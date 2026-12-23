//! O uso medido de cada chamada ao modelo.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::*;
use m3gan_ponte::{Agora, DesfechoDaChamada, PapelDaChamada, TarefaEmAndamento};
use modelo::Falha;
use tokio::time::sleep;

use DesfechoDaChamada::{Cancelada, Concluida, Falhou};
use PapelDaChamada::{Conferencia, Escolha, Plano};

const ABRIR: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#;

fn vistos(tarefa: &TarefaEmAndamento) -> Vec<(PapelDaChamada, String, DesfechoDaChamada)> {
    let usos = tarefa.usos().unwrap();
    usos.into_iter()
        .map(|uso| (uso.papel, uso.modelo, uso.desfecho))
        .collect()
}

async fn ate_o_fim(tarefa: &Arc<TarefaEmAndamento>) {
    let com = |texto| {
        let mut tela = tela("Entrada", &["Abrir", "Abrir"], texto);
        tela.elementos[1].detalhe = Some("da Bia".into());
        tela
    };
    let mut texto = "";
    for _ in 0..500 {
        let andamento = tarefa.clone().proximo_ate(com(texto), None).await.unwrap();
        match andamento.agora {
            Agora::OlharDeNovo => {}
            Agora::Esperar => sleep(Duration::from_millis(20)).await,
            Agora::Agir { liberado, .. } => {
                liberado.tirar_se(false).unwrap();
                texto = "Lida";
            }
            _ => return,
        }
    }
    panic!("a tarefa não saiu do lugar");
}

#[tokio::test]
async fn cada_chamada_chega_com_papel_modelo_tokens_e_custo() {
    let fins = [Resposta::Diz(0, 0.9)];
    let planos = vec![plano(&[ABRIR])];
    let (tarefa, _) = tarefa_com("lê", planos, Some((1, 0.95)), &fins);
    assert!(vistos(&tarefa).is_empty());
    ate_o_fim(&tarefa).await;
    assert_eq!(
        vistos(&tarefa),
        [
            (Plano, "m".into(), Concluida),
            (Escolha, "m".into(), Concluida),
            (Conferencia, "fim".into(), Concluida),
        ]
    );
    for uso in tarefa.usos().unwrap() {
        assert_eq!((uso.entrada, uso.saida), (Some(1000), Some(10)));
        assert_eq!((uso.cache_gravado, uso.cache_lido), (Some(200), Some(300)));
        assert_eq!(uso.custo, Some(2030));
        assert!(uso.total > Duration::ZERO);
    }
    // Só o plano chega aos poucos.
    let usos = tarefa.usos().unwrap();
    assert!(usos[0].ate_primeiro_texto.unwrap() <= usos[0].total);
    assert_eq!(usos[1].ate_primeiro_texto, None);
    assert_eq!(usos[2].ate_primeiro_texto, None);
}

#[tokio::test]
async fn a_falha_chega_com_o_texto_dela() {
    let fins = [Resposta::Falha(Falha::SemRede)];
    let (tarefa, _) = tarefa_com("lê", vec![plano(&[ABRIR])], Some((1, 0.95)), &fins);
    ate_o_fim(&tarefa).await;
    let texto = Falha::SemRede.to_string();
    let ultimo = (Conferencia, "fim".into(), Falhou { texto });
    assert_eq!(vistos(&tarefa).last(), Some(&ultimo));
}

#[tokio::test]
async fn a_chamada_cancelada_tambem_aparece() {
    let (tarefa, mut modelo) = tarefa("lê", vec![preso(&[ABRIR])]);
    let entrada = tela("Entrada", &["Abrir"], "");
    let espera = tokio::spawn(tarefa.clone().proximo_ate(entrada, None));
    modelo.comecou.recv().await.unwrap();
    tarefa.cancelar().unwrap();
    let _ = espera.await.unwrap();
    modelo.soltou.recv().await.unwrap();
    for _ in 0..500 {
        if !vistos(&tarefa).is_empty() {
            break;
        }
        sleep(Duration::from_millis(5)).await;
    }
    assert_eq!(vistos(&tarefa), [(Plano, "m".into(), Cancelada)]);
}

#[tokio::test]
async fn cada_tarefa_tem_o_proprio_uso() {
    let planos = vec![plano(&[ABRIR]), plano(&[ABRIR])];
    let fins = [Resposta::Diz(0, 0.9), Resposta::Falha(Falha::SemRede)];
    let (cerebro, _modelo) = cerebro_com(planos, Some((1, 0.95)), &fins);
    let [uma, outra] = ["lê", "abre"].map(|pedido| cerebro.nova_tarefa(pedido.into()).unwrap());
    let ate_a_conferencia = |desfecho| {
        [
            (Plano, "m".into(), Concluida),
            (Escolha, "m".into(), Concluida),
            (Conferencia, "fim".into(), desfecho),
        ]
    };
    ate_o_fim(&uma).await;
    assert_eq!(vistos(&uma), ate_a_conferencia(Concluida));
    assert!(vistos(&outra).is_empty());
    // A segunda também chama o modelo, e a lista da primeira não muda.
    ate_o_fim(&outra).await;
    assert_eq!(vistos(&uma), ate_a_conferencia(Concluida));
    let texto = Falha::SemRede.to_string();
    assert_eq!(vistos(&outra), ate_a_conferencia(Falhou { texto }));
}
