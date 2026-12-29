use std::fs;
use std::process::Command;
use std::time::{Duration, Instant, SystemTime};

use rusqlite::Connection;

use super::registro::{Pasta, apagar_tudo, dados, encher, mexer, pedidos};
use crate::banco::{Banco, migrar};
use crate::canal::INTERVALO;
use crate::dados::desde_1970;
use crate::*;

const DIA: Duration = Duration::from_secs(24 * 60 * 60);

fn dados_de(dias: u32) -> Dados {
    Dados {
        quando: SystemTime::now() - DIA * dias,
        ..dados()
    }
}

/// Muda o prazo sabendo o que vence com ele, como a janela faz.
fn definir_prazo(canal: &CanalDaPessoa, dias: u16) -> Result<(), Erro> {
    let limite = SystemTime::now().checked_sub(DIA * u32::from(dias));
    let lista = canal.listar()?;
    let vencem = |interacao: &&Interacao| Some(interacao.dados.quando) <= limite;
    canal.definir_prazo(dias, lista.iter().filter(vencem).map(|i| i.id).collect(), 0)
}

/// Muda o banco para todas as interações vencerem daqui a `falta`. A data muda numa ordem só,
/// então nenhum teste corre contra o relógio para chegar antes do vencimento.
fn vencer_daqui_a(canal: &CanalDaPessoa, falta: Duration) {
    let feito = canal.porta.pedir(move |banco| {
        let quando = desde_1970(SystemTime::now() - DIA * 90 + falta);
        let sql = "UPDATE interacoes SET quando = ?1";
        banco.conexao.execute(sql, [quando])?;
        Ok(())
    });
    feito.unwrap();
}

#[test]
fn pausa_vale_em_todos_os_caminhos_e_depois_de_reabrir() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let id = canal.registrar(canal.marcar(), Meio::Voz, "antes".into(), dados());
    canal.pausar().unwrap();
    drop(canal);

    let canal = pasta.abrir();
    assert!(canal.ajustes().unwrap().pausado);
    let feito_na_pausa = canal.marcar();
    canal.registrar(canal.marcar(), Meio::Voz, "voz".into(), dados());
    canal.registrar(canal.marcar(), Meio::Texto, "texto".into(), dados());
    canal.corrigir(id, canal.marcar(), Meio::Voz, "correção".into(), dados());
    canal
        .canal_de_fora()
        .registrar(canal.marcar(), "de fora".into(), dados());
    canal.avaliar(id, Avaliacao::Ruim);
    canal.indicar_trabalho(id, "Projeto".into());
    canal.retomar().unwrap();
    assert!(!canal.ajustes().unwrap().pausado);
    // Pedido feito na pausa que só terminou depois dela.
    canal.registrar(
        feito_na_pausa,
        Meio::Voz,
        "começou na pausa".into(),
        dados(),
    );

    let lista = canal.listar().unwrap();
    assert_eq!(lista.len(), 1);
    assert_eq!(lista[0].pedido, "antes");
    assert_eq!(lista[0].avaliacao, None);
    assert_eq!(lista[0].trabalho, None);
    canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois", "antes"]);
    assert_eq!(canal.falhas(), 0);
}

#[test]
fn em_pausa_ainda_da_para_apagar_e_exportar() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let id = canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    canal.pausar().unwrap();
    assert!(canal.exportar().unwrap().contains("girassol"));
    assert!(canal.apagar(id).unwrap());
    apagar_tudo(&canal).unwrap();
    assert!(canal.ajustes().unwrap().pausado);
}

#[test]
fn apagar_tudo_leva_os_totais_e_mantem_os_ajustes() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    definir_prazo(&canal, 30).unwrap();
    encher(&canal, &dados());
    canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados_de(31));
    assert_eq!(canal.totais().unwrap().len(), 1);
    apagar_tudo(&canal).unwrap();
    assert!(canal.listar().unwrap().is_empty());
    assert!(canal.totais().unwrap().is_empty());
    assert!(!pasta.contem("girassol"));
    assert!(!pasta.contem("com.exemplo"));
    let ajustes = canal.ajustes().unwrap();
    assert_eq!((ajustes.pausado, ajustes.prazo_em_dias), (false, 30));
}

