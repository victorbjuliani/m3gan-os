use std::collections::HashMap;
use std::future::pending;
use std::pin::pin;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::task::{Context, Poll, Waker};
use std::thread;
use std::time::{Duration, Instant};

use m3gan_ponte::{Cancelamento, Cerebro, ConfiguracaoDoCerebro, ErroCerebro};
use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa,
};
use tokio::net::{TcpListener, TcpStream};
use tokio::runtime::{Handle, Id};
use tokio::sync::Notify;
use tokio::time::timeout;

const HAIKU: &str = "claude-haiku-5-5";
const SONNET: &str = "claude-sonnet-5-6";
const CHAVE: &str = "sk-inventada-1234567890";
const PRAZO: Duration = Duration::from_secs(5);

fn configuracao(limite: Option<f64>) -> ConfiguracaoDoCerebro {
    ConfiguracaoDoCerebro {
        modelo_do_plano: HAIKU.into(),
        modelo_da_escolha: HAIKU.into(),
        limites: limite
            .map(|limite| (HAIKU.into(), limite))
            .into_iter()
            .collect(),
        modelo_da_conferencia: HAIKU.into(),
        // Valor de teste. Nenhum limite da conferência foi aprovado.
        limite_da_conferencia: Some(0.9),
    }
}

#[derive(Clone, Copy)]
enum Preparo {
    Responder,
    /// Só responde depois do aviso do teste.
    ResponderDepois,
    Falhar,
    /// Usa o relógio e a rede do runtime, como o provedor de verdade, sem sair do computador.
    UsarRede,
    Prender,
    /// Ocupa a thread até o teste liberar, como uma conta demorada.
    Ocupar,
    Panico,
}

/// Avisa quando um pedido começa, com o runtime em que ele roda, e quando é solto.
struct Falso {
    /// Os modelos perguntados, na ordem.
    fichas: Arc<Mutex<Vec<String>>>,
    preparo: Preparo,
    aviso: Arc<Notify>,
    livre: Arc<AtomicBool>,
    comecou: Mutex<mpsc::Sender<(Id, Option<String>)>>,
    soltou: Mutex<mpsc::Sender<()>>,
}

struct Solto(mpsc::Sender<()>);

impl Drop for Solto {
    fn drop(&mut self) {
        let _ = self.0.send(());
    }
}

struct Cena {
    cerebro: Arc<Cerebro>,
    aviso: Arc<Notify>,
    livre: Arc<AtomicBool>,
    comecou: Comecos,
    soltou: mpsc::Receiver<()>,
}

type Comecos = mpsc::Receiver<(Id, Option<String>)>;

fn falso(preparo: Preparo) -> (Falso, Comecos, mpsc::Receiver<()>) {
    let (comecou, comecos) = mpsc::channel();
    let (soltou, soltos) = mpsc::channel();
    let falso = Falso {
        fichas: Arc::default(),
        preparo,
        aviso: Arc::default(),
        livre: Arc::default(),
        comecou: comecou.into(),
        soltou: soltou.into(),
    };
    (falso, comecos, soltos)
}

fn cena(preparo: Preparo) -> Cena {
    let (falso, comecou, soltou) = falso(preparo);
    Cena {
        aviso: falso.aviso.clone(),
        livre: falso.livre.clone(),
        cerebro: Cerebro::com(vec![Arc::new(falso)], configuracao(Some(0.9))).unwrap(),
        comecou,
        soltou,
    }
}

