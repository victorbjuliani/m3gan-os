use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant, SystemTime};

use rusqlite::Connection;

use crate::banco::{
    ARQUIVO, Banco, PASSOS, do_arquivo, do_sqlite, ler_por_fora, lido, migrar, refazer, separar,
};
use crate::canal::Ordem;
use crate::*;

#[cfg(unix)]
mod disco_ruim;

/// Pasta própria de cada teste, apagada no fim.
pub(super) struct Pasta(pub(super) PathBuf);

impl Pasta {
    pub(super) fn nova() -> Self {
        static PROXIMA: AtomicU32 = AtomicU32::new(0);
        let nome = format!(
            "interacoes-{}-{}",
            std::process::id(),
            PROXIMA.fetch_add(1, Ordering::Relaxed)
        );
        let pasta = std::env::temp_dir().join(nome);
        fs::create_dir(&pasta).unwrap();
        Self(pasta)
    }

    /// O registro de quem já disse que ele pode guardar.
    pub(super) fn abrir(&self) -> CanalDaPessoa {
        let canal = self.abrir_sem_resposta();
        if !canal.ajustes().unwrap().respondeu {
            canal.responder(true).unwrap();
        }
        canal
    }

    pub(super) fn abrir_sem_resposta(&self) -> CanalDaPessoa {
        CanalDaPessoa::abrir(&self.0).unwrap()
    }

    pub(super) fn arquivo(&self) -> PathBuf {
        self.0.join(ARQUIVO)
    }

    /// Procura nos bytes de tudo o que está na pasta, incluindo o diário do SQLite.
    pub(super) fn contem(&self, trecho: &str) -> bool {
        fs::read_dir(&self.0).unwrap().any(|arquivo| {
            let bytes = fs::read(arquivo.unwrap().path()).unwrap();
            bytes
                .windows(trecho.len())
                .any(|parte| parte == trecho.as_bytes())
        })
    }
}

impl Drop for Pasta {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Apaga o que está na lista agora, como a janela faz.
pub(super) fn apagar_tudo(canal: &CanalDaPessoa) -> Result<(), Erro> {
    let lista = canal.listar()?;
    canal.apagar_tudo(lista.iter().map(|interacao| interacao.id).collect())
}

pub(super) fn dados() -> Dados {
    Dados {
        quando: SystemTime::now(),
        apps: vec![App::novo("com.exemplo.Agenda").unwrap()],
        passos: 3,
        resultado: Resultado::Concluido,
        duracao: Duration::from_millis(1500),
        custo_em_microdolares: Some(420),
        leu_de_fora: false,
    }
}

pub(super) fn pedidos(canal: &CanalDaPessoa) -> Vec<String> {
    let lista = canal.listar().unwrap();
    lista
        .into_iter()
        .map(|interacao| interacao.pedido)
        .collect()
}

#[test]
fn guarda_todos_os_campos_e_sobrevive_a_reabertura() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let mut esperados = dados();
    esperados
        .apps
        .push(App::novo("com.exemplo.Correio").unwrap());
    esperados.leu_de_fora = true;
    let id = canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "abre a agenda".into(),
        esperados.clone(),
    );
    canal.avaliar(id, Avaliacao::Boa);
    canal.indicar_trabalho(id, "Projeto Girassol".into());
    drop(canal);

    let lista = pasta.abrir().listar().unwrap();
    assert_eq!(lista.len(), 1);
    let lida = &lista[0];
    assert_eq!(lida.id, id);
    assert_eq!(lida.origem, Origem::Voz);
    assert_eq!(lida.pedido, "abre a agenda");
    assert_eq!(lida.avaliacao, Some(Avaliacao::Boa));
    assert_eq!(lida.trabalho.as_deref(), Some("Projeto Girassol"));
    assert_eq!(lida.corrige, None);
    let diferenca = esperados.quando.duration_since(lida.dados.quando).unwrap();
    assert!(diferenca < Duration::from_millis(1), "{diferenca:?}");
    esperados.quando = lida.dados.quando;
    assert_eq!(lida.dados, esperados);
}

#[test]
fn guarda_cada_resultado_e_o_custo_vazio() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let todos = [
        Resultado::Concluido,
        Resultado::SemConfirmacao,
        Resultado::Parado,
        Resultado::Recusado,
        Resultado::Travou,
    ];
    for resultado in todos {
        let sem_custo = Dados {
            resultado,
            custo_em_microdolares: None,
            ..dados()
        };
        canal.registrar(canal.marcar(), Meio::Texto, "x".into(), sem_custo);
    }
    let lista = canal.listar().unwrap();
    let lidos: Vec<_> = lista.iter().rev().map(|i| i.dados.resultado).collect();
    assert_eq!(lidos, todos);
    assert!(
        lista
            .iter()
            .all(|i| i.dados.custo_em_microdolares.is_none())
    );
}

#[test]
fn so_o_canal_da_pessoa_grava_voz_ou_texto() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "a".into(), dados());
    canal.registrar(canal.marcar(), Meio::Texto, "b".into(), dados());
    let de_fora = canal.canal_de_fora();
    de_fora.registrar(de_fora.marcar(), "c".into(), dados());
    let origens: Vec<_> = canal.listar().unwrap().iter().map(|i| i.origem).collect();
    assert_eq!(origens, [Origem::OutroPrograma, Origem::Texto, Origem::Voz]);
}

#[test]
fn correcao_fica_ligada_e_sobrevive_ao_fim_da_corrigida() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let errada = canal.registrar(canal.marcar(), Meio::Voz, "abre o correio".into(), dados());
    let certa = canal.corrigir(
        errada,
        canal.marcar(),
        Meio::Voz,
        "não, a agenda".into(),
        dados(),
    );
    assert_eq!(canal.listar().unwrap()[0].corrige, Some(errada));

    assert!(canal.apagar(errada).unwrap());
    let atrasada = canal.corrigir(
        errada,
        canal.marcar(),
        Meio::Texto,
        "a agenda".into(),
        dados(),
    );
    let lista = canal.listar().unwrap();
    assert_eq!(
        lista.iter().map(|i| i.id).collect::<Vec<_>>(),
        [atrasada, certa]
    );
    assert_eq!(lista[0].origem, Origem::Texto);
    assert_eq!(lista[1].origem, Origem::Voz);
    assert!(lista.iter().all(|i| i.corrige.is_none()));
    assert_eq!(canal.falhas(), 0);
}

#[test]
fn gravar_nao_espera_o_banco() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let (soltar, preso) = mpsc::channel::<()>();
    let segurar = move |_: &mut Banco| {
        let _ = preso.recv();
    };
    canal.porta.mandar(Ordem::Controlar(Box::new(segurar)));
    let (avisar, voltaram) = mpsc::channel();
    let no_prazo = thread::scope(|escopo| {
        escopo.spawn(|| {
            let id = canal.registrar(canal.marcar(), Meio::Voz, "um".into(), dados());
            canal.corrigir(id, canal.marcar(), Meio::Voz, "dois".into(), dados());
            canal.avaliar(id, Avaliacao::Ruim);
            canal.indicar_trabalho(id, "Projeto".into());
            canal
                .canal_de_fora()
                .registrar(canal.marcar(), "três".into(), dados());
            avisar.send(()).unwrap();
        });
        // A gravação só é solta depois desta espera.
        let no_prazo = voltaram.recv_timeout(Duration::from_secs(60)).is_ok();
        soltar.send(()).unwrap();
        no_prazo
    });
    assert!(no_prazo, "alguma gravação esperou o banco");
    assert_eq!(pedidos(&canal), ["três", "dois", "um"]);
}

#[test]
fn canal_fechado_nao_trava_quem_pede() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let de_fora = canal.canal_de_fora();
    let (avisar, fechou) = mpsc::channel();
    thread::spawn(move || {
        drop(canal);
        avisar.send(()).unwrap();
    });
    let no_prazo = fechou.recv_timeout(Duration::from_secs(60)).is_ok();
    assert!(no_prazo, "o canal não fechou");
    de_fora.registrar(de_fora.marcar(), "tarde demais".into(), dados());
    assert_eq!(de_fora.porta.falhas.load(Ordering::Relaxed), 1);
    assert!(matches!(
        de_fora.porta.pedir(|_| Ok(())),
        Err(Erro::Fechado)
    ));
}

/// Textos de vários tamanhos, dos que cabem numa página aos que ocupam a página inteira.
pub(super) fn encher(canal: &CanalDaPessoa, dados: &Dados) -> Vec<Id> {
    let registrar = |n: usize| {
        let pedido = format!("girassol {}", "azul ".repeat(n * 7 % 90));
        let id = canal.registrar(canal.marcar(), Meio::Voz, pedido, dados.clone());
        canal.indicar_trabalho(id, "Projeto Margarida".into());
        id
    };
    (0..120).map(registrar).collect()
}

#[test]
fn apagar_uma_remove_do_arquivo_e_so_ela() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "fica".into(), dados());
    let id = canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    assert_eq!(canal.listar().unwrap().len(), 2);
    assert!(pasta.contem("girassol"), "o teste precisa enxergar o texto");
    assert!(canal.apagar(id).unwrap());
    // Com o banco ainda aberto, quando o diário do SQLite está na pasta.
    assert!(!pasta.contem("girassol"));
    assert!(!canal.apagar(id).unwrap());
    assert_eq!(pedidos(&canal), ["fica"]);
}

#[test]
fn apagar_uma_a_uma_nao_deixa_resto() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let mut ids = encher(&canal, &dados());
    // Fora de ordem, para o SQLite juntar e dividir páginas no caminho.
    ids.sort_by_key(|id| id.0 * 37 % 101);
    for id in ids {
        assert!(canal.apagar(id).unwrap());
    }
    assert!(!pasta.contem("girassol"));
    assert!(!pasta.contem("Margarida"));
}

#[test]
fn trocar_o_trabalho_nao_deixa_o_nome_antigo_no_arquivo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let id = canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
    canal.indicar_trabalho(id, "Projeto Margarida".into());
    canal.indicar_trabalho(id, "Outro".into());
    canal.listar().unwrap();
    assert!(!pasta.contem("Margarida"));
}

#[test]
fn numero_apagado_nao_volta() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let antiga = canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
    apagar_tudo(&canal).unwrap();
    drop(canal);
    let canal = pasta.abrir();
    let nova = canal.registrar(canal.marcar(), Meio::Voz, "y".into(), dados());
    assert!(nova.0 > antiga.0);
}

#[test]
fn marca_de_leitura_e_origem_nao_mudam() {
    for leu_de_fora in [true, false] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        let dados = Dados {
            leu_de_fora,
            ..dados()
        };
        canal
            .canal_de_fora()
            .registrar(canal.marcar(), "x".into(), dados);
        drop(canal);
        let direto = Connection::open(pasta.arquivo()).unwrap();
        for troca in ["leu_de_fora = NOT leu_de_fora", "origem = 'voz'"] {
            let feito = direto.execute(&format!("UPDATE interacoes SET {troca}"), []);
            assert!(feito.is_err(), "{troca}");
        }
    }
}

#[cfg(unix)]
#[test]
fn so_o_dono_le_o_banco_e_o_diario() {
    use std::os::unix::fs::PermissionsExt;
    let pasta = Pasta::nova();
    let conferir = || {
        let mut vistos = 0;
        for arquivo in fs::read_dir(&pasta.0).unwrap() {
            let arquivo = arquivo.unwrap();
            let modo = arquivo.metadata().unwrap().permissions().mode() & 0o777;
            assert_eq!(modo, 0o600, "{:?}", arquivo.file_name());
            vistos += 1;
        }
        vistos
    };
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
    canal.listar().unwrap();
    assert_eq!(conferir(), 2, "banco e diário");
    drop(canal);

    fs::set_permissions(pasta.arquivo(), fs::Permissions::from_mode(0o644)).unwrap();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "y".into(), dados());
    canal.listar().unwrap();
    assert_eq!(conferir(), 2, "banco e diário");
}

#[test]
fn segunda_copia_do_app_nao_abre_o_mesmo_banco() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    // Cada recusa leva 1 segundo. Sem o limite da caixa, o SQLite esperaria 5. A máquina
    // lenta pode atrasar uma tentativa, então basta que uma volte antes de 4.
    let inicio = Instant::now();
    loop {
        let tentativa = Instant::now();
        let segunda = CanalDaPessoa::abrir(&pasta.0);
        assert!(matches!(segunda, Err(Erro::Banco(_))));
        if tentativa.elapsed() < Duration::from_secs(4) {
            break;
        }
        assert!(inicio.elapsed() < Duration::from_secs(60), "espera demais");
    }
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
    assert_eq!(pedidos(&canal), ["x"]);
}

#[test]
fn migracao_leva_os_dados_e_desfaz_se_falhar() {
    let versao = |conexao: &Connection| -> u32 {
        let ler = |linha: &rusqlite::Row<'_>| linha.get(0);
        conexao
            .pragma_query_value(None, "user_version", ler)
            .unwrap()
    };
    let mut conexao = Connection::open_in_memory().unwrap();
    let v1 = "CREATE TABLE t (a TEXT); INSERT INTO t VALUES ('dado');";
    let v2 = "ALTER TABLE t ADD COLUMN b INTEGER NOT NULL DEFAULT 7;";
    migrar(&mut conexao, &[v1]).unwrap();
    assert_eq!(versao(&conexao), 1);

    assert!(migrar(&mut conexao, &[v1, v2, "NADA"]).is_err());
    assert_eq!(versao(&conexao), 1);
    assert!(conexao.prepare("SELECT b FROM t").is_err());

    // Aqui só o COMMIT falha.
    let orfa = "CREATE TABLE f (a INTEGER REFERENCES p (a) DEFERRABLE INITIALLY DEFERRED);
        CREATE TABLE p (a INTEGER PRIMARY KEY); INSERT INTO f VALUES (9);";
    assert!(migrar(&mut conexao, &[v1, orfa]).is_err());
    assert_eq!(versao(&conexao), 1);

    for _ in 0..2 {
        migrar(&mut conexao, &[v1, v2]).unwrap();
        assert_eq!(versao(&conexao), 2);
        let ler = |linha: &rusqlite::Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        let lido: (String, i64) = conexao.query_row("SELECT * FROM t", [], ler).unwrap();
        assert_eq!(lido, ("dado".into(), 7));
    }
    assert!(matches!(
        migrar(&mut conexao, &[v1]),
        Err(Erro::VersaoMaisNova)
    ));
}

