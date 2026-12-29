//! O que cada tarefa e cada comando deixam no registro local.

mod comum;

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, SystemTime};

use comum::Resposta::{Diz, Presa};
use comum::*;
use interacoes::{CanalDaPessoa, Interacao, Meio, Origem, Resultado};
use m3gan_ponte::{
    Agora, Anotacao, ErroCerebro, ErroRegistro, PassoLiberado, Registro, TarefaEmAndamento, Tela,
};
use plano::Elemento;
use tokio::time::{sleep, timeout};

const PASSO: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": 1}}"#;
const ROLAR: &str = r#"{"intencao": "descer", "acao": {"rolar": 3}}"#;
const ENVIAR: &str = r#"{"intencao": "enviar", "acao": {"clicar": 1}}"#;
const FIM: &str = r#"{"fim": "pronto"}"#;

struct Pasta(PathBuf);

impl Pasta {
    /// Com a resposta da pessoa já dada, se houver uma.
    fn nova(guardar: Option<bool>) -> Self {
        static PROXIMA: AtomicU32 = AtomicU32::new(0);
        let numero = PROXIMA.fetch_add(1, Ordering::Relaxed);
        let nome = format!("ponte-registro-{}-{numero}", std::process::id());
        let pasta = std::env::temp_dir().join(nome);
        std::fs::create_dir(&pasta).unwrap();
        let pasta = Self(pasta);
        if let Some(guardar) = guardar {
            pasta.canal().responder(guardar).unwrap();
        }
        pasta
    }

    fn canal(&self) -> CanalDaPessoa {
        CanalDaPessoa::abrir(&self.0).unwrap()
    }

    async fn abrir(&self) -> Result<Arc<Registro>, ErroRegistro> {
        Registro::abrir(self.0.to_str().unwrap().into()).await
    }

    /// O que ficou no arquivo, com o registro já solto.
    fn lido(&self) -> Vec<Interacao> {
        self.canal().listar().unwrap()
    }

    fn sql(&self, sql: &str) {
        let arquivo = self.0.join("interacoes.sqlite3");
        rusqlite::Connection::open(arquivo)
            .unwrap()
            .execute_batch(sql)
            .unwrap();
    }
}