#[test]
fn vencida_vira_so_numero_no_mes() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "dentro do prazo".into(),
        dados_de(89),
    );
    // Dia 10 de março de 2025, ao meio-dia, em UTC.
    let quando = SystemTime::UNIX_EPOCH + Duration::from_secs(1_741_608_000);
    let registrar = |passos, custo_em_microdolares| {
        let dados = Dados {
            quando,
            passos,
            custo_em_microdolares,
            ..dados()
        };
        canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados);
        canal.totais().unwrap()
    };
    let primeiro = registrar(1, None);
    assert_eq!(primeiro.len(), 1);
    assert_eq!(primeiro[0].custo_em_microdolares, None);
    assert_eq!(primeiro[0].sem_custo, Some(1));
    registrar(2, Some(5));
    registrar(4, None);
    // Custo zero é conhecido: é o do comando que não usa modelo.
    registrar(16, Some(0));
    let depois = registrar(8, Some(6));
    let esperado = Total {
        mes: "2025-03".into(),
        origem: Origem::Voz,
        resultado: Resultado::Concluido,
        quantidade: 5,
        passos: 31,
        duracao_em_ms: 7500,
        custo_em_microdolares: Some(11),
        sem_custo: Some(2),
    };
    assert_eq!(depois, [esperado]);
    assert_eq!(pedidos(&canal), ["dentro do prazo"]);
    assert!(!pasta.contem("girassol"));
}

/// O fuso vale para o processo inteiro. Por isso o teste se chama de novo, um processo por fuso.
#[test]
fn o_mes_do_total_e_o_da_hora_local() {
    if let Ok(meses) = std::env::var("MESES_ESPERADOS") {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        definir_prazo(&canal, u16::MAX).unwrap();
        // Dia 1º de dezembro de 2025, à 1h e às 4h em UTC. Em São Paulo, a primeira ainda é 30
        // de novembro. As duas vencem na mesma rodada.
        for segundos in [1_764_550_800, 1_764_561_600] {
            let quando = SystemTime::UNIX_EPOCH + Duration::from_secs(segundos);
            canal.registrar(
                canal.marcar(),
                Meio::Voz,
                "x".into(),
                Dados { quando, ..dados() },
            );
        }
        definir_prazo(&canal, 1).unwrap();
        let totais = canal.totais().unwrap();
        let lidos: Vec<_> = totais
            .iter()
            .map(|t| format!("{} {}", t.mes, t.quantidade))
            .collect();
        assert_eq!(lidos.join(", "), meses);
        return;
    }
    for (fuso, meses) in [("<-03>3", "2025-12 1, 2025-11 1"), ("UTC0", "2025-12 2")] {
        let saida = Command::new(std::env::current_exe().unwrap())
            .args(["--exact", "testes::prazo::o_mes_do_total_e_o_da_hora_local"])
            .envs([("TZ", fuso), ("MESES_ESPERADOS", meses)])
            .output()
            .unwrap();
        let texto = String::from_utf8_lossy(&saida.stdout);
        assert!(saida.status.success(), "{fuso}: {texto}");
        assert!(texto.contains("1 passed"), "o teste não rodou: {texto}");
    }
}

#[test]
fn totais_da_segunda_versao_dizem_quantos_ficaram_sem_custo_quando_da_para_saber() {
    let pasta = Pasta::nova();
    let mut antigo = Connection::open(pasta.arquivo()).unwrap();
    let passos = [
        include_str!("../esquema_1.sql"),
        include_str!("../esquema_2.sql"),
    ];
    migrar(&mut antigo, &passos).unwrap();
    antigo
        .execute_batch(
            "INSERT INTO totais VALUES ('2025-03', 'voz', 'concluido', 4, 9, 100, 11);
             INSERT INTO totais VALUES ('2025-03', 'texto', 'concluido', 3, 5, 100, NULL);
             INSERT INTO totais VALUES ('2025-03', 'outro_programa', 'concluido', 2, 2, 9, 0);",
        )
        .unwrap();
    drop(antigo);
    let canal = pasta.abrir();
    let contar = || {
        let mut totais = canal.totais().unwrap();
        totais.sort_by_key(|total| total.origem as u8);
        totais
            .iter()
            .map(|t| (t.quantidade, t.custo_em_microdolares, t.sem_custo))
            .collect::<Vec<_>>()
    };
    let gratis = (2, Some(0), None);
    let antes = [(4, Some(11), None), (3, None, Some(3)), gratis];
    assert_eq!(contar(), antes);
    // O que vence depois soma nos dois. O que não dava para saber continua assim.
    let dados = Dados {
        quando: SystemTime::UNIX_EPOCH + Duration::from_secs(1_741_608_000),
        ..dados()
    };
    canal.registrar(canal.marcar(), Meio::Voz, "a".into(), dados.clone());
    canal.registrar(canal.marcar(), Meio::Texto, "b".into(), dados);
    let depois = [(5, Some(431), None), (4, Some(420), Some(3)), gratis];
    assert_eq!(contar(), depois);
    drop(canal);
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql = "SELECT count(*) FROM sqlite_schema WHERE name = 'antigos'";
    let sobrou: i64 = direto.query_row(sql, [], |linha| linha.get(0)).unwrap();
    assert_eq!(sobrou, 0);
}

