//! A espera pela reação do app depois de cada ação, com telas e horários inventados.

mod comum;

use std::time::Duration;

use comum::*;
use plano::{ConfiguracaoDaConducao, Resposta, Tela};

use Resposta::{Continuar, Nenhuma, Sim};

fn em(janela: &str, itens: &[&str], texto: &str) -> Tela {
    tela(janela, itens, texto)
}

fn caixa(texto: &str) -> Tela {
    em("Entrada", &["Abrir", "Seguir"], texto)
}

/// O texto novo é o efeito, e o item novo muda a lista.
fn quadro(janela: &str, item: &str) -> Tela {
    em(janela, &["Abrir", "Seguir", item], "Pronto")
}

/// A ação já foi entregue, com a tela sem texto. Depois dela, o modelo diz que acabou.
async fn depois_de(feita: &str) -> Cena {
    let mut cena = cena(&[acao("agir", feita), fim()]);
    assert_eq!(cena.seguir(&caixa("")).await, "agir: agir");
    cena
}

const ACOES: [&str; 4] = [
    r#"{"clicar": 1}"#,
    r#"{"apertar": ["enter"]}"#,
    r#"{"rolar": 3}"#,
    ABRIR,
];
const ABRIR: &str = r#"{"abrir": "Mapas"}"#;

/// Entrega cada leitura e compara a resposta.
async fn conferir(cena: &mut Cena, leituras: &[(&Tela, u64, &str)], caso: &str) {
    for (n, (tela, depois, rumo)) in leituras.iter().enumerate() {
        let veio = cena.ler(tela, *depois, Nenhuma).await;
        assert_eq!(veio, *rumo, "{caso}, leitura {}", n + 1);
    }
}

#[tokio::test]
async fn so_segue_com_o_efeito_e_a_mesma_lista_em_duas_leituras() {
    let mut cena = depois_de(ACOES[0]).await;
    let leituras = [
        // A leitura veio cedo demais.
        (&caixa(""), 100, "esperar"),
        (&quadro("Entrada", "Carregando"), 100, "esperar"),
        // O efeito continua, mas a lista mudou.
        (&caixa("Pronto"), 100, "esperar"),
        // O efeito sumiu, e a conta recomeça.
        (&caixa(""), 100, "esperar"),
        (&caixa("Pronto"), 100, "esperar"),
        (&caixa("Pronto 2"), 100, "conferir true"),
    ];
    conferir(&mut cena, &leituras, "").await;
}

#[tokio::test]
async fn a_lista_que_nunca_para_segue_com_o_efeito_em_tres_leituras() {
    let mut cena = depois_de(ACOES[0]).await;
    let leituras = [
        (&quadro("Entrada", "1"), 100, "esperar"),
        (&quadro("Entrada", "2"), 100, "esperar"),
        (&quadro("Entrada", "3"), 100, "conferir true"),
    ];
    conferir(&mut cena, &leituras, "").await;
}

/// O prazo corre da primeira leitura, porque a ação também leva tempo.
#[tokio::test]
async fn so_o_fim_do_prazo_conta_como_falta_de_efeito() {
    let parada = caixa("");
    for feita in ACOES {
        let prazo = if feita == ABRIR { 5000 } else { 1500 };
        let mut cena = depois_de(feita).await;
        let leituras = [
            (&parada, 60_000, "esperar"),
            (&parada, prazo - 1, "esperar"),
            (&parada, 1, "conferir false"),
        ];
        conferir(&mut cena, &leituras, feita).await;
        assert!(cena.conducao.provados().is_empty(), "{feita}");
    }
}

/// Uma janela sem elementos pode estar se montando, seja ela qual for.
#[tokio::test]
async fn a_janela_vazia_nao_prova_nada_antes_do_prazo() {
    let vazia = em("Entrada", &[], "Pronto");
    for feita in ACOES {
        let mut cena = depois_de(feita).await;
        conferir(&mut cena, &[(&vazia, 100, "esperar"); 3], feita).await;
    }
}

/// Depois de abrir, a lista muda sem o app pedido aparecer.
#[tokio::test]
async fn a_tela_que_ainda_muda_renova_o_prazo_uma_vez() {
    let mut cena = depois_de(ABRIR).await;
    let [um, dois, tres, quatro] = ["1", "2", "3", "4"].map(|item| quadro("Entrada", item));
    let leituras = [
        (&um, 100, "esperar"),
        (&dois, 5000, "esperar"),
        (&tres, 4999, "esperar"),
        (&quatro, 1, "conferir false"),
    ];
    conferir(&mut cena, &leituras, "").await;
}