impl Provedor for Falso {
    fn nome(&self) -> &'static str {
        "claude"
    }

    fn ficha(&self, modelo: &str) -> Option<Ficha> {
        self.fichas.lock().unwrap().push(modelo.into());
        let normal = Tarifa {
            entrada: 0,
            cache_gravado: 0,
            cache_lido: 0,
            saida: 0,
        };
        let preco = Preco {
            normal,
            longo: None,
        };
        Some(Ficha {
            desliga_raciocinio: true,
            preco,
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        Box::pin(async {
            let _solto = Solto(self.soltou.lock().unwrap().clone());
            let thread = thread::current().name().map(Into::into);
            let comecou = self.comecou.lock().unwrap().clone();
            comecou.send((Handle::current().id(), thread)).unwrap();
            match self.preparo {
                Preparo::Responder => Ok(()),
                Preparo::ResponderDepois => {
                    self.aviso.notified().await;
                    Ok(())
                }
                Preparo::Falhar => Err(Falha::ChaveInvalida),
                Preparo::UsarRede => {
                    tokio::time::sleep(Duration::from_millis(1)).await;
                    let servidor = TcpListener::bind("127.0.0.1:0").await.unwrap();
                    TcpStream::connect(servidor.local_addr().unwrap())
                        .await
                        .unwrap();
                    Ok(())
                }
                Preparo::Prender => pending().await,
                Preparo::Ocupar => {
                    let inicio = Instant::now();
                    while !self.livre.load(Ordering::SeqCst) && inicio.elapsed() < PRAZO {
                        thread::sleep(Duration::from_millis(1));
                    }
                    Ok(())
                }
                Preparo::Panico => panic!("falha proposital"),
            }
        })
    }

    fn planejar<'a>(&'a self, _: &'a str, _: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        unreachable!("nenhum teste daqui planeja")
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        unreachable!("nenhum teste daqui escolhe")
    }
}

#[tokio::test]
async fn liga_com_o_claude_sem_usar_a_rede() {
    Cerebro::ligar(CHAVE.into(), configuracao(Some(0.9)))
        .await
        .unwrap();
}

#[test]
fn ligar_nao_ocupa_a_thread_de_quem_chama() {
    // Uma máquina parada bem na hora pode terminar antes da primeira consulta, mas não sempre.
    let pendente = (0..20).any(|_| {
        let mut ligar = pin!(Cerebro::ligar(CHAVE.into(), configuracao(Some(0.9))));
        let mut contexto = Context::from_waker(Waker::noop());
        ligar.as_mut().poll(&mut contexto).is_pending()
    });
    assert!(pendente);
}

#[tokio::test]
async fn limite_que_falta_ou_nao_serve_e_recusado_ao_ligar() {
    let outro = HashMap::from([(SONNET.to_string(), 0.9)]);
    let mut casos: Vec<_> = [None, Some(0.0), Some(-0.1), Some(1.01), Some(f64::NAN)]
        .map(configuracao)
        .into();
    casos.push(ConfiguracaoDoCerebro {
        limites: outro,
        ..configuracao(None)
    });
    for caso in casos {
        let limites = format!("{:?}", caso.limites);
        let erro = Cerebro::ligar(CHAVE.into(), caso).await.err().unwrap();
        let modelo = HAIKU.into();
        assert_eq!(erro, ErroCerebro::SemLimite { modelo }, "{limites}");
        let texto = "O modelo claude-haiku-5-5 está sem um limite de confiança entre 0 e 1 na configuração.";
        assert_eq!(erro.to_string(), texto);
    }
    for limite in [0.01, 1.0] {
        Cerebro::ligar(CHAVE.into(), configuracao(Some(limite)))
            .await
            .unwrap();
    }
}