#[test]
fn totais_separam_mes_origem_e_resultado() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    definir_prazo(&canal, u16::MAX).unwrap();
    let marco = SystemTime::UNIX_EPOCH + Duration::from_secs(1_741_608_000);
    let em = |quando, resultado| Dados {
        quando,
        resultado,
        ..dados()
    };
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "a".into(),
        em(marco, Resultado::Concluido),
    );
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "b".into(),
        em(marco, Resultado::Concluido),
    );
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "c".into(),
        em(marco, Resultado::Travou),
    );
    canal.registrar(
        canal.marcar(),
        Meio::Texto,
        "d".into(),
        em(marco, Resultado::Concluido),
    );
    let abril = marco + DIA * 31;
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "e".into(),
        em(abril, Resultado::Concluido),
    );
    assert_eq!(canal.listar().unwrap().len(), 5);
    definir_prazo(&canal, 90).unwrap();
    let totais = canal.totais().unwrap();
    assert_eq!(totais[0].mes, "2025-04", "o mês mais novo vem primeiro");
    let mut grupos: Vec<_> = totais
        .iter()
        .map(|t| (t.mes.as_str(), t.origem, t.resultado, t.quantidade))
        .collect();
    grupos.sort_by_key(|(mes, origem, _, quantidade)| (*mes, *origem as u8, -quantidade));
    assert_eq!(
        grupos,
        [
            ("2025-03", Origem::Voz, Resultado::Concluido, 2),
            ("2025-03", Origem::Voz, Resultado::Travou, 1),
            ("2025-03", Origem::Texto, Resultado::Concluido, 1),
            ("2025-04", Origem::Voz, Resultado::Concluido, 1),
        ]
    );
}

#[test]
fn vence_ao_abrir_e_ao_encurtar_o_prazo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    encher(&canal, &dados_de(11));
    let id = canal.registrar(canal.marcar(), Meio::Voz, "corrigida".into(), dados_de(11));
    canal.corrigir(
        id,
        canal.marcar(),
        Meio::Voz,
        "correção".into(),
        dados_de(2),
    );
    assert_eq!(canal.listar().unwrap().len(), 122);
    definir_prazo(&canal, 10).unwrap();
    assert!(!pasta.contem("girassol"));
    assert!(!pasta.contem("Margarida"));
    let lista = canal.listar().unwrap();
    assert_eq!(lista.len(), 1);
    assert_eq!(lista[0].corrige, None);
    drop(canal);

    let direto = Connection::open(pasta.arquivo()).unwrap();
    direto
        .execute("UPDATE interacoes SET quando = 0", [])
        .unwrap();
    drop(direto);
    let _canal = pasta.abrir();
    assert!(!pasta.contem("correção"));
}

