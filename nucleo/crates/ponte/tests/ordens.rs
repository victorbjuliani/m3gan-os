//! O que a pessoa lê e manda no registro. Todo pedido daqui é inventado.

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, SystemTime};

use interacoes::{Id, Meio, Origem, Resultado};
use m3gan_ponte::{ErroRegistro, Leitura, Registro};

const DIA: Duration = Duration::from_secs(24 * 60 * 60);

struct Pasta(PathBuf);

impl Pasta {
    fn nova() -> Self {
        static PROXIMA: AtomicU32 = AtomicU32::new(0);
        let numero = PROXIMA.fetch_add(1, Ordering::Relaxed);
        let nome = format!("ponte-ordens-{}-{numero}", std::process::id());
        let pasta = std::env::temp_dir().join(nome);
        std::fs::create_dir(&pasta).unwrap();
        Self(pasta)
    }

    async fn abrir(&self) -> Arc<Registro> {
        let pasta = self.0.to_str().unwrap().into();
        Registro::abrir(pasta).await.unwrap()
    }

    /// Com o registro fechado.
    fn sql(&self, sql: &str) {
        let arquivo = self.0.join("interacoes.sqlite3");
        let banco = rusqlite::Connection::open(arquivo).unwrap();
        banco.execute_batch(sql).unwrap();
    }
}

impl Drop for Pasta {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// Anota um comando que a pessoa pediu há tantos dias.
fn pedir(registro: &Arc<Registro>, pedido: &str, dias: u32) {
    let quando = SystemTime::now() - DIA * dias;
    let anotacao = registro.clone().anotar(Meio::Voz, quando).unwrap();
    let app = Some("com.exemplo.Agenda".into());
    anotacao.comando(pedido.into(), app, true).unwrap();
}

async fn ler(registro: &Arc<Registro>) -> Leitura {
    registro.clone().ler().await.unwrap()
}

async fn pedidos(registro: &Arc<Registro>) -> Vec<String> {
    let lidos = ler(registro).await.interacoes;
    lidos.into_iter().map(|um| um.pedido).collect()
}

async fn ids(registro: &Arc<Registro>) -> Vec<Id> {
    let lidos = ler(registro).await.interacoes;
    lidos.iter().map(|um| um.id).collect()
}

#[tokio::test]
async fn a_leitura_traz_os_pedidos_os_totais_e_os_ajustes() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    for (pedido, dias) in [("sobe", 100), ("desce", 1), ("abre a agenda", 0)] {
        pedir(&registro, pedido, dias);
    }
    let lido = ler(&registro).await;
    let pedidos: Vec<_> = lido.interacoes.iter().map(|um| &um.pedido).collect();
    assert_eq!(pedidos, ["abre a agenda", "desce"]);
    let um = &lido.interacoes[0];
    assert_eq!(um.origem, Origem::Voz);
    assert_eq!(um.dados.resultado, Resultado::SemConfirmacao);
    assert_eq!(um.dados.apps[0].identificador(), "com.exemplo.Agenda");
    // O de cem dias atrás venceu e ficou só na soma.
    assert_eq!(lido.totais.len(), 1);
    let total = &lido.totais[0];
    assert_eq!((total.quantidade, total.sem_custo), (1, Some(0)));
    let ajustes = lido.ajustes;
    assert!(ajustes.respondeu && !ajustes.pausado && !ajustes.pausa_so_ate_fechar);
    assert_eq!((ajustes.prazo_em_dias, lido.falhas), (90, 0));
}

#[tokio::test]
async fn nada_entra_antes_do_sim_e_o_nao_continua_valendo() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    pedir(&registro, "antes da resposta", 0);
    assert!(pedidos(&registro).await.is_empty());
    assert!(!ler(&registro).await.ajustes.respondeu);
    // Pausar e voltar a guardar não respondem pela pessoa.
    registro.clone().pausar().await.unwrap();
    assert!(!ler(&registro).await.ajustes.respondeu);
    registro.clone().voltar_a_guardar().await.unwrap();
    pedir(&registro, "ainda sem resposta", 0);
    assert!(pedidos(&registro).await.is_empty());
    assert!(!ler(&registro).await.ajustes.respondeu);

    registro.clone().responder(false).await.unwrap();
    pedir(&registro, "depois do não", 0);
    let ajustes = ler(&registro).await.ajustes;
    assert!(ajustes.respondeu && ajustes.pausado);
    assert!(pedidos(&registro).await.is_empty());

    registro.clone().responder(true).await.unwrap();
    pedir(&registro, "depois do sim", 0);
    assert_eq!(pedidos(&registro).await, ["depois do sim"]);
}

#[tokio::test]
async fn a_pausa_vale_ate_a_pessoa_voltar_a_guardar() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    registro.clone().pausar().await.unwrap();
    pedir(&registro, "na pausa", 0);
    drop(registro);

    let registro = pasta.abrir().await;
    let ajustes = ler(&registro).await.ajustes;
    assert!(ajustes.pausado && !ajustes.pausa_so_ate_fechar);
    pedir(&registro, "na pausa, depois de abrir de novo", 0);
    assert!(pedidos(&registro).await.is_empty());
    registro.clone().voltar_a_guardar().await.unwrap();
    pedir(&registro, "depois da pausa", 0);
    assert_eq!(pedidos(&registro).await, ["depois da pausa"]);
}