#[test]
fn segredo_nao_chega_ao_arquivo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let segredo = "a minha senha é girassol";
    let id = canal.registrar(canal.marcar(), Meio::Voz, segredo.into(), dados());
    canal.corrigir(id, canal.marcar(), Meio::Texto, segredo.into(), dados());
    canal
        .canal_de_fora()
        .registrar(canal.marcar(), segredo.into(), dados());
    canal.indicar_trabalho(id, segredo.into());
    let lista = canal.listar().unwrap();
    assert!(lista.iter().all(|i| i.pedido == MARCA));
    assert_eq!(lista[2].trabalho.as_deref(), Some(MARCA));
    assert!(!pasta.contem("girassol"));
}

#[test]
fn falha_ao_gravar_so_soma_no_contador() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let rodar = |sql: &'static str| {
        let feito = canal
            .porta
            .pedir(move |banco| Ok(banco.conexao.execute_batch(sql)?));
        feito.unwrap();
    };
    let id = canal.registrar(canal.marcar(), Meio::Voz, "guardado".into(), dados());
    rodar(
        "CREATE TEMP TRIGGER i BEFORE INSERT ON interacoes BEGIN SELECT RAISE(ABORT, 'i'); END;
         CREATE TEMP TRIGGER u BEFORE UPDATE ON interacoes BEGIN SELECT RAISE(ABORT, 'u'); END;
         CREATE TEMP TRIGGER d BEFORE DELETE ON interacoes BEGIN SELECT RAISE(ABORT, 'd'); END;",
    );
    canal.registrar(canal.marcar(), Meio::Voz, "perdido".into(), dados());
    canal.avaliar(id, Avaliacao::Boa);
    canal.indicar_trabalho(id, "Projeto".into());
    // Apagar que falha é erro, e não "já não existia".
    assert!(matches!(canal.apagar(id), Err(Erro::Banco(_))));
    assert!(matches!(apagar_tudo(&canal), Err(Erro::Banco(_))));
    assert_eq!(canal.falhas(), 3);
    rodar("DROP TRIGGER i; DROP TRIGGER u; DROP TRIGGER d;");
    canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois", "guardado"]);
    assert_eq!(canal.falhas(), 3);
}

#[test]
fn abre_no_modo_que_apaga_de_verdade() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let modo = canal.porta.pedir(|banco| {
        let texto = |linha: &rusqlite::Row<'_>| linha.get::<_, String>(0);
        let numero = |linha: &rusqlite::Row<'_>| linha.get::<_, i64>(0);
        let conexao = &banco.conexao;
        Ok((
            conexao.pragma_query_value(None, "secure_delete", numero)?,
            conexao.pragma_query_value(None, "journal_mode", texto)?,
            conexao.pragma_query_value(None, "locking_mode", texto)?,
            // Quanto a segunda cópia do app espera, em milissegundos.
            conexao.pragma_query_value(None, "busy_timeout", numero)?,
            // O que o SQLite guarda enquanto trabalha fica na memória.
            conexao.pragma_query_value(None, "temp_store", numero)?,
        ))
    });
    let esperado = (1, "truncate".into(), "exclusive".into(), 1000, 2);
    assert_eq!(modo.unwrap(), esperado);
}

#[test]
fn banco_mais_novo_que_o_app_nao_abre() {
    let pasta = Pasta::nova();
    drop(pasta.abrir());
    let direto = Connection::open(pasta.arquivo()).unwrap();
    direto.pragma_update(None, "user_version", 99).unwrap();
    drop(direto);
    let aberto = CanalDaPessoa::abrir(&pasta.0);
    assert!(matches!(aberto, Err(Erro::VersaoMaisNova)));
}

/// Muda o arquivo por fora do app, sem deixar nele o que havia antes. Enquanto muda, as tabelas
/// aceitam qualquer coisa. Depois, voltam a conferir o que é gravado.
pub(super) fn mexer(pasta: &Pasta, sql: &str) {
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let rodar = |sql: &str| direto.execute_batch(sql).unwrap();
    let trocar = |por: &str| {
        rodar(&format!(
            "PRAGMA writable_schema = ON;
             UPDATE sqlite_schema SET sql = {por}
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%';
             PRAGMA writable_schema = RESET;"
        ))
    };
    rodar(
        "PRAGMA secure_delete = ON; PRAGMA foreign_keys = OFF;
         CREATE TEMP TABLE esquema AS SELECT name AS nome, sql AS era FROM sqlite_schema;
         DROP TRIGGER marcas_nao_mudam;",
    );
    // O número da linha continua sendo a chave.
    let mut solta = "replace(sql, 'INTEGER PRIMARY', '@')".to_string();
    for tirar in [" NOT NULL", " STRICT", " INTEGER", " TEXT"] {
        solta = format!("replace({solta}, '{tirar}', '')");
    }
    trocar(&format!("replace({solta}, '@', 'INTEGER PRIMARY')"));
    rodar(sql);
    trocar("(SELECT era FROM esquema WHERE nome = name)");
    // Com o esquema inteiro de volta, o registro só vê o que `sql` mudou.
    let gatilho = "SELECT era FROM esquema WHERE nome = 'marcas_nao_mudam'";
    let gatilho = direto.query_row(gatilho, [], |linha| linha.get::<_, String>(0));
    rodar(&gatilho.unwrap());
}

/// Três pedidos, com o do meio corrigido pelo último e estragado.
fn com_uma_estragada(troca: &str) -> (Pasta, CanalDaPessoa) {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let marca = canal.marcar();
    let antes = canal.registrar(marca, Meio::Voz, "antes".into(), dados());
    let meio = canal.corrigir(antes, marca, Meio::Voz, "girassol".into(), dados());
    canal.corrigir(meio, marca, Meio::Voz, "depois".into(), dados());
    drop(canal);
    let mudar = format!("UPDATE interacoes SET {troca} WHERE pedido = 'girassol'");
    mexer(&pasta, &mudar);
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    (pasta, canal)
}

#[test]
fn linha_estragada_nao_esconde_as_outras_e_some_ao_apagar_tudo() {
    for troca in [
        "resultado = 'outro'",
        "origem = 'outra'",
        "apps = 'x'",
        "apps = '[\"Contrato da Marina.docx\"]'",
        "avaliacao = 'média'",
        "passos = -1",
        "passos = 1 << 40",
        "passos = 'x'",
        "passos = NULL",
        "passos = 1.5",
        "custo_em_microdolares = -1",
        "duracao_em_ms = -1",
        "leu_de_fora = 'x'",
        "leu_de_fora = -1",
        "leu_de_fora = 7",
        "trabalho = x'ff'",
        "quando = -1",
        "quando = 'ontem'",
        "quando = 253402300800000",
        "id = 0",
        "id = (1 << 53) + 1",
        "id = 9223372036854775807",
    ] {
        let (pasta, canal) = com_uma_estragada(troca);
        let lido = canal.ler().unwrap();
        assert_eq!(
            (lido.interacoes.len(), lido.ilegiveis.len()),
            (2, 1),
            "{troca}"
        );
        assert_eq!(pedidos(&canal), ["depois", "antes"], "{troca}");
        assert!(lido.interacoes[0].corrige.is_none(), "{troca}");
        let copia: serde_json::Value = serde_json::from_str(&canal.exportar().unwrap()).unwrap();
        assert_eq!(copia["interacoes"][1]["pedido"], "antes");
        assert_eq!(copia["ilegiveis"], 1, "{troca}");
        // Ela continua guardada até a pessoa decidir ou o prazo passar.
        assert!(pasta.contem("girassol"));
        drop(canal);

        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        assert_eq!(canal.ler().unwrap().ilegiveis.len(), 1, "{troca}");
        canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
        assert_eq!((pedidos(&canal).len(), canal.falhas()), (3, 0), "{troca}");
        assert!(canal.apagar(Id(1)).unwrap(), "{troca}");

        // A pessoa só viu as outras duas. Se elas mudaram, nada some.
        assert!(matches!(canal.apagar_tudo(vec![Id(3)]), Err(Erro::Mudou)));
        assert_eq!(canal.ler().unwrap().ilegiveis.len(), 1);
        apagar_tudo(&canal).unwrap();
        let lido = canal.ler().unwrap();
        assert_eq!(
            (lido.interacoes.len(), lido.ilegiveis.len()),
            (0, 0),
            "{troca}"
        );
        assert!(!pasta.contem("girassol"), "{troca}");
    }
}

/// Uma correção estragada seria regravada ao apagar a corrigida, e o banco recusaria.
#[test]
fn correcao_estragada_nao_trava_nenhuma_ordem() {
    let (pasta, canal) = com_uma_estragada("passos = 'x', leu_de_fora = 'x', pedido = x'ff'");
    canal.pausar().unwrap();
    canal.retomar().unwrap();
    canal.responder(true).unwrap();
    canal.definir_prazo(30, vec![], 0).unwrap();
    assert!(canal.apagar(Id(1)).unwrap());
    canal.apagar_tudo(vec![Id(3)]).unwrap();
    assert_eq!(canal.falhas(), 0);
    assert!(!pasta.contem("girassol"));
    // Nesta mesma abertura, apagar um pedido ainda solta a correção dele.
    let marca = canal.marcar();
    let um = canal.registrar(marca, Meio::Voz, "um".into(), dados());
    canal.corrigir(um, marca, Meio::Voz, "dois".into(), dados());
    assert!(canal.apagar(um).unwrap());
    assert!(canal.listar().unwrap()[0].corrige.is_none());
}

#[test]
fn corrigida_e_correcao_estragadas_saem_juntas() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let marca = canal.marcar();
    let um = canal.registrar(marca, Meio::Voz, "um".into(), dados());
    canal.corrigir(um, marca, Meio::Voz, "dois".into(), dados());
    drop(canal);
    mexer(&pasta, "UPDATE interacoes SET passos = 'x'");
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert_eq!(canal.ler().unwrap().ilegiveis.len(), 2);
    assert!(pedidos(&canal).is_empty());
}

/// Nada entra nem vence até a pessoa responder de novo.
#[test]
fn ajustes_estragados_nao_valem_como_resposta() {
    for troca in [
        "DELETE FROM ajustes",
        "UPDATE ajustes SET prazo_em_dias = -1",
        "UPDATE ajustes SET prazo_em_dias = 65536",
        "UPDATE ajustes SET prazo_em_dias = 1.5",
        "UPDATE ajustes SET prazo_em_dias = NULL",
        "UPDATE ajustes SET respondeu = 7",
        "UPDATE ajustes SET respondeu = 1.0",
        "UPDATE ajustes SET respondeu = '1'",
        "UPDATE ajustes SET pausado = 0.0",
        "UPDATE ajustes SET pausado = '0'",
        "UPDATE ajustes SET respondeu = 'x'",
        "UPDATE ajustes SET pausado = 7",
        "UPDATE ajustes SET pausado = NULL",
        "INSERT INTO ajustes (rowid, pausado, prazo_em_dias, respondeu) VALUES (0, 0, 1, 1)",
        "INSERT INTO ajustes (pausado, prazo_em_dias, respondeu) VALUES ('x', 'x', 'x')",
    ] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        canal.definir_prazo(365, vec![], 0).unwrap();
        let velha = Dados {
            quando: SystemTime::now() - Duration::from_secs(200 * 24 * 60 * 60),
            ..dados()
        };
        canal.registrar(canal.marcar(), Meio::Voz, "antes".into(), velha);
        canal.pausar().unwrap();
        drop(canal);
        mexer(&pasta, troca);

        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        canal.registrar(canal.marcar(), Meio::Voz, "sem o sim".into(), dados());
        let lido = canal.ler().unwrap();
        let (ajustes, pedidos) = (lido.ajustes, pedidos(&canal));
        assert!(!ajustes.respondeu && !ajustes.pausado, "{troca}");
        assert_eq!(
            (ajustes.prazo_em_dias, lido.ilegiveis.len()),
            (90, 0),
            "{troca}"
        );
        assert_eq!(pedidos, ["antes"], "{troca}");
        assert!(canal.exportar().is_ok(), "{troca}");
        canal.responder(false).unwrap();
        drop(canal);
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        assert!(canal.ajustes().unwrap().pausado, "{troca}");
    }
}

#[test]
fn arquivo_bom_nao_muda_ao_abrir() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let marca = canal.marcar();
    let um = canal.registrar(marca, Meio::Voz, "um".into(), dados());
    canal.corrigir(um, marca, Meio::Texto, "dois".into(), dados());
    canal.pausar().unwrap();
    let antes = serde_json::to_value(canal.ler().unwrap()).unwrap();
    drop(canal);
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert_eq!(serde_json::to_value(canal.ler().unwrap()).unwrap(), antes);
}

/// O maior número que fica ainda deixa a numeração seguir.
#[test]
fn numero_no_teto_nao_trava_os_seguintes() {
    let (pasta, mut canal) = com_uma_estragada("id = 1 << 53");
    for pedido in ["um", "dois"] {
        canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados());
        drop(canal);
        canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    }
    assert_eq!(canal.ler().unwrap().ilegiveis.len(), 0);
    let esperados = ["girassol", "dois", "um", "depois", "antes"];
    assert_eq!(pedidos(&canal), esperados);
}

/// Ela não pode se ligar a um pedido futuro que receba o número.
#[test]
fn correcao_de_um_pedido_que_nao_existe_perde_a_ligacao() {
    for troca in ["corrige = -1", "corrige = 777"] {
        let (_pasta, canal) = com_uma_estragada(troca);
        let lido = canal.ler().unwrap();
        assert_eq!((lido.interacoes.len(), lido.ilegiveis.len()), (3, 0));
        assert!(lido.interacoes[1].corrige.is_none(), "{troca}");
        assert_eq!(lido.interacoes[0].corrige, Some(Id(2)));
    }
}

/// O conserto é recusado, mas tudo dá para ler.
#[test]
fn sem_conseguir_consertar_o_que_se_le_continua_aberto() {
    let abrir = || {
        com_uma_estragada(
            "corrige = 777; CREATE TRIGGER t BEFORE UPDATE ON interacoes
                BEGIN SELECT RAISE(ABORT, 't'); END; SELECT 1 FROM interacoes",
        )
    };
    let (_pasta, canal) = abrir();
    assert_eq!(canal.ler().unwrap().interacoes.len(), 3);
    apagar_tudo(&canal).unwrap();

    // Os índices continuam valendo depois do conserto que se desfez.
    let (pasta, canal) = abrir();
    canal.corrigir(Id(1), canal.marcar(), Meio::Voz, "nova".into(), dados());
    assert_eq!(canal.ler().unwrap().interacoes.len(), 4);
    drop(canal);
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql = "SELECT integrity_check FROM pragma_integrity_check(1)";
    let conferido = direto.query_row(sql, [], |linha| linha.get::<_, String>(0));
    assert_eq!(conferido.unwrap(), "ok");
}