#[test]
fn vence_com_o_app_parado() {
    assert!(INTERVALO <= Duration::from_secs(60 * 60));
    let pasta = Pasta::nova();
    let canal = CanalDaPessoa::abrir_com(&pasta.0, Duration::from_millis(20)).unwrap();
    canal.responder(true).unwrap();
    canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
    assert_eq!(pedidos(&canal), ["girassol"]);
    vencer_daqui_a(&canal, Duration::ZERO);
    // Nenhuma ordem depois desta. O limite só evita que o teste trave.
    let limite = Instant::now() + Duration::from_secs(60);
    while pasta.contem("girassol") {
        assert!(Instant::now() < limite, "não venceu sozinha");
        std::thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn exporta_em_json_sem_perder_campo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados_de(91));
    let id = canal.registrar(canal.marcar(), Meio::Voz, "abre a agenda".into(), dados());
    let json: serde_json::Value = serde_json::from_str(&canal.exportar().unwrap()).unwrap();
    let lida = &json["interacoes"][0];
    assert_eq!(lida["id"], id.0);
    assert_eq!(lida["origem"], "voz");
    assert_eq!(lida["pedido"], "abre a agenda");
    assert_eq!(lida["apps"][0], "com.exemplo.Agenda");
    assert_eq!(lida["resultado"], "concluido");
    assert_eq!(lida["duracao_em_ms"], 1500);
    assert!(lida["quando_em_ms"].as_i64().unwrap() > 1_700_000_000_000);
    let mes = &json["totais"][0]["mes"];
    assert_eq!(mes.as_str().unwrap().len(), 7);
    let esperado = serde_json::json!([{
        "mes": mes,
        "origem": "voz",
        "resultado": "concluido",
        "quantidade": 1,
        "passos": 3,
        "duracao_em_ms": 1500,
        "custo_em_microdolares": 420,
        "sem_custo": 0,
    }]);
    assert_eq!(json["totais"], esperado);
    let esperado = serde_json::json!({
        "pausado": false,
        "pausa_so_ate_fechar": false,
        "prazo_em_dias": 90,
        "respondeu": true,
    });
    assert_eq!(json["ajustes"], esperado);
}

#[test]
fn sem_conseguir_gravar_vale_a_pausa() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let rodar = |sql: &'static str| {
        let feito = move |banco: &mut Banco| Ok(banco.conexao.execute_batch(sql)?);
        canal.porta.pedir(feito).unwrap();
    };
    canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados());
    // Sem nada vencido, não há o que gravar nem falha a contar.
    rodar("PRAGMA query_only = ON");
    canal.ler().unwrap();
    assert_eq!(canal.falhas(), 0);
    rodar("PRAGMA query_only = OFF; UPDATE interacoes SET quando = 0; PRAGMA query_only = ON;");
    assert!(matches!(canal.pausar(), Err(Erro::Banco(_))));
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.pausado && ajustes.pausa_so_ate_fechar);
    assert!(canal.retomar().is_err());
    assert!(canal.ajustes().unwrap().pausado);
    // O prazo também não pôde ser aplicado, e isso aparece.
    assert!(canal.falhas() > 0);
    rodar("PRAGMA query_only = OFF");
    let antes = canal.falhas();
    canal.registrar(canal.marcar(), Meio::Voz, "em pausa".into(), dados());
    canal.pausar().unwrap();
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.pausado && !ajustes.pausa_so_ate_fechar);
    canal.retomar().unwrap();
    assert!(pedidos(&canal).is_empty());
    assert_eq!(canal.falhas(), antes);
}

#[test]
fn banco_da_primeira_versao_ganha_pausa_e_prazo() {
    let pasta = Pasta::nova();
    let mut antigo = Connection::open(pasta.arquivo()).unwrap();
    migrar(&mut antigo, &[include_str!("../esquema_1.sql")]).unwrap();
    antigo
        .execute_batch(
            "INSERT INTO interacoes (quando, origem, pedido, apps, passos, resultado,
                duracao_em_ms, leu_de_fora)
             VALUES (unixepoch() * 1000, 'voz', 'abre a agenda', '[]', 1, 'concluido', 10, 0)",
        )
        .unwrap();
    drop(antigo);
    let canal = pasta.abrir();
    assert_eq!(pedidos(&canal), ["abre a agenda"]);
    let ajustes = canal.ajustes().unwrap();
    assert_eq!((ajustes.pausado, ajustes.prazo_em_dias), (false, 90));
}

/// Prende uma interação por uma regra que só é conferida no COMMIT.
fn prender(canal: &CanalDaPessoa) {
    let sql = "CREATE TABLE preso (
            id INTEGER REFERENCES interacoes (id) DEFERRABLE INITIALLY DEFERRED);
        INSERT INTO preso SELECT id FROM interacoes;";
    let feito = canal
        .porta
        .pedir(move |banco| Ok(banco.conexao.execute_batch(sql)?));
    feito.unwrap();
}

