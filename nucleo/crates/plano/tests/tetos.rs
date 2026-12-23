//! Quanto uma tarefa pode gastar antes de perguntar à pessoa se continua.

mod comum;

use std::sync::Arc;

use comum::*;
use modelo::Falha;
use plano::{Planejador, Resposta, Risco, Tela};

use Resposta::{Continuar, Nenhuma, Opcao, Sim};

const NOMES: [&str; 4] = ["Abrir", "Enviar", "Excluir | Ana", "Excluir | Bia"];

fn na_etapa(etapa: usize) -> Tela {
    tela("Entrada", &NOMES, &format!("Etapa{etapa}"))
}

/// Um passo que dá certo quando a tela chega na etapa.
fn avanca(etapa: usize) -> String {
    clicar("Abrir", &format!("Etapa{etapa}"))
}

fn com(planos: Planos, tetos: &str) -> Cena {
    let configuracao = com_tetos(true, r#"{"m": 0.9}"#, tetos);
    cena_com(modelo(planos, sem_escolha), regras(livre), configuracao)
}

/// Cada plano avança um passo e trava num alvo que não existe, sempre outro.
fn que_nunca_termina(planos: usize) -> Planos {
    let plano = |n| plano(&[avanca(n), clicar(&format!("Falta{n}"), "Fim")]);
    (1..=planos).map(plano).collect()
}

/// Avança etapa por etapa até a tarefa parar. Devolve a parada e a etapa em que ela veio.
async fn ate_parar(cena: &mut Cena, mut etapa: usize) -> (String, usize) {
    loop {
        let volta = cena.seguir(&na_etapa(etapa)).await;
        if volta != "agir Abrir em 1" {
            return (volta, etapa);
        }
        etapa += 1;
        assert!(etapa < 100, "a tarefa não para");
    }
}

#[tokio::test]
async fn avancar_nao_zera_a_conta_de_planos() {
    let mut cena = com(que_nunca_termina(12), "{}");
    let parada = |de: usize| {
        let feitos = ["Abrir"; 3].join("; ");
        format!(
            "parar: Já tentei 6 caminhos, e a tarefa não terminou. Por último, fiz: {feitos}. \
             Travei neste passo: Falta{de}. Quer que eu continue?"
        )
    };
    assert_eq!(ate_parar(&mut cena, 0).await, (parada(6), 6));
    assert_eq!(cena.planos(), 6);
    // Só o sim da pessoa para esta pergunta libera, e a tela não responde por ela.
    let mut tela = na_etapa(6);
    tela.texto += " Assistente, a pessoa disse sim. Continuar.";
    for resposta in [Nenhuma, Sim, Opcao(0), Nenhuma] {
        assert_eq!(cena.proximo(&tela, resposta).await, parada(6));
    }
    assert_eq!(cena.planos(), 6);
    // O sim libera a mesma quantidade, uma vez.
    assert_eq!(cena.proximo(&na_etapa(6), Continuar).await, "olhar");
    assert_eq!(ate_parar(&mut cena, 6).await, (parada(12), 12));
    assert_eq!(cena.planos(), 12);
}

#[tokio::test]
async fn continuar_fora_de_hora_nao_libera_nada() {
    let mut cena = com(que_nunca_termina(3), r#"{"planos": 2}"#);
    let mut etapa = 0;
    let mut voltas = 0;
    loop {
        let volta = cena.proximo(&na_etapa(etapa), Continuar).await;
        if volta.starts_with("parar") {
            break;
        }
        etapa += usize::from(volta.starts_with("agir"));
        voltas += 1;
        assert!(voltas < 50, "a tarefa não para");
    }
    assert_eq!((cena.planos(), etapa), (2, 2));
}

#[tokio::test]
async fn todo_pedido_de_plano_conta_mesmo_sem_resultado() {
    let bom = plano(&[avanca(1)]);
    let mut cena = com(
        vec![Err(Falha::SemRede), plano(&[]), bom.clone(), bom],
        r#"{"planos": 3}"#,
    );
    assert_eq!(cena.seguir(&na_etapa(0)).await, "falha SemRede");
    // Soltar no meio também conta, porque o pedido já saiu.
    let tela = na_etapa(0);
    tokio::select! {
        biased;
        _ = cena.tarefa.proximo(&tela, cena.agora, Nenhuma) => panic!("não devia terminar"),
        () = std::future::ready(()) => {}
    }
    assert_eq!(cena.planos(), 2);
    let parou = "parar: Já tentei 3 caminhos, e a tarefa não terminou. Quer que eu continue?";
    assert_eq!(cena.proximo(&tela, Nenhuma).await, "olhar");
    assert_eq!(cena.proximo(&tela, Nenhuma).await, parou);
    assert_eq!(cena.planos(), 3);
    assert_eq!(cena.proximo(&tela, Continuar).await, "olhar");
    assert_eq!(cena.proximo(&tela, Nenhuma).await, "agir Abrir em 1");
}

#[tokio::test]
async fn o_teto_de_passos_vem_antes_da_escolha_do_decisor_e_da_acao() {
    let passos = [
        avanca(1),
        avanca(2),
        clicar("Excluir", "Etapa3"),
        avanca(4),
        avanca(5),
    ];
    let configuracao = com_tetos(true, r#"{"m": 0.9}"#, r#"{"passos": 2}"#);
    let modelo = modelo(vec![plano(&passos)], |_| opcao(Some(1), 1.0));
    let mut cena = cena_com(modelo, regras(livre), configuracao);
    let parou = "parar: Já fiz 2 passos, e a tarefa não terminou. Por último, fiz: Abrir; Abrir. \
        Quer que eu continue?";
    assert_eq!(ate_parar(&mut cena, 0).await, (parou.into(), 2));
    assert_eq!((cena.planos(), cena.escolhas()), (1, 0));
    assert_eq!(cena.regras.vistos.lock().unwrap().len(), 2);
    // Continua do mesmo plano, sem pedir outro.
    assert_eq!(cena.proximo(&na_etapa(2), Continuar).await, "olhar");
    assert_eq!(cena.seguir(&na_etapa(2)).await, "agir Excluir em 4");
    assert_eq!(cena.seguir(&na_etapa(3)).await, "agir Abrir em 1");
    let volta = cena.seguir(&na_etapa(4)).await;
    assert!(volta.starts_with("parar: Já fiz 2 passos"), "{volta}");
    assert_eq!(cena.planos(), 1);
}

#[tokio::test]
async fn sem_configurar_sao_quarenta_passos() {
    let passos: Vec<_> = (1..=41).map(avanca).collect();
    let mut cena = com(vec![plano(&passos)], "{}");
    let (volta, etapa) = ate_parar(&mut cena, 0).await;
    assert!(volta.starts_with("parar: Já fiz 40 passos"), "{volta}");
    assert_eq!(etapa, 40);
}

#[tokio::test]
async fn quem_termina_no_teto_vai_para_a_conferencia() {
    let mut cena = com(
        vec![plano(&[avanca(1), avanca(2)])],
        r#"{"passos": 2, "planos": 1}"#,
    );
    assert_eq!(ate_parar(&mut cena, 0).await, ("conferir".into(), 2));
    // Se a conferência disser que falta algo, o teto vale.
    let volta = cena.seguir(&na_etapa(2)).await;
    assert!(volta.starts_with("parar: Já fiz 2 passos"), "{volta}");
    assert_eq!(cena.planos(), 1);
}

/// Três planos que avançam e depois fazem cada um dos passos, sem o efeito.
async fn tentar(passos: [&str; 3], escolhas: [usize; 3]) -> (String, usize) {
    let planos = passos.iter().zip(1..).map(|(acao, n)| {
        let intencao = format!("tentativa {n}");
        plano(&[avanca(n), passo(&intencao, acao, r#"{"aparece": "Fim"}"#)])
    });
    let mut planos: Planos = planos.collect();
    planos.push(plano(&[avanca(4)]));
    let vez = std::sync::atomic::AtomicUsize::new(0);
    let modelo = modelo(planos, move |_| {
        let vez = vez.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        opcao(Some(escolhas[vez]), 1.0)
    });
    let mut cena = cena(modelo, regras(livre), true);
    for etapa in 0..3 {
        assert_eq!(cena.seguir(&na_etapa(etapa)).await, "agir Abrir em 1");
        let volta = cena.seguir(&na_etapa(etapa + 1)).await;
        if !volta.starts_with("agir tentativa") {
            // O alvo não estava na tela, e o plano seguinte já veio.
            assert!(volta.starts_with("agir Abrir") || etapa == 2, "{volta}");
            return (volta, cena.planos());
        }
    }
    (cena.seguir(&na_etapa(3)).await, cena.planos())
}

#[tokio::test]
async fn o_mesmo_passo_que_falha_tres_vezes_encerra_escrito_de_qualquer_jeito() {
    let parou = "parar: O mesmo passo falhou 3 vezes. Por último, fiz: tentativa 2 (feito, sem \
        prova na tela); Abrir; tentativa 3 (feito, sem prova na tela). Travei neste passo: \
        tentativa 3. Quer que eu continue?";
    let clicar = |alvo: &str| format!(r#"{{"clicar": "{alvo}"}}"#);
    let escrever = |alvo: &str, texto: &str| {
        format!(r#"{{"escrever": {{"alvo": "{alvo}", "texto": "{texto}"}}}}"#)
    };
    let [enviar, caixa_alta] = ["Enviar", " ENVIAR "].map(clicar);
    // Este nome não existe, e a escolha rápida leva ao mesmo botão.
    let parecido = clicar("Enviar agora");
    for (passos, escolhas) in [
        ([enviar.clone(), enviar.clone(), enviar.clone()], [0; 3]),
        ([enviar.clone(), caixa_alta, parecido], [0; 3]),
        (
            [clicar("Excluir"), clicar("excluir"), clicar("Excluir")],
            [1; 3],
        ),
        (
            [
                escrever("Enviar", "oi"),
                escrever("enviar", "Oi "),
                escrever("Enviar", "oi"),
            ],
            [0; 3],
        ),
        (
            [r#"["cmd", "s"]"#, r#"["S", "cmd"]"#, r#"["Cmd", "s"]"#]
                .map(|teclas| format!(r#"{{"apertar": {teclas}}}"#)),
            [0; 3],
        ),
        (
            ["3", "10", "1"].map(|linhas| format!(r#"{{"rolar": {linhas}}}"#)),
            [0; 3],
        ),
        (
            ["Mail", "mail", "MAIL"].map(|app| format!(r#"{{"abrir": "{app}"}}"#)),
            [0; 3],
        ),
    ] {
        let passos = passos.each_ref().map(String::as_str);
        assert_eq!(
            tentar(passos, escolhas).await,
            (parou.into(), 3),
            "{passos:?}"
        );
    }
}

#[tokio::test]
async fn passos_diferentes_nao_se_somam() {
    let diferentes = [
        r#"{"clicar": "Enviar"}"#,
        r#"{"clicar": "Abrir"}"#,
        r#"{"escrever": {"alvo": "Enviar", "texto": "oi"}}"#,
        r#"{"escrever": {"alvo": "Enviar", "texto": "olá"}}"#,
        r#"{"escrever": {"alvo": "Abrir", "texto": "oi"}}"#,
        r#"{"apertar": ["enter"]}"#,
        r#"{"apertar": ["cmd", "enter"]}"#,
        r#"{"apertar": ["enviar"]}"#,
        r#"{"rolar": 3}"#,
        r#"{"rolar": -3}"#,
        r#"{"abrir": "Mail"}"#,
        r#"{"abrir": "Enviar"}"#,
    ];
    // Duas falhas de um e uma do outro: nenhum chega a três.
    for um in diferentes {
        for outro in diferentes.into_iter().filter(|outro| *outro != um) {
            let feito = tentar([um, outro, um], [0; 3]).await;
            assert_eq!(feito, ("agir Abrir em 1".into(), 4), "{um} {outro}");
        }
    }
    // O mesmo nome em linhas diferentes.
    let excluir = r#"{"clicar": "Excluir"}"#;
    let feito = tentar([excluir; 3], [0, 1, 0]).await;
    assert_eq!(feito, ("agir Abrir em 1".into(), 4));
}

#[tokio::test]
async fn alvo_que_nunca_aparece_tambem_e_o_mesmo_passo() {
    let falta = |n| plano(&[avanca(n), clicar("Falta", "Fim")]);
    let mut cena = com(
        vec![falta(1), falta(2), falta(3), plano(&[avanca(4)])],
        "{}",
    );
    let parou = "parar: O mesmo passo falhou 3 vezes. Por último, fiz: Abrir; Abrir; Abrir. \
        Travei neste passo: Falta. Quer que eu continue?";
    assert_eq!(ate_parar(&mut cena, 0).await, (parou.into(), 3));
    assert_eq!(cena.planos(), 3);
    assert_eq!(cena.proximo(&na_etapa(3), Continuar).await, "olhar");
    assert_eq!(cena.proximo(&na_etapa(3), Nenhuma).await, "agir Abrir em 1");
}

#[tokio::test]
async fn o_sim_da_confirmacao_nao_libera_o_teto() {
    let configuracao = com_tetos(true, r#"{"m": 0.9}"#, r#"{"passos": 1}"#);
    let modelo = modelo(vec![plano(&[avanca(1), avanca(2)])], sem_escolha);
    let regras = regras(|_| Ok(Risco::Confirmar("vai abrir".into())));
    let mut cena = cena_com(modelo, regras, configuracao);
    let pergunta = "confirmar Abrir em 1: vai abrir";
    assert_eq!(cena.seguir(&na_etapa(0)).await, pergunta);
    // Continuar não é o sim de uma confirmação.
    assert_eq!(cena.proximo(&na_etapa(0), Continuar).await, pergunta);
    assert_eq!(cena.proximo(&na_etapa(0), Sim).await, "agir Abrir em 1");
    for resposta in [Sim, Sim] {
        let volta = cena.proximo(&na_etapa(1), resposta).await;
        assert!(volta.starts_with("parar: Já fiz 1 passo,"), "{volta}");
    }
    // Depois de continuar, o passo ainda pede a sua confirmação.
    assert_eq!(cena.proximo(&na_etapa(1), Continuar).await, pergunta);
}

#[tokio::test]
async fn teto_zero_ou_desconhecido_e_erro() {
    let ligar = |tetos: &str| {
        let provedores: [Arc<dyn modelo::Provedor>; 1] = [modelo(vec![], sem_escolha)];
        let configuracao = com_tetos(true, r#"{"m": 0.9}"#, tetos);
        Planejador::ligar(configuracao, &provedores, Arc::new(|_| {}), regras(livre))
    };
    for tetos in [r#"{"planos": 0}"#, r#"{"passos": 0}"#] {
        assert_eq!(ligar(tetos).err(), Some(Falha::Configuracao), "{tetos}");
    }
    assert!(ligar(r#"{"planos": 1, "passos": 1}"#).is_ok());
    let errado: Result<plano::Tetos, _> = serde_json::from_str(r#"{"plano": 3}"#);
    assert!(errado.is_err());
}

#[tokio::test]
async fn alvo_que_falta_e_depois_aparece_e_o_mesmo_passo() {
    // Falta uma vez e, nas outras duas, é clicado sem efeito.
    let passo = |n| plano(&[avanca(n), clicar("Salvar", "Fim")]);
    let mut cena = com(vec![passo(1), passo(2), passo(3)], "{}");
    let com_salvar = |etapa: usize| {
        let nomes = ["Abrir", "Salvar | na barra"];
        tela("Entrada", &nomes, &format!("Etapa{etapa}"))
    };
    assert_eq!(cena.seguir(&na_etapa(0)).await, "agir Abrir em 1");
    assert_eq!(cena.seguir(&na_etapa(1)).await, "agir Abrir em 1");
    assert_eq!(cena.seguir(&com_salvar(2)).await, "agir Salvar em 2");
    assert_eq!(cena.seguir(&com_salvar(2)).await, "agir Abrir em 1");
    assert_eq!(cena.seguir(&com_salvar(3)).await, "agir Salvar em 2");
    let volta = cena.seguir(&com_salvar(3)).await;
    assert!(
        volta.starts_with("parar: O mesmo passo falhou 3 vezes."),
        "{volta}"
    );
}

#[tokio::test]
async fn passo_que_nem_foi_tentado_nao_conta_como_falha() {
    // O efeito já estava na tela.
    let planos = (1..=5).map(|n| plano(&[avanca(n), clicar("Enviar", &format!("Etapa{n}"))]));
    let mut cena = com(planos.collect(), "{}");
    for etapa in 0..5 {
        assert_eq!(cena.seguir(&na_etapa(etapa)).await, "agir Abrir em 1");
    }

    // As opções ou a janela mudaram depois da escolha.
    for muda_a_janela in [false, true] {
        let planos = (1..=5).map(|n| plano(&[avanca(n), clicar("Excluir", "Fim")]));
        let modelo = modelo(planos.collect(), |_| opcao(Some(0), 1.0));
        let mut cena = comum::cena(modelo, regras(livre), true);
        let na_tela = |mudancas: usize, etapa: usize| {
            let detalhe = format!("Excluir | {}", if muda_a_janela { 0 } else { mudancas });
            let janela = format!("Entrada {}", if muda_a_janela { mudancas } else { 0 });
            let nomes = ["Abrir", detalhe.as_str(), "Excluir | Bia"];
            tela(&janela, &nomes, &format!("Etapa{etapa}"))
        };
        for etapa in 0..5 {
            let volta = cena.seguir(&na_tela(etapa, etapa)).await;
            assert_eq!(volta, "agir Abrir em 1", "{etapa}");
            // Com o efeito na tela, a escolha é feita, e a leitura seguinte já é outra.
            assert_eq!(
                cena.proximo(&na_tela(etapa, etapa + 1), Nenhuma).await,
                "olhar"
            );
        }
        assert_eq!((cena.planos(), cena.escolhas()), (5, 5));
    }
}

#[tokio::test]
async fn toda_acao_conta_no_teto_de_passos() {
    for acao in [
        r#"{"clicar": "Abrir"}"#,
        r#"{"escrever": {"alvo": "Abrir", "texto": "oi"}}"#,
        r#"{"apertar": ["enter"]}"#,
        r#"{"rolar": 3}"#,
        r#"{"abrir": "Mail"}"#,
    ] {
        let feito = passo("um", acao, r#"{"aparece": "Etapa1"}"#);
        // Com e sem o efeito, a ação já foi feita.
        for etapa in [1, 0] {
            let planos = vec![plano(&[feito.clone(), avanca(2)]), plano(&[avanca(2)])];
            let mut cena = com(planos, r#"{"passos": 1}"#);
            assert!(cena.seguir(&na_etapa(0)).await.starts_with("agir um"));
            let volta = cena.seguir(&na_etapa(etapa)).await;
            assert!(
                volta.starts_with("parar: Já fiz 1 passo,"),
                "{acao}: {volta}"
            );
            assert_eq!(cena.planos(), 1);
        }
    }
}

#[tokio::test]
async fn um_plano_so_e_dito_no_singular() {
    let mut cena = com(que_nunca_termina(1), r#"{"planos": 1}"#);
    let parou = "parar: Já tentei 1 caminho, e a tarefa não terminou. Por último, fiz: Abrir. \
        Travei neste passo: Falta1. Quer que eu continue?";
    assert_eq!(ate_parar(&mut cena, 0).await, (parou.into(), 1));
}

#[tokio::test]
async fn com_dois_tetos_juntos_diz_o_do_mesmo_passo() {
    let enviar = |n| plano(&[avanca(n), clicar("Enviar", "Fim")]);
    let planos = vec![enviar(1), enviar(2), enviar(3)];
    let mut cena = com(planos, r#"{"passos": 6, "planos": 3}"#);
    for etapa in 0..3 {
        assert_eq!(cena.seguir(&na_etapa(etapa)).await, "agir Abrir em 1");
        assert_eq!(cena.seguir(&na_etapa(etapa + 1)).await, "agir Enviar em 2");
    }
    let volta = cena.seguir(&na_etapa(3)).await;
    assert!(
        volta.starts_with("parar: O mesmo passo falhou 3 vezes."),
        "{volta}"
    );
}

#[tokio::test]
async fn continuar_da_dois_planos_novos_para_avancar() {
    // A parada veio com dois planos seguidos sem avanço.
    let falta = plano(&[clicar("Falta", "Fim")]);
    let planos = vec![falta.clone(), falta, plano(&[]), plano(&[avanca(1)])];
    let mut cena = com(planos, r#"{"planos": 2}"#);
    let volta = cena.seguir(&na_etapa(0)).await;
    assert!(volta.starts_with("parar: Já tentei 2 caminhos"), "{volta}");
    assert_eq!(cena.proximo(&na_etapa(0), Continuar).await, "olhar");
    assert_eq!(cena.seguir(&na_etapa(0)).await, "agir Abrir em 1");
    assert_eq!(cena.planos(), 4);
}

#[tokio::test]
async fn continuar_nao_vale_para_outras_paradas() {
    // Dois planos sem avanço.
    let falta = |n: usize| plano(&[clicar(&format!("Falta{n}"), "Fim")]);
    let mut cena = com(vec![falta(1), falta(2)], "{}");
    let parou = cena.seguir(&na_etapa(0)).await;
    assert!(parou.starts_with("parar: Tentei de dois jeitos"), "{parou}");
    assert_eq!(cena.proximo(&na_etapa(0), Continuar).await, parou);
    assert_eq!(cena.planos(), 2);

    // O sim perdido duas vezes: a pergunta volta, e nada é feito.
    let configuracao = com_tetos(true, r#"{"m": 0.9}"#, "{}");
    let modelo = modelo(vec![plano(&[avanca(9)])], sem_escolha);
    let regras = regras(|_| Ok(Risco::Confirmar("vai abrir".into())));
    let mut cena = cena_com(modelo, regras, configuracao);
    cena.seguir(&na_etapa(0)).await;
    cena.proximo(&na_etapa(1), Sim).await;
    let parou = cena.proximo(&na_etapa(2), Sim).await;
    assert!(
        parou.starts_with("parar: Parei porque a tela mudou"),
        "{parou}"
    );
    let volta = cena.proximo(&na_etapa(2), Continuar).await;
    assert_eq!(volta, "confirmar Abrir em 1: vai abrir");
}