/// Os 5 segundos da janela nova contam da primeira leitura.
#[tokio::test]
async fn a_janela_nova_do_mesmo_app_ganha_o_prazo_de_abrir() {
    let branca = em("Nova", &[], "");
    for feita in &ACOES[..3] {
        let mut cena = depois_de(feita).await;
        let leituras = [
            (&caixa(""), 100, "esperar"),
            (&branca, 1400, "esperar"),
            (&branca, 3599, "esperar"),
            (&branca, 1, "conferir false"),
        ];
        conferir(&mut cena, &leituras, feita).await;

        // O prazo maior vale também se ela já fechou, e a página pronta prova depois do curto.
        let mut cena = depois_de(feita).await;
        let leituras = [
            (&branca, 100, "esperar"),
            (&caixa(""), 4899, "esperar"),
            (&caixa("Pronto"), 0, "esperar"),
            (&caixa("Pronto"), 100, "conferir true"),
        ];
        conferir(&mut cena, &leituras, feita).await;
    }
}

fn com_prazos(prazos: &str, respostas: &[String]) -> Cena {
    let bruta = format!(
        r#"{{"modelo": {{"provedor": "teste", "modelo": "m"}}, "passos": 9, "prazos": {prazos}}}"#
    );
    let configuracao: ConfiguracaoDaConducao = serde_json::from_str(&bruta).unwrap();
    cena_com(configuracao, respostas)
}