/// Em alguns estragos no índice, a conferência do SQLite devolve erro em vez de dizer o problema.
#[test]
fn indice_que_nem_se_confere_nao_impede_abrir() {
    let mut falharam = 0;
    for byte in 1..=7 {
        for bit in 0..8 {
            let pasta = Pasta::nova();
            let canal = pasta.abrir();
            canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
            drop(canal);
            let total = "INSERT INTO totais VALUES ('2026-08', 'voz', 'parado', 5, 5, 5, 5, 0)";
            mexer(&pasta, total);
            let direto = Connection::open(pasta.arquivo()).unwrap();
            let raiz = "SELECT rootpage FROM sqlite_schema WHERE name = 'totais_chave'";
            let raiz: u32 = direto.query_row(raiz, [], |linha| linha.get(0)).unwrap();
            let raiz = raiz as usize;
            drop(direto);
            // O cabeçalho da única entrada do índice fica logo antes do texto dela.
            let mut bytes = fs::read(pasta.arquivo()).unwrap();
            let pagina = &mut bytes[(raiz - 1) * 4096..raiz * 4096];
            let chave = b"2026-08vozparado";
            let texto = pagina.windows(chave.len()).position(|parte| parte == chave);
            pagina[texto.unwrap() - byte] ^= 1 << bit;
            fs::write(pasta.arquivo(), bytes).unwrap();
            let direto = Connection::open(pasta.arquivo()).unwrap();
            let conferir = "SELECT integrity_check FROM pragma_integrity_check(1)";
            let conferido = direto.query_row(conferir, [], |linha| linha.get::<_, String>(0));
            falharam += u32::from(conferido.is_err());
            drop(direto);
            // A página do índice deixou de ser uma página: nem apagá-lo o SQLite consegue.
            if conferido.is_ok_and(|texto| texto.contains("Tree")) {
                continue;
            }

            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            let lido = canal.ler().unwrap();
            assert_eq!(
                (lido.totais.len(), lido.ilegiveis.len()),
                (1, 0),
                "{byte} {bit}"
            );
            apagar_tudo(&canal).unwrap();
        }
    }
    assert!(falharam > 0, "nenhum caso chegou à conferência que falha");
}

/// Com um pedido repetido, o arquivo não tem conserto. Aqui um gatilho também não deixa mudar nele o que
/// o conserto antigo mudaria.
fn sem_conserto_nenhum(sql: &str) -> Pasta {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for _ in 0..3 {
        canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    }
    drop(canal);
    mexer(&pasta, sql);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    trocar_o_numero(&mut bytes, pagina(&pasta, "interacoes"), 3, 2);
    fs::write(pasta.arquivo(), bytes).unwrap();
    pasta
}

/// Um sim estragado não pode valer só porque o conserto falhou.
#[test]
fn ajustes_estragados_sem_conserto_nao_abrem() {
    let pasta = sem_conserto_nenhum(
        "UPDATE ajustes SET respondeu = 7; CREATE TRIGGER t BEFORE DELETE ON ajustes
            BEGIN SELECT RAISE(ABORT, 't'); END;",
    );
    let aberto = CanalDaPessoa::abrir(&pasta.0);
    assert!(matches!(aberto, Err(Erro::Banco(_))));
}

/// Se tudo dá para ler, o registro abre sem conserto nenhum.
#[test]
fn sem_conserto_nenhum_o_que_se_le_continua_a_vista() {
    let pasta = sem_conserto_nenhum(
        "UPDATE interacoes SET corrige = 777; CREATE TRIGGER t BEFORE UPDATE ON interacoes
            BEGIN SELECT RAISE(ABORT, 't'); END;",
    );
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert_eq!((pedidos(&canal).len(), canal.falhas()), (3, 1));
    let ligadas = |banco: &mut Banco| {
        let ler = |linha: &rusqlite::Row<'_>| linha.get::<_, bool>(0);
        Ok(banco
            .conexao
            .pragma_query_value(None, "foreign_keys", ler)?)
    };
    assert!(canal.porta.pedir(ligadas).unwrap());
}

/// Um sim estragado não vale, mesmo se o arquivo não deixa apagá-lo.
#[test]
fn ajustes_estragados_que_nao_saem_nao_valem() {
    let pasta = Pasta::nova();
    drop(pasta.abrir());
    mexer(
        &pasta,
        "UPDATE ajustes SET respondeu = 7; CREATE TRIGGER t BEFORE DELETE ON ajustes
            BEGIN SELECT RAISE(ABORT, 't'); END;",
    );
    let canal = pasta.abrir_sem_resposta();
    assert!(!canal.ajustes().unwrap().respondeu);
}

/// Troca uma letra nos bytes do arquivo, uma ocorrência por vez: na tabela ou no índice.
#[test]
fn uma_letra_trocada_nos_bytes_nao_trava_nenhuma_ordem() {
    let achar = |bytes: &[u8], de: &str| -> Vec<usize> {
        let janelas = bytes.windows(de.len()).enumerate();
        let iguais = janelas.filter(|(_, parte)| *parte == de.as_bytes());
        iguais.map(|(lugar, _)| lugar).collect()
    };
    for (de, por) in [
        ("2026-08vozparado", "2026-08vozparadp"),
        ("2026-08vozparado", "2026-08voxparado"),
        ("2026-08vozparado", "2026/08vozparado"),
        // Fica com a mesma chave do outro total.
        ("2026-08vozparado", "2026-09vozparado"),
        ("2026-09vozparado", "2026-08vozparado"),
    ] {
        let mut sumiu = [0; 2];
        for vez in 0..2 {
            let pasta = Pasta::nova();
            let canal = pasta.abrir();
            canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
            drop(canal);
            mexer(
                &pasta,
                "INSERT INTO totais VALUES ('2026-08', 'voz', 'parado', 5, 5, 5, 5, 0),
                    ('2026-09', 'voz', 'parado', 7, 7, 7, 7, 0),
                    ('2026-08', 'texto', 'parado', 1, 1, 1, 1, 0),
                    ('2026-08', 'voz', 'concluido', 1, 1, 1, 1, 0)",
            );
            let mut bytes = fs::read(pasta.arquivo()).unwrap();
            let lugares = achar(&bytes, de);
            assert_eq!(lugares.len(), 2, "uma na tabela e outra no índice");
            bytes[lugares[vez]..][..por.len()].copy_from_slice(por.as_bytes());
            fs::write(pasta.arquivo(), bytes).unwrap();

            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            let lido = canal.ler().unwrap();
            assert_eq!(pedidos(&canal), ["nova"], "{por} {vez}");
            sumiu[vez] = lido.ilegiveis.len();
            assert_eq!(lido.totais.len() + sumiu[vez], 4, "{por} {vez}");
            // De dois com a mesma chave, fica o primeiro.
            if sumiu[vez] == 1 && por.ends_with("vozparado") && !por.contains('/') {
                assert!(lido.totais.iter().any(|total| total.quantidade == 5));
            }
            assert!(canal.exportar().is_ok());
            canal.definir_prazo(30, vec![], 0).unwrap();
            apagar_tudo(&canal).unwrap();
            let lido = canal.ler().unwrap();
            assert_eq!(
                (lido.totais.len(), lido.ilegiveis.len(), canal.falhas()),
                (0, 0, 0)
            );
        }
        // Só no índice, os dois totais continuam bons.
        sumiu.sort_unstable();
        assert_eq!(sumiu, [0, 1], "{por}");
    }
}

/// Sem a numeração do SQLite, a seguinte ainda não bate nas que existem.
#[test]
fn numeracao_perdida_nao_perde_pedido() {
    for troca in [
        "DELETE FROM sqlite_sequence",
        "UPDATE sqlite_sequence SET seq = 9223372036854775807",
        "UPDATE sqlite_sequence SET seq = 'x'",
        "UPDATE sqlite_sequence SET seq = 2.5",
    ] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        canal.registrar(canal.marcar(), Meio::Voz, "um".into(), dados());
        canal.registrar(canal.marcar(), Meio::Voz, "dois".into(), dados());
        drop(canal);
        mexer(&pasta, troca);
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        canal.registrar(canal.marcar(), Meio::Voz, "três".into(), dados());
        assert_eq!(pedidos(&canal), ["três", "dois", "um"], "{troca}");
        assert_eq!(canal.falhas(), 0, "{troca}");
    }
}

#[test]
fn queda_da_gravacao_nao_derruba_quem_pede() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let caiu = canal.porta.pedir::<()>(|_| panic!("queda de propósito"));
    assert!(matches!(caiu, Err(Erro::Fechado)));
    assert!(matches!(canal.listar(), Err(Erro::Fechado)));
}

#[test]
fn apagar_tudo_nao_deixa_resto() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    encher(&canal, &dados());
    assert_eq!(canal.listar().unwrap().len(), 120);
    assert!(
        pasta.contem("Margarida"),
        "o teste precisa enxergar o texto"
    );
    apagar_tudo(&canal).unwrap();
    assert!(canal.listar().unwrap().is_empty());
    for texto in ["girassol", "Margarida", "com.exemplo"] {
        assert!(!pasta.contem(texto), "{texto}");
    }
}

/// Onde começa a página da tabela no arquivo.
fn pagina(pasta: &Pasta, tabela: &str) -> usize {
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql = "SELECT rootpage FROM sqlite_schema WHERE name = ?1";
    let raiz: u32 = direto
        .query_row(sql, [tabela], |linha| linha.get(0))
        .unwrap();
    (raiz as usize - 1) * 4096
}

/// Troca a primeira letra do tipo no esquema. O SQLite usa a tabela, e o `VACUUM` não a vê.
fn trocar_o_tipo(bytes: &mut [u8], tipo_e_nome: &str) {
    let mut trechos = bytes[..4096].windows(tipo_e_nome.len());
    let onde = trechos.position(|trecho| trecho == tipo_e_nome.as_bytes());
    bytes[onde.unwrap()] ^= 32;
}

/// Faz uma tabela apontar para a página da outra.
fn dividir_a_pagina(bytes: &mut [u8], tabela: &str, outra: &str) {
    // O número da página vem logo depois do tipo e dos dois nomes.
    let numero = |nome: &str| {
        let comeco = format!("table{nome}{nome}");
        let mut trechos = bytes[..4096].windows(comeco.len());
        let onde = trechos.position(|trecho| trecho == comeco.as_bytes());
        onde.unwrap() + comeco.len()
    };
    let (de, para) = (numero(outra), numero(tabela));
    bytes[para] = bytes[de];
}

/// O tipo, o nome e o SQL de cada parte do esquema.
fn esquema(pasta: &Pasta) -> Vec<String> {
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql =
        "SELECT type || ' ' || name || ' ' || coalesce(sql, '') FROM sqlite_schema ORDER BY 1";
    let mut consulta = direto.prepare(sql).unwrap();
    let partes = consulta.query_map([], |linha| linha.get(0)).unwrap();
    partes.collect::<Result<_, _>>().unwrap()
}

/// Estraga o arquivo e confere que, com sucesso, nada sobra nele e a escolha da pessoa continua.
#[test]
fn apagar_tudo_num_arquivo_danificado_nao_deixa_texto() {
    type Estrago = fn(&Pasta, &mut Vec<u8>);
    let estragos: [(&str, Estrago); 15] = [
        ("arquivo bom", |_, _| {}),
        ("uma linha a menos na conta da página", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes") + 4] -= 1;
        }),
        ("linhas fora de ordem", |pasta, bytes| {
            // Os endereços das linhas vêm depois dos 8 bytes do começo da página.
            let enderecos = pagina(pasta, "interacoes") + 8;
            bytes.swap(enderecos, enderecos + 4);
            bytes.swap(enderecos + 1, enderecos + 5);
        }),
        ("texto solto no espaço vazio", |pasta, bytes| {
            bytes[pagina(pasta, "totais") + 1000..][..8].copy_from_slice(b"girassol");
        }),
        ("página do índice estragada", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes_corrige")] = 0;
        }),
        ("pedidos no lugar da numeração", |pasta, bytes| {
            let pedidos = pagina(pasta, "interacoes");
            bytes.copy_within(pedidos..pedidos + 4096, pagina(pasta, "sqlite_sequence"));
        }),
        ("numeração atrasada", |pasta, bytes| {
            let numeracao = &mut bytes[pagina(pasta, "sqlite_sequence")..][..4096];
            // O número vem logo depois do nome, no fim da página.
            assert!(numeracao.ends_with(b"interacoes\x03"));
            numeracao[4095] = 1;
        }),
        ("tabela dos ajustes sem tipo", |_, bytes| {
            trocar_o_tipo(bytes, "tableajustes");
        }),
        ("tabela das estranhas sem tipo", |_, bytes| {
            trocar_o_tipo(bytes, "tableestranhas");
        }),
        ("tabela dos pedidos sem tipo", |_, bytes| {
            trocar_o_tipo(bytes, "tableinteracoes");
        }),
        ("numeração na página dos ajustes", |_, bytes| {
            dividir_a_pagina(bytes, "sqlite_sequence", "ajustes");
        }),
        ("numeração na página dos totais", |_, bytes| {
            dividir_a_pagina(bytes, "sqlite_sequence", "totais");
        }),
        ("numeração na página das estranhas", |_, bytes| {
            dividir_a_pagina(bytes, "sqlite_sequence", "estranhas");
        }),
        ("letra do esquema que não se lê", |_, bytes| {
            let comentario = b"-- lista em JSON";
            let mut trechos = bytes[..4096].windows(comentario.len());
            let onde = trechos.position(|trecho| trecho == comentario).unwrap();
            bytes[onde + 3] ^= 128;
        }),
        ("gatilho sem tipo", |_, bytes| {
            trocar_o_tipo(bytes, "triggermarcas_nao_mudam");
        }),
    ];
    let novo = Pasta::nova();
    drop(novo.abrir());
    let do_novo = esquema(&novo);
    for (nome, estragar) in estragos {
        for (pausado, prazo) in [(false, 90), (true, 365)] {
            let pasta = Pasta::nova();
            let canal = pasta.abrir();
            canal.definir_prazo(prazo, vec![], 0).unwrap();
            // A do meio corrige a primeira, e o índice das correções as põe em outra ordem.
            let marca = canal.marcar();
            let primeira = canal.registrar(marca, Meio::Voz, "girassol".into(), dados());
            canal.corrigir(primeira, marca, Meio::Voz, "tulipa".into(), dados());
            canal.registrar(marca, Meio::Voz, "hortelã".into(), dados());
            let vistas = canal.listar().unwrap().iter().map(|um| um.id).collect();
            if pausado {
                canal.pausar().unwrap();
            }
            drop(canal);
            let mut bytes = fs::read(pasta.arquivo()).unwrap();
            estragar(&pasta, &mut bytes);
            fs::write(pasta.arquivo(), bytes).unwrap();

            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            // O que a janela mostra, ou o que ela mostrava antes de a leitura falhar.
            let vistas = canal.listar().map_or(vistas, |lista| {
                lista.iter().map(|um| um.id).collect::<Vec<_>>()
            });
            assert!(matches!(canal.apagar_tudo(vec![]), Err(Erro::Mudou)));
            canal.apagar_tudo(vistas).unwrap();
            for texto in ["girassol", "tulipa", "hortelã", "com.exemplo"] {
                assert!(!pasta.contem(texto), "{nome}: {texto}");
            }
            // Outra cópia do app continua sem entrar, mesmo com o arquivo começado de novo.
            if pausado && nome.starts_with("página") {
                assert!(CanalDaPessoa::abrir(&pasta.0).is_err());
            }
            for _ in 0..2 {
                let ajustes = canal.ler().unwrap().ajustes;
                assert!(ajustes.respondeu && !ajustes.pausa_so_ate_fechar, "{nome}");
                assert_eq!((ajustes.pausado, ajustes.prazo_em_dias), (pausado, prazo));
            }
            drop(canal);

            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            let ajustes = canal.ler().unwrap().ajustes;
            assert!(ajustes.respondeu, "{nome}");
            assert_eq!((ajustes.pausado, ajustes.prazo_em_dias), (pausado, prazo));
            canal.retomar().unwrap();
            let id = canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
            assert!(id > Id(3), "{nome}: o número de um apagado voltou");
            assert_eq!((pedidos(&canal), canal.falhas()), (vec!["nova".into()], 0));
            drop(canal);
            assert_eq!(esquema(&pasta), do_novo, "{nome}");
        }
    }
}

