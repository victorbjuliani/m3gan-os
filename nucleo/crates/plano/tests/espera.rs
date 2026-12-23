//! A espera pela reação do app, com telas e horários inventados.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::*;
use modelo::Falha;
use plano::{Planejador, Resposta, Risco, Tarefa, Tela};

use Resposta::{Nenhuma, Opcao, Sim};

fn caixa(texto: &str) -> Tela {
    tela("Entrada", &["Abrir", "Seguir"], texto)
}

/// A lista muda, com ou sem o efeito.
fn outra(extra: &str, texto: &str) -> Tela {
    tela("Entrada", &["Abrir", "Seguir", extra], texto)
}

/// O primeiro passo já foi entregue. Só há mais um plano, que rola a tela.
async fn depois_de_agir(acao: &str, efeito: &str) -> Cena {
    let seguir = clicar("Seguir", "Fim");
    let rolar = passo("outro", r#"{"rolar": 3}"#, r#"{"aparece": "Fim"}"#);
    let planos = vec![
        plano(&[passo("primeiro", acao, efeito), seguir]),
        plano(&[rolar]),
    ];
    let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
    let agir = cena.seguir(&caixa("Rascunho")).await;
    assert!(agir.starts_with("agir primeiro"), "{agir}");
    cena
}

async fn clicou() -> Cena {
    depois_de_agir(r#"{"clicar": "Abrir"}"#, r#"{"aparece": "Pronto"}"#).await
}

/// Toda ação com todo efeito: o prazo da ação e a tela em que o efeito já apareceu.
fn casos() -> Vec<(&'static str, u64, &'static str, Tela)> {
    let acoes = [
        (r#"{"clicar": "Abrir"}"#, 1500),
        (r#"{"escrever": {"alvo": "Abrir", "texto": "oi"}}"#, 1500),
        (r#"{"apertar": ["enter"]}"#, 1500),
        (r#"{"rolar": 3}"#, 1500),
        (r#"{"abrir": "Mail"}"#, 5000),
    ];
    let efeitos = [
        (r#"{"aparece": "Pronto"}"#, caixa("Rascunho Pronto")),
        (r#"{"some": "Rascunho"}"#, caixa("")),
        (
            r#"{"janela": "Nova"}"#,
            tela("Nova", &["Abrir", "Seguir"], "Rascunho"),
        ),
    ];
    let casos = acoes.into_iter().flat_map(|(acao, prazo)| {
        let efeitos = efeitos.clone().into_iter();
        efeitos.map(move |(efeito, pronta)| (acao, prazo, efeito, pronta))
    });
    casos.collect()
}

const SEGUIU: &str = "agir Seguir em 2";

#[tokio::test]
async fn so_segue_com_o_efeito_e_a_mesma_lista_em_duas_leituras() {
    let mut cena = clicou().await;
    for (tela, volta) in [
        // A leitura veio cedo demais. Nada é descartado.
        (caixa(""), "esperar"),
        (outra("Carregando", ""), "esperar"),
        (outra("Carregando", "Pronto"), "esperar"),
        // O efeito continua, mas a lista mudou.
        (caixa("Pronto"), "esperar"),
        // O efeito sumiu, e a conta recomeça.
        (caixa(""), "esperar"),
        (caixa("Pronto"), "esperar"),
        (caixa("Pronto 2"), SEGUIU),
    ] {
        assert_eq!(cena.ler(&tela, 100, Nenhuma).await, volta);
    }
    assert_eq!(cena.planos(), 1);
}

#[tokio::test]
async fn lista_que_nunca_para_segue_com_o_efeito_em_tres_leituras() {
    let mut cena = clicou().await;
    for (quadro, volta) in [("1", "esperar"), ("2", "esperar"), ("3", SEGUIU)] {
        assert_eq!(
            cena.ler(&outra(quadro, "Pronto"), 100, Nenhuma).await,
            volta
        );
    }
}

#[tokio::test]
async fn so_o_fim_do_prazo_conta_como_falha() {
    let parada = caixa("Rascunho");
    for (acao, prazo, efeito, _) in casos() {
        let mut cena = depois_de_agir(acao, efeito).await;
        // O prazo corre da primeira leitura, porque a ação também leva tempo.
        assert_eq!(cena.ler(&parada, 60_000, Nenhuma).await, "esperar");
        let quase = cena.ler(&parada, prazo - 1, Nenhuma).await;
        let caso = format!("{acao} {efeito}");
        assert_eq!((quase.as_str(), cena.planos()), ("esperar", 1), "{caso}");
        assert_eq!(cena.ler(&parada, 1, Nenhuma).await, "olhar", "{caso}");
        assert_eq!(cena.planos(), 2);
        let pedidos = cena.modelo.pedidos.lock().unwrap();
        assert!(pedidos[1].1.contains("o efeito esperado não apareceu"));
    }
}

#[tokio::test]
async fn as_regras_valem_para_toda_acao_e_todo_efeito() {
    for (acao, _, efeito, pronta) in casos() {
        let caso = format!("{acao} {efeito}");
        let mut cena = depois_de_agir(acao, efeito).await;
        assert_eq!(cena.ler(&pronta, 100, Nenhuma).await, "esperar", "{caso}");
        assert_eq!(cena.ler(&pronta, 100, Nenhuma).await, SEGUIU, "{caso}");

        // A lista que nunca para.
        let mut cena = depois_de_agir(acao, efeito).await;
        for (quadro, volta) in [(1, "esperar"), (2, "esperar"), (3, SEGUIU)] {
            let mut tela = pronta.clone();
            tela.elementos[0].nome = format!("Quadro {quadro}");
            assert_eq!(cena.ler(&tela, 100, Nenhuma).await, volta, "{caso}");
        }

        // Uma janela sem elementos pode estar se montando, seja ela qual for.
        let janelas =
            ["Aviso", "Entrada", "Nova"].map(|janela| [(janela, "Mail"), (janela, "Terminal")]);
        for (janela, app) in janelas.into_iter().flatten() {
            let mut vazia = tela(janela, &[], "");
            vazia.app = app.into();
            let mut cena = depois_de_agir(acao, efeito).await;
            for _ in 0..3 {
                assert_eq!(cena.ler(&vazia, 100, Nenhuma).await, "esperar", "{caso}");
            }
        }

        // A janela de outro app só espera o prazo depois de abrir.
        let mut outra = tela("Sem título", &["Cancelar"], "");
        outra.app = "Terminal".into();
        let mut cena = depois_de_agir(acao, efeito).await;
        assert_eq!(cena.ler(&outra, 100, Nenhuma).await, "esperar", "{caso}");
        let abriu = acao.contains("abrir");
        let volta = if abriu { "esperar" } else { "olhar" };
        assert_eq!(cena.ler(&outra, 100, Nenhuma).await, volta, "{caso}");
        let pedidos = cena.modelo.pedidos.lock().unwrap();
        let motivo = "apareceu uma janela que o plano não previa";
        let ultimo = &pedidos.last().unwrap().1;
        assert_eq!(ultimo.contains(motivo), !abriu, "{caso}");
    }
}

#[tokio::test]
async fn tela_que_ainda_muda_renova_o_prazo_uma_vez() {
    let mut cena = clicou().await;
    for (quadro, depois, volta) in [
        ("1", 100, "esperar"),
        ("2", 1500, "esperar"),
        ("3", 1499, "esperar"),
        ("4", 1, "olhar"),
    ] {
        assert_eq!(
            cena.ler(&outra(quadro, ""), depois, Nenhuma).await,
            volta,
            "{quadro}"
        );
    }
}

#[tokio::test]
async fn texto_que_muda_sozinho_nao_faz_a_espera_durar_para_sempre() {
    // Com o efeito, o relógio não atrapalha. Sem ele, o prazo acaba.
    let mut cena = clicou().await;
    assert_eq!(
        cena.ler(&caixa("Pronto 14:32:05"), 100, Nenhuma).await,
        "esperar"
    );
    assert_eq!(
        cena.ler(&caixa("Pronto 14:32:06"), 1000, Nenhuma).await,
        SEGUIU
    );
    let mut cena = clicou().await;
    let mut leituras = 0;
    loop {
        leituras += 1;
        let volta = cena.ler(&caixa(&leituras.to_string()), 500, Nenhuma).await;
        if volta == "olhar" {
            break;
        }
        assert_eq!(volta, "esperar");
        assert!(leituras < 20, "a espera não termina");
    }
    assert_eq!(leituras, 7);
}

#[tokio::test]
async fn janela_inesperada_em_duas_leituras_encerra_a_espera() {
    let de_outro_app = |app: &str, janela: &str, nomes: &[&str], texto: &str| {
        let mut tela = tela(janela, nomes, texto);
        tela.app = app.into();
        tela
    };
    let aviso = |nomes: &[&str]| de_outro_app("Terminal", "Aviso", nomes, "");
    // O texto esperado, num aviso de outro app, também não vale.
    let com_texto = de_outro_app("Terminal", "Aviso", &["Ok"], "Pronto");
    let mesmo_titulo = de_outro_app("Terminal", "Entrada", &["Abrir", "Seguir"], "");
    for janela in [aviso(&["Ok"]), com_texto, mesmo_titulo] {
        for efeito in [r#"{"aparece": "Pronto"}"#, r#"{"janela": "Nova"}"#] {
            let mut cena = depois_de_agir(r#"{"clicar": "Abrir"}"#, efeito).await;
            assert_eq!(cena.ler(&janela, 10, Nenhuma).await, "esperar");
            assert_eq!(cena.ler(&janela, 10, Nenhuma).await, "olhar");
            let pedidos = cena.modelo.pedidos.lock().unwrap();
            assert!(
                pedidos[1]
                    .1
                    .contains("apareceu uma janela que o plano não previa")
            );
        }
    }
    // Sem nenhum elemento, ela ainda pode estar se montando.
    let mut cena = clicou().await;
    for _ in 0..3 {
        assert_eq!(cena.ler(&aviso(&[]), 100, Nenhuma).await, "esperar");
    }
    // O mesmo título em apps diferentes são duas janelas.
    let mut cena = clicou().await;
    assert_eq!(cena.ler(&aviso(&["Ok"]), 10, Nenhuma).await, "esperar");
    let igual = de_outro_app("WhatsApp", "Aviso", &["Ok"], "");
    assert_eq!(cena.ler(&igual, 10, Nenhuma).await, "esperar");
    // Uma leitura só, uma janela depois da outra ou a janela se montando não encerram.
    let mut cena = clicou().await;
    for tela in [
        aviso(&["Ok"]),
        aviso(&["Ok", "Cancelar"]),
        de_outro_app("Terminal", "Outro aviso", &["Ok", "Cancelar"], ""),
        caixa(""),
        aviso(&["Ok"]),
    ] {
        assert_eq!(cena.ler(&tela, 10, Nenhuma).await, "esperar");
    }
}

#[tokio::test]
async fn janela_esperada_tambem_precisa_assentar() {
    let efeito = r#"{"janela": "Nova"}"#;
    let mut cena = depois_de_agir(r#"{"abrir": "Mail"}"#, efeito).await;
    let nova = tela("Nova", &["Abrir", "Seguir"], "");
    assert_eq!(cena.ler(&nova, 10, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&nova, 10, Nenhuma).await, SEGUIU);

    // A janela pedida que ainda carrega não é uma surpresa.
    let mut cena = depois_de_agir(r#"{"abrir": "Mail"}"#, efeito).await;
    let vazia = tela("Nova", &[], "");
    let intermediaria = tela("Sem título", &["Cancelar"], "");
    let vazia_e_outra = tela("Sem título", &[], "");
    for tela in [&vazia, &vazia, &vazia_e_outra, &vazia_e_outra] {
        assert_eq!(cena.ler(tela, 500, Nenhuma).await, "esperar");
    }
    // Abrir passa por outras janelas até chegar na pedida.
    for _ in 0..3 {
        assert_eq!(cena.ler(&intermediaria, 500, Nenhuma).await, "esperar");
    }
    assert_eq!(cena.ler(&nova, 1000, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&nova, 1000, Nenhuma).await, SEGUIU);
}

#[tokio::test]
async fn a_conferencia_sabe_se_a_tela_assentou() {
    // O efeito só aparece na última leitura do prazo, já renovado.
    for (cedo, volta) in [(true, "conferir"), (false, "conferir sem assentar")] {
        let planos = vec![plano(&[clicar("Abrir", "Pronto")])];
        let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
        cena.seguir(&caixa("")).await;
        if !cedo {
            assert_eq!(cena.ler(&caixa(""), 10, Nenhuma).await, "esperar");
            assert_eq!(cena.ler(&outra("1", ""), 1500, Nenhuma).await, "esperar");
            assert_eq!(cena.ler(&caixa("Pronto"), 1500, Nenhuma).await, volta);
        } else {
            assert_eq!(cena.ler(&caixa("Pronto"), 10, Nenhuma).await, "esperar");
            assert_eq!(cena.ler(&caixa("Pronto"), 10, Nenhuma).await, volta);
        }
    }
}

#[tokio::test]
async fn esperar_nao_repete_a_acao_nem_chama_ninguem_e_volta_na_hora() {
    let mut cena = clicou().await;
    for resposta in [Nenhuma, Sim, Opcao(0)] {
        cena.agora += Duration::from_millis(10);
        let parada = caixa("");
        let volta = tokio::select! {
            biased;
            volta = cena.tarefa.proximo(&parada, cena.agora, resposta) => contar(volta),
            () = std::future::ready(()) => panic!("a espera prendeu quem chamou"),
        };
        assert_eq!(volta, "esperar");
    }
    assert_eq!((cena.planos(), cena.escolhas()), (1, 0));
    assert_eq!(cena.regras.vistos.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn o_tempo_de_espera_nao_inclui_o_da_acao_nem_o_do_modelo() {
    let mut cena = clicou().await;
    assert_eq!(cena.tarefa.tempo_de_espera(), Duration::ZERO);
    cena.ler(&caixa(""), 9000, Nenhuma).await;
    cena.ler(&caixa(""), 700, Nenhuma).await;
    assert_eq!(cena.tarefa.tempo_de_espera(), Duration::from_millis(700));
    assert_eq!(cena.ler(&caixa(""), 800, Nenhuma).await, "olhar");
    // Uma leitura com a hora para trás não quebra nem desconta.
    cena.ler(&caixa(""), 9000, Nenhuma).await;
    cena.ler(&caixa(""), 9000, Nenhuma).await;
    cena.agora = Duration::ZERO;
    assert_eq!(cena.ler(&caixa(""), 0, Nenhuma).await, "esperar");
    assert_eq!(cena.tarefa.tempo_de_espera(), Duration::from_millis(1500));
}

fn com_prazos(prazos: &str) -> Result<Cena, Falha> {
    let papel = r#"{"provedor": "teste", "modelo": "m"}"#;
    let configuracao = serde_json::from_str(&format!(
        r#"{{"modelos": {{"plano": {papel}, "escolha": {papel}}}, "caminho_rapido": true,
            "limites": {{"m": 0.9}}, "prazos": {prazos}}}"#
    ));
    let modelo = modelo(vec![plano(&[clicar("Abrir", "Pronto")]); 2], sem_escolha);
    let regras = regras(livre);
    let provedores: [Arc<dyn modelo::Provedor>; 1] = [modelo.clone()];
    let planejador = Planejador::ligar(
        configuracao.unwrap(),
        &provedores,
        Arc::new(|_| {}),
        regras.clone(),
    )?;
    Ok(Cena {
        modelo,
        regras,
        tarefa: Tarefa::nova(Arc::new(planejador), PEDIDO.into()),
        agora: Duration::ZERO,
    })
}

#[tokio::test]
async fn o_prazo_vem_da_configuracao_e_nao_pode_ser_zero() {
    let errado: Result<plano::Prazos, _> = serde_json::from_str(r#"{"clicar": 300}"#);
    assert!(errado.is_err());
    for prazos in [r#"{"acao": 0}"#, r#"{"abrir": 0}"#] {
        assert_eq!(com_prazos(prazos).err(), Some(Falha::Configuracao));
    }
    let mut cena = com_prazos(r#"{"acao": 300}"#).ok().unwrap();
    cena.seguir(&caixa("")).await;
    assert_eq!(cena.ler(&caixa(""), 10, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&caixa(""), 299, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&caixa(""), 1, Nenhuma).await, "olhar");
}

async fn perguntou(antes: &Tela) -> Cena {
    let modelo = modelo(vec![plano(&[clicar("Seguir", "Fim")]); 2], sem_escolha);
    let regras = regras(|_| Ok(Risco::Confirmar("vai enviar".into())));
    let mut cena = cena(modelo, regras, true);
    assert_eq!(cena.seguir(antes).await, PERGUNTA);
    cena
}

const PERGUNTA: &str = "confirmar Seguir em 2: vai enviar";

#[tokio::test]
async fn o_relogio_da_tela_nao_repete_a_confirmacao() {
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
        ("1:10:10:10", "1:10:10:11", 60, false),
    ] {
        let mut cena = perguntou(&caixa(antes)).await;
        let volta = cena.ler(&caixa(depois), segundos * 1000, Sim).await;
        let esperada = if vale { SEGUIU } else { PERGUNTA };
        assert_eq!(volta, esperada, "{antes} -> {depois}");
    }
}

#[tokio::test]
async fn mudar_o_alvo_ou_a_lista_pede_novo_sim() {
    let com = |detalhe: &str, extra: &str| tela("Entrada", &["Abrir", detalhe, extra], "14:32");
    let antes = com("Seguir | para Marina", "Assunto às 14:00");
    for (depois, vale) in [
        (com("Seguir | para Marina", "Assunto às 14:00"), true),
        (com("Seguir | para Mariana", "Assunto às 14:00"), false),
        (com("Seguir | para Marina", "Outro assunto"), false),
        // Num botão ou campo, até um minuto a mais é outra coisa.
        (com("Seguir | para Marina", "Assunto às 14:01"), false),
    ] {
        let mut cena = perguntou(&antes).await;
        let volta = cena.ler(&depois, 1000, Sim).await;
        assert_eq!(volta, if vale { SEGUIU } else { PERGUNTA });
    }
    // O número é a posição do clique, e o papel diz o que ele é.
    let mut trocada = antes.clone();
    trocada.elementos[0].numero = 9;
    let mut papel = antes.clone();
    papel.elementos[1].papel = "link".into();
    for depois in [trocada, papel] {
        let mut cena = perguntou(&antes).await;
        assert_eq!(cena.ler(&depois, 1000, Sim).await, PERGUNTA);
    }
}

#[tokio::test]
async fn o_sim_nao_vale_com_outro_app_ou_janela_na_frente() {
    let mut outro_app = caixa("");
    outro_app.app = "WhatsApp".into();
    for na_frente in [outro_app, tela("Outra", &["Abrir", "Seguir"], "")] {
        let mut cena = perguntou(&caixa("")).await;
        assert_eq!(cena.ler(&na_frente, 1000, Sim).await, "olhar");
        assert_eq!(cena.planos(), 2);
        // O plano novo pergunta de novo.
        assert_eq!(cena.ler(&na_frente, 1000, Nenhuma).await, PERGUNTA);
    }
}

#[tokio::test]
async fn sim_perdido_duas_vezes_para_e_explica() {
    let parou = "parar: Parei porque a tela mudou de novo depois do seu sim. Confira o que está \
        nela e peça outra vez.";
    let mut cena = perguntou(&caixa("notícia 1")).await;
    assert_eq!(cena.ler(&caixa("notícia 2"), 1000, Sim).await, PERGUNTA);
    assert_eq!(cena.ler(&caixa("notícia 3"), 1000, Sim).await, parou);
    assert_eq!(cena.regras.vistos.lock().unwrap().len(), 2);
    // Insistir não reabre a conta.
    assert_eq!(cena.ler(&caixa("notícia 4"), 1000, Nenhuma).await, PERGUNTA);
    assert_eq!(cena.ler(&caixa("notícia 5"), 1000, Sim).await, parou);

    // Um passo que dá certo zera a conta. Ler sem responder não conta.
    let passos = [clicar("Abrir", "Pronto"), clicar("Seguir", "Fim")];
    let modelo = modelo(vec![plano(&passos)], sem_escolha);
    let regras = regras(|_| Ok(Risco::Confirmar("vai enviar".into())));
    let mut cena = comum::cena(modelo, regras, true);
    let abrir = "confirmar Abrir em 1: vai enviar";
    assert_eq!(cena.seguir(&caixa("1")).await, abrir);
    assert_eq!(cena.ler(&caixa("2"), 1000, Nenhuma).await, abrir);
    assert_eq!(cena.ler(&caixa("3"), 1000, Nenhuma).await, abrir);
    assert_eq!(cena.ler(&caixa("4"), 1000, Sim).await, abrir);
    assert_eq!(cena.ler(&caixa("4"), 1000, Sim).await, "agir Abrir em 1");
    assert_eq!(cena.proximo(&caixa("Pronto 1"), Nenhuma).await, PERGUNTA);
    assert_eq!(cena.ler(&caixa("Pronto 2"), 1000, Sim).await, PERGUNTA);
    assert_eq!(cena.ler(&caixa("Pronto 2"), 1000, Sim).await, SEGUIU);
}