#[test]
fn commit_recusado_ao_apagar_tudo_e_erro_e_nao_apaga() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados_de(91));
    canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
    prender(&canal);
    assert!(matches!(apagar_tudo(&canal), Err(Erro::Banco(_))));
    assert_eq!(pedidos(&canal), ["nova"]);
    assert_eq!(canal.totais().unwrap().len(), 1);
}

#[test]
fn commit_recusado_ao_vencer_nao_conta_nem_apaga() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
    prender(&canal);
    vencer_daqui_a(&canal, Duration::ZERO);
    assert_eq!(canal.falhas(), 0);
    assert_eq!(pedidos(&canal), ["x"]);
    assert_eq!(canal.falhas(), 1);
    assert!(canal.totais().unwrap().is_empty());
}

#[test]
fn commit_recusado_ao_definir_o_prazo_mantem_o_anterior() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados_de(10));
    prender(&canal);
    assert!(matches!(definir_prazo(&canal, 5), Err(Erro::Banco(_))));
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
    assert_eq!(pedidos(&canal), ["x"]);
}

#[test]
fn total_estragado_nao_esconde_o_resto_nem_volta_a_valer() {
    for troca in [
        "resultado = 'outro'",
        "origem = 'outra'",
        "quantidade = -1",
        "quantidade = 0",
        "quantidade = 9223372036854775807",
        "passos = -1",
        "passos = 'x'",
        "duracao_em_ms = -1",
        "custo_em_microdolares = -1",
        "custo_em_microdolares = 9223372036854775807",
        "sem_custo = -1",
        "sem_custo = 9223372036854775807",
        "mes = 'Contrato da Marina'",
        "mes = ''",
        "mes = '2026-13'",
        "mes = '2026-00'",
        "mes = '2026/12'",
        "mes = '202a-12'",
    ] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados_de(91));
        canal.registrar(canal.marcar(), Meio::Texto, "velha".into(), dados_de(91));
        canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
        drop(canal);
        mexer(
            &pasta,
            &format!("UPDATE totais SET {troca} WHERE origem = 'voz'"),
        );
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let lido = canal.ler().unwrap();
        assert_eq!((lido.totais.len(), lido.ilegiveis.len()), (1, 1), "{troca}");
        assert_eq!(lido.totais[0].origem, Origem::Texto);
        assert_eq!(pedidos(&canal), ["nova"]);

        // O total novo do mesmo mês começa do zero, sem herdar o número estragado, e é um só.
        for _ in 0..2 {
            canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados_de(91));
            canal.ler().unwrap();
        }
        let lido = canal.ler().unwrap();
        let da_voz = lido.totais.iter().find(|total| total.origem == Origem::Voz);
        assert_eq!(
            da_voz.map(|total| (total.quantidade, total.passos)),
            Some((2, 6))
        );
        assert_eq!(lido.totais.len(), 2);
        assert_eq!((lido.ilegiveis.len(), canal.falhas()), (1, 0), "{troca}");
        apagar_tudo(&canal).unwrap();
        let lido = canal.ler().unwrap();
        assert_eq!((lido.totais.len(), lido.ilegiveis.len()), (0, 0), "{troca}");
    }
}

/// O prazo da linha estragada conta de quando ela foi achada. A data dela pode ser o que não se lê.
#[test]
fn linha_estragada_sai_com_o_prazo_sem_entrar_na_soma() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for pedido in ["velha", "girassol"] {
        canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados_de(10));
    }
    drop(canal);
    mexer(&pasta, "UPDATE interacoes SET quando = -1 WHERE id = 2");
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    // A pessoa só viu uma.
    assert!(matches!(
        canal.definir_prazo(5, vec![], 0),
        Err(Erro::Mudou)
    ));
    canal.definir_prazo(5, vec![Id(1)], 0).unwrap();
    let lido = canal.ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.ilegiveis.len()), (0, 1));
    assert_eq!((lido.totais[0].quantidade, lido.totais[0].passos), (1, 3));

    for (dias, sobram) in [(4, 1), (5, 0)] {
        let feito = canal.porta.pedir(move |banco| {
            let achada = desde_1970(SystemTime::now() - DIA * dias);
            let sql = "UPDATE estranhas SET achada_em = ?1";
            Ok(banco.conexao.execute(sql, [achada])?)
        });
        feito.unwrap();
        assert_eq!(canal.ler().unwrap().ilegiveis.len(), sobram, "{dias}");
    }
    assert!(!pasta.contem("girassol"));
    assert_eq!(canal.totais().unwrap().len(), 1);
}