#[tokio::test]
async fn cada_papel_usa_o_modelo_da_configuracao() {
    // O Sonnet sempre raciocina: serve para o plano e não para a escolha.
    let no_plano = |limites: &[&str]| ConfiguracaoDoCerebro {
        modelo_do_plano: SONNET.into(),
        modelo_da_escolha: HAIKU.into(),
        limites: limites
            .iter()
            .map(|modelo| (modelo.to_string(), 0.9))
            .collect(),
        ..configuracao(None)
    };
    let (falso, _comecos, _soltos) = falso(Preparo::Responder);
    let pedidos = falso.fichas.clone();
    Cerebro::com(vec![Arc::new(falso)], no_plano(&[HAIKU])).unwrap();
    assert_eq!(pedidos.lock().unwrap()[..2], [SONNET, HAIKU]);

    // Só o de quem escolhe precisa de limite.
    Cerebro::ligar(CHAVE.into(), no_plano(&[HAIKU]))
        .await
        .unwrap();
    let erro = Cerebro::ligar(CHAVE.into(), no_plano(&[SONNET])).await;
    let modelo = HAIKU.into();
    assert_eq!(erro.err(), Some(ErroCerebro::SemLimite { modelo }));

    let na_escolha = ConfiguracaoDoCerebro {
        modelo_do_plano: HAIKU.into(),
        modelo_da_escolha: SONNET.into(),
        ..no_plano(&[SONNET, HAIKU])
    };
    let erro = Cerebro::ligar(CHAVE.into(), na_escolha).await;
    assert_eq!(erro.err(), Some(Falha::Configuracao.into()));
}

#[tokio::test]
async fn a_conferencia_do_fim_exige_o_modelo_e_recusa_limite_invalido() {
    let com = |modelo: &str, limite: Option<f64>| ConfiguracaoDoCerebro {
        modelo_da_conferencia: modelo.into(),
        limite_da_conferencia: limite,
        ..configuracao(Some(0.9))
    };
    for limite in [0.0, -1.0, 0.5, 1.01, f64::NAN] {
        let erro = Cerebro::ligar(CHAVE.into(), com(HAIKU, Some(limite))).await;
        let erro = erro.err().unwrap();
        let modelo = HAIKU.into();
        assert_eq!(
            erro,
            ErroCerebro::LimiteDoFimInvalido { modelo },
            "{limite}"
        );
        let texto = "O limite do modelo claude-haiku-5-5 para conferir o fim precisa ser maior que 0,5 e no máximo 1.";
        assert_eq!(erro.to_string(), texto);
    }
    for limite in [None, Some(0.51), Some(1.0)] {
        Cerebro::ligar(CHAVE.into(), com(HAIKU, limite))
            .await
            .unwrap();
    }
    // Sem modelo, ou com um que sempre raciocina.
    for (modelo, limite) in [
        ("", None),
        ("", Some(0.9)),
        (SONNET, None),
        (SONNET, Some(0.9)),
    ] {
        let erro = Cerebro::ligar(CHAVE.into(), com(modelo, limite)).await;
        assert_eq!(erro.err(), Some(Falha::Configuracao.into()), "{modelo}");
    }
}

#[tokio::test]
async fn a_chave_nao_aparece_no_erro() {
    for chave in [
        "",
        "  ",
        "sk-inventada com espaço",
        "sk-inventada\nx",
        "sk-inventação",
    ] {
        let erro = Cerebro::ligar(chave.into(), configuracao(Some(0.9)))
            .await
            .err()
            .unwrap();
        assert_eq!(erro, ErroCerebro::from(Falha::ChaveInvalida), "{chave:?}");
        for texto in [erro.to_string(), format!("{erro:?}")] {
            assert!(!texto.contains("inventa"), "{texto}");
        }
    }
}

#[tokio::test]
async fn preparar_responde_e_a_falha_chega_com_o_texto_dela() {
    for (preparo, esperado) in [
        (Preparo::Responder, Ok(())),
        (Preparo::UsarRede, Ok(())),
        (
            Preparo::Falhar,
            Err(ErroCerebro::from(Falha::ChaveInvalida)),
        ),
        (Preparo::Panico, Err(ErroCerebro::Interno)),
    ] {
        let cena = cena(preparo);
        let nunca = Cancelamento::new().unwrap();
        assert_eq!(cena.cerebro.preparar_ate(nunca).await, esperado);
    }
    let falha = ErroCerebro::from(Falha::ChaveInvalida).to_string();
    assert_eq!(falha, Falha::ChaveInvalida.to_string());
}

