//! O fim da tarefa: o que a conferência diz e o que o Swift recebe.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::Resposta::{Diz, Presa};
use comum::*;
use m3gan_ponte::{Agora, ErroCerebro, TarefaEmAndamento, Tela};
use modelo::Falha;
use tokio::time::{sleep, timeout};

const ABRIR: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": 1}}"#;
const ARQUIVAR: &str = r#"{"intencao": "arquivar", "acao": {"clicar": 2}}"#;
const FIM: &str = r#"{"fim": "pronto"}"#;

fn com(texto: &str) -> Tela {
    tela("Entrada", &["Abrir", "Arquivar"], texto)
}

/// Lê a tela até a ponte pedir algo além de olhar ou esperar.
async fn seguir(tarefa: &Arc<TarefaEmAndamento>, tela: &Tela) -> Agora {
    for _ in 0..500 {
        let andamento = tarefa.clone().proximo_ate(tela.clone(), None).await;
        match andamento.unwrap().agora {
            Agora::OlharDeNovo => {}
            Agora::Esperar => sleep(Duration::from_millis(20)).await,
            agora => return agora,
        }
    }
    panic!("a tarefa não saiu do lugar");
}

async fn agir(tarefa: &Arc<TarefaEmAndamento>, tela: &Tela) {
    match seguir(tarefa, tela).await {
        Agora::Agir { liberado, .. } => liberado.tirar_se(false).unwrap(),
        outro => panic!("veio {}", nome(&outro)),
    };
}

#[tokio::test]
async fn so_a_conferencia_com_confianca_diz_concluido_e_uma_vez() {
    let falha = Falha::SemRede;
    for (resposta, esperado, motivo) in [
        (Diz(0, 0.8), "concluído", None),
        (Diz(0, 0.79), "sem confirmação", None),
        (Diz(2, 0.99), "sem confirmação", None),
        (
            Resposta::Falha(falha),
            "sem confirmação",
            Some(falha.to_string()),
        ),
    ] {
        let decisoes = [ABRIR, FIM].map(diz).into();
        let (tarefa, modelo) = tarefa_com("lê a mensagem", decisoes, &[resposta]);
        agir(&tarefa, &com("")).await;
        // Depois do fim, a resposta se repete sem conferir nem decidir de novo.
        for tela in ["Lida", "Lida", "outra"] {
            let agora = seguir(&tarefa, &com(tela)).await;
            assert_eq!(nome(&agora), esperado, "{resposta:?}");
            if let Agora::SemConfirmacao { motivo: veio } = agora {
                assert_eq!(veio, motivo, "{resposta:?}");
            }
        }
        let conferencias = modelo.conferencias.lock().unwrap();
        let [conferencia] = &conferencias[..] else {
            panic!("conferiu {} vezes", conferencias.len());
        };
        // O modelo da conferência recebe a fala, o que foi feito e a tela que assentou.
        assert!(conferencia.starts_with("fim "), "{conferencia}");
        for parte in [
            r#""tarefa":"lê a mensagem""#,
            r#""passos":[{"efeito":{"aparece":"Lida"},"intencao":"abrir a mensagem"}]"#,
            r#""texto":"Lida""#,
        ] {
            assert!(conferencia.contains(parte), "{conferencia}");
        }
    }
}

#[tokio::test]
async fn sem_limite_a_tarefa_segue_se_falta_uma_parte_e_nunca_diz_concluido() {
    let decisoes = [ABRIR, FIM, ARQUIVAR, FIM].map(diz).into();
    let fins = [Diz(1, 0.6), Diz(0, 1.0)];
    let (cerebro, modelo) = cerebro_com(decisoes, &fins, None);
    let tarefa = cerebro.nova_tarefa("lê e arquiva".into(), None).unwrap();
    agir(&tarefa, &com("")).await;
    agir(&tarefa, &com("Lida")).await;
    for _ in 0..2 {
        let agora = seguir(&tarefa, &com("Arquivada")).await;
        assert!(matches!(agora, Agora::SemConfirmacao { motivo: None }));
    }
    assert_eq!(modelo.conferencias.lock().unwrap().len(), 2);
}