impl Drop for Pasta {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

async fn anotar(pasta: &Pasta) -> Arc<Anotacao> {
    let registro = pasta.abrir().await.unwrap();
    registro.anotar(Meio::Voz, SystemTime::now()).unwrap()
}

/// Uma tarefa anotada, de um cérebro só dela.
async fn anotada(
    pasta: &Pasta,
    pedido: &str,
    decisoes: Vec<Linha>,
    fins: &[Resposta],
) -> (Arc<TarefaEmAndamento>, Modelo) {
    let (cerebro, modelo) = cerebro_com(decisoes, fins, Some(LIMITE_DE_TESTE));
    let anotacao = anotar(pasta).await;
    let tarefa = cerebro.nova_tarefa(pedido.into(), Some(anotacao));
    (tarefa.unwrap(), modelo)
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

async fn liberado(tarefa: &Arc<TarefaEmAndamento>, tela: &Tela) -> Arc<PassoLiberado> {
    match seguir(tarefa, tela).await {
        Agora::Agir { liberado, .. } => liberado,
        outro => panic!("veio {}", nome(&outro)),
    }
}

/// Espera a leitura cancelada acabar. Ela só para depois da máscara.
async fn solta(tarefa: &Arc<TarefaEmAndamento>) {
    while Arc::strong_count(tarefa) > 1 {
        sleep(Duration::from_micros(50)).await;
    }
}

fn entrada(texto: &str) -> Tela {
    tela("Entrada", &["Abrir"], texto)
}

fn apps(lida: &Interacao) -> String {
    serde_json::to_string(&lida.dados.apps).unwrap()
}

/// O texto das telas anteriores fica inteiro na memória, e só nela: o registro não o recebe, nem o que
/// a ponte devolve, e ele some com a tarefa.
#[tokio::test]
async fn o_texto_das_telas_nao_sai_da_memoria() {
    const FLOR: &str = "margarida";
    let pasta = Pasta::nova(Some(true));
    let decisoes = [PASSO, PASSO, FIM].map(diz).into();
    let (tarefa, _modelo) = anotada(&pasta, "abre", decisoes, &[Diz(0, 0.9)]).await;
    let mut devolvido = String::new();
    for tela in [&entrada(""), &entrada(FLOR), &entrada("Lida")] {
        for _ in 0..500 {
            let andamento = tarefa
                .clone()
                .proximo_ate(tela.clone(), None)
                .await
                .unwrap();
            devolvido += &andamento.feitos.join("\n");
            match andamento.agora {
                Agora::OlharDeNovo => {}
                Agora::Esperar => sleep(Duration::from_millis(20)).await,
                Agora::Agir { liberado, passo } => {
                    devolvido += &passo.intencao;
                    liberado.tirar_se(false).unwrap();
                    break;
                }
                Agora::Concluido | Agora::SemConfirmacao { .. } => break,
                outro => panic!("veio {}", nome(&outro)),
            }
        }
    }
    assert!(devolvido.contains("abrir a mensagem") && !devolvido.contains(FLOR));
    let memoria = Arc::downgrade(&tarefa);
    drop(tarefa);
    assert!(memoria.upgrade().is_none());
    assert_eq!(pasta.lido().len(), 1);
    for arquivo in std::fs::read_dir(&pasta.0).unwrap() {
        let bytes = std::fs::read(arquivo.unwrap().path()).unwrap();
        let achou = bytes
            .windows(FLOR.len())
            .any(|parte| parte == FLOR.as_bytes());
        assert!(!achou);
    }
}

#[tokio::test]
async fn a_tarefa_entra_uma_vez_com_o_que_a_ponte_viu() {
    let pasta = Pasta::nova(Some(true));
    let fins = [Diz(0, 0.9)];
    let (cerebro, _modelo) = cerebro_com([PASSO, FIM].map(diz).into(), &fins, Some(0.8));
    let registro = pasta.abrir().await.unwrap();
    let quando = SystemTime::now() - Duration::from_secs(60);
    let anotacao = registro.clone().anotar(Meio::Texto, quando).unwrap();
    let tarefa = cerebro
        .nova_tarefa("lê a mensagem".into(), Some(anotacao))
        .unwrap();
    let passo = liberado(&tarefa, &entrada("")).await;
    passo.tirar_se(false).unwrap();
    // Tirar de novo é erro e não conta outro passo.
    assert!(passo.tirar_se(false).is_err());
    sleep(Duration::from_millis(30)).await;
    let outra = Tela {
        identidade: Some("com.exemplo.Agenda".into()),
        ..entrada("Lida")
    };
    for _ in 0..3 {
        assert_eq!(nome(&seguir(&tarefa, &outra).await), "concluído");
    }
    tarefa.cancelar().unwrap();
    assert_eq!(registro.falhas().unwrap(), 0);
    drop((passo, tarefa, registro));

    let lidos = pasta.lido();
    assert_eq!(lidos.len(), 1);
    let lida = &lidos[0];
    assert_eq!(
        (lida.origem, lida.pedido.as_str()),
        (Origem::Texto, "lê a mensagem")
    );
    assert_eq!(lida.dados.resultado, Resultado::Concluido);
    assert_eq!(lida.dados.passos, 1);
    assert_eq!(apps(lida), r#"["com.apple.mail","com.exemplo.Agenda"]"#);
    // Três chamadas de 2.030 bilionésimos de dólar.
    assert_eq!(lida.dados.custo_em_microdolares, Some(7));
    assert!(lida.dados.leu_de_fora);
    let diferenca = quando.duration_since(lida.dados.quando).unwrap();
    assert!(diferenca < Duration::from_millis(1));
    let duracao = lida.dados.duracao;
    assert!(duracao >= Duration::from_millis(30) && duracao < Duration::from_secs(50));
}

#[tokio::test]
async fn cada_fim_tem_o_seu_resultado() {
    let sem_decisao = ["isto não é uma decisão", "nem isto"].map(diz);
    let no_m3gan = Tela {
        app: "M3gan OS".into(),
        ..entrada("")
    };
    let casos = [
        (
            "lê a mensagem",
            vec![diz(FIM)],
            entrada(""),
            Resultado::SemConfirmacao,
            Some(3),
        ),
        (
            "lê a mensagem",
            sem_decisao.into(),
            entrada(""),
            Resultado::Travou,
            Some(5),
        ),
        (
            "lê a mensagem",
            vec![diz(PASSO)],
            no_m3gan,
            Resultado::Recusado,
            Some(3),
        ),
        // O pedido não chega ao modelo, e o registro guarda só a marca.
        (
            "a minha senha é girassol",
            vec![],
            entrada("oi"),
            Resultado::Recusado,
            Some(0),
        ),
    ];
    for (pedido, decisoes, tela, resultado, custo) in casos {
        let pasta = Pasta::nova(Some(true));
        let (tarefa, _modelo) = anotada(&pasta, pedido, decisoes, &[Diz(2, 0.99)]).await;
        seguir(&tarefa, &tela).await;
        // A tarefa continua guardada: o fim entra na hora.
        let lidos = pasta.lido();
        assert_eq!(lidos.len(), 1, "{pedido}");
        let dados = &lidos[0].dados;
        assert_eq!(dados.resultado, resultado);
        assert_eq!(
            (dados.custo_em_microdolares, dados.passos),
            (custo, 0),
            "{resultado:?}"
        );
        assert_eq!(dados.leu_de_fora, custo != Some(0));
        let marcado = pedido.contains("senha");
        assert_eq!(lidos[0].pedido, if marcado { "[oculto]" } else { pedido });
    }
}

#[tokio::test]
async fn parar_no_passo_que_usa_um_dado_escondido_e_recusa() {
    let pasta = Pasta::nova(Some(true));
    let abrir = r#"{"intencao": "abrir", "acao": {"abrir": "Site [oculto1]"}}"#;
    let (tarefa, _modelo) = anotada(&pasta, "faz isso", vec![diz(abrir)], &[]).await;
    let agora = seguir(&tarefa, &tela("Conta 482913", &["Abrir"], "")).await;
    assert_eq!(nome(&agora), "parar");
    let dados = &pasta.lido()[0].dados;
    assert_eq!((dados.resultado, dados.passos), (Resultado::Recusado, 0));
}

#[tokio::test]
async fn se_falta_uma_parte_a_tarefa_ainda_nao_acabou() {
    let pasta = Pasta::nova(Some(true));
    let decisoes = [PASSO, FIM, ROLAR].map(diz).into();
    let (tarefa, _modelo) = anotada(&pasta, "lê e desce", decisoes, &[Diz(1, 0.9)]).await;
    for texto in ["", "Lida"] {
        let passo = liberado(&tarefa, &entrada(texto)).await;
        passo.tirar_se(false).unwrap();
    }
    tarefa.cancelar().unwrap();
    let lidos = pasta.lido();
    assert_eq!(lidos.len(), 1);
    let dados = &lidos[0].dados;
    assert_eq!((dados.resultado, dados.passos), (Resultado::Parado, 2));
}

#[tokio::test]
async fn acao_feita_sem_efeito_visivel_fica_sem_confirmacao() {
    let pasta = Pasta::nova(Some(true));
    let (tarefa, _modelo) = anotada(&pasta, "lê a mensagem", vec![diz(ENVIAR)], &[]).await;
    let enviar = tela("Entrada", &["Enviar"], "");
    let Agora::Confirmar { pergunta, .. } = seguir(&tarefa, &enviar).await else {
        panic!("não perguntou");
    };
    let com_sim = tarefa.clone().proximo_ate(enviar.clone(), Some(pergunta));
    let Agora::Agir { liberado, .. } = com_sim.await.unwrap().agora else {
        panic!("não liberou");
    };
    liberado.tirar_se(false).unwrap();
    assert_eq!(nome(&seguir(&tarefa, &enviar).await), "parar");
    let dados = &pasta.lido()[0].dados;
    assert_eq!(
        (dados.resultado, dados.passos),
        (Resultado::SemConfirmacao, 1)
    );
}

#[tokio::test]
async fn a_pergunta_de_continuar_nao_e_o_fim() {
    let pasta = Pasta::nova(Some(true));
    let decisoes = [ROLAR; 41].map(diz).into();
    let (tarefa, _modelo) = anotada(&pasta, "desce", decisoes, &[]).await;
    let etapa = |n: usize| entrada(&format!("etapa {n}"));
    for n in 0..40 {
        let passo = liberado(&tarefa, &etapa(n)).await;
        passo.tirar_se(false).unwrap();
    }
    assert_eq!(nome(&seguir(&tarefa, &etapa(40)).await), "continuar");
    // A pessoa diz não.
    tarefa.cancelar().unwrap();
    let lidos = pasta.lido();
    assert_eq!(lidos.len(), 1);
    let dados = &lidos[0].dados;
    assert_eq!((dados.resultado, dados.passos), (Resultado::Parado, 40));
}

#[tokio::test]
async fn a_chamada_cancelada_entra_no_custo() {
    // Presa na decisão e presa na conferência, canceladas pela tarefa e pelo cancelamento dela.
    for (decisoes, passos, custo) in [
        (vec![preso(PASSO)], 0, 3),
        ([PASSO, FIM].map(diz).into(), 1, 7),
    ] {
        for pelo_cancelamento in [false, true] {
            let pasta = Pasta::nova(Some(true));
            let (tarefa, mut modelo) = anotada(&pasta, "lê", decisoes.clone(), &[Presa]).await;
            if passos > 0 {
                let passo = liberado(&tarefa, &entrada("")).await;
                passo.tirar_se(false).unwrap();
            }
            let espera = tokio::spawn({
                let tarefa = tarefa.clone();
                async move {
                    loop {
                        let lida = tarefa.clone().proximo_ate(entrada("Lida"), None);
                        if let Err(erro) = lida.await {
                            return erro;
                        }
                        sleep(Duration::from_millis(5)).await;
                    }
                }
            });
            timeout(PRAZO, modelo.comecou.recv()).await.unwrap();
            // Outra leitura não entra, e não registra no lugar da que está no meio.
            let outra = tarefa.clone().proximo_ate(entrada(""), None).await;
            assert_eq!(outra.err(), Some(ErroCerebro::Ocupada));
            if pelo_cancelamento {
                tarefa.cancelamento().unwrap().cancelar().unwrap();
            } else {
                tarefa.cancelar().unwrap();
            }
            assert_eq!(espera.await.unwrap(), ErroCerebro::Cancelado);
            // A tarefa continua guardada. Quem registra é a chamada, ao ser solta.
            timeout(PRAZO, modelo.soltou.recv()).await.unwrap();
            let lidos = pasta.lido();
            assert_eq!(lidos.len(), 1);
            let dados = &lidos[0].dados;
            assert_eq!((dados.resultado, dados.passos), (Resultado::Parado, passos));
            // A tela pode ter saído antes do cancelamento.
            assert!(dados.leu_de_fora);
            assert_eq!(
                dados.custo_em_microdolares,
                Some(custo),
                "{pelo_cancelamento}"
            );
        }
    }
}

/// Em cada caso a tarefa e o passo continuam guardados, e o arquivo abre mesmo assim.
#[tokio::test]
async fn todo_cancelamento_registra_na_hora() {
    let caso = async |cancelar: fn(&TarefaEmAndamento, &PassoLiberado)| {
        let pasta = Pasta::nova(Some(true));
        let (tarefa, modelo) = anotada(&pasta, "lê", vec![diz(PASSO)], &[]).await;
        let passo = liberado(&tarefa, &entrada("")).await;
        cancelar(&tarefa, &passo);
        assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::Cancelado));
        let depois = tarefa.clone().proximo_ate(entrada("Lida"), None).await;
        assert_eq!(depois.err(), Some(ErroCerebro::Cancelado));
        let lidos = pasta.lido();
        assert_eq!(lidos.len(), 1);
        let dados = &lidos[0].dados;
        assert_eq!((dados.resultado, dados.passos), (Resultado::Parado, 0));
        assert_eq!(dados.custo_em_microdolares, Some(3));
        assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
    };
    caso(|tarefa, _| {
        tarefa.cancelar().unwrap();
        tarefa.cancelar().unwrap();
    })
    .await;
    caso(|tarefa, _| tarefa.cancelamento().unwrap().cancelar().unwrap()).await;
    // A `Task` de quem executa foi cancelada.
    caso(|_, passo| {
        assert_eq!(passo.tirar_se(true).err(), Some(ErroCerebro::Cancelado));
    })
    .await;
}

#[tokio::test]
async fn cancelar_durante_a_mascara_nao_chama_o_modelo() {
    let grande = entrada(&"palavra comum ".repeat(4000));
    let mut tarde = 0;
    for espera in 0..20 {
        let pasta = Pasta::nova(Some(true));
        let (tarefa, modelo) = anotada(&pasta, "lê", vec![diz(PASSO)], &[]).await;
        let chamou = || !modelo.pedidos.lock().unwrap().is_empty();
        let leitura = tokio::spawn(tarefa.clone().proximo_ate(grande.clone(), None));
        sleep(Duration::from_millis(espera)).await;
        tarefa.cancelar().unwrap();
        let ja_tinha_chamado = chamou();
        let _ = leitura.await.unwrap();
        solta(&tarefa).await;
        let dados = &pasta.lido()[0].dados;
        assert_eq!(dados.leu_de_fora, chamou(), "{espera}");
        tarde += u32::from(chamou() && !ja_tinha_chamado);
    }
    // Sobra o instante entre a última conferência e o pedido.
    assert!(tarde <= 5, "{tarde}");
}

/// Quem fecha o app cancela a tarefa e espera isto.
#[tokio::test]
async fn esvaziar_espera_a_tarefa_cancelada_que_ainda_esta_acabando() {
    let pasta = Pasta::nova(Some(true));
    // Só a tentativa de gravar é contada, na hora em que ela acontece.
    // A coluna a mais impede o conserto ao abrir, que tiraria o gatilho, e conta uma falha.
    pasta.sql(
        "ALTER TABLE interacoes ADD COLUMN a_mais TEXT;
         CREATE TRIGGER t BEFORE INSERT ON interacoes BEGIN SELECT RAISE(ABORT, 'cheio'); END",
    );
    let registro = pasta.abrir().await.unwrap();
    let grande = entrada(&"palavra comum ".repeat(4000));
    for vez in 1..=20 {
        let (cerebro, _modelo) = cerebro_com(vec![diz(PASSO)], &[], None);
        let anotacao = if vez % 2 == 0 {
            registro.clone().anotar(Meio::Voz, SystemTime::now())
        } else {
            registro.de_fora().unwrap().anotar(SystemTime::now())
        };
        // Quem fez o pedido ainda a guarda, e isso não pode prender a espera.
        let anotacao = anotacao.unwrap();
        let tarefa = cerebro.nova_tarefa("lê".into(), Some(anotacao.clone()));
        let tarefa = tarefa.unwrap();
        let leitura = tokio::spawn(tarefa.clone().proximo_ate(grande.clone(), None));
        sleep(Duration::from_millis(vez)).await;
        tarefa.cancelar().unwrap();
        tarefa.cancelar().unwrap();
        // Numa máquina rápida, a leitura pode ter acabado antes do cancelamento.
        let _ = leitura.await.unwrap();
        let esvaziou = timeout(PRAZO, registro.clone().esvaziar()).await;
        esvaziou.unwrap().unwrap();
        assert_eq!(registro.falhas(), Ok(1 + vez));
        drop(anotacao);
    }
}

#[tokio::test]
async fn cancelar_durante_a_previa_registra_na_hora() {
    let grande = entrada(&"palavra comum ".repeat(4000));
    for _ in 0..5 {
        let pasta = Pasta::nova(Some(true));
        let (tarefa, _modelo) = anotada(&pasta, "lê", vec![], &[]).await;
        let previa = tokio::spawn(tarefa.clone().previa(grande.clone()));
        sleep(Duration::from_millis(2)).await;
        tarefa.cancelar().unwrap();
        assert_eq!(pasta.lido()[0].dados.resultado, Resultado::Parado);
        let _ = previa.await.unwrap();
    }
}

/// O cancelamento cai em qualquer ponto do começo da chamada. Ou ela não sai, ou o registro tem o
/// custo dela.
#[tokio::test(flavor = "multi_thread")]
async fn cancelar_no_comeco_da_chamada_nao_perde_o_custo() {
    let pasta = Pasta::nova(Some(true));
    let registro = pasta.abrir().await.unwrap();
    let mut com_custo = 0;
    for volta in 0..1000 {
        let (cerebro, _modelo) = cerebro_com(vec![preso(PASSO)], &[], None);
        let anotacao = registro.clone().anotar(Meio::Voz, SystemTime::now());
        let tarefa = cerebro.nova_tarefa("lê".into(), Some(anotacao.unwrap()));
        let tarefa = tarefa.unwrap();
        let espera = tokio::spawn(tarefa.clone().proximo_ate(entrada(""), None));
        let inicio = std::time::Instant::now();
        while inicio.elapsed() < Duration::from_micros(volta * 2) {
            std::hint::spin_loop();
        }
        tarefa.cancelar().unwrap();
        assert_eq!(espera.await.unwrap().err(), Some(ErroCerebro::Cancelado));
        solta(&tarefa).await;
        com_custo += usize::from(!tarefa.usos().unwrap().is_empty());
    }
    drop(registro);
    let lidos = pasta.lido();
    assert_eq!(lidos.len(), 1000);
    let custos = lidos.iter().map(|um| um.dados.custo_em_microdolares);
    assert_eq!(custos.filter(|custo| *custo != Some(0)).count(), com_custo);
}

#[tokio::test]
async fn a_tarefa_largada_ou_quebrada_tambem_entra() {
    let sem_conexao = || Err(modelo::Falha::SemConexao);
    let casos = [
        (vec![], 0, Resultado::Parado, false),
        (vec![diz(PASSO)], 1, Resultado::Parado, true),
        // O modelo falhou, e ninguém tentou de novo. Sem conexão, a tela não saiu do computador.
        (vec![sem_conexao()], 1, Resultado::Travou, false),
        (vec![sem_conexao(), diz(PASSO)], 2, Resultado::Parado, true),
        // A conexão caiu, e a tela pode ter saído.
        (
            vec![Err(modelo::Falha::SemRede)],
            1,
            Resultado::Travou,
            true,
        ),
    ];
    for (decisoes, leituras, resultado, marcou) in casos {
        let pasta = Pasta::nova(Some(true));
        let (tarefa, _modelo) = anotada(&pasta, "lê", decisoes, &[]).await;
        for _ in 0..leituras {
            let _ = tarefa.clone().proximo_ate(entrada(""), None).await;
        }
        drop(tarefa);
        let lidos = pasta.lido();
        assert_eq!(lidos.len(), 1);
        assert_eq!(lidos[0].dados.resultado, resultado, "{leituras}");
        assert_eq!(lidos[0].dados.leu_de_fora, marcou, "{leituras}");
    }

    // O pedido recusado na prévia, que ninguém leva adiante.
    let pasta = Pasta::nova(Some(true));
    let (tarefa, _modelo) = anotada(&pasta, "a minha senha é girassol", vec![], &[]).await;
    tarefa.clone().previa(entrada("")).await.unwrap();
    drop(tarefa);
    assert_eq!(pasta.lido()[0].dados.resultado, Resultado::Recusado);

    // O passo liberado não vale sem a tarefa: ele não entraria no registro.
    let pasta = Pasta::nova(Some(true));
    let (tarefa, _modelo) = anotada(&pasta, "lê", vec![diz(PASSO)], &[]).await;
    let passo = liberado(&tarefa, &entrada("")).await;
    drop(tarefa);
    assert_eq!(passo.tirar_se(false).err(), Some(ErroCerebro::PassoVencido));

    // Sem decisão para dar, o modelo de mentira entra em pânico. A tarefa continua guardada.
    let pasta = Pasta::nova(Some(true));
    let (tarefa, _modelo) = anotada(&pasta, "lê", vec![], &[]).await;
    let quebrou = tarefa.clone().proximo_ate(entrada(""), None).await;
    assert_eq!(quebrou.err(), Some(ErroCerebro::Interno));
    assert_eq!(pasta.lido()[0].dados.resultado, Resultado::Travou);

    // A leitura solta no meio, sem cancelar.
    let pasta = Pasta::nova(Some(true));
    let (tarefa, mut modelo) = anotada(&pasta, "lê", vec![preso(PASSO)], &[]).await;
    let leitura = tokio::spawn(tarefa.clone().proximo_ate(entrada(""), None));
    timeout(PRAZO, modelo.comecou.recv()).await.unwrap();
    leitura.abort();
    timeout(PRAZO, modelo.soltou.recv()).await.unwrap();
    drop(tarefa);
    let dados = &pasta.lido()[0].dados;
    assert_eq!(
        (dados.resultado, dados.custo_em_microdolares),
        (Resultado::Parado, Some(3))
    );
}

/// O passo de uma tarefa já registrada sumiria do registro.
#[tokio::test]
async fn depois_de_parar_a_tarefa_nao_segue() {
    let pasta = Pasta::nova(Some(true));
    let decisoes = vec![diz(PASSO), diz(PASSO)];
    let (tarefa, modelo) = anotada(&pasta, "lê a mensagem", decisoes, &[]).await;
    let no_m3gan = Tela {
        app: "M3gan OS".into(),
        ..entrada("")
    };
    let mut textos = vec![];
    for tela in [&no_m3gan, &entrada(""), &entrada("Lida")] {
        match seguir(&tarefa, tela).await {
            Agora::Parar { texto } => textos.push(texto),
            outro => panic!("veio {}", nome(&outro)),
        }
    }
    assert_eq!((&textos[0], &textos[0]), (&textos[1], &textos[2]));
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
    assert_eq!(pasta.lido()[0].dados.resultado, Resultado::Recusado);
}

#[tokio::test]
async fn a_marca_de_fora_diz_se_alguma_tela_foi_ao_modelo() {
    let cofre = Tela {
        app: "1Password".into(),
        ..entrada("Oi")
    };
    let casos = [
        // Só o título e o nome de um botão. Quem fez a página escolhe os dois.
        (entrada(""), 1, true),
        (entrada("Oi"), 1, true),
        (cofre, 0, false),
    ];
    for (tela, chamadas, esperado) in casos {
        let pasta = Pasta::nova(Some(true));
        let (tarefa, modelo) = anotada(&pasta, "lê", vec![diz(PASSO)], &[]).await;
        tarefa.clone().proximo_ate(tela, None).await.unwrap();
        assert_eq!(modelo.pedidos.lock().unwrap().len(), chamadas);
        drop(tarefa);
        let lida = &pasta.lido()[0];
        assert_eq!(lida.dados.leu_de_fora, esperado);
        // O app da tela recusada não foi usado.
        assert_eq!(apps(lida).contains("com.apple.mail"), esperado);
    }
}

#[tokio::test]
async fn o_comando_simples_entra_com_custo_zero() {
    let pasta = Pasta::nova(Some(true));
    for (app, feito) in [
        (Some("com.microsoft.Outlook"), true),
        // Um título de documento não passa por identificador.
        (Some("Contrato da Marina.docx"), false),
        (None, true),
    ] {
        let anotacao = anotar(&pasta).await;
        let comando = |pedido: &str| anotacao.comando(pedido.into(), app.map(Into::into), feito);
        comando("abre o Outlook").unwrap();
        // Uma anotação é de um pedido só.
        comando("outra vez").unwrap();
    }
    let mut lidos = pasta.lido();
    lidos.reverse();
    let resumo: Vec<_> = lidos
        .iter()
        .map(|um| (apps(um), um.dados.resultado))
        .collect();
    assert_eq!(
        resumo,
        [
            (
                r#"["com.microsoft.Outlook"]"#.into(),
                Resultado::SemConfirmacao
            ),
            ("[]".into(), Resultado::Travou),
            ("[]".into(), Resultado::SemConfirmacao),
        ]
    );
    for um in &lidos {
        assert_eq!(
            (um.origem, um.pedido.as_str()),
            (Origem::Voz, "abre o Outlook")
        );
        assert_eq!(um.dados.custo_em_microdolares, Some(0));
        assert_eq!(
            um.dados.passos,
            u32::from(um.dados.resultado != Resultado::Travou)
        );
        assert!(!um.dados.leu_de_fora);
    }
}

#[tokio::test]
async fn outro_programa_so_anota_e_a_origem_e_sempre_dele() {
    let pasta = Pasta::nova(Some(true));
    let registro = pasta.abrir().await.unwrap();
    let de_fora = registro.de_fora().unwrap();
    let anotar = || de_fora.anotar(SystemTime::now()).unwrap();
    anotar().comando("desce".into(), None, true).unwrap();
    let (cerebro, _modelo) = cerebro_com(vec![], &[], None);
    let tarefa = cerebro.nova_tarefa("lê".into(), Some(anotar())).unwrap();
    tarefa.cancelar().unwrap();
    drop((tarefa, registro));
    // Com o registro fechado, o que vier depois se perde, sem derrubar ninguém.
    anotar().comando("tarde demais".into(), None, true).unwrap();
    let lidos = pasta.lido();
    let pedidos: Vec<_> = lidos.iter().map(|um| um.pedido.as_str()).collect();
    assert_eq!(pedidos, ["lê", "desce"]);
    assert!(lidos.iter().all(|um| um.origem == Origem::OutroPrograma));
}

#[tokio::test]
async fn nada_entra_antes_da_resposta_nem_do_que_foi_pedido_antes_dela() {
    for guardar in [None, Some(false)] {
        let pasta = Pasta::nova(guardar);
        let (tarefa, _modelo) = anotada(&pasta, "girassol", vec![diz(PASSO)], &[]).await;
        let _ = tarefa.clone().proximo_ate(entrada(""), None).await;
        drop(tarefa);
        anotar(&pasta)
            .await
            .comando("girassol".into(), None, true)
            .unwrap();
        assert!(pasta.lido().is_empty());
    }
}

/// Cada frase daqui aparece na tela, no que o modelo escreveu ou no que a assistente digitou.
#[tokio::test]
async fn nenhum_texto_da_tela_nem_da_assistente_chega_ao_arquivo() {
    let pasta = Pasta::nova(Some(true));
    let escrever =
        r#"{"intencao": "escrever cravo", "acao": {"escrever": {"item": 2, "texto": "lavanda"}}}"#;
    let decisoes = vec![diz(escrever), diz(r#"{"fim": "hortelã"}"#)];
    let (tarefa, _modelo) = anotada(&pasta, "responde a mensagem", decisoes, &[Diz(0, 0.9)]).await;
    let com = |texto: &str, escrito: &str| {
        let mut lida = tela("Janela magnólia", &["Botão begônia"], texto);
        lida.app = "App azaleia".into();
        lida.elementos.push(Elemento {
            numero: 2,
            papel: "campo".into(),
            nome: escrito.into(),
            detalhe: Some("Rótulo camélia".into()),
        });
        lida
    };
    let agora = seguir(&tarefa, &com("Texto girassol", "")).await;
    let liberado = match agora {
        Agora::Agir { liberado, .. } => liberado,
        outro => panic!("veio {}", nome(&outro)),
    };
    liberado.tirar_se(false).unwrap();
    seguir(&tarefa, &com("Texto girassol e tulipa", "lavanda")).await;
    drop((liberado, tarefa));

    let exportado = pasta.canal().exportar().unwrap();
    assert!(exportado.contains("responde a mensagem"));
    let mut bytes = exportado.into_bytes();
    for arquivo in std::fs::read_dir(&pasta.0).unwrap() {
        bytes.extend(std::fs::read(arquivo.unwrap().path()).unwrap());
    }
    let tudo = String::from_utf8_lossy(&bytes);
    for frase in [
        "magnólia",
        "begônia",
        "azaleia",
        "camélia",
        "girassol",
        "tulipa",
        "cravo",
        "lavanda",
        "hortelã",
    ] {
        assert!(!tudo.contains(frase), "{frase}");
    }
}

#[tokio::test]
async fn abrir_nao_espera_o_disco_na_thread_de_quem_chama() {
    let pasta = Pasta::nova(Some(true));
    let _aberto = pasta.abrir().await.unwrap();
    // Com o arquivo em uso, a segunda abertura espera um segundo. A primeira volta dela não.
    tokio::select! {
        biased;
        _ = pasta.abrir() => panic!("esperou o disco"),
        _ = std::future::ready(()) => {}
    }
}

#[tokio::test]
async fn o_registro_que_nao_abre_diz_por_que() {
    let pasta = Pasta::nova(Some(true));
    let aberto = pasta.abrir().await.unwrap();
    assert_eq!(pasta.abrir().await.err(), Some(ErroRegistro::SemAcesso));
    drop(aberto);
    drop(pasta.abrir().await.unwrap());
    pasta.sql("PRAGMA user_version = 99");
    assert_eq!(
        pasta.abrir().await.err(),
        Some(ErroRegistro::VersaoMaisNova)
    );
    let recomecar = || Registro::recomecar(pasta.0.to_str().unwrap().into());
    assert_eq!(recomecar().await.err(), Some(ErroRegistro::VersaoMaisNova));
    // Um arquivo que já não é um registro.
    let arquivo = pasta.0.join("interacoes.sqlite3");
    std::fs::write(&arquivo, [b'x'; 8192]).unwrap();
    assert_eq!(pasta.abrir().await.err(), Some(ErroRegistro::Danificado));
    drop(recomecar().await.unwrap());
    assert_eq!(recomecar().await.err(), Some(ErroRegistro::Mudou));
    let sem_pasta = Registro::abrir("/nao/existe".into()).await;
    assert_eq!(sem_pasta.err(), Some(ErroRegistro::SemAcesso));
}

#[tokio::test]
async fn as_falhas_de_gravacao_sao_contadas() {
    let pasta = Pasta::nova(Some(true));
    // A coluna a mais impede o conserto ao abrir, que tiraria o gatilho, e conta uma falha.
    pasta.sql(
        "ALTER TABLE interacoes ADD COLUMN a_mais TEXT;
         CREATE TRIGGER t BEFORE INSERT ON interacoes BEGIN SELECT RAISE(ABORT, 'cheio'); END",
    );
    let registro = pasta.abrir().await.unwrap();
    assert_eq!(registro.falhas().unwrap(), 1);
    let anotacao = registro
        .clone()
        .anotar(Meio::Voz, SystemTime::now())
        .unwrap();
    anotacao.comando("desce".into(), None, true).unwrap();
    for _ in 0..500 {
        if registro.falhas().unwrap() == 2 {
            return;
        }
        sleep(Duration::from_millis(10)).await;
    }
    panic!("a falha não foi contada");
}