#[test]
fn recomeco_que_nem_esvazia_nao_muda_nada() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "antes".into(), dados());
    let feito = canal.porta.pedir(|banco| {
        let fica = banco.o_que_fica()?;
        banco.conexao.execute_batch("BEGIN")?;
        let feito = banco.recomecar(PASSOS, fica);
        banco.conexao.execute_batch("ROLLBACK")?;
        Ok(feito)
    });
    assert!(matches!(feito, Ok(Err(Erro::Banco(_)))));
    canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois", "antes"]);
    assert!(canal.ajustes().unwrap().respondeu);
}

/// O recomeço não responde pela pessoa.
#[test]
fn recomeco_sem_resposta_continua_sem_resposta() {
    let pasta = Pasta::nova();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    let recomecar = |banco: &mut Banco| banco.recomecar(PASSOS, banco.o_que_fica()?);
    canal.porta.pedir(recomecar).unwrap();
    assert!(!canal.ajustes().unwrap().respondeu);
    drop(canal);
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert!(!canal.ajustes().unwrap().respondeu);
}

/// Num arquivo bom, apagar tudo é uma gravação só, e não há momento em que a resposta se perca.
#[test]
fn arquivo_bom_nao_recomeca() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    drop(canal);
    // Um arquivo começado de novo volta com zero.
    let direto = Connection::open(pasta.arquivo()).unwrap();
    direto.pragma_update(None, "application_id", 7).unwrap();
    drop(direto);
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    apagar_tudo(&canal).unwrap();
    let ler = |banco: &mut Banco| {
        let ler = |linha: &rusqlite::Row<'_>| linha.get(0);
        Ok::<i32, _>(
            banco
                .conexao
                .pragma_query_value(None, "application_id", ler)?,
        )
    };
    assert_eq!(canal.porta.pedir(ler).unwrap(), 7);
}

#[test]
fn so_a_falha_do_arquivo_faz_recomecar() {
    use rusqlite::ffi;
    let falha = |codigo| rusqlite::Error::SqliteFailure(ffi::Error::new(codigo), None);
    for codigo in [
        ffi::SQLITE_ERROR,
        ffi::SQLITE_CORRUPT,
        ffi::SQLITE_CONSTRAINT,
    ] {
        assert!(do_arquivo(&falha(codigo)), "{codigo}");
    }
    for codigo in [
        ffi::SQLITE_FULL,
        ffi::SQLITE_IOERR,
        ffi::SQLITE_CANTOPEN,
        ffi::SQLITE_READONLY,
        ffi::SQLITE_NOMEM,
        ffi::SQLITE_BUSY,
    ] {
        assert!(!do_arquivo(&falha(codigo)), "{codigo}");
    }
}

/// Faz o SQLite parar uma vez só, no começo do `VACUUM` de número `qual`.
fn parar_no_vacuum(canal: &CanalDaPessoa, qual: u32) {
    use rusqlite::ffi;
    use std::cell::Cell;
    // Quantos faltam, e se o de agora já foi contado: o aviso vem a cada passo do comando.
    thread_local!(static VACUUM: Cell<(u32, bool)> = const { Cell::new((0, false)) });
    unsafe extern "C" fn parar(banco: *mut std::ffi::c_void) -> std::ffi::c_int {
        // SAFETY: é a conexão em que este aviso foi ligado, com um comando rodando agora. O texto dele
        // vale enquanto ele roda, e os comandos internos do SQLite não têm texto.
        let e_vacuum = unsafe {
            let ultimo = ffi::sqlite3_next_stmt(banco.cast(), std::ptr::null_mut());
            let texto = ffi::sqlite3_sql(ultimo);
            (!texto.is_null()).then(|| std::ffi::CStr::from_ptr(texto) == c"VACUUM")
        };
        match (e_vacuum, VACUUM.get()) {
            (Some(true), (faltam @ 1.., false)) => {
                VACUUM.set((faltam - 1, true));
                (faltam == 1).into()
            }
            (Some(false), (faltam, _)) => {
                VACUUM.set((faltam, false));
                0
            }
            _ => 0,
        }
    }
    let ligar = move |banco: &mut Banco| {
        VACUUM.set((qual, false));
        // SAFETY: a conexão está aberta e fica nesta thread até o fim do registro.
        unsafe {
            let conexao = banco.conexao.handle();
            ffi::sqlite3_progress_handler(conexao, 1, Some(parar), conexao.cast());
        }
        Ok(())
    };
    canal.porta.pedir(ligar).unwrap();
}

/// Se o `VACUUM` para por um motivo que não é o arquivo, recomeçar arriscaria a resposta à toa.
#[test]
fn falha_que_nao_e_do_arquivo_nao_recomeca() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    encher(&canal, &dados());
    let vistas = canal.listar().unwrap().iter().map(|um| um.id).collect();
    parar_no_vacuum(&canal, 1);
    let Err(Erro::Banco(erro)) = canal.apagar_tudo(vistas) else {
        panic!("não disse que falhou");
    };
    let codigo = erro.sqlite_error_code();
    assert_eq!(codigo, Some(rusqlite::ErrorCode::OperationInterrupted));
    assert!(canal.ajustes().unwrap().respondeu);
    // As linhas já saíram, e a nova tentativa termina.
    canal.apagar_tudo(vec![]).unwrap();
    assert!(!pasta.contem("girassol") && !pasta.contem("Margarida"));
}

/// Troca o número de um pedido na página. O SQLite não confere se ele se repete nem se está em ordem.
fn trocar_o_numero(bytes: &mut [u8], pagina: usize, de: u8, para: u8) {
    let dois =
        |bytes: &[u8], onde: usize| usize::from(bytes[onde]) << 8 | usize::from(bytes[onde + 1]);
    for qual in 0..dois(bytes, pagina + 3) {
        // O número vem depois do tamanho, que ocupa mais um byte enquanto o bit do alto estiver ligado.
        let mut onde = pagina + dois(bytes, pagina + 8 + 2 * qual);
        while bytes[onde] & 0x80 != 0 {
            onde += 1;
        }
        if bytes[onde + 1] == de {
            bytes[onde + 1] = para;
            return;
        }
    }
    panic!("não achei o pedido {de}");
}

/// Quatro pedidos, com o número de um trocado no arquivo. Cada bit de `velhos` diz se um deles tem
/// quarenta dias. Com `corrigem`, cada um corrige o anterior, e apagar o corrigido regrava a correção.
fn com_o_numero_trocado(
    textos: [&str; 4],
    velhos: u32,
    corrigem: bool,
    (de, para): (u8, u8),
) -> (Pasta, CanalDaPessoa) {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for (vez, pedido) in (0u32..).zip(textos) {
        let dias = if velhos >> vez & 1 == 1 { 40 } else { 1 };
        let quando = SystemTime::now() - Duration::from_secs(dias * 86_400 + u64::from(vez));
        let (marca, dados) = (canal.marcar(), Dados { quando, ..dados() });
        match vez {
            1.. if corrigem => {
                canal.corrigir(Id(vez.into()), marca, Meio::Voz, pedido.into(), dados)
            }
            _ => canal.registrar(marca, Meio::Voz, pedido.into(), dados),
        };
    }
    canal.ler().unwrap();
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    trocar_o_numero(&mut bytes, pagina(&pasta, "interacoes"), de, para);
    fs::write(pasta.arquivo(), bytes).unwrap();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert_eq!(canal.ler().unwrap().interacoes.len(), 4, "{de}, {para}");
    (pasta, canal)
}

/// Dois pedidos com o mesmo número, ou um fora de ordem, saem com o primeiro sim da pessoa.
#[test]
fn numero_repetido_ou_fora_de_ordem_nao_impede_de_apagar_tudo() {
    let textos = ["girassol", "tulipa", "hortelã", "cravo"];
    for (de, para) in [(4, 3), (1, 9)] {
        let (pasta, canal) = com_o_numero_trocado(textos, 0b1111, false, (de, para));
        let vistas: Vec<_> = canal.listar().unwrap().iter().map(|um| um.id).collect();
        let menos_uma = vistas[1..].to_vec();
        assert!(matches!(canal.apagar_tudo(menos_uma), Err(Erro::Mudou)));
        canal.apagar_tudo(vistas).unwrap();
        assert!(canal.ler().unwrap().interacoes.is_empty(), "{de}, {para}");
        for texto in textos {
            assert!(!pasta.contem(texto), "{texto}");
        }
    }
}

/// Procurar pelo número numa tabela fora de ordem pode não achar o pedido que está nela.
#[test]
fn numero_fora_de_ordem_nao_solta_a_correcao() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for _ in 0..8 {
        canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    }
    drop(canal);
    mexer(&pasta, "UPDATE interacoes SET corrige = 6 WHERE id = 2");
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    // A busca começa pelo quarto, e o 9 a manda para o lado errado.
    trocar_o_numero(&mut bytes, pagina(&pasta, "interacoes"), 4, 9);
    fs::write(pasta.arquivo(), bytes).unwrap();
    let lista = CanalDaPessoa::abrir(&pasta.0).unwrap().listar().unwrap();
    assert!(lista.len() == 8 && lista.iter().any(|um| um.id == Id(6)));
    let corrige = lista.iter().find(|um| um.id == Id(2)).unwrap().corrige;
    assert_eq!(corrige, Some(Id(6)));
}

/// Com os números trocados, o SQLite pode apagar a linha errada. O prazo só muda se saiu exatamente o
/// que venceu. Se não, nada sai, e o erro não manda perguntar de novo.
#[test]
fn prazo_menor_nunca_leva_pedido_novo_nem_deixa_o_que_venceu() {
    // Com textos iguais, só a hora diz qual é qual.
    let horas = |lista: Vec<Interacao>| {
        let mut horas: Vec<_> = lista.into_iter().map(|um| um.dados.quando).collect();
        horas.sort_unstable();
        horas
    };
    let (mut deram_certo, mut falharam) = (0, 0);
    for (velhos, corrigem) in (0..16).flat_map(|velhos| [(velhos, false), (velhos, true)]) {
        for (de, para) in (1..=4).flat_map(|de| (1..=9).map(move |para| (de, para))) {
            let (_pasta, canal) =
                com_o_numero_trocado(["girassol"; 4], velhos, corrigem, (de, para));
            let antes = horas(canal.listar().unwrap());
            let limite = SystemTime::now() - Duration::from_secs(30 * 86_400);
            let lista = canal.listar().unwrap();
            let (venceram, novos): (Vec<_>, Vec<_>) =
                lista.into_iter().partition(|um| um.dados.quando <= limite);
            match canal.definir_prazo(30, venceram.iter().map(|um| um.id).collect(), 0) {
                Ok(()) => {
                    deram_certo += 1;
                    let lido = canal.ler().unwrap();
                    let caso = format!("{velhos:b}, {corrigem}, {de}, {para}");
                    assert_eq!(horas(lido.interacoes), horas(novos), "{caso}");
                    let somados: i64 = lido.totais.iter().map(|total| total.quantidade).sum();
                    assert_eq!(somados, venceram.len() as i64, "{caso}");
                }
                Err(Erro::Banco(_)) => {
                    falharam += 1;
                    assert_eq!(horas(canal.listar().unwrap()), antes);
                    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
                }
                Err(erro) => panic!("{velhos:b}, {corrigem}, {de}, {para}: {erro}"),
            }
        }
    }
    assert!(deram_certo > 0 && falharam > 0, "{deram_certo}, {falharam}");
}

