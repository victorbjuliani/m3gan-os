//! A tarefa como o Swift a conduz. As regras de risco são as de verdade.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::*;
use m3gan_ponte::{Agora, Andamento, ErroCerebro, PassoLiberado, TarefaEmAndamento, Tela};
use plano::{Acao, AppAberto};

const PASSO: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": 1}}"#;
const ROLAR: &str = r#"{"intencao": "descer", "acao": {"rolar": 3}}"#;
const ENVIAR: &str = r#"{"intencao": "enviar", "acao": {"clicar": 1}}"#;
const FIM: &str = r#"{"fim": "pronto"}"#;

/// Lê a tela e, se a ponte só pede para olhar de novo, lê a mesma outra vez.
async fn ler(tarefa: &Arc<TarefaEmAndamento>, tela: &Tela, sim: Option<u64>) -> Andamento {
    let andamento = tarefa.clone().proximo_ate(tela.clone(), sim).await.unwrap();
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

/// O número da pergunta, com os motivos.
fn pergunta(andamento: Andamento) -> (u64, Vec<String>) {
    match andamento.agora {
        Agora::Confirmar {
            pergunta, motivos, ..
        } => (pergunta, motivos),
        outro => panic!("veio {}", nome(&outro)),
    }
}

#[tokio::test]
async fn decidir_nao_libera_nada_e_diz_o_que_a_acao_abre() {
    let abrir = r#"{"intencao": "ver a agenda", "acao": {"abrir": "Calendar"}}"#;
    for (decisao, citado) in [(PASSO, None), (abrir, Some("Calendar"))] {
        let (tarefa, modelo) = tarefa("lê a mensagem", vec![diz(decisao)]);
        let entrada = tela("Entrada", &["Abrir"], "");
        let andamento = tarefa.clone().proximo_ate(entrada, None).await.unwrap();
        assert_eq!(nome(&andamento.agora), "olhar");
        assert_eq!(andamento.citado.as_deref(), citado);
        assert!(andamento.feitos.is_empty());
        // A fala da pessoa e a tela chegam ao modelo, e a identidade do app, não.
        let pedido = modelo.pedidos.lock().unwrap()[0].clone();
        assert!(pedido.contains(r#""pedido":"lê a mensagem""#), "{pedido}");
        let com_tela = pedido.contains("Entrada") && !pedido.contains("com.apple");
        assert!(com_tela, "{pedido}");
    }
}

#[tokio::test]
async fn a_tarefa_segue_acao_por_acao_ate_o_fim() {
    let (tarefa, _) = tarefa("lê a mensagem", [PASSO, ROLAR, FIM].map(diz).into());
    let andamento = ler(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await;
    assert!(andamento.feitos.is_empty());
    // O alvo vem junto para mostrar, sem tirar a ação.
    let Agora::Agir { liberado, passo } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    assert_eq!(
        (passo.intencao.as_str(), passo.alvo.unwrap().numero),
        ("abrir a mensagem", 1)
    );
    let execucao = liberado.tirar_se(false).unwrap();
    assert!(execucao.acao == Acao::Clicar("Abrir".into()));
    assert_eq!(execucao.alvo.unwrap().numero, 1);

    let lida = tela("Entrada", &["Abrir"], "Lida");
    let andamento = assentar(&tarefa, &lida).await;
    assert_eq!(andamento.feitos, ["abrir a mensagem"]);
    let execucao = self::liberado(andamento).tirar_se(false).unwrap();
    assert!(execucao.acao == Acao::Rolar(3) && execucao.alvo.is_none());

    let fim = tela("Entrada", &["Abrir"], "Lida Fim");
    // Continua no fim, sem pedir outra decisão.
    for _ in 0..3 {
        let andamento = assentar(&tarefa, &fim).await;
        assert_eq!(nome(&andamento.agora), "sem confirmação");
        assert_eq!(andamento.feitos, ["abrir a mensagem", "descer"]);
    }
}

#[tokio::test]
async fn um_passo_vale_uma_vez_e_so_ate_a_leitura_seguinte() {
    let (tarefa, _) = tarefa("lê a mensagem", [PASSO, ROLAR].map(diz).into());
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
    let (uma, _) = tarefa("lê a mensagem", vec![diz(PASSO)]);
    let (outra, _) = tarefa("lê a mensagem", vec![diz(PASSO)]);
    let da_uma = liberado(ler(&uma, &entrada, None).await);
    let da_outra = liberado(ler(&outra, &entrada, None).await);
    outra.cancelar().unwrap();
    da_uma.tirar_se(false).unwrap();
    assert_eq!(da_outra.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
}

#[tokio::test]
async fn o_sim_so_vale_para_a_pergunta_que_esta_na_tela() {
    let entrada = tela("Entrada", &["Enviar"], "");
    let (tarefa, _) = tarefa("manda o e-mail", vec![diz(ENVIAR)]);
    let andamento = ler(&tarefa, &entrada, None).await;
    let Agora::Confirmar { passo, .. } = &andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    assert_eq!(passo.intencao, "enviar");
    assert_eq!(passo.alvo.as_ref().unwrap().nome, "Enviar");
    let (primeira, motivos) = pergunta(andamento);
    assert!(motivos.len() == 1 && motivos[0].starts_with("Clicar em"));
    // Sem resposta, a pergunta volta com outro número, e o sim à primeira já não vale.
    let (segunda, _) = pergunta(ler(&tarefa, &entrada, None).await);
    assert_ne!(primeira, segunda);
    let (terceira, _) = pergunta(ler(&tarefa, &entrada, Some(primeira)).await);
    let execucao = liberado(ler(&tarefa, &entrada, Some(terceira)).await)
        .tirar_se(false)
        .unwrap();
    assert!(execucao.acao == Acao::Clicar("Enviar".into()));
}

#[tokio::test]
async fn o_sim_de_uma_tarefa_nao_vale_em_outra() {
    let entrada = tela("Entrada", &["Enviar"], "");
    let nova = || tarefa("manda o e-mail", vec![diz(ENVIAR)]).0;
    let (uma, outra) = (nova(), nova());
    let (da_uma, _) = pergunta(ler(&uma, &entrada, None).await);
    pergunta(ler(&outra, &entrada, None).await);
    let andamento = ler(&outra, &entrada, Some(da_uma)).await;
    assert_eq!(nome(&andamento.agora), "confirmar");
}

/// O envio deu certo ou caiu a rede, e o modelo decide enviar outra vez.
#[tokio::test]
async fn a_pergunta_diz_o_que_ja_foi_feito_e_o_que_nao_teve_efeito() {
    let (tarefa, _) = tarefa("manda o e-mail", [ENVIAR, ENVIAR].map(diz).into());
    let entrada = tela("Entrada", &["Enviar"], "");
    let (sim, _) = pergunta(ler(&tarefa, &entrada, None).await);
    liberado(ler(&tarefa, &entrada, Some(sim)).await)
        .tirar_se(false)
        .unwrap();
    let depois = tela("Entrada", &["Enviar"], "Sem\nconexão");
    let (_, motivos) = pergunta(assentar(&tarefa, &depois).await);
    let feita = "Já fiz isto uma vez: enviar. Depois, a tela mostrou “Sem conexão”. Faço de novo?";
    assert!(motivos.len() == 2 && motivos[0].starts_with("Clicar em"));
    assert_eq!(motivos[1], feita);

    let (tarefa, _) = self::tarefa("lê a mensagem", [PASSO, ROLAR].map(diz).into());
    let entrada = tela("Entrada", &["Abrir"], "");
    liberado(ler(&tarefa, &entrada, None).await)
        .tirar_se(false)
        .unwrap();
    let (_, motivos) = pergunta(assentar(&tarefa, &entrada).await);
    let [motivo] = &motivos[..] else {
        panic!("{motivos:?}");
    };
    assert!(motivo.starts_with("Cliquei em “Abrir” e não vi mudança. Posso "));
}

#[tokio::test]
async fn no_teto_so_o_sim_da_pessoa_continua() {
    let (tarefa, _) = tarefa("lê a mensagem", vec![diz(ROLAR); 41]);
    let etapa = |n: usize| tela("Entrada", &["Abrir"], &format!("Etapa {n}"));
    let mut andamento = ler(&tarefa, &etapa(0), None).await;
    for n in 1..=40 {
        liberado(andamento).tirar_se(false).unwrap();
        andamento = assentar(&tarefa, &etapa(n)).await;
    }
    let pergunta = |andamento: Andamento| match andamento.agora {
        Agora::Continuar { pergunta, texto } => {
            assert!(texto.starts_with("Já fiz 40 passos"), "{texto}");
            assert!(texto.ends_with("Quer que eu continue?"), "{texto}");
            pergunta
        }
        outro => panic!("veio {}", nome(&outro)),
    };
    let velha = pergunta(andamento);
    let atual = pergunta(ler(&tarefa, &etapa(40), None).await);
    assert_ne!(velha, atual);
    let atual = pergunta(ler(&tarefa, &etapa(40), Some(velha)).await);
    let andamento = ler(&tarefa, &etapa(40), Some(atual)).await;
    assert_eq!(nome(&andamento.agora), "agir");
}

#[tokio::test]
async fn a_recusa_e_a_falta_de_decisao_chegam_com_o_texto() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (tarefa_um, _) = tarefa(
        "lê a mensagem",
        ["isto não é uma decisão", "nem isto"].map(diz).into(),
    );
    let andamento = ler(&tarefa_um, &entrada, None).await;
    let texto = |andamento: Andamento| match andamento.agora {
        Agora::Parar { texto } => texto,
        outro => panic!("veio {}", nome(&outro)),
    };
    assert_eq!(
        texto(andamento),
        "Parei porque não consegui planejar esta tarefa."
    );

    let (recusada, _) = tarefa("lê a mensagem", vec![diz(PASSO)]);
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

/// "Calendar" é o "calendário" que a pessoa disse, se o Mac confirma. Vale a última informação.
#[tokio::test]
async fn o_app_do_mac_chega_as_regras_e_a_prova() {
    let abrir = r#"{"intencao": "ver a agenda", "acao": {"abrir": "Calendar"}}"#;
    let app = |identidade: &str, nome: &str| AppAberto {
        identidade: identidade.into(),
        nomes: vec![nome.into()],
    };
    let agenda = || Some(app("com.apple.iCal", "Calendário"));
    let falso = || Some(app("com.exemplo.falso", "Outro"));
    let entrada = tela("Entrada", &["Abrir"], "");
    for (citados, livre) in [
        (vec![("Calendar", agenda())], true),
        (vec![], false),
        (vec![("Calendar", falso()), ("Calendar", agenda())], true),
        (vec![("Calendar", agenda()), ("Calendar", falso())], false),
        (vec![("Calendar", agenda()), ("Mail", falso())], true),
        (vec![("Mail", agenda())], false),
        // Dizer que não se sabe apaga o que se sabia.
        (vec![("Calendar", agenda()), ("Calendar", None)], false),
    ] {
        let (tarefa, _) = tarefa("abre o calendário", [abrir, FIM].map(diz).into());
        let decidir = tarefa.clone().proximo_ate(entrada.clone(), None);
        assert_eq!(decidir.await.unwrap().citado.as_deref(), Some("Calendar"));
        for (citado, app) in citados {
            tarefa.identificar(citado.into(), app).unwrap();
        }
        let andamento = ler(&tarefa, &entrada, None).await;
        if !livre {
            let (_, motivos) = pergunta(andamento);
            assert!(motivos[0].contains("que você não citou"));
            continue;
        }
        liberado(andamento).tirar_se(false).unwrap();
        let mes = Tela {
            app: "Calendário".into(),
            identidade: Some("com.apple.iCal".into()),
            ..tela("Mês", &["Hoje"], "Dezembro")
        };
        let andamento = assentar(&tarefa, &mes).await;
        assert_eq!(andamento.feitos, ["ver a agenda"]);
    }
}

/// O app em que a pessoa falou não é um app novo, mesmo sem ela dizer o nome dele.
#[tokio::test]
async fn voltar_ao_app_do_comeco_nao_pergunta() {
    let abrir = r#"{"intencao": "voltar", "acao": {"abrir": "Correio"}}"#;
    let correio = "com.exemplo.correio";
    let entrada = Tela {
        identidade: Some(correio.into()),
        ..tela("Entrada", &["Abrir"], "")
    };
    for (identidade, esperado) in [(correio, "agir"), ("com.exemplo.outro", "confirmar")] {
        let (tarefa, _) = tarefa("lê a mensagem", vec![diz(abrir)]);
        let decidir = tarefa.clone().proximo_ate(entrada.clone(), None);
        assert_eq!(decidir.await.unwrap().citado.as_deref(), Some("Correio"));
        let app = AppAberto {
            identidade: identidade.into(),
            nomes: vec![],
        };
        tarefa.identificar("Correio".into(), Some(app)).unwrap();
        let andamento = ler(&tarefa, &entrada, None).await;
        assert_eq!(nome(&andamento.agora), esperado, "{identidade}");
    }
}

#[tokio::test]
async fn cancelar_solta_a_decisao_no_meio_e_nada_mais_chega() {
    let entrada = tela("Entrada", &["Abrir"], "");
    // A primeira linha chega, e a segunda nunca.
    let (tarefa, mut modelo) = tarefa("lê a mensagem", vec![preso(PASSO)]);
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
    let (tarefa, _) = tarefa("lê a mensagem", vec![diz(PASSO)]);
    let passo = liberado(ler(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await);
    tarefa.cancelar().unwrap();
    for _ in 0..2 {
        assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
    }
}

#[tokio::test]
async fn tirar_numa_task_cancelada_cancela_a_tarefa() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (tarefa, _) = tarefa("lê a mensagem", vec![diz(PASSO)]);
    let passo = liberado(ler(&tarefa, &entrada, None).await);
    assert_eq!(passo.tirar_se(true).err(), Some(ErroCerebro::Cancelado));
    assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
    let depois = tarefa.clone().proximo_ate(entrada, None).await;
    assert_eq!(depois.err(), Some(ErroCerebro::Cancelado));
}

#[tokio::test]
async fn a_falha_do_modelo_nao_acaba_com_a_tarefa_e_o_panico_acaba() {
    let entrada = tela("Entrada", &["Abrir"], "");
    let (com_falha, _) = tarefa("lê", vec![Err(modelo::Falha::SemRede), diz(PASSO)]);
    let erro = com_falha
        .clone()
        .proximo_ate(entrada.clone(), None)
        .await
        .err();
    assert_eq!(erro, Some(modelo::Falha::SemRede.into()));
    liberado(ler(&com_falha, &entrada, None).await)
        .tirar_se(false)
        .unwrap();

    // Sem decisão para dar, o modelo de mentira entra em pânico, e a tarefa não segue mais.
    let (com_panico, modelo) = tarefa("lê", vec![]);
    for _ in 0..3 {
        let erro = com_panico.clone().proximo_ate(entrada.clone(), None).await;
        assert_eq!(erro.err(), Some(ErroCerebro::Interno));
    }
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
}