#[tokio::test]
async fn cancelar_solta_o_pedido_em_andamento() {
    let cena = cena(Preparo::Prender);
    let cancelamento = Cancelamento::new().unwrap();
    let (cerebro, copia) = (cena.cerebro.clone(), cancelamento.clone());
    let espera = tokio::spawn(async move { cerebro.preparar_ate(copia).await });
    tokio::task::yield_now().await;
    cena.comecou.recv_timeout(PRAZO).unwrap();
    assert!(cena.soltou.try_recv().is_err());
    cancelamento.cancelar().unwrap();
    let fim = timeout(PRAZO, espera).await.unwrap().unwrap();
    assert_eq!(fim, Err(ErroCerebro::Cancelado));
    cena.soltou.recv_timeout(PRAZO).unwrap();
}

#[tokio::test]
async fn o_que_ja_foi_cancelado_nao_responde_nem_abre_pedido() {
    let cena = cena(Preparo::Responder);
    let cancelamento = Cancelamento::new().unwrap();
    cancelamento.cancelar().unwrap();
    for _ in 0..1000 {
        let fim = cena.cerebro.preparar_ate(cancelamento.clone()).await;
        assert_eq!(fim, Err(ErroCerebro::Cancelado));
    }
    thread::sleep(Duration::from_millis(50));
    assert!(cena.comecou.try_recv().is_err(), "abriu um pedido");
}

#[test]
fn o_cancelamento_ganha_da_resposta_que_chegou_junto() {
    // Sem a ordem certa, a resposta ganharia em metade das vezes.
    for _ in 0..20 {
        let cena = cena(Preparo::ResponderDepois);
        let cancelamento = Cancelamento::new().unwrap();
        let mut preparar = pin!(cena.cerebro.preparar_ate(cancelamento.clone()));
        let mut contexto = Context::from_waker(Waker::noop());
        assert!(preparar.as_mut().poll(&mut contexto).is_pending());
        cena.aviso.notify_one();
        cena.soltou.recv_timeout(PRAZO).unwrap();
        // Dá tempo de o runtime guardar a resposta, que ninguém leu ainda.
        thread::sleep(Duration::from_millis(20));
        cancelamento.cancelar().unwrap();
        let fim = preparar.as_mut().poll(&mut contexto);
        assert_eq!(fim, Poll::Ready(Err(ErroCerebro::Cancelado)));
    }
}

#[test]
fn soltar_o_futuro_tambem_solta_o_pedido() {
    let cena = cena(Preparo::Prender);
    {
        let nunca = Cancelamento::new().unwrap();
        let mut preparar = pin!(cena.cerebro.preparar_ate(nunca));
        let mut contexto = Context::from_waker(Waker::noop());
        assert!(preparar.as_mut().poll(&mut contexto).is_pending());
        cena.comecou.recv_timeout(PRAZO).unwrap();
    }
    cena.soltou.recv_timeout(PRAZO).unwrap();
}

/// Mesmo com outro runtime em volta, como o deste teste.
#[tokio::test]
async fn quem_chama_nao_espera_e_tudo_roda_no_mesmo_runtime() {
    let mut runtimes = Vec::new();
    for _ in 0..2 {
        let cena = cena(Preparo::Ocupar);
        let nunca = Cancelamento::new().unwrap();
        let mut preparar = pin!(cena.cerebro.preparar_ate(nunca));
        let mut contexto = Context::from_waker(Waker::noop());
        assert!(preparar.as_mut().poll(&mut contexto).is_pending());
        assert!(cena.soltou.try_recv().is_err(), "esperou o pedido acabar");
        cena.livre.store(true, Ordering::SeqCst);
        let (runtime, thread) = cena.comecou.recv_timeout(PRAZO).unwrap();
        assert_eq!(thread.as_deref(), Some("m3gan-cerebro"));
        runtimes.push(runtime);
    }
    assert_eq!(runtimes[0], runtimes[1]);
}
