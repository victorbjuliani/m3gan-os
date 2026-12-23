//! O fim da tarefa: o que a conferência diz e o que o Swift recebe.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::Resposta::{Diz, Presa};
use comum::*;
use m3gan_ponte::{Agora, ErroCerebro, TarefaEmAndamento};
use modelo::Falha;
use plano::Tela;
use tokio::time::{sleep, timeout};

const ABRIR: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#;
const ARQUIVAR: &str = r#"{"intencao": "arquivar", "acao": {"clicar": "Arquivar"}, "efeito": {"aparece": "Arquivada"}}"#;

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
        // O limite da escolha é outro, de 0,9, e não entra aqui.
        (Diz(0, 0.79), "sem confirmação", None),
        (Diz(2, 0.99), "sem confirmação", None),
        (
            Resposta::Falha(falha),
            "sem confirmação",
            Some(falha.to_string()),
        ),
    ] {
        let planos = vec![plano(&[ABRIR])];
        let (tarefa, modelo) = tarefa_com("lê a mensagem", planos, None, &[resposta]);
        agir(&tarefa, &com("")).await;
        // Depois do fim, a resposta se repete sem conferir nem planejar de novo.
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
        // O modelo da conferência recebe a fala, os passos provados e a tela que assentou.
        assert!(conferencia.starts_with("fim "), "{conferencia}");
        for parte in [
            r#""tarefa":"lê a mensagem""#,
            r#""intencao":"abrir a mensagem""#,
            r#""texto":"Lida""#,
        ] {
            assert!(conferencia.contains(parte), "{conferencia}");
        }
    }
}

#[tokio::test]
async fn sem_limite_a_tarefa_segue_se_falta_uma_parte_e_nunca_diz_concluido() {
    let planos = vec![plano(&[ABRIR]), plano(&[ARQUIVAR])];
    let fins = [Diz(1, 0.6), Diz(0, 1.0)];
    let (cerebro, modelo) = cerebro_com_limite(planos, None, &fins, None);
    let tarefa = cerebro.nova_tarefa("lê e arquiva".into()).unwrap();
    agir(&tarefa, &com("")).await;
    agir(&tarefa, &com("Lida")).await;
    for _ in 0..2 {
        let agora = seguir(&tarefa, &com("Arquivada")).await;
        assert!(matches!(agora, Agora::SemConfirmacao { motivo: None }));
    }
    assert_eq!(modelo.conferencias.lock().unwrap().len(), 2);
}

#[tokio::test]
async fn se_falta_uma_parte_a_tarefa_segue_com_outro_plano() {
    let planos = vec![plano(&[ABRIR]), plano(&[ARQUIVAR])];
    let fins = [Diz(1, 0.6), Diz(0, 0.9)];
    let (tarefa, modelo) = tarefa_com("lê e arquiva", planos, None, &fins);
    agir(&tarefa, &com("")).await;
    agir(&tarefa, &com("Lida")).await;
    let agora = seguir(&tarefa, &com("Arquivada")).await;
    assert_eq!(nome(&agora), "concluído");
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 2);
    let conferencias = modelo.conferencias.lock().unwrap();
    assert!(!conferencias[0].contains(r#""intencao":"arquivar""#));
    // A segunda conferência tem a prova dos dois planos.
    for passo in ["abrir a mensagem", "arquivar"] {
        assert!(conferencias[1].contains(&format!(r#""intencao":"{passo}""#)));
    }
}

#[tokio::test]
async fn a_tela_que_nao_assenta_nunca_vira_concluido() {
    let planos = vec![plano(&[ABRIR])];
    let (tarefa, modelo) = tarefa_com("lê a mensagem", planos, None, &[Diz(0, 1.0)]);
    agir(&tarefa, &com("")).await;
    // A tela muda até o prazo de 1,5 segundo acabar duas vezes, e o efeito só aparece ali.
    let mut agora = Agora::Esperar;
    for texto in ["Carregando", "Quase", "Lida"] {
        assert_eq!(nome(&agora), "esperar");
        let andamento = tarefa.clone().proximo_ate(com(texto), None).await;
        agora = andamento.unwrap().agora;
        sleep(Duration::from_millis(1600)).await;
    }
    assert_eq!(nome(&agora), "sem confirmação");
    // E a tarefa acabou: a tela parada não traz outra conferência nem outro plano.
    for _ in 0..3 {
        let agora = seguir(&tarefa, &com("Lida")).await;
        assert_eq!(nome(&agora), "sem confirmação");
    }
    assert!(modelo.conferencias.lock().unwrap().is_empty());
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn cancelar_no_meio_da_conferencia_fecha_o_pedido() {
    let planos = vec![plano(&[ABRIR])];
    let (tarefa, mut modelo) = tarefa_com("lê a mensagem", planos, None, &[Presa]);
    agir(&tarefa, &com("")).await;
    // A resposta do plano já foi solta.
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
    assert!(modelo.soltou.try_recv().is_err());
    tarefa.cancelar().unwrap();
    let fim = timeout(PRAZO, espera).await.unwrap().unwrap();
    assert_eq!(fim, ErroCerebro::Cancelado);
    timeout(PRAZO, modelo.soltou.recv()).await.unwrap().unwrap();
}

#[tokio::test]
async fn panico_na_conferencia_chega_como_erro() {
    // Sem resposta para dar, o modelo de mentira entra em pânico.
    let (tarefa, modelo) = tarefa_com("lê a mensagem", vec![plano(&[ABRIR])], None, &[]);
    agir(&tarefa, &com("")).await;
    let erro = loop {
        match tarefa.clone().proximo_ate(com("Lida"), None).await {
            Ok(andamento) => assert_eq!(nome(&andamento.agora), "esperar"),
            Err(erro) => break erro,
        }
    };
    assert_eq!(erro, ErroCerebro::Interno);
    // E a tarefa não segue mais.
    let erro = tarefa.clone().proximo_ate(com("Lida"), None).await.err();
    assert_eq!(erro, Some(ErroCerebro::Interno));
    assert_eq!(modelo.conferencias.lock().unwrap().len(), 1);
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
}