/// O item que não se lê também só sai com o prazo novo se a pessoa souber.
#[test]
fn prazo_menor_so_leva_a_linha_estragada_que_a_pessoa_contou() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    for pedido in ["girassol", "tulipa"] {
        canal.registrar(canal.marcar(), Meio::Voz, pedido.into(), dados());
    }
    drop(canal);
    mexer(&pasta, "UPDATE interacoes SET quando = -1");
    let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
    let achada = desde_1970(SystemTime::now() - DIA * 5);
    let feito = canal.porta.pedir(move |banco| {
        let sql = "UPDATE estranhas SET achada_em = ?1 WHERE rowid = 1";
        Ok(banco.conexao.execute(sql, [achada])?)
    });
    assert_eq!(feito.unwrap(), 1);
    let achadas = canal.ler().unwrap().ilegiveis;
    assert_eq!((achadas.len(), desde_1970(achadas[0])), (2, achada));

    for (dias, ilegiveis) in [(5, 0), (5, 2), (6, 1)] {
        let feito = canal.definir_prazo(dias, vec![], ilegiveis);
        assert!(matches!(feito, Err(Erro::Mudou)), "{dias}, {ilegiveis}");
    }
    let lido = canal.ler().unwrap();
    assert_eq!((lido.ilegiveis.len(), lido.ajustes.prazo_em_dias), (2, 90));
    canal.definir_prazo(6, vec![], 0).unwrap();
    assert_eq!(canal.ler().unwrap().ilegiveis.len(), 2);
    canal.definir_prazo(5, vec![], 1).unwrap();
    assert_eq!(canal.ler().unwrap().ilegiveis.len(), 1);
    // Com a data estragada, ela conta como a mais antiga, para a conta da janela dar igual.
    let feito = canal.porta.pedir(|banco| {
        banco.pausar(true)?;
        let sql = "UPDATE estranhas SET achada_em = -10000000000000";
        Ok((banco.conexao.execute(sql, [])?, banco.ilegiveis()?))
    });
    assert_eq!(feito.unwrap(), (1, vec![SystemTime::UNIX_EPOCH]));
}

/// Achada no futuro ou sem hora, ela nunca sairia com o prazo.
#[test]
fn hora_estragada_da_linha_separada_volta_para_agora() {
    let dia = 86_400_000;
    let ha_tres_dias = format!("unixepoch() * 1000 - 3 * {dia}");
    for (hora, dias) in [("1 << 62", 0), ("'x'", 0), ("NULL", 0), (&ha_tres_dias, 3)] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir();
        canal.registrar(canal.marcar(), Meio::Voz, "girassol".into(), dados());
        drop(canal);
        mexer(&pasta, "UPDATE interacoes SET passos = -1");
        drop(CanalDaPessoa::abrir(&pasta.0).unwrap());
        mexer(&pasta, &format!("UPDATE estranhas SET achada_em = {hora}"));
        // Com a linha recusando a troca, ele abre do mesmo jeito.
        if dias == 0 {
            let outra = Pasta::nova();
            fs::copy(pasta.arquivo(), outra.arquivo()).unwrap();
            mexer(&outra, "UPDATE estranhas SET linha = x'ff'");
            assert!(CanalDaPessoa::abrir(&outra.0).is_ok(), "{hora}");
        }
        let canal = CanalDaPessoa::abrir(&pasta.0).unwrap();
        let feito = canal.porta.pedir(|banco| {
            let sql = "SELECT achada_em FROM estranhas";
            Ok(banco.conexao.query_row(sql, [], |linha| linha.get(0))?)
        });
        let achada: i64 = feito.unwrap();
        let faz = desde_1970(SystemTime::now()) - achada;
        assert!((0..60_000).contains(&(faz - dias * dia)), "{hora} {faz}");
    }
}

#[test]
fn prazo_que_nao_grava_e_erro() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let rodar = |sql: &'static str| {
        let feito = canal
            .porta
            .pedir(move |banco| Ok(banco.conexao.execute_batch(sql)?));
        feito.unwrap();
    };
    rodar("CREATE TEMP TRIGGER u BEFORE UPDATE ON ajustes BEGIN SELECT RAISE(ABORT, 'u'); END;");
    assert!(matches!(definir_prazo(&canal, 5), Err(Erro::Banco(_))));
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
}

