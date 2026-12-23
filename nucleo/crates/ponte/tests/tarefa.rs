//! A tarefa como o Swift a conduz. As regras de risco são as de verdade.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::*;
use m3gan_ponte::{
    Agora, Andamento, ErroCerebro, Escolha, PassoLiberado, RespostaDaPessoa, TarefaEmAndamento,
    Tela,
};
use plano::{Acao, Efeito};

const PASSO: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#;
const ROLAR: &str = r#"{"intencao": "descer", "acao": {"rolar": 3}, "efeito": {"aparece": "Fim"}}"#;
const ENVIAR: &str =
    r#"{"intencao": "enviar", "acao": {"clicar": "Enviar"}, "efeito": {"aparece": "Enviada"}}"#;

/// Lê a tela e, se a ponte só pede para olhar de novo, lê a mesma outra vez.
async fn ler(
    tarefa: &Arc<TarefaEmAndamento>,
    tela: &Tela,
    resposta: Option<RespostaDaPessoa>,
) -> Andamento {
    let andamento = tarefa
        .clone()
        .proximo_ate(tela.clone(), resposta)
        .await
        .unwrap();
    match andamento.agora {
        Agora::OlharDeNovo => tarefa
            .clone()
            .proximo_ate(tela.clone(), None)
            .await
            .unwrap(),
        _ => andamento,
    }
}