#[tokio::test]
async fn se_falta_uma_parte_a_tarefa_segue_com_outra_decisao() {
    let decisoes = [ABRIR, FIM, ARQUIVAR, FIM].map(diz).into();
    let fins = [Diz(1, 0.6), Diz(0, 0.9)];
    let (tarefa, modelo) = tarefa_com("lê e arquiva", decisoes, &fins);
    agir(&tarefa, &com("")).await;
    agir(&tarefa, &com("Lida")).await;
    let agora = seguir(&tarefa, &com("Arquivada")).await;
    assert_eq!(nome(&agora), "concluído");
    let pedidos = modelo.pedidos.lock().unwrap();
    assert_eq!(pedidos.len(), 4);
    assert!(pedidos[2].contains("a conferência diz que falta uma parte"));
    let conferencias = modelo.conferencias.lock().unwrap();
    assert!(!conferencias[0].contains(r#""intencao":"arquivar""#));
    // A segunda conferência tem a prova das duas ações.
    for passo in ["abrir a mensagem", "arquivar"] {
        assert!(conferencias[1].contains(&format!(r#""intencao":"{passo}""#)));
    }
}

/// A primeira ação tem prova, e a última não mostrou nada. A tela não serve para conferir o fim.
#[tokio::test]
async fn a_ultima_acao_sem_resultado_nao_acaba_como_concluida() {
    let decisoes = [ABRIR, ARQUIVAR, FIM].map(diz).into();
    let (tarefa, modelo) = tarefa_com("lê e arquiva", decisoes, &[Diz(0, 0.99)]);
    agir(&tarefa, &com("")).await;
    agir(&tarefa, &com("Lida")).await;
    let agora = seguir(&tarefa, &com("Lida")).await;
    assert_eq!(nome(&agora), "sem confirmação");
    assert!(modelo.conferencias.lock().unwrap().is_empty());
}

/// O modelo disse que acabou logo depois de uma ação que não mostrou nada.
#[tokio::test]
async fn sem_ver_o_resultado_da_ultima_acao_nao_ha_conferencia() {
    let decisoes = [ABRIR, FIM].map(diz).into();
    let (tarefa, modelo) = tarefa_com("lê a mensagem", decisoes, &[Diz(0, 1.0)]);
    agir(&tarefa, &com("")).await;
    // Nem a tela que muda depois traz outra conferência ou outra decisão.
    for texto in ["", "", "Lida"] {
        let agora = seguir(&tarefa, &com(texto)).await;
        assert_eq!(nome(&agora), "sem confirmação");
    }
    assert!(modelo.conferencias.lock().unwrap().is_empty());
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 2);
}

#[tokio::test]
async fn cancelar_no_meio_da_conferencia_fecha_o_pedido() {
    let decisoes = [ABRIR, FIM].map(diz).into();
    let (tarefa, mut modelo) = tarefa_com("lê a mensagem", decisoes, &[Presa]);
    agir(&tarefa, &com("")).await;
    // A resposta da primeira decisão já foi solta.
    modelo.soltou.recv().await.unwrap();
    let espera = tokio::spawn({
        let tarefa = tarefa.clone();
        async move {
            loop {
                let andamento = tarefa.clone().proximo_ate(com("Lida"), None).await;
                if let Err(erro) = andamento {
                    return erro;
                }
            }
        }
    });
    timeout(PRAZO, modelo.comecou.recv())
        .await
        .unwrap()
        .unwrap();
    // A da segunda decisão também, e a da conferência ainda não.
    modelo.soltou.recv().await.unwrap();
    assert!(modelo.soltou.try_recv().is_err());
    tarefa.cancelar().unwrap();
    let fim = timeout(PRAZO, espera).await.unwrap().unwrap();
    assert_eq!(fim, ErroCerebro::Cancelado);
    timeout(PRAZO, modelo.soltou.recv()).await.unwrap().unwrap();
}

#[tokio::test]
async fn panico_na_conferencia_chega_como_erro() {
    // Sem resposta para dar, o modelo de mentira entra em pânico.
    let (tarefa, modelo) = tarefa_com("lê a mensagem", [ABRIR, FIM].map(diz).into(), &[]);
    agir(&tarefa, &com("")).await;
    let erro = loop {
        match tarefa.clone().proximo_ate(com("Lida"), None).await {
            Ok(andamento) => assert!(["esperar", "olhar"].contains(&nome(&andamento.agora))),
            Err(erro) => break erro,
        }
    };
    assert_eq!(erro, ErroCerebro::Interno);
    // E a tarefa não segue mais.
    let erro = tarefa.clone().proximo_ate(com("Lida"), None).await.err();
    assert_eq!(erro, Some(ErroCerebro::Interno));
    assert_eq!(modelo.conferencias.lock().unwrap().len(), 1);
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 2);
}