#[test]
fn sem_somar_nos_totais_nao_apaga() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados_de(10));
    let feito = canal.porta.pedir(|banco| {
        let sql = "CREATE TEMP TRIGGER i BEFORE INSERT ON totais
            BEGIN SELECT RAISE(ABORT, 'i'); END;";
        Ok(banco.conexao.execute_batch(sql)?)
    });
    feito.unwrap();
    assert!(matches!(definir_prazo(&canal, 5), Err(Erro::Banco(_))));
    assert_eq!(pedidos(&canal), ["x"]);
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
}

#[test]
fn sem_apagar_nao_soma_nos_totais() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados_de(10));
    let feito = canal.porta.pedir(|banco| {
        let sql = "CREATE TEMP TRIGGER d BEFORE DELETE ON interacoes
            BEGIN SELECT RAISE(ABORT, 'd'); END;";
        Ok(banco.conexao.execute_batch(sql)?)
    });
    feito.unwrap();
    assert!(matches!(definir_prazo(&canal, 5), Err(Erro::Banco(_))));
    assert!(canal.totais().unwrap().is_empty());
}

#[test]
fn a_primeira_lista_depois_de_vencer_ja_vem_sem_a_interacao() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
    vencer_daqui_a(&canal, Duration::from_secs(60));
    assert_eq!(pedidos(&canal), ["x"], "venceu antes da hora");
    // A folga existe para a troca da data não valer como a ordem que vence. Se a máquina
    // demorar mais que ela, o resultado é o mesmo.
    vencer_daqui_a(&canal, Duration::from_millis(300));
    std::thread::sleep(Duration::from_millis(400));
    assert!(pedidos(&canal).is_empty());
}

#[test]
fn tempo_absurdo_nao_impede_de_vencer() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let absurdo = |dias| Dados {
        duracao: Duration::MAX,
        ..dados_de(dias)
    };
    // Duas na mesma rodada e uma na rodada seguinte.
    canal.registrar(canal.marcar(), Meio::Voz, "a".into(), absurdo(40));
    canal.registrar(canal.marcar(), Meio::Voz, "b".into(), absurdo(40));
    definir_prazo(&canal, 30).unwrap();
    canal.registrar(canal.marcar(), Meio::Voz, "c".into(), absurdo(40));
    let totais = canal.totais().unwrap();
    assert_eq!(totais.len(), 1);
    assert_eq!(totais[0].quantidade, 3);
    assert_eq!(totais[0].duracao_em_ms, 3 << 32);
    assert_eq!(canal.falhas(), 0);
}

#[test]
fn pedido_feito_na_pausa_fica_de_fora_mesmo_depois_de_reabrir() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let antes_da_pausa = canal.marcar();
    canal.pausar().unwrap();
    let na_pausa = canal.marcar();
    canal.retomar().unwrap();
    let antes_de_fechar = canal.marcar();
    drop(canal);
    let canal = pasta.abrir();
    let da_segunda_vez = canal.marcar();
    drop(canal);
    let canal = pasta.abrir();
    for marca in [antes_da_pausa, na_pausa, antes_de_fechar, da_segunda_vez] {
        canal.registrar(marca, Meio::Voz, "de antes".into(), dados());
    }
    assert!(pedidos(&canal).is_empty());
    canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois"]);
}

#[test]
fn apagar_tudo_apaga_os_dois_ou_nenhum() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(canal.marcar(), Meio::Voz, "velha".into(), dados_de(91));
    canal.registrar(canal.marcar(), Meio::Voz, "nova".into(), dados());
    let feito = canal.porta.pedir(|banco| {
        let sql = "CREATE TEMP TRIGGER d BEFORE DELETE ON totais
            BEGIN SELECT RAISE(ABORT, 'd'); END;";
        Ok(banco.conexao.execute_batch(sql)?)
    });
    feito.unwrap();
    assert!(matches!(apagar_tudo(&canal), Err(Erro::Banco(_))));
    assert_eq!(pedidos(&canal), ["nova"]);
    assert_eq!(canal.totais().unwrap().len(), 1);
}