/// Lê a mesma tela enquanto a ponte pedir para esperar.
async fn assentar(tarefa: &Arc<TarefaEmAndamento>, tela: &Tela) -> Andamento {
    loop {
        let andamento = ler(tarefa, tela, None).await;
        let Agora::Esperar = andamento.agora else {
            return andamento;
        };
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
}

fn liberado(andamento: Andamento) -> Arc<PassoLiberado> {
    match andamento.agora {
        Agora::Agir { liberado, .. } => liberado,
        outro => panic!("veio {}", nome(&outro)),
    }
}

fn sim(pergunta: u64) -> Option<RespostaDaPessoa> {
    let escolha = Escolha::Sim;
    Some(RespostaDaPessoa { pergunta, escolha })
}

fn opcao(pergunta: u64, posicao: u32) -> Option<RespostaDaPessoa> {
    let escolha = Escolha::Opcao { posicao };
    Some(RespostaDaPessoa { pergunta, escolha })
}

#[tokio::test]
async fn o_plano_inteiro_chega_antes_do_primeiro_passo_e_nao_libera_nada() {
    let (tarefa, modelo) = tarefa("lê a mensagem", vec![plano(&[PASSO, ROLAR])]);
    let andamento = tarefa
        .clone()
        .proximo_ate(tela("Entrada", &["Abrir"], ""), None)
        .await
        .unwrap();
    assert_eq!(nome(&andamento.agora), "olhar");
    let intencoes: Vec<_> = andamento
        .faltam
        .iter()
        .map(|passo| passo.intencao.as_str())
        .collect();
    assert_eq!(intencoes, ["abrir a mensagem", "descer"]);
    assert!(andamento.faltam[0].acao == Acao::Clicar("Abrir".into()));
    assert!(andamento.faltam[1].efeito == Efeito::Aparece("Fim".into()));
    // A fala da pessoa e a tela chegam ao modelo, e a identidade do app, não.
    let pedido = modelo.pedidos.lock().unwrap()[0].clone();
    assert!(pedido.contains(r#""pedido":"lê a mensagem""#), "{pedido}");
    assert!(
        pedido.contains("Entrada") && !pedido.contains("com.apple"),
        "{pedido}"
    );
}

#[tokio::test]
async fn a_tarefa_segue_passo_a_passo_ate_o_fim() {
    let (tarefa, _) = tarefa("lê a mensagem", vec![plano(&[PASSO, ROLAR])]);
    let andamento = ler(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await;
    assert_eq!((andamento.faltam.len(), andamento.provados), (2, 0));
    // O alvo vem junto para mostrar, sem tirar a ação.
    assert!(matches!(&andamento.agora, Agora::Agir { alvo: Some(alvo), .. } if alvo.numero == 1));
    let execucao = liberado(andamento).tirar_se(false).unwrap();
    assert!(execucao.acao == Acao::Clicar("Abrir".into()));
    assert_eq!(execucao.alvo.unwrap().numero, 1);

    let lida = tela("Entrada", &["Abrir"], "Lida");
    let andamento = assentar(&tarefa, &lida).await;
    assert_eq!((andamento.faltam.len(), andamento.provados), (1, 1));
    assert!(matches!(&andamento.agora, Agora::Agir { alvo: None, .. }));
    let execucao = liberado(andamento).tirar_se(false).unwrap();
    assert!(execucao.acao == Acao::Rolar(3));
    assert!(execucao.alvo.is_none());

    let fim = tela("Entrada", &["Abrir"], "Lida Fim");
    // Continua no fim, sem pedir outro plano.
    for _ in 0..3 {
        let andamento = assentar(&tarefa, &fim).await;
        assert_eq!(nome(&andamento.agora), "sem confirmação");
        assert!(andamento.faltam.is_empty());
    }
}

#[tokio::test]
async fn um_passo_vale_uma_vez_e_so_ate_a_leitura_seguinte() {
    let (tarefa, _) = tarefa("lê a mensagem", vec![plano(&[PASSO, ROLAR])]);
    let entrada = tela("Entrada", &["Abrir"], "");
    let passo = liberado(ler(&tarefa, &entrada, None).await);
    passo.tirar_se(false).unwrap();
    assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::PassoVencido));

    let lida = tela("Entrada", &["Abrir"], "Lida");
    let velho = liberado(assentar(&tarefa, &lida).await);
    let andamento = ler(&tarefa, &lida, None).await;
    assert_eq!(nome(&andamento.agora), "esperar");
    assert_eq!(velho.tirar_se(false).err(), Some(ErroCerebro::PassoVencido));
}

#[tokio::test]
async fn passo_de_uma_tarefa_nao_vence_nem_vale_por_outra() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (uma, _) = tarefa("lê a mensagem", vec![plano(&[PASSO])]);
    let (outra, _) = tarefa("lê a mensagem", vec![plano(&[PASSO])]);
    let da_uma = liberado(ler(&uma, &entrada, None).await);
    let da_outra = liberado(ler(&outra, &entrada, None).await);
    outra.cancelar().unwrap();
    da_uma.tirar_se(false).unwrap();
    assert_eq!(da_outra.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
}

#[tokio::test]
async fn o_sim_so_vale_para_a_pergunta_que_esta_na_tela() {
    let entrada = tela("Entrada", &["Enviar"], "");
    let (tarefa, _) = tarefa("manda o e-mail", vec![plano(&[ENVIAR])]);
    let pergunta = |andamento: Andamento| match andamento.agora {
        Agora::Confirmar {
            pergunta,
            passo,
            alvo,
            motivo,
        } => {
            assert_eq!(passo.intencao, "enviar");
            assert_eq!(alvo.unwrap().nome, "Enviar");
            assert!(!motivo.is_empty());
            pergunta
        }
        outro => panic!("veio {}", nome(&outro)),
    };
    let primeira = pergunta(ler(&tarefa, &entrada, None).await);
    // Sem resposta, a pergunta volta com outro número, e o sim à primeira já não vale.
    let segunda = pergunta(ler(&tarefa, &entrada, None).await);
    assert_ne!(primeira, segunda);
    let terceira = pergunta(ler(&tarefa, &entrada, sim(primeira)).await);
    // Uma posição não é um sim.
    let quarta = pergunta(ler(&tarefa, &entrada, opcao(terceira, 0)).await);
    let execucao = liberado(ler(&tarefa, &entrada, sim(quarta)).await)
        .tirar_se(false)
        .unwrap();
    assert!(execucao.acao == Acao::Clicar("Enviar".into()));
}

#[tokio::test]
async fn o_sim_de_uma_tarefa_nao_vale_em_outra() {
    let entrada = tela("Entrada", &["Enviar"], "");
    let nova = || tarefa("manda o e-mail", vec![plano(&[ENVIAR])]).0;
    let (uma, outra) = (nova(), nova());
    let numero = |andamento: Andamento| match andamento.agora {
        Agora::Confirmar { pergunta, .. } => pergunta,
        outro => panic!("veio {}", nome(&outro)),
    };
    let da_uma = numero(ler(&uma, &entrada, None).await);
    numero(ler(&outra, &entrada, None).await);
    let andamento = ler(&outra, &entrada, sim(da_uma)).await;
    assert_eq!(nome(&andamento.agora), "confirmar");
}

#[tokio::test]
async fn a_escolha_da_pessoa_leva_ao_elemento_certo() {
    let entrada = tela("Entrada", &["Abrir", "Abrir"], "");
    let (tarefa, _) = tarefa("lê a mensagem", vec![plano(&[PASSO])]);
    let pergunta = |andamento: Andamento| match andamento.agora {
        Agora::Escolher { pergunta, opcoes } => {
            assert_eq!(
                opcoes.iter().map(|um| um.numero).collect::<Vec<_>>(),
                [1, 2]
            );
            pergunta
        }
        outro => panic!("veio {}", nome(&outro)),
    };
    let velha = pergunta(ler(&tarefa, &entrada, None).await);
    let atual = pergunta(ler(&tarefa, &entrada, None).await);
    let atual = {
        assert_ne!(velha, atual);
        // Nem a resposta à pergunta velha, nem um sim, nem uma posição que não existe.
        let atual = pergunta(ler(&tarefa, &entrada, opcao(velha, 1)).await);
        let atual = pergunta(ler(&tarefa, &entrada, sim(atual)).await);
        pergunta(ler(&tarefa, &entrada, opcao(atual, 2)).await)
    };
    let execucao = liberado(ler(&tarefa, &entrada, opcao(atual, 1)).await)
        .tirar_se(false)
        .unwrap();
    assert_eq!(execucao.alvo.unwrap().numero, 2);
}

#[tokio::test]
async fn a_escolha_rapida_vem_antes_da_pessoa_e_respeita_o_limite() {
    let entrada = tela("Entrada", &["Abrir", "Abrir"], "");
    for (confianca, esperado) in [(0.9, "agir"), (0.89, "escolher")] {
        let escolha = Some((1, confianca));
        // Os dois botões precisam ser diferentes para o modelo.
        let mut entrada = entrada.clone();
        entrada.elementos[1].detalhe = Some("da Bia".into());
        let (tarefa, _) = tarefa_com("lê a mensagem", vec![plano(&[PASSO])], escolha, &[]);
        let mut andamento = ler(&tarefa, &entrada, None).await;
        if let Agora::OlharDeNovo = andamento.agora {
            andamento = ler(&tarefa, &entrada, None).await;
        }
        assert_eq!(nome(&andamento.agora), esperado, "{confianca}");
        if esperado == "agir" {
            let execucao = liberado(andamento).tirar_se(false).unwrap();
            assert_eq!(execucao.alvo.unwrap().numero, 2);
        }
    }
}

#[tokio::test]
async fn no_teto_so_o_sim_da_pessoa_continua() {
    // Cada plano é inútil, porque o alvo não existe, e o mesmo passo falha três vezes.
    let falta = r#"{"intencao": "achar", "acao": {"clicar": "Falta"}, "efeito": {"aparece": "X"}}"#;
    let avanca = |n: u32| {
        format!(
            r#"{{"intencao": "seguir", "acao": {{"clicar": "Abrir"}}, "efeito": {{"aparece": "Etapa{n}"}}}}"#
        )
    };
    let planos = (1..=3)
        .map(|n| plano(&[&avanca(n), falta]))
        .chain([plano(&[PASSO])]);
    let (tarefa, _) = tarefa("lê a mensagem", planos.collect());
    let etapa = |n: u32| tela("Entrada", &["Abrir"], &format!("Etapa{n}"));
    let mut andamento = ler(&tarefa, &etapa(0), None).await;
    for n in 1..=3 {
        liberado(andamento).tirar_se(false).unwrap();
        andamento = assentar(&tarefa, &etapa(n)).await;
    }
    let pergunta = |andamento: Andamento| match andamento.agora {
        Agora::Continuar { pergunta, texto } => {
            assert!(
                texto.starts_with("O mesmo passo falhou 3 vezes."),
                "{texto}"
            );
            assert!(texto.ends_with("Quer que eu continue?"), "{texto}");
            pergunta
        }
        outro => panic!("veio {}", nome(&outro)),
    };
    let velha = pergunta(andamento);
    let atual = pergunta(ler(&tarefa, &etapa(3), None).await);
    assert_ne!(velha, atual);
    let atual = pergunta(ler(&tarefa, &etapa(3), sim(velha)).await);
    let andamento = ler(&tarefa, &etapa(3), sim(atual)).await;
    assert_eq!(nome(&andamento.agora), "agir");
}

#[tokio::test]
async fn a_recusa_e_a_falta_de_plano_chegam_com_o_texto() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (tarefa_um, _) = tarefa(
        "lê a mensagem",
        vec![plano(&["isto não é um passo"]), plano(&["nem isto"])],
    );
    ler(&tarefa_um, &entrada, None).await;
    let andamento = ler(&tarefa_um, &entrada, None).await;
    let texto = |andamento: Andamento| match andamento.agora {
        Agora::Parar { texto } => texto,
        outro => panic!("veio {}", nome(&outro)),
    };
    assert_eq!(
        texto(andamento),
        "Parei porque não consegui planejar esta tarefa."
    );

    let (recusada, _) = tarefa("lê a mensagem", vec![plano(&[PASSO])]);
    let no_m3gan = Tela {
        app: "M3gan OS".into(),
        ..entrada
    };
    let recusa = texto(ler(&recusada, &no_m3gan, None).await);
    assert!(
        recusa.starts_with("Parei porque não posso fazer isto:"),
        "{recusa}"
    );
}

#[tokio::test]
async fn a_identidade_chega_ao_plano_antes_ou_depois_do_passo() {
    let abrir = r#"{"intencao": "abrir", "acao": {"abrir": "Calendar"}, "efeito": {"aparece": "Dezembro"}}"#;
    let calendario = |identidade: Option<&str>| Tela {
        app: "Calendário".into(),
        identidade: identidade.map(Into::into),
        ..tela("Mês", &["Hoje"], "Dezembro")
    };
    let ical = "com.apple.iCal";
    // Quando se diz de quem é o app, o que a leitura traz e se o efeito vale.
    for (antes, depois, lida, vale) in [
        (Some(ical), None, Some(ical), true),
        (None, Some(ical), Some(ical), true),
        (None, None, Some(ical), false),
        (Some(ical), None, None, false),
        (Some("com.exemplo.falso"), None, Some(ical), false),
        // A última informação vale.
        (Some("com.exemplo.falso"), Some(ical), Some(ical), true),
    ] {
        let caso = format!("{antes:?} {depois:?} {lida:?}");
        let (tarefa, _) = tarefa("abre o calendário", vec![plano(&[abrir]), plano(&[ROLAR])]);
        if antes.is_some() {
            tarefa
                .identificar("Calendar".into(), antes.map(Into::into))
                .unwrap();
        }
        liberado(ler(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await)
            .tirar_se(false)
            .unwrap();
        if depois.is_some() {
            tarefa
                .identificar("Calendar".into(), depois.map(Into::into))
                .unwrap();
        }
        let mut agora = String::new();
        for _ in 0..3 {
            agora = nome(&ler(&tarefa, &calendario(lida), None).await.agora).into();
        }
        assert_eq!(agora == "sem confirmação", vale, "{caso}: {agora}");
    }
}

#[tokio::test]
async fn cancelar_solta_o_plano_no_meio_e_nada_mais_chega() {
    let entrada = tela("Entrada", &["Abrir"], "");
    // A primeira linha chega, e a segunda nunca.
    let (tarefa, mut modelo) = tarefa("lê a mensagem", vec![preso(&[PASSO])]);
    let espera = tokio::spawn({
        let (tarefa, entrada) = (tarefa.clone(), entrada.clone());
        async move { tarefa.clone().proximo_ate(entrada, None).await }
    });
    modelo.comecou.recv().await.unwrap();
    // Enquanto isso, outra leitura não entra.
    let outra = tokio::time::timeout(PRAZO, tarefa.clone().proximo_ate(entrada.clone(), None));
    let outra = outra.await.expect("ficou na fila");
    assert_eq!(outra.err(), Some(ErroCerebro::Ocupada));
    assert!(modelo.soltou.try_recv().is_err());
    tarefa.cancelar().unwrap();
    assert_eq!(espera.await.unwrap().err(), Some(ErroCerebro::Cancelado));
    // Na hora, sem esperar o pedido fechar, e sem abrir outro.
    for _ in 0..100 {
        let depois = tarefa.clone().proximo_ate(entrada.clone(), None).await;
        assert_eq!(depois.err(), Some(ErroCerebro::Cancelado));
    }
    tokio::time::timeout(PRAZO, modelo.soltou.recv())
        .await
        .unwrap()
        .unwrap();
    tokio::time::sleep(Duration::from_millis(50)).await;
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn passo_entregue_deixa_de_valer_com_o_cancelamento() {
    let (tarefa, _) = tarefa("lê a mensagem", vec![plano(&[PASSO])]);
    let passo = liberado(ler(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await);
    tarefa.cancelar().unwrap();
    for _ in 0..2 {
        assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
    }
}

#[tokio::test]
async fn tirar_numa_task_cancelada_cancela_a_tarefa() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (tarefa, _) = tarefa("lê a mensagem", vec![plano(&[PASSO])]);
    let passo = liberado(ler(&tarefa, &entrada, None).await);
    assert_eq!(passo.tirar_se(true).err(), Some(ErroCerebro::Cancelado));
    assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
    let depois = tarefa.clone().proximo_ate(entrada, None).await;
    assert_eq!(depois.err(), Some(ErroCerebro::Cancelado));
}

#[tokio::test]
async fn a_falha_do_modelo_nao_acaba_com_a_tarefa_e_o_panico_acaba() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (com_falha, _) = tarefa("lê", vec![Err(modelo::Falha::SemRede), plano(&[PASSO])]);
    let erro = com_falha
        .clone()
        .proximo_ate(entrada.clone(), None)
        .await
        .err();
    assert_eq!(erro, Some(modelo::Falha::SemRede.into()));
    liberado(ler(&com_falha, &entrada, None).await)
        .tirar_se(false)
        .unwrap();

    // Sem plano para dar, o modelo de mentira entra em pânico, e a tarefa não segue mais.
    let (com_panico, modelo) = tarefa("lê", vec![]);
    for _ in 0..3 {
        let erro = com_panico.clone().proximo_ate(entrada.clone(), None).await;
        assert_eq!(erro.err(), Some(ErroCerebro::Interno));
    }
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn vale_a_ultima_identidade_de_cada_nome_citado() {
    let abrir =
        r#"{"intencao": "abrir", "acao": {"abrir": "Calendar"}, "efeito": {"janela": "Agenda"}}"#;
    let ical = Some("com.apple.iCal".to_string());
    let falso = Some("com.exemplo.falso".to_string());
    // O app na frente é o Calendário, e só o nome "Calendar" é do passo.
    for (citados, vale) in [
        (
            vec![("Calendar", falso.clone()), ("Calendar", ical.clone())],
            true,
        ),
        (
            vec![("Calendar", ical.clone()), ("Calendar", falso.clone())],
            false,
        ),
        (
            vec![("Calendar", ical.clone()), ("Mail", falso.clone())],
            true,
        ),
        (vec![("Mail", ical.clone()), ("Calendar", falso)], false),
        // Dizer que não se sabe apaga o que se sabia.
        (vec![("Calendar", ical.clone()), ("Calendar", None)], false),
    ] {
        let caso = format!("{citados:?}");
        let (tarefa, _modelo) = tarefa("abre", vec![plano(&[abrir]), plano(&[ROLAR])]);
        let entrada = tela("Entrada", &["Abrir"], "");
        liberado(ler(&tarefa, &entrada, None).await)
            .tirar_se(false)
            .unwrap();
        for (citado, identidade) in citados {
            tarefa.identificar(citado.into(), identidade).unwrap();
        }
        let agenda = Tela {
            app: "Calendário".into(),
            identidade: ical.clone(),
            ..tela("Agenda", &["Hoje"], "")
        };
        let mut agora = "";
        for _ in 0..3 {
            agora = nome(&ler(&tarefa, &agenda, None).await.agora);
        }
        assert_eq!(agora == "sem confirmação", vale, "{caso}: {agora}");
    }
}