/// O mesmo com os itens que não se leem. O número deles não importa a ninguém, e escrever o arquivo de
/// novo dá outro a cada um: saem exatamente os que venceram.
#[test]
fn prazo_menor_nunca_leva_item_ilegivel_a_mais() {
    for velhos in 1..16u32 {
        for (de, para) in (1..=4).flat_map(|de| (1..=6).map(move |para| (de, para))) {
            let pasta = Pasta::nova();
            let canal = pasta.abrir();
            for _ in 0..4 {
                canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
            }
            canal.ler().unwrap();
            drop(canal);
            mexer(&pasta, "UPDATE interacoes SET quando = -1");
            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            let datar = move |banco: &mut Banco| {
                let sql = "UPDATE estranhas SET achada_em = achada_em - rowid
                    - 3456000000 * (?1 >> (rowid - 1) & 1)";
                Ok(banco.conexao.execute(sql, [velhos])?)
            };
            assert_eq!(canal.porta.pedir(datar).unwrap(), 4);
            drop(canal);
            let mut bytes = fs::read(pasta.arquivo()).unwrap();
            trocar_o_numero(&mut bytes, pagina(&pasta, "estranhas"), de, para);
            fs::write(pasta.arquivo(), bytes).unwrap();
            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            let horas = || {
                let mut horas = canal.ler().unwrap().ilegiveis;
                horas.sort_unstable();
                horas
            };
            let antes = horas();
            let limite = SystemTime::now() - Duration::from_secs(30 * 86_400);
            let (venceram, novos): (Vec<_>, Vec<_>) =
                antes.iter().partition(|achada| **achada <= limite);
            let caso = format!("{velhos:b}, {de}, {para}");
            canal
                .definir_prazo(30, vec![], venceram.len() as u32)
                .unwrap();
            assert_eq!(horas(), novos, "{caso}");
        }
    }
}

/// Um item ilegível sem data que se leia não esconde os pedidos, e conta como achado agora.
#[test]
fn item_ilegivel_sem_data_nao_esconde_os_pedidos() {
    for data in ["NULL", "'ontem'", "x'00'", "1.5"] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        let id = canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
        let estragar = move |banco: &mut Banco| {
            // A tabela de verdade não aceita uma data assim.
            Ok(banco.conexao.execute_batch(&format!(
                "DROP TABLE estranhas;
                 CREATE TABLE estranhas (achada_em, linha);
                 INSERT INTO estranhas VALUES ({data}, 'uma linha');"
            ))?)
        };
        canal.porta.pedir(estragar).unwrap();
        let antes = SystemTime::now() - Duration::from_secs(1);
        let lido = canal.ler().unwrap();
        assert_eq!((lido.interacoes.len(), lido.ilegiveis.len()), (1, 1));
        assert!(lido.ilegiveis[0] >= antes, "{data}");
        assert_eq!(canal.estrago().unwrap(), None, "{data}");
        assert!(canal.exportar().is_ok(), "{data}");

        assert!(matches!(
            canal.definir_prazo(30, vec![], 1),
            Err(Erro::Mudou)
        ));
        canal.definir_prazo(30, vec![], 0).unwrap();
        assert_eq!(canal.ler().unwrap().ilegiveis.len(), 1, "{data}");
        canal.definir_prazo(0, vec![id], 1).unwrap();
        let lido = canal.ler().unwrap();
        assert!(lido.interacoes.is_empty() && lido.ilegiveis.is_empty());
    }
}

/// Se a página dos itens ilegíveis se estraga e ainda dá para contá-los, os pedidos continuam à vista.
#[test]
fn itens_ilegiveis_que_so_se_contam_nao_escondem_os_pedidos() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for pedido in ["girassol", "tulipa", "hortelã", "cravo", "lírio"] {
        canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados());
    }
    canal.ler().unwrap();
    drop(canal);
    mexer(&pasta, "UPDATE interacoes SET quando = -1 WHERE id > 2");
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    // Sem a primeira resposta, o registro abre mesmo com a página estragada.
    estragar_aberto(&canal, "UPDATE ajustes SET respondeu = 0");
    drop(canal);
    let (bom, pagina) = (
        fs::read(pasta.arquivo()).unwrap(),
        pagina(&pasta, "estranhas"),
    );
    let mut so_contam = 0;
    for bit in 0..112 {
        let mut bytes = bom.clone();
        bytes[pagina + bit / 8] ^= 1 << (bit % 8);
        fs::write(pasta.arquivo(), bytes).unwrap();
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let coluna = |sql: &'static str| {
            let ler = move |banco: &mut Banco| {
                let mut consulta = banco.conexao.prepare(sql)?;
                let linhas = consulta.query_map([], |linha| linha.get::<_, i64>(0))?;
                Ok(linhas.collect::<Result<Vec<_>, _>>().ok())
            };
            canal.porta.pedir(ler).unwrap()
        };
        let Some(quantas) = coluna("SELECT count(*) FROM estranhas") else {
            continue;
        };
        let antes = SystemTime::now() - Duration::from_secs(1);
        let lido = canal.ler().unwrap();
        assert_eq!(lido.interacoes.len(), 2, "{bit}");
        if coluna("SELECT typeof(achada_em) = 'integer' FROM estranhas").is_none() {
            so_contam += 1;
            assert_eq!(lido.ilegiveis.len() as i64, quantas[0], "{bit}");
            assert!(quantas[0] > 0 && lido.ilegiveis.iter().all(|achada| *achada >= antes));
        }
    }
    assert!(so_contam > 0);
}

/// Sem a hora de um pedido, não dá para saber se ficou o que não venceu. Na dúvida, nada muda. Ao abrir,
/// uma hora assim já sai da lista, então aqui ela se estraga com o registro aberto.
#[test]
fn hora_estragada_ou_ausente_nao_deixa_o_prazo_mudar() {
    for hora in ["NULL", "'ontem'", "x'00'"] {
        for (qual, vence) in [(1, true), (2, false)] {
            let pasta = Pasta::nova();
            let canal = pasta.abrir();
            for dias in [40, 1, 40] {
                let quando = SystemTime::now() - Duration::from_secs(dias * 86_400);
                let dados = Dados { quando, ..dados() };
                canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados);
            }
            canal.ler().unwrap();
            let estragar = move |banco: &mut Banco| {
                // A tabela de verdade não aceita uma hora assim.
                Ok(banco.conexao.execute_batch(&format!(
                    "PRAGMA foreign_keys = OFF;
                     CREATE TABLE copia AS SELECT * FROM interacoes;
                     DROP TABLE interacoes;
                     ALTER TABLE copia RENAME TO interacoes;
                     UPDATE interacoes SET quando = {hora} WHERE id = {qual};"
                ))?)
            };
            canal.porta.pedir(estragar).unwrap();
            let vistas = [1, 3].into_iter().filter(|id| !vence || *id != qual);
            let feito = canal.definir_prazo(30, vistas.map(Id).collect(), 0);
            assert!(matches!(feito, Err(Erro::Banco(_))), "{hora}, {qual}");
            let contar = |banco: &mut Banco| {
                let sql = "SELECT (SELECT count(*) FROM interacoes), (SELECT count(*) FROM totais),
                    (SELECT prazo_em_dias FROM ajustes)";
                let ler = |linha: &rusqlite::Row<'_>| {
                    Ok((
                        linha.get::<_, i64>(0)?,
                        linha.get::<_, i64>(1)?,
                        linha.get::<_, i64>(2)?,
                    ))
                };
                Ok(banco.conexao.query_row(sql, [], ler)?)
            };
            assert_eq!(
                canal.porta.pedir(contar).unwrap(),
                (3, 0, 90),
                "{hora}, {qual}"
            );
        }
    }
}

/// O gatilho estragado só falha ao gravar. Sem a primeira resposta, apagar não a inventa.
#[test]
fn gatilho_estragado_nao_impede_de_apagar_tudo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    let vistas = canal.listar().unwrap().iter().map(|um| um.id).collect();
    estragar_aberto(&canal, "UPDATE ajustes SET respondeu = 0");
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    let onde = bytes.windows(10).position(|trecho| trecho == b"NEW.origem");
    bytes[onde.unwrap() + 8] = b'u';
    fs::write(pasta.arquivo(), bytes).unwrap();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert!(!canal.ler().unwrap().ajustes.respondeu);
    canal.apagar_tudo(vistas).unwrap();
    assert!(!pasta.contem("girassol"));
    assert!(!canal.ler().unwrap().ajustes.respondeu);
    canal.registrar(canal.marcar(), Meio::Voz, "tulipa".into(), dados());
    assert!(canal.ler().unwrap().interacoes.is_empty());
}

/// Um registro sem pedidos, com o esquema estragado.
fn com_o_esquema_estragado(estragar: impl Fn(&mut [u8])) -> (Pasta, CanalDaPessoa) {
    let pasta = Pasta::nova();
    drop(pasta.abrir());
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    estragar(&mut bytes);
    fs::write(pasta.arquivo(), bytes).unwrap();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    (pasta, canal)
}

/// O `VACUUM` tira do arquivo a tabela que ele não vê. Se parasse aí, ela não voltaria.
#[test]
fn falha_no_meio_nunca_deixa_o_registro_sem_abrir() {
    for tabela in ["tableajustes", "tableestranhas"] {
        for qual in [1, 2] {
            let (pasta, canal) = com_o_esquema_estragado(|bytes| trocar_o_tipo(bytes, tabela));
            parar_no_vacuum(&canal, qual);
            let _ = canal.apagar_tudo(vec![]);
            drop(canal);
            let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
            assert!(canal.ler().unwrap().ajustes.respondeu, "{tabela}, {qual}");
        }
    }
}

/// A pausa que não chegou ao arquivo continua valendo, e passa a ficar gravada.
#[test]
fn recomeco_nao_tira_a_pausa_que_nao_foi_gravada() {
    let (_pasta, canal) = com_o_esquema_estragado(|bytes| trocar_o_tipo(bytes, "tableajustes"));
    let so_ler = |sim: bool| {
        let mudar =
            move |banco: &mut Banco| Ok(banco.conexao.pragma_update(None, "query_only", sim)?);
        canal.porta.pedir(mudar).unwrap();
    };
    so_ler(true);
    assert!(canal.pausar().is_err());
    so_ler(false);
    canal.apagar_tudo(vec![]).unwrap();
    canal.registrar(canal.marcar(), Meio::Voz, "na pausa".into(), dados());
    assert!(pedidos(&canal).is_empty());
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.pausado && !ajustes.pausa_so_ate_fechar);
}

/// Uma linha dos ajustes não aparece como item que não deu para ler.
#[test]
fn ajustes_na_pagina_das_estranhas_voltam_para_a_deles() {
    let (_pasta, canal) =
        com_o_esquema_estragado(|bytes| dividir_a_pagina(bytes, "ajustes", "estranhas"));
    let lido = canal.ler().unwrap();
    assert!(lido.ilegiveis.is_empty());
    assert_eq!(canal.falhas(), 0);
}

/// Quatro pedidos numa lista que não se lê, porque a página conta uma linha a mais.
fn com_a_lista_ilegivel(pausado: bool) -> (Pasta, CanalDaPessoa) {
    com_a_lista_ilegivel_depois_de(|canal| {
        if pausado {
            canal.pausar().unwrap();
        }
    })
}

fn com_a_lista_ilegivel_depois_de(ultima: impl Fn(&CanalDaPessoa)) -> (Pasta, CanalDaPessoa) {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.definir_prazo(30, vec![], 0).unwrap();
    for pedido in ["girassol", "tulipa", "hortelã", "cravo"] {
        canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados());
    }
    canal.ler().unwrap();
    ultima(&canal);
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    let pagina = pagina(&pasta, "interacoes");
    bytes[pagina + 4] += 1;
    // Dois endereços iguais: com o número repetido, o arquivo não tem conserto.
    bytes.copy_within(pagina + 8..pagina + 10, pagina + 10);
    fs::write(pasta.arquivo(), bytes).unwrap();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    (pasta, canal)
}

#[test]
fn da_para_apagar_a_lista_que_nao_se_le() {
    for pausado in [false, true] {
        let (pasta, canal) = com_a_lista_ilegivel(pausado);
        assert!(canal.ler().is_err());
        let estrago = Estrago {
            ids: None,
            tem_totais: false,
            pausado,
            respondeu: true,
            prazo_em_dias: Some(30),
        };
        assert_eq!(canal.estrago().unwrap(), Some(estrago));
        let vistas = (1..=4).map(Id).collect();
        assert!(matches!(canal.apagar_tudo(vistas), Err(Erro::Mudou)));
        canal.apagar_sem_ver().unwrap();
        assert_eq!(canal.estrago().unwrap(), None);
        for texto in ["girassol", "tulipa", "hortelã", "cravo"] {
            assert!(!pasta.contem(texto), "{texto}");
        }
        drop(canal);
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let ajustes = canal.ler().unwrap().ajustes;
        assert!(ajustes.respondeu && ajustes.pausado == pausado);
        assert_eq!(ajustes.prazo_em_dias, 30);
        canal.retomar().unwrap();
        let id = canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
        assert!(id > Id(4), "o número de um apagado voltou");
        assert_eq!(pedidos(&canal), ["nova"]);
    }
}

/// Apagar não responde pela pessoa.
#[test]
fn sem_a_primeira_resposta_apagar_sem_ver_nao_vira_um_sim() {
    let (pasta, canal) = com_a_lista_ilegivel_depois_de(|canal| {
        estragar_aberto(canal, "UPDATE ajustes SET respondeu = 0, pausado = 1");
    });
    assert!(!canal.estrago().unwrap().unwrap().respondeu);
    canal.apagar_sem_ver().unwrap();
    assert!(!pasta.contem("girassol"));
    let ninguem_guarda = |canal: &CanalDaPessoa| {
        canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
        let lido = canal.ler().unwrap();
        assert!(!lido.ajustes.respondeu && lido.interacoes.is_empty());
    };
    ninguem_guarda(&canal);
    drop(canal);
    ninguem_guarda(&CanalDaPessoa::abrir(&pasta.0).unwrap());
}

#[test]
fn lista_que_se_le_nao_sai_sem_a_pessoa_ver() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    assert_eq!(canal.estrago().unwrap(), None);
    assert!(matches!(canal.apagar_sem_ver(), Err(Erro::Mudou)));
    assert_eq!(pedidos(&canal), ["girassol"]);
}

/// Estraga o registro aberto, por dentro.
fn estragar_aberto(canal: &CanalDaPessoa, sql: &'static str) {
    let rodar = move |banco: &mut Banco| Ok(banco.conexao.execute_batch(sql)?);
    canal.porta.pedir(rodar).unwrap();
}

#[test]
fn sem_a_linha_dos_ajustes_da_para_apagar_tudo_e_o_prazo_volta_ao_do_comeco() {
    for pausado in [false, true] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        canal.definir_prazo(30, vec![], 0).unwrap();
        let id = canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
        canal.ler().unwrap();
        if pausado {
            canal.pausar().unwrap();
        }
        estragar_aberto(&canal, "DELETE FROM ajustes");
        let estrago = canal.estrago().unwrap().unwrap();
        assert!(estrago.prazo_em_dias.is_none() && !estrago.tem_totais);
        assert_eq!((estrago.ids, estrago.pausado), (Some(vec![id]), pausado));
        assert!(matches!(canal.apagar_tudo(vec![]), Err(Erro::Mudou)));
        canal.apagar_tudo(vec![id]).unwrap();
        assert!(!pasta.contem("girassol"));
        let ajustes = canal.ler().unwrap().ajustes;
        assert!(ajustes.respondeu && ajustes.pausado == pausado);
        assert_eq!(ajustes.prazo_em_dias, 90);
    }
}