#[tokio::test]
async fn a_pausa_que_nao_grava_vale_ate_fechar_e_a_leitura_diz() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    drop(registro);
    // A coluna a mais impede o conserto ao abrir, que tiraria o gatilho.
    pasta.sql(
        "ALTER TABLE interacoes ADD COLUMN a_mais TEXT;
         CREATE TRIGGER t BEFORE UPDATE ON ajustes BEGIN SELECT RAISE(ABORT, 'cheio'); END",
    );
    let registro = pasta.abrir().await;
    let pausa = registro.clone().pausar().await;
    assert_eq!(pausa, Err(ErroRegistro::Falhou));
    pedir(&registro, "na pausa", 0);
    let lido = ler(&registro).await;
    assert!(lido.interacoes.is_empty());
    assert!(lido.ajustes.pausado && lido.ajustes.pausa_so_ate_fechar);
    let volta = registro.clone().voltar_a_guardar().await;
    assert_eq!(volta, Err(ErroRegistro::Falhou));
    assert!(ler(&registro).await.ajustes.pausado);
}

#[tokio::test]
async fn apagar_um_tira_so_ele() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    pedir(&registro, "sobe", 0);
    pedir(&registro, "desce", 0);
    let sobe = ids(&registro).await[1];
    assert_eq!(registro.clone().apagar(sobe).await, Ok(true));
    assert_eq!(registro.clone().apagar(sobe).await, Ok(false));
    assert_eq!(pedidos(&registro).await, ["desce"]);
}

#[tokio::test]
async fn so_some_o_que_a_pessoa_viu() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    pedir(&registro, "de cem dias", 100);
    pedir(&registro, "de quarenta dias", 40);
    let vistos = ids(&registro).await;
    pedir(&registro, "enquanto ela pensa", 0);

    let tudo = registro.clone().apagar_tudo(vistos.clone()).await;
    assert_eq!(tudo, Err(ErroRegistro::Mudou));
    let prazo = registro.clone().mudar_prazo(20, vec![], 0).await;
    assert_eq!(prazo, Err(ErroRegistro::Mudou));
    let lido = ler(&registro).await;
    assert_eq!((lido.interacoes.len(), lido.totais.len()), (2, 1));
    assert_eq!(lido.ajustes.prazo_em_dias, 90);

    // O de quarenta dias vence com o prazo novo e vai para a soma do mês dele.
    registro.clone().mudar_prazo(20, vistos, 0).await.unwrap();
    let lido = ler(&registro).await;
    assert_eq!((lido.interacoes.len(), lido.ajustes.prazo_em_dias), (1, 20));
    let somados: i64 = lido.totais.iter().map(|total| total.quantidade).sum();
    assert_eq!(somados, 2);

    let vistos = ids(&registro).await;
    registro.clone().apagar_tudo(vistos).await.unwrap();
    let lido = ler(&registro).await;
    assert!(lido.interacoes.is_empty() && lido.totais.is_empty());
    assert!(lido.ajustes.respondeu && !lido.ajustes.pausado);
}

#[tokio::test]
async fn uma_linha_estranha_no_arquivo_nao_esconde_o_resto() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    pedir(&registro, "sobe", 0);
    pedir(&registro, "desce", 0);
    registro.clone().esvaziar().await.unwrap();
    drop(registro);
    pasta.sql("UPDATE interacoes SET passos = -1 WHERE id = 1");
    let registro = pasta.abrir().await;
    assert_eq!(pedidos(&registro).await, ["desce"]);
    assert_eq!(ler(&registro).await.ilegiveis.len(), 1);
    let vistos = ids(&registro).await;
    registro.clone().apagar_tudo(vistos).await.unwrap();
    assert_eq!(ler(&registro).await.ilegiveis.len(), 0);
}

#[tokio::test]
async fn a_exportacao_traz_tudo_com_o_segredo_escondido() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    pedir(&registro, "desce a página", 0);
    pedir(&registro, "a minha senha é girassol", 0);
    let copia = registro.clone().exportar().await.unwrap();
    assert!(copia.contains("desce a página") && copia.contains("[oculto]"));
    assert!(!copia.contains("girassol"));
    // Exportar não muda nada.
    assert_eq!(pedidos(&registro).await.len(), 2);
}

#[tokio::test]
async fn a_ordem_que_ja_saiu_vale_mesmo_solta() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    // Muitas vezes, porque a ordem às vezes já começou quando é solta.
    for vez in 0..100 {
        let pausar = vez % 2 == 0;
        let ordem = async {
            if pausar {
                registro.clone().pausar().await
            } else {
                registro.clone().voltar_a_guardar().await
            }
        };
        tokio::select! {
            biased;
            _ = ordem => {}
            _ = std::future::ready(()) => {}
        }
        registro.clone().esvaziar().await.unwrap();
        assert_eq!(ler(&registro).await.ajustes.pausado, pausar, "{vez}");
    }
}

#[tokio::test]
async fn esvaziar_espera_a_fila_e_nenhuma_ordem_prende_quem_chama() {
    let pasta = Pasta::nova();
    let registro = pasta.abrir().await;
    registro.clone().responder(true).await.unwrap();
    drop(registro);
    // A coluna a mais impede o conserto ao abrir, que tiraria o gatilho, e conta uma falha.
    pasta.sql(
        "ALTER TABLE interacoes ADD COLUMN a_mais TEXT;
         CREATE TRIGGER t BEFORE INSERT ON interacoes BEGIN SELECT RAISE(ABORT, 'cheio'); END",
    );
    let registro = pasta.abrir().await;
    for _ in 0..3000 {
        pedir(&registro, "desce", 0);
    }
    // Com a fila cheia, a primeira volta não pode esperar a resposta.
    let ordem = registro.clone().ler();
    tokio::select! {
        biased;
        _ = ordem => panic!("esperou o disco"),
        _ = std::future::ready(()) => {}
    }
    registro.clone().esvaziar().await.unwrap();
    // Cada gravação da fila já foi tentada.
    assert_eq!(registro.falhas(), Ok(3001));
    assert_eq!(ler(&registro).await.falhas, 3001);
}