#[tokio::test]
async fn o_prazo_vem_da_configuracao_e_o_de_abrir_nunca_encurta_a_espera() {
    let errado: Result<plano::Prazos, _> = serde_json::from_str(r#"{"clicar": 300}"#);
    assert!(errado.is_err());
    let respostas = [clicar(1), fim()];
    let nova = em("Nova", &[], "");
    for (prazos, tela, prazo) in [
        (r#"{"acao": 300}"#, caixa(""), 300),
        (r#"{"acao": 3000, "abrir": 1000}"#, nova, 3000),
    ] {
        let mut cena = com_prazos(prazos, &respostas);
        cena.seguir(&caixa("")).await;
        let leituras = [
            (&tela, 10, "esperar"),
            (&tela, prazo - 1, "esperar"),
            (&tela, 1, "conferir false"),
        ];
        conferir(&mut cena, &leituras, prazos).await;
    }
}

/// O texto que muda também renova o prazo, e uma vez só.
#[tokio::test]
async fn o_texto_que_muda_sozinho_nao_faz_a_espera_durar_para_sempre() {
    let mut cena = depois_de(ABRIR).await;
    let leituras = [
        (&caixa("1"), 100, "esperar"),
        (&caixa("2"), 5000, "esperar"),
        (&caixa("3"), 4999, "esperar"),
        (&caixa("4"), 1, "conferir false"),
    ];
    conferir(&mut cena, &leituras, "").await;
}

/// A mudança só chega na última leitura do prazo já renovado. Ela prova, e a tela não assentou.
#[tokio::test]
async fn a_conferencia_sabe_que_a_tela_ainda_mudava_no_fim_do_prazo() {
    let mut cena = depois_de(ACOES[0]).await;
    let [uma, duas, tres] = ["Uma", "Duas", "Tres"].map(|janela| em(janela, &["Abrir"], ""));
    let leituras = [
        (&caixa(""), 100, "esperar"),
        (&uma, 1400, "esperar"),
        (&duas, 3600, "esperar"),
        (&tres, 5000, "conferir false"),
    ];
    conferir(&mut cena, &leituras, "").await;
    assert_eq!(cena.conducao.provados().len(), 1);
}

/// Dois apps com o mesmo título não somam leituras, também com o mesmo nome.
#[tokio::test]
async fn a_conta_de_leituras_nao_passa_de_um_app_a_outro() {
    for (nome, identidade) in [
        ("WhatsApp", "net.whatsapp"),
        ("Mail", "com.exemplo.mail"),
        ("WhatsApp", ""),
    ] {
        let mut cena = depois_de(ACOES[0]).await;
        let telas = ["1", "2", "3", "4"].map(|item| Tela {
            identidade: Some("com.apple.mail".into()),
            ..quadro("Entrada", item)
        });
        let [mut outro, dois, tres, quatro] = telas;
        (outro.app, outro.identidade) = (nome.into(), Some(identidade.into()));
        let leituras = [
            (&outro, 100, "esperar"),
            (&dois, 100, "esperar"),
            (&tres, 100, "esperar"),
            (&quatro, 100, "conferir true"),
        ];
        conferir(&mut cena, &leituras, &format!("{nome} {identidade}")).await;
    }
}

/// As duas janelas mostram o efeito, e a conta de leituras não passa de uma para a outra.
#[tokio::test]
async fn cada_janela_assenta_sozinha() {
    for [antiga, nova] in [
        ["Uma", "Outra"],
        ["Nova", "Nova antiga"],
        ["Nova antiga", "Nova"],
    ] {
        for leituras in [
            // Duas na antiga, com a lista mudando, e a terceira na nova.
            vec![
                quadro(antiga, "1"),
                quadro(antiga, "2"),
                quadro(nova, "3"),
                quadro(nova, "4"),
            ],
            // A mesma lista nas duas.
            vec![quadro(antiga, "1"), quadro(nova, "1")],
        ] {
            let mut cena = depois_de(ACOES[0]).await;
            for tela in &leituras {
                conferir(&mut cena, &[(tela, 100, "esperar")], antiga).await;
            }
            let ultima = leituras.last().unwrap();
            conferir(&mut cena, &[(ultima, 100, "conferir true")], antiga).await;
        }
    }
}

#[tokio::test]
async fn esperar_nao_repete_a_acao_nem_chama_ninguem_e_volta_na_hora() {
    let mut cena = depois_de(ACOES[0]).await;
    for resposta in [Nenhuma, Sim, Continuar] {
        cena.agora += Duration::from_millis(10);
        let parada = caixa("");
        let rumo = tokio::select! {
            biased;
            rumo = cena.conducao.proximo(&parada, cena.agora, resposta) => contar(rumo),
            () = std::future::ready(()) => panic!("a espera prendeu quem chamou"),
        };
        assert_eq!(rumo, "esperar");
    }
    assert_eq!(cena.pedidos(), 1);
    assert_eq!(cena.regras.0.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn o_tempo_de_espera_nao_inclui_o_da_acao_nem_o_do_modelo() {
    let mut cena = cena(&[clicar(1), clicar(2)]);
    cena.seguir(&caixa("")).await;
    assert_eq!(cena.conducao.tempo_de_espera(), Duration::ZERO);
    let leituras = [
        (&caixa(""), 9000, "esperar"),
        (&caixa(""), 700, "esperar"),
        (&caixa(""), 800, "olhar"),
    ];
    conferir(&mut cena, &leituras, "").await;
    assert_eq!(cena.conducao.tempo_de_espera(), Duration::from_millis(1500));
    // A pergunta não é espera pelo app.
    let pergunta = "confirmar: clicar no 2 [sem efeito: clicar no 1]";
    assert_eq!(cena.ler(&caixa(""), 9000, Nenhuma).await, pergunta);
    assert_eq!(cena.ler(&caixa(""), 9000, Sim).await, "agir: clicar no 2");
    cena.ler(&caixa(""), 9000, Nenhuma).await;
    // Uma leitura com a hora para trás não quebra nem desconta.
    cena.agora = Duration::ZERO;
    assert_eq!(cena.ler(&caixa(""), 0, Nenhuma).await, "esperar");
    assert_eq!(cena.conducao.tempo_de_espera(), Duration::from_millis(1500));
}

/// O relógio que anda no tempo certo não muda a tela que a pessoa viu.
#[tokio::test]
async fn o_relogio_da_tela_nao_repete_a_confirmacao() {
    let caixa = |texto: &str| em("Entrada", &["Abrir", "Enviar"], texto);
    for (antes, depois, segundos, vale) in [
        ("14:32:05", "14:32:09", 4, true),
        ("São 14:32, terça", "São 14:33, terça", 4, true),
        ("(9:59)", "(10:01)", 90, true),
        ("faltam 00:10:00", "faltam 00:09:56", 4, true),
        ("14:32:05", "14:32:05", 4, true),
        ("14:32:05", "14:32:10", 4, true),
        // Andou mais que o tempo real: é outro horário, e não um relógio.
        ("Reunião às 14:00", "Reunião às 15:00", 4, false),
        ("14:32:05", "14:32:11", 4, false),
        ("14:30", "14:32", 59, false),
        // Andou menos, mesmo com a pessoa demorando a responder.
        ("Reunião às 14:00", "Reunião às 14:05", 600, false),
        ("14:32:05", "14:32:09", 6, false),
        ("14:32", "14:42", 600, true),
        ("almoço às 12:00", "almoço às 12:00", 600, true),
        // Outro texto mudou junto.
        ("14:32:05 total 10", "14:32:06 total 1000", 1, false),
        ("14:32:05", "14:32:06 14:32:06", 1, false),
        ("14:32", "14:32:01", 1, false),
        ("chegada ()", "chegada (14:32)", 1, false),
        ("ida (14:32) volta ()", "ida () volta (14:32)", 1, false),
        ("chegada (\0)", "chegada (14:32)", 1, false),
        // Parece hora, mas não é.
        ("placar 1:2", "placar 1:3", 60, false),
        ("versão 1:75", "versão 1:76", 60, false),
        ("item 114:10", "item 114:11", 60, false),
        ("versão 1:59", "versão 1:60", 60, false),
        ("versão 1:10:75", "versão 1:10:76", 1, false),
        ("1:10:10:10", "1:10:10:11", 60, false),
    ] {
        let mut cena = cena(&[clicar(2), clicar(2)]);
        let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
        assert_eq!(cena.seguir(&caixa(antes)).await, pergunta);
        let rumo = cena.ler(&caixa(depois), segundos * 1000, Sim).await;
        let esperado = if vale { "agir: clicar no 2" } else { "olhar" };
        assert_eq!(rumo, esperado, "{antes} -> {depois}");
    }
}