/// Sem saber dos totais, a janela diz que eles saem.
#[test]
fn estrago_nas_outras_tabelas_nao_esconde_a_lista() {
    for (sql, tem_totais) in [("DROP TABLE totais", true), ("DROP TABLE estranhas", false)] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        estragar_aberto(&canal, sql);
        let estrago = canal.estrago().unwrap().unwrap();
        assert_eq!(estrago.ids, Some(vec![]), "{sql}");
        assert!(estrago.prazo_em_dias.is_some() && estrago.tem_totais == tem_totais);
    }
}

/// Num arquivo bom, sem uma tabela ou sem um índice, apagar tudo funciona e não responde pela pessoa.
#[test]
fn apagar_tudo_nao_muda_a_resposta() {
    for respondeu in [true, false] {
        for sql in [
            "",
            "DROP TABLE totais",
            "DROP TABLE estranhas",
            "DROP TABLE ajustes",
            "DROP INDEX totais_chave",
        ] {
            let pasta = Pasta::nova();
            let canal = pasta.abrir();
            let id = canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
            canal.ler().unwrap();
            let estragar = move |banco: &mut Banco| {
                let sql = format!("UPDATE ajustes SET respondeu = {respondeu}; {sql}");
                banco.respondeu = respondeu;
                Ok(banco.conexao.execute_batch(&sql)?)
            };
            canal.porta.pedir(estragar).unwrap();
            assert!(matches!(canal.apagar_tudo(vec![]), Err(Erro::Mudou)));
            canal.apagar_tudo(vec![id]).unwrap();
            assert!(!pasta.contem("girassol"), "{sql}");
            let conferir = |canal: &CanalDaPessoa| {
                assert_eq!(canal.estrago().unwrap(), None, "{sql}");
                assert_eq!(canal.ler().unwrap().ajustes.respondeu, respondeu, "{sql}");
            };
            conferir(&canal);
            drop(canal);
            conferir(&CanalDaPessoa::abrir(&pasta.0).unwrap());
        }
    }
}

/// Faz falhar, como um disco que falha, todo comando que comece por `sql`. Vazio desliga.
fn parar_no_comando(canal: &CanalDaPessoa, sql: &'static str) {
    use rusqlite::ffi;
    use std::cell::Cell;
    thread_local!(static COMANDO: Cell<&'static str> = const { Cell::new("") });
    unsafe extern "C" fn parar(banco: *mut std::ffi::c_void) -> std::ffi::c_int {
        let sql = COMANDO.get();
        // SAFETY: é a conexão em que este aviso foi ligado, e os comandos da lista estão abertos.
        unsafe {
            let mut um = ffi::sqlite3_next_stmt(banco.cast(), std::ptr::null_mut());
            while !um.is_null() {
                let texto = ffi::sqlite3_sql(um);
                if !sql.is_empty()
                    && !texto.is_null()
                    && ffi::sqlite3_stmt_busy(um) != 0
                    && std::ffi::CStr::from_ptr(texto)
                        .to_bytes()
                        .starts_with(sql.as_bytes())
                {
                    return 1;
                }
                um = ffi::sqlite3_next_stmt(banco.cast(), um);
            }
        }
        0
    }
    let ligar = move |banco: &mut Banco| {
        COMANDO.set(sql);
        // SAFETY: a conexão está aberta e fica nesta thread até o fim do registro.
        unsafe {
            let conexao = banco.conexao.handle();
            ffi::sqlite3_progress_handler(conexao, 1, Some(parar), conexao.cast());
        }
        Ok(())
    };
    canal.porta.pedir(ligar).unwrap();
}

/// Um registro bom não é apagado nem perde o prazo porque o disco falhou uma vez.
#[test]
fn falha_do_disco_na_leitura_nao_apaga_nem_vira_estrago() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.definir_prazo(30, vec![], 0).unwrap();
    let id = canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    canal.ler().unwrap();
    for sql in [
        "SELECT * FROM interacoes",
        "SELECT * FROM totais",
        "SELECT prazo_em_dias",
        "SELECT iif(typeof(achada_em)",
    ] {
        parar_no_comando(&canal, sql);
        assert!(canal.estrago().is_err(), "{sql}");
    }
    parar_no_comando(&canal, "SELECT * FROM interacoes");
    assert!(canal.apagar_sem_ver().is_err());
    parar_no_comando(&canal, "SELECT prazo_em_dias");
    assert!(canal.apagar_tudo(vec![id]).is_err());
    parar_no_comando(&canal, "DELETE FROM interacoes");
    assert!(canal.apagar_tudo(vec![id]).is_err());
    parar_no_comando(&canal, "");
    let lido = canal.ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.ajustes.prazo_em_dias), (1, 30));
}

#[test]
fn falha_do_disco_nao_e_estrago() {
    let falha = |codigo| {
        let erro = rusqlite::ffi::Error::new(codigo);
        lido::<()>(Err(rusqlite::Error::SqliteFailure(erro, None).into()))
    };
    assert!(falha(rusqlite::ffi::SQLITE_IOERR).is_err());
    assert!(matches!(falha(rusqlite::ffi::SQLITE_CORRUPT), Ok(None)));
    let json = serde_json::from_str::<u8>("x").unwrap_err();
    assert!(matches!(lido::<()>(Err(json.into())), Ok(None)));
    assert!(lido::<()>(Err(Erro::Fechado)).is_err());
}

/// A sobra nos totais só aparece ao reabrir, porque o índice deles não a mostra.
#[test]
fn nada_de_outra_tabela_sobra_nos_totais() {
    for (tabela, outra) in [("totais", "sqlite_sequence"), ("ajustes", "totais")] {
        let (pasta, canal) =
            com_o_esquema_estragado(|bytes| dividir_a_pagina(bytes, tabela, outra));
        canal.apagar_tudo(vec![]).unwrap();
        drop(canal);
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let lido = canal.ler().unwrap();
        assert_eq!(
            (lido.ilegiveis.len(), lido.totais.len()),
            (0, 0),
            "{tabela}"
        );
    }
}

/// Se parar depois de esvaziar, o registro fica sem resposta, e nunca com um sim.
#[test]
fn recomeco_interrompido_fica_sem_resposta() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    let feito = canal
        .porta
        .pedir(|banco| Ok(banco.recomecar(&["isto não é SQL"], banco.o_que_fica()?)));
    assert!(feito.unwrap().is_err());
    canal.registrar(canal.marcar(), Meio::Voz, "tulipa".into(), dados());
    assert!(canal.ler().is_err());
    // Descartado, e não uma gravação que falhou.
    assert_eq!(canal.falhas(), 0);
    drop(canal);
    assert!(!pasta.contem("girassol") && !pasta.contem("tulipa"));
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    let lido = canal.ler().unwrap();
    assert!(!lido.ajustes.respondeu && lido.interacoes.is_empty());
}

#[test]
fn pasta_que_nao_existe_e_erro() {
    let pasta = Pasta::nova();
    let aberto = CanalDaPessoa::abrir(&pasta.0.join("outra"));
    assert!(matches!(aberto, Err(Erro::Arquivo(_))));
}

#[cfg(unix)]
#[test]
fn pasta_fechada_diz_que_falta_permissao() {
    use std::os::unix::fs::PermissionsExt;
    let pasta = Pasta::nova();
    let trocar = |modo| fs::set_permissions(&pasta.0, fs::Permissions::from_mode(modo)).unwrap();
    trocar(0o500);
    let aberto = CanalDaPessoa::abrir(&pasta.0);
    trocar(0o700);
    let Err(Erro::Arquivo(erro)) = aberto else {
        panic!("abriu numa pasta fechada");
    };
    assert_eq!(erro.kind(), ErrorKind::PermissionDenied);
}

#[test]
fn fechar_espera_o_que_esta_na_fila() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let (soltar, preso) = mpsc::channel::<()>();
    let segurar = move |_: &mut Banco| {
        let _ = preso.recv();
    };
    canal.porta.mandar(Ordem::Controlar(Box::new(segurar)));
    let fechar = thread::spawn(move || {
        canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
        drop(canal);
    });
    thread::sleep(Duration::from_millis(300));
    assert!(!fechar.is_finished(), "fechou sem esperar a fila");
    soltar.send(()).unwrap();
    fechar.join().unwrap();
    assert!(pasta.contem("girassol"));
}

/// Muda o prazo para 30 dias com o que se lê agora, ou deixa que ele vença sozinho. Diz se deu certo.
fn vencer_em_trinta(canal: &CanalDaPessoa, sozinho: bool) -> bool {
    if sozinho {
        estragar_aberto(canal, "UPDATE ajustes SET prazo_em_dias = 30");
        canal.ajustes().unwrap();
        return canal.falhas() == 0;
    }
    let limite = SystemTime::now() - Duration::from_secs(30 * 86_400);
    let lista = canal.listar().unwrap();
    let vencem = lista.iter().filter(|um| um.dados.quando <= limite);
    let feito = canal.definir_prazo(30, vencem.map(|um| um.id).collect(), 0);
    assert!(!matches!(feito, Err(Erro::Mudou)));
    feito.is_ok()
}

/// Um pedido novo e dois de quarenta dias, num arquivo que se estraga depois.
fn com_dois_velhos(estragar: impl Fn(&Pasta, &mut [u8])) -> (Pasta, CanalDaPessoa) {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for (pedido, dias) in [("hortelã", 1), ("girassol", 40), ("tulipa", 40)] {
        let quando = SystemTime::now() - Duration::from_secs(dias * 86_400);
        let dados = Dados { quando, ..dados() };
        canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados);
    }
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    estragar(&pasta, &mut bytes);
    fs::write(pasta.arquivo(), bytes).unwrap();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    (pasta, canal)
}

/// O texto que a lista já não alcança também sai, e o pedido novo fica.
#[test]
fn prazo_num_arquivo_danificado_nao_deixa_texto_do_que_venceu() {
    type Estrago = fn(&Pasta, &mut [u8]);
    let estragos: [(&str, Estrago); 9] = [
        ("uma linha a menos na conta da página", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes") + 4] -= 1;
        }),
        ("pedidos no lugar da numeração", |pasta, bytes| {
            let pedidos = pagina(pasta, "interacoes");
            bytes.copy_within(pedidos..pedidos + 4096, pagina(pasta, "sqlite_sequence"));
        }),
        ("numeração na página dos ajustes", |_, bytes| {
            dividir_a_pagina(bytes, "sqlite_sequence", "ajustes");
        }),
        ("numeração na página dos pedidos", |_, bytes| {
            dividir_a_pagina(bytes, "sqlite_sequence", "interacoes");
        }),
        ("itens ilegíveis que não existem", |pasta, bytes| {
            bytes[pagina(pasta, "estranhas") + 3] = 1;
        }),
        ("pedidos que não existem", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes") + 3] = 1;
        }),
        ("página da numeração estragada", |pasta, bytes| {
            bytes[pagina(pasta, "sqlite_sequence")] = 0;
        }),
        ("endereço estragado na numeração", |pasta, bytes| {
            bytes[pagina(pasta, "sqlite_sequence") + 8] ^= 1;
        }),
        ("página do índice estragada", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes_corrige")] = 0;
        }),
    ];
    for (nome, estragar) in estragos {
        for sozinho in [false, true] {
            let (pasta, canal) = com_dois_velhos(estragar);
            assert!(vencer_em_trinta(&canal, sozinho), "{nome}, {sozinho}");
            for texto in ["girassol", "tulipa"] {
                assert!(!pasta.contem(texto), "{nome}, {sozinho}: {texto}");
            }
            assert_eq!(pedidos(&canal), ["hortelã"], "{nome}, {sozinho}");
            assert!(canal.ler().unwrap().ilegiveis.is_empty(), "{nome}");
            let id = canal.registrar(canal.marcar(), Meio::Voz, "cravo".into(), dados());
            assert!(id > Id(2), "{nome}, {sozinho}: {id:?}");
            drop(canal);
            assert_eq!(pedidos(&pasta.abrir()), ["cravo", "hortelã"], "{nome}");
            let direto = Connection::open(pasta.arquivo()).unwrap();
            let sql = "SELECT count(*) FROM sqlite_sequence";
            let numeracoes: u32 = direto.query_row(sql, [], |linha| linha.get(0)).unwrap();
            assert_eq!(numeracoes, 1, "{nome}");
        }
    }
}

/// Com dois pedidos de mesmo número, não dá para saber qual sai. Nada vence, o app conta uma falha só,
/// e apagar tudo conserta.
#[test]
fn arquivo_sem_conserto_nao_vence_nem_diz_que_venceu() {
    for sozinho in [false, true] {
        let (pasta, canal) = com_dois_velhos(|pasta, bytes| {
            trocar_o_numero(bytes, pagina(pasta, "interacoes"), 3, 2);
        });
        assert!(!vencer_em_trinta(&canal, sozinho));
        for _ in 0..3 {
            assert_eq!((canal.listar().unwrap().len(), canal.falhas()), (3, 1));
        }
        let prazo = canal.ajustes().unwrap().prazo_em_dias;
        assert_eq!(prazo, if sozinho { 30 } else { 90 });
        apagar_tudo(&canal).unwrap();
        assert!(!pasta.contem("girassol") && !pasta.contem("hortelã"));
        canal.definir_prazo(60, vec![], 0).unwrap();
    }
}

/// O nome de uma coluna estragado no esquema também tem conserto.
#[test]
fn coluna_com_o_nome_estragado_volta_ao_normal() {
    for (nome, letra) in [
        ("sem_custo", b'c'),
        ("prazo_em_dias", b'q'),
        ("pedido TEXT", b'q'),
    ] {
        let (pasta, canal) = com_dois_velhos(|_, bytes| {
            let onde = bytes[..4096]
                .windows(nome.len())
                .position(|t| t == nome.as_bytes());
            bytes[onde.unwrap()] = letra;
        });
        assert_eq!(pedidos(&canal), ["tulipa", "girassol", "hortelã"], "{nome}");
        assert!(canal.ajustes().unwrap().respondeu || nome == "prazo_em_dias");
        canal.responder(true).unwrap();
        assert!(vencer_em_trinta(&canal, true), "{nome}");
        assert_eq!(pedidos(&canal), ["hortelã"], "{nome}");
        assert!(!pasta.contem("girassol"), "{nome}");
    }
}

/// O dano que aparece com o app aberto conta uma falha só.
#[test]
fn vencer_que_falha_conta_uma_vez() {
    let (_pasta, canal) = com_dois_velhos(|_, _| {});
    estragar_aberto(
        &canal,
        "ALTER TABLE totais RENAME COLUMN sem_custo TO outra",
    );
    assert!(!vencer_em_trinta(&canal, true));
    for _ in 0..3 {
        assert_eq!((canal.listar().unwrap().len(), canal.falhas()), (3, 1));
    }
}

/// Depois de um dano sem conserto, o prazo só volta a valer com o registro vazio.
#[test]
fn sem_conserto_o_prazo_espera_apagar_tudo() {
    let (_pasta, canal) = com_dois_velhos(|_, _| {});
    let marcar = |banco: &mut Banco| {
        banco.inteiro = false;
        Ok(())
    };
    canal.porta.pedir(marcar).unwrap();
    assert!(!vencer_em_trinta(&canal, false));
    assert_eq!(canal.listar().unwrap().len(), 3);
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
    apagar_tudo(&canal).unwrap();
    assert!(vencer_em_trinta(&canal, false));
}

/// Escrever o arquivo de novo deixaria para trás a tabela com o tipo estragado.
#[test]
fn conserto_nao_perde_a_tabela_com_o_tipo_estragado() {
    for tabela in ["tableajustes", "tableestranhas", "tablesqlite_sequence"] {
        let (pasta, canal) = com_dois_velhos(|pasta, bytes| {
            bytes[pagina(pasta, "interacoes_corrige")] = 0;
            trocar_o_tipo(bytes, tabela);
        });
        assert_eq!(pedidos(&canal), ["tulipa", "girassol", "hortelã"]);
        assert!(canal.ajustes().unwrap().respondeu, "{tabela}");
        drop(canal);
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        assert_eq!(pedidos(&canal), ["tulipa", "girassol", "hortelã"]);
        assert!(canal.ler().unwrap().ajustes.respondeu, "{tabela}");
    }
}

/// Se apagar um vencido leva outro junto, nada vence, nem sozinho.
#[test]
fn vencer_sozinho_nunca_leva_pedido_novo() {
    for estrago in [
        "DELETE FROM interacoes WHERE id = 1",
        "UPDATE interacoes SET id = 9 WHERE id = 1",
        "UPDATE interacoes SET quando = quando + 1 WHERE id = 1",
        "INSERT INTO estranhas VALUES (4000000000000, 'a mais')",
    ] {
        let (_pasta, canal) = com_dois_velhos(|_, _| {});
        let gatilho = format!(
            "CREATE TEMP TRIGGER leva AFTER DELETE ON main.interacoes BEGIN {estrago}; END"
        );
        let criar = move |banco: &mut Banco| Ok(banco.conexao.execute_batch(&gatilho)?);
        canal.porta.pedir(criar).unwrap();
        assert!(!vencer_em_trinta(&canal, true), "{estrago}");
        assert_eq!(pedidos(&canal), ["tulipa", "girassol", "hortelã"]);
        assert!(canal.totais().unwrap().is_empty());
    }
}

/// Sem poder gravar, o arquivo danificado fica como está.
#[test]
fn conserto_que_nao_grava_nao_muda_nada() {
    let (pasta, canal) = com_dois_velhos(|_, _| {});
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    bytes[pagina(&pasta, "interacoes") + 4] -= 1;
    fs::write(pasta.arquivo(), &bytes).unwrap();
    let mut conexao = Connection::open(pasta.arquivo()).unwrap();
    conexao.busy_timeout(Duration::ZERO).unwrap();
    // Quem está lendo não deixa gravar.
    let outra = Connection::open(pasta.arquivo()).unwrap();
    let ler = "BEGIN; SELECT * FROM ajustes;";
    outra.execute_batch(ler).unwrap();
    assert!(refazer(&mut conexao, true).is_err());
    assert!(fs::read(pasta.arquivo()).unwrap() == bytes);
    drop(outra);
    refazer(&mut conexao, true).unwrap();
    drop(conexao);
    // O pedido que a conta da página escondia era um dos velhos.
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert_eq!(pedidos(&canal), ["girassol", "hortelã"]);
    assert!(!pasta.contem("tulipa"));
}

/// O arquivo bom não é escrito de novo a cada abertura.
#[test]
fn abrir_o_arquivo_bom_nao_grava_as_paginas() {
    let (pasta, canal) = com_dois_velhos(|_, _| {});
    canal.apagar(Id(1)).unwrap();
    drop(canal);
    drop(CanalDaPessoa::abrir(&pasta.0).unwrap());
    let antes = fs::read(pasta.arquivo()).unwrap();
    // A versão que o SQLite usa para saber se o arquivo mudou.
    let versao = |bytes: &[u8]| u32::from_be_bytes(bytes[24..28].try_into().unwrap());
    drop(CanalDaPessoa::abrir(&pasta.0).unwrap());
    let depois = fs::read(pasta.arquivo()).unwrap();
    assert!(depois[100..] == antes[100..]);
    assert!(versao(&depois) - versao(&antes) <= 1);
}

/// Um arquivo inteiro, com o esquema de um novo, em que só mudou o que `sql` mudou.
fn inteiro_com(sql: &str) -> (Pasta, CanalDaPessoa) {
    let (pasta, canal) = com_dois_velhos(|_, _| {});
    drop(canal);
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql = format!("PRAGMA foreign_keys = OFF; {sql}");
    direto.execute_batch(&sql).unwrap();
    drop(direto);
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    (pasta, canal)
}

#[test]
fn arquivo_inteiro_com_uma_linha_estragada_tambem_se_conserta() {
    let (_pasta, canal) = inteiro_com("UPDATE ajustes SET respondeu = 7");
    let respondeu = canal.ajustes().unwrap().respondeu;
    assert!(!respondeu, "um sim estragado valeu");

    let total = "INSERT INTO totais VALUES ('2026-01', 'voz', 'concluido', -5, 6, 7, 8, 0)";
    let (_pasta, canal) = inteiro_com(total);
    let lido = canal.ler().unwrap();
    assert_eq!((lido.totais.len(), lido.ilegiveis.len()), (0, 1));

    let (_pasta, canal) = inteiro_com("UPDATE interacoes SET corrige = 777 WHERE id = 2");
    let lista = canal.listar().unwrap();
    assert!(lista.iter().all(|um| um.corrige.is_none()));
}

/// Um bit no tipo faz do texto um número. Ele não volta como um pedido que a pessoa não fez.
#[test]
fn texto_que_virou_numero_e_ilegivel() {
    for no_trabalho in [false, true] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        let pedido = if no_trabalho { "girassol" } else { "sai" };
        let id = canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados());
        canal.indicar_trabalho(id, "sol".into());
        drop(canal);
        let mut bytes = fs::read(pasta.arquivo()).unwrap();
        let folha = pagina(&pasta, "interacoes");
        let linha = folha + (usize::from(bytes[folha + 8]) << 8 | usize::from(bytes[folha + 9]));
        // Os tipos das colunas vêm em ordem, antes dos valores. 19 é um texto de três bytes.
        let tipos = &bytes[linha..linha + 20];
        let coluna = if no_trabalho {
            tipos.iter().rposition(|tipo| *tipo == 19)
        } else {
            tipos
                .iter()
                .skip(6)
                .position(|tipo| *tipo == 19)
                .map(|n| n + 6)
        };
        bytes[linha + coluna.unwrap()] = 3;
        fs::write(pasta.arquivo(), bytes).unwrap();
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let lido = canal.ler().unwrap();
        assert!(lido.interacoes.is_empty(), "{no_trabalho}");
        assert_eq!((lido.ilegiveis.len(), canal.falhas()), (1, 0));
    }
}

/// Uma queda no meio do conserto pode deixar páginas velhas depois do fim do arquivo.
#[test]
fn texto_depois_do_fim_do_arquivo_sai() {
    let (pasta, canal) = com_dois_velhos(|_, _| {});
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    bytes.extend(b"jasmim".repeat(1000));
    fs::write(pasta.arquivo(), bytes).unwrap();
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    assert_eq!((pedidos(&canal).len(), canal.falhas()), (3, 0));
    assert!(!pasta.contem("jasmim"));
}

/// Quem está com o app aberto e não pede nada também vê o prazo valer.
#[test]
fn vence_ao_abrir_sem_nenhuma_ordem() {
    let (pasta, canal) = com_dois_velhos(|_, _| {});
    estragar_aberto(&canal, "UPDATE interacoes SET quando = 0 WHERE id > 1");
    // O canal some sem fechar o registro, como numa queda, e o vencido continua no arquivo.
    let bytes = fs::read(pasta.arquivo()).unwrap();
    drop(canal);
    fs::write(pasta.arquivo(), bytes).unwrap();
    assert!(pasta.contem("girassol"));
    let _canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    let limite = Instant::now() + Duration::from_secs(30);
    while pasta.contem("girassol") {
        assert!(Instant::now() < limite, "o vencido continua no arquivo");
        thread::sleep(Duration::from_millis(10));
    }
}

/// O arquivo pode estar inteiro e ter um pedido que o app nunca gravaria.
#[test]
fn pedido_impossivel_num_arquivo_inteiro_vai_para_os_ilegiveis() {
    let (pasta, canal) = com_dois_velhos(|_, _| {});
    drop(canal);
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql = "UPDATE interacoes SET quando = -1 WHERE id = 1";
    direto.execute(sql, []).unwrap();
    drop(direto);
    let lido = CanalDaPessoa::abrir(&pasta.0).unwrap().ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.ilegiveis.len()), (2, 1));
}

/// Um total que nem se lê não impede de abrir, de registrar nem de apagar tudo.
#[test]
fn total_ilegivel_nao_esconde_os_pedidos() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "hortelã".into(), dados());
    drop(canal);
    mexer(
        &pasta,
        "INSERT INTO totais VALUES ('2026-01', 'voz', 'concluido', 5, 6, 7, 8, 0),
            ('2026-02', 'texto', 'parado', 5, 6, 7, NULL, 5)",
    );
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    bytes[pagina(&pasta, "totais") + 10] ^= 1;
    fs::write(pasta.arquivo(), bytes).unwrap();
    for _ in 0..2 {
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        assert_eq!(pedidos(&canal), ["hortelã"]);
    }
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    canal.registrar(canal.marcar(), Meio::Voz, "cravo".into(), dados());
    assert_eq!(pedidos(&canal), ["cravo", "hortelã"]);
    apagar_tudo(&canal).unwrap();
    assert!(!pasta.contem("hortelã"));
}

/// Com ou sem conserto, abrir muitas vezes não faz o arquivo crescer.
#[test]
fn arquivo_danificado_nao_cresce_a_cada_abertura() {
    let estragos: [fn(&Pasta, &mut [u8]); 2] = [
        |pasta, bytes| {
            let pedidos = pagina(pasta, "interacoes");
            let linha = usize::from(bytes[pedidos + 8]) << 8 | usize::from(bytes[pedidos + 9]);
            bytes[pedidos + linha] ^= 0x80;
        },
        |pasta, bytes| trocar_o_numero(bytes, pagina(pasta, "interacoes"), 3, 2),
    ];
    for estragar in estragos {
        let (pasta, canal) = com_dois_velhos(estragar);
        drop(canal);
        let tamanho = || {
            drop(CanalDaPessoa::abrir(&pasta.0).unwrap());
            fs::metadata(pasta.arquivo()).unwrap().len()
        };
        let primeiro = tamanho();
        for _ in 0..5 {
            assert_eq!(tamanho(), primeiro);
        }
    }
}

/// A conferência do SQLite não olha as páginas livres, e uma delas pode ter a cópia de outra.
#[test]
fn prazo_nao_deixa_texto_na_pagina_livre() {
    for sozinho in [false, true] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        for _ in 0..300 {
            let quando = SystemTime::now() - Duration::from_secs(40 * 86_400);
            let dados = Dados { quando, ..dados() };
            canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados);
        }
        canal.registrar(canal.marcar(), Meio::Voz, "hortelã".into(), dados());
        for id in 51..=250 {
            canal.apagar(Id(id)).unwrap();
        }
        drop(canal);
        let mut bytes = fs::read(pasta.arquivo()).unwrap();
        // O cabeçalho diz qual é a primeira página da lista das livres, e ela diz quais são as outras.
        let numero = |onde: usize| {
            u32::from_be_bytes(bytes[onde..onde + 4].try_into().unwrap()) as usize - 1
        };
        let livre = numero(numero(32) * 4096 + 8) * 4096;
        assert!(bytes[livre..livre + 4096].iter().all(|byte| *byte == 0));
        let com_texto = (4096..bytes.len()).step_by(4096).find(|onde| {
            let folha = &bytes[*onde..onde + 4096];
            folha[0] == 13 && folha.windows(8).any(|trecho| trecho == b"girassol")
        });
        let com_texto = com_texto.unwrap();
        bytes.copy_within(com_texto..com_texto + 4096, livre);
        fs::write(pasta.arquivo(), bytes).unwrap();
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        assert!(vencer_em_trinta(&canal, sozinho));
        assert_eq!(pedidos(&canal), ["hortelã"]);
        assert!(!pasta.contem("girassol"), "{sozinho}");
    }
}

/// Uma tabela que aponta para a página de outra não leva as linhas da outra.
#[test]
fn tabela_na_pagina_de_outra_nao_leva_as_linhas_dela() {
    let nomes = ["sqlite_sequence", "ajustes", "totais", "estranhas"];
    for (qual, outra) in nomes.iter().flat_map(|qual| {
        let outras = ["interacoes", "totais", "estranhas"];
        outras
            .map(|outra| (*qual, outra))
            .into_iter()
            .filter(|(a, b)| a != b)
    }) {
        let (pasta, canal) = com_dois_velhos(|_, _| {});
        drop(canal);
        mexer(
            &pasta,
            "INSERT INTO totais VALUES ('2026-01', 'voz', 'concluido', 5, 6, 7, 8, 0);
             INSERT INTO estranhas VALUES (4000000000000, 'uma'), (4000000000001, 'outra');",
        );
        let mut bytes = fs::read(pasta.arquivo()).unwrap();
        dividir_a_pagina(&mut bytes, qual, outra);
        fs::write(pasta.arquivo(), bytes).unwrap();
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let caso = format!("{qual} na de {outra}");
        assert_eq!(pedidos(&canal), ["tulipa", "girassol", "hortelã"], "{caso}");
        let lido = canal.ler().unwrap();
        if qual != "totais" {
            assert_eq!(lido.totais.len(), 1, "{caso}");
        }
        if qual != "estranhas" {
            assert!(lido.ilegiveis.len() >= 2, "{caso}");
        }
        assert_eq!(canal.falhas(), 0, "{caso}");
    }
}

/// Um registro com pedidos, estragado a ponto de não abrir.
fn que_nao_abre(estragar: impl Fn(&Pasta, &mut Vec<u8>)) -> Pasta {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    encher(&canal, &dados());
    canal.definir_prazo(30, vec![], 0).unwrap();
    canal.pausar().unwrap();
    drop(canal);
    let mut bytes = fs::read(pasta.arquivo()).unwrap();
    estragar(&pasta, &mut bytes);
    fs::write(pasta.arquivo(), bytes).unwrap();
    pasta
}

#[test]
fn arquivo_que_nem_abre_da_para_apagar_e_recomeca_sem_resposta() {
    type Estrago = fn(&Pasta, &mut Vec<u8>);
    let estragos: [(&str, Estrago); 6] = [
        ("cabeçalho apagado", |_, bytes| bytes[..100].fill(0)),
        ("esquema apagado", |_, bytes| bytes[100..4096].fill(0)),
        ("tabela dos pedidos apagada", |pasta, bytes| {
            let pagina = pagina(pasta, "interacoes");
            bytes[pagina] = 0;
        }),
        ("tabela sem nome", |_, bytes| {
            let onde = bytes
                .windows(23)
                .position(|t| t == b"CREATE TABLE interacoes");
            bytes[onde.unwrap() + 13] = b'j';
        }),
        ("numeração apagada e pedidos repetidos", |pasta, bytes| {
            let numeracao = pagina(pasta, "sqlite_sequence");
            bytes[numeracao] = 0;
            // Dois endereços iguais na página que aponta para as outras.
            let pedidos = pagina(pasta, "interacoes") + 12;
            bytes.copy_within(pedidos..pedidos + 2, pedidos + 2);
        }),
        ("arquivo cortado", |_, bytes| bytes.truncate(5000)),
    ];
    for (nome, estragar) in estragos {
        let pasta = que_nao_abre(estragar);
        assert!(pasta.contem("girassol") || nome == "arquivo cortado");
        // Sem o diário, que uma cópia da pasta pode não ter, dá no mesmo.
        for _ in 0..2 {
            let erro = CanalDaPessoa::abrir(&pasta.0).err().unwrap();
            assert!(erro.danificado(), "{nome}: {erro}");
            let _ = fs::remove_file(pasta.0.join(format!("{ARQUIVO}-journal")));
        }
        let canal = CanalDaPessoa::recomecar(&pasta.0).unwrap();
        assert!(!pasta.contem("girassol"), "{nome}");
        assert!(!pasta.contem("com.exemplo"), "{nome}");
        for vez in 1..=2 {
            let lido = canal.ler().unwrap();
            assert!(
                lido.interacoes.is_empty() && lido.totais.is_empty(),
                "{nome}"
            );
            let ajustes = lido.ajustes;
            assert!(!ajustes.respondeu && !ajustes.pausado, "{nome}");
            assert_eq!((ajustes.prazo_em_dias, canal.falhas()), (90, 0), "{nome}");
            let id = canal.registrar(canal.marcar(), Meio::Voz, "cedo".into(), dados());
            assert_eq!(id, Id(vez), "{nome}");
        }
        canal.responder(true).unwrap();
        canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
        drop(canal);
        assert_eq!(pedidos(&pasta.abrir()), ["depois"], "{nome}");
    }
}

/// O arquivo tem conserto, mas a gravação dele falha. Chamar isso de dano ofereceria apagar o que volta
/// inteiro na próxima abertura.
#[test]
fn conserto_que_nao_grava_nao_vira_dano() {
    for tabela in ["ajustes", "sqlite_sequence"] {
        let pasta = que_nao_abre(|pasta, bytes| {
            let pagina = pagina(pasta, tabela);
            bytes[pagina] = 0;
        });
        let mut conexao = Connection::open(pasta.arquivo()).unwrap();
        conexao.busy_timeout(Duration::ZERO).unwrap();
        // Quem está lendo não deixa gravar.
        let outra = Connection::open(pasta.arquivo()).unwrap();
        let ler = "BEGIN; SELECT count(*) FROM sqlite_schema;";
        outra.execute_batch(ler).unwrap();
        let erro = separar(&mut conexao).unwrap_err();
        assert!(!erro.danificado(), "{tabela}: {erro}");
        drop(outra);
        assert!(separar(&mut conexao).unwrap(), "{tabela}");
        drop(conexao);
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        assert_eq!(canal.listar().unwrap().len(), 120, "{tabela}");
    }
}

/// Com pedidos repetidos ele não é refeito, mas ainda abriria se desse para gravar nele.
#[test]
fn arquivo_que_so_nao_deixa_gravar_nao_e_dano() {
    let pasta = sem_conserto_nenhum("UPDATE ajustes SET respondeu = 7");
    let mut conexao = Connection::open(pasta.arquivo()).unwrap();
    conexao.busy_timeout(Duration::ZERO).unwrap();
    let outra = Connection::open(pasta.arquivo()).unwrap();
    let ler = "BEGIN; SELECT count(*) FROM sqlite_schema;";
    outra.execute_batch(ler).unwrap();
    assert!(!separar(&mut conexao).unwrap_err().danificado());
    drop(outra);
    assert!(!separar(&mut conexao).unwrap());
}

/// O disco que falha, a falta de espaço e o arquivo preso não são dano.
#[test]
fn so_o_que_esta_escrito_no_arquivo_e_dano() {
    use rusqlite::ffi::*;
    for codigo in [
        SQLITE_FULL,
        SQLITE_IOERR,
        SQLITE_NOMEM,
        SQLITE_BUSY,
        SQLITE_LOCKED,
        SQLITE_READONLY,
        SQLITE_CANTOPEN,
        SQLITE_PERM,
    ] {
        assert!(!do_sqlite(codigo).danificado(), "{codigo}");
    }
    for codigo in [SQLITE_CORRUPT, SQLITE_NOTADB] {
        assert!(do_sqlite(codigo).danificado(), "{codigo}");
    }
    assert!(!Erro::VersaoMaisNova.danificado());
}

/// Quando o disco não deixa ler, o SQLite responde que o arquivo está danificado. Um registro bom não pode
/// ser oferecido para apagar por isso, nem depois de uma queda, com o diário por desfazer.
#[cfg(unix)]
#[test]
fn leitura_que_falha_no_disco_nao_e_dano() {
    let diario = format!("{ARQUIVO}-journal");
    for (bom, ruim, leituras) in [
        // Uma abertura lê a mesma página do registro até duas vezes, e a do diário, uma.
        (que_nao_abre(|_, _| {}), ARQUIVO, 2),
        (depois_de_uma_queda(), ARQUIVO, 2),
        (depois_de_uma_queda(), &diario, 1),
    ] {
        let ruim = bom.0.join(ruim);
        let arquivos = [bom.arquivo(), bom.0.join(&diario)];
        let bytes = arquivos.each_ref().map(|onde| fs::read(onde).unwrap());
        let refazer = || {
            for (onde, bytes) in arquivos.iter().zip(&bytes) {
                fs::write(onde, bytes).unwrap();
            }
        };
        let (mut resolvidas, mut recusadas) = (0, 0);
        for onde in (0..fs::read(&ruim).unwrap().len()).step_by(4096) {
            // O disco volta a ler depois da primeira abertura, ou nunca mais, nem por fora do SQLite.
            for vezes in [1, leituras, u32::MAX] {
                let caso = format!("{}, {onde}, {vezes}", ruim.display());
                let ler = |arquivo: &Path| match vezes {
                    u32::MAX if arquivo == ruim => Err(ErrorKind::Other.into()),
                    _ => ler_por_fora(arquivo),
                };
                refazer();
                disco_ruim::falhar(&ruim, onde, vezes);
                // Um índice que não se lê é refeito, e o registro abre.
                match Banco::abrir_relendo(&bom.0, &ler).map(drop) {
                    Ok(()) => resolvidas += 1,
                    Err(erro) => {
                        recusadas += 1;
                        assert!(!erro.danificado(), "{caso}: {erro}");
                    }
                }
                assert!(disco_ruim::parar() < vezes, "{caso}: não foi lida");
                refazer();
                disco_ruim::falhar(&ruim, onde, vezes);
                let erro = Banco::recomecar_fechado(&bom.0, &ler).unwrap_err();
                assert!(!erro.danificado(), "{caso}: {erro}");
                disco_ruim::parar();
                let canal = CanalDaPessoa::abrir(&bom.0).unwrap();
                assert_eq!(pedidos(&canal).len(), 120, "{caso}");
            }
        }
        assert!(resolvidas > 0 && recusadas > 0, "{}", ruim.display());
    }
}

#[test]
fn ler_por_fora_diz_quando_o_arquivo_nao_se_le() {
    let pasta = que_nao_abre(|_, _| {});
    assert!(ler_por_fora(&pasta.arquivo()).is_ok());
    // Uma pasta abre, mas não se lê.
    assert!(ler_por_fora(&pasta.0).is_err());
}

/// Se o SQLite lesse outro arquivo ao abrir, a falha dele também passaria por dano. O registro é grande
/// para o que não cabe na memória do SQLite ter de ir para um arquivo.
#[cfg(unix)]
#[test]
fn ao_abrir_o_sqlite_so_le_o_registro_e_o_diario() {
    use std::collections::BTreeSet;
    use std::os::unix::fs::MetadataExt;
    type Estrago = fn(&Pasta, &mut Vec<u8>);
    let estragos: [(&str, Estrago); 5] = [
        ("bom", |_, _| {}),
        ("modo WAL no cabeçalho", |_, bytes| bytes[18..20].fill(2)),
        ("ajustes", |pasta, bytes| {
            bytes[pagina(pasta, "ajustes")] = 0
        }),
        ("índice", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes_corrige")] = 0;
        }),
        ("pedidos", |pasta, bytes| {
            bytes[pagina(pasta, "interacoes")] = 0;
        }),
    ];
    let grande = Pasta::nova();
    let canal = grande.abrir();
    for _ in 0..12_000 {
        let pedido = "girassol ".repeat(50);
        canal.registrar(canal.marcar(), Meio::Voz, pedido, dados());
    }
    canal.listar().unwrap();
    drop(canal);
    for (nome, estragar) in estragos {
        let pasta = Pasta::nova();
        let mut bytes = fs::read(grande.arquivo()).unwrap();
        estragar(&grande, &mut bytes);
        fs::write(pasta.arquivo(), bytes).unwrap();
        disco_ruim::lidos();
        let aberto = Banco::abrir(&pasta.0).map(drop);
        assert_eq!(aberto.is_ok(), nome != "pedidos", "{nome}");
        let diario = pasta.0.join(format!("{ARQUIVO}-journal"));
        let podem = [pasta.arquivo(), diario].map(|onde| fs::metadata(onde).unwrap().ino());
        let lidos = disco_ruim::lidos();
        assert!(!lidos.is_empty(), "{nome}");
        assert!(lidos.is_subset(&BTreeSet::from(podem)), "{nome}: leu outro");
    }
}

/// O registro de um app que caiu no meio de uma gravação: as páginas novas já estão nele, e as antigas, no
/// diário.
#[cfg(unix)]
fn depois_de_uma_queda() -> Pasta {
    let (inteiro, queda) = (que_nao_abre(|_, _| {}), Pasta::nova());
    let gravando = Connection::open(inteiro.arquivo()).unwrap();
    gravando
        .execute_batch(
            "PRAGMA journal_mode = TRUNCATE; PRAGMA cache_size = 1; BEGIN;
             UPDATE interacoes SET pedido = 'pela metade';",
        )
        .unwrap();
    for arquivo in [ARQUIVO.to_string(), format!("{ARQUIVO}-journal")] {
        fs::copy(inteiro.0.join(&arquivo), queda.0.join(&arquivo)).unwrap();
    }
    assert!(queda.contem("pela metade"));
    queda
}

/// Só o dano deixa recomeçar. O arquivo bom, preso, sem permissão ou de versão mais nova fica como está.
#[test]
fn recomecar_so_mexe_no_arquivo_danificado() {
    let recusa = |pasta: &Pasta, danificado: bool| {
        let antes = fs::read(pasta.arquivo()).unwrap();
        let erro = CanalDaPessoa::recomecar(&pasta.0).err().unwrap();
        assert_eq!(erro.danificado(), danificado, "{erro}");
        // Só o contador de aberturas, no cabeçalho, pode mudar.
        let depois = fs::read(pasta.arquivo()).unwrap();
        assert!(depois[100..] == antes[100..], "{erro}");
        erro
    };
    let bom = que_nao_abre(|_, _| {});
    assert!(matches!(recusa(&bom, false), Erro::Mudou));

    let aberta = CanalDaPessoa::abrir(&bom.0).unwrap();
    assert!(matches!(recusa(&bom, false), Erro::Banco(_)));
    drop(aberta);

    // Danificado, mas preso por outra cópia do app.
    let preso = que_nao_abre(|pasta, bytes| {
        let pagina = pagina(pasta, "interacoes");
        bytes[pagina] = 0;
    });
    let outra = Connection::open(preso.arquivo()).unwrap();
    outra.execute_batch("BEGIN EXCLUSIVE").unwrap();
    assert!(matches!(recusa(&preso, false), Erro::Banco(_)));
    drop(outra);

    // O esquema que esta versão não entende.
    let novo = que_nao_abre(|_, bytes| {
        bytes[63] = PASSOS.len() as u8 + 1;
        let onde = bytes.windows(12).position(|t| t == b"CREATE TABLE");
        bytes[onde.unwrap()] = b'K';
    });
    assert!(matches!(recusa(&novo, false), Erro::VersaoMaisNova));

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let fechada = que_nao_abre(|_, bytes| bytes[100..4096].fill(0));
        let permitir = |modo| {
            fs::set_permissions(&fechada.0, fs::Permissions::from_mode(modo)).unwrap();
        };
        permitir(0o000);
        let erro = CanalDaPessoa::recomecar(&fechada.0).err().unwrap();
        permitir(0o700);
        assert!(!erro.danificado(), "{erro}");
        assert!(fechada.contem("girassol"));
    }
}
