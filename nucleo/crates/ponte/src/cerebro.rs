//! O cérebro ligado: a chave, os modelos e o lugar onde as chamadas de rede rodam.

use std::io;
use std::sync::{Arc, LazyLock};

use modelo::{Chave, Claude, Falha, Medidor, ModeloEscolhido, Provedor};
use plano::{Condutor, ConfiguracaoDaConducao, Prazos};
use risco::Conferencia;
use tokio::runtime::{Builder, Runtime};
use tokio::sync::watch;
use tokio::task::JoinSet;

use crate::mascara::RegrasComMascara;
use crate::uso::Usos;

pub(crate) const THREADS: &str = "m3gan-cerebro";

/// Um só para o app inteiro. As threads dele esperam a rede no lugar da thread da tela.
pub(crate) static RUNTIME: LazyLock<io::Result<Runtime>> = LazyLock::new(|| {
    let mut construtor = Builder::new_multi_thread();
    construtor.worker_threads(2).thread_name(THREADS);
    construtor.enable_all().build()
});

/// Nenhuma traz a chave, o pedido nem o que o provedor respondeu.
#[derive(Clone, Debug, PartialEq, Eq, thiserror::Error, uniffi::Error)]
#[uniffi::export(Display)]
pub enum ErroCerebro {
    #[error(
        "O limite do modelo {modelo} para conferir o fim precisa ser maior que 0,5 e no máximo 1."
    )]
    LimiteDoFimInvalido { modelo: String },
    /// O texto é o que a pessoa lê.
    #[error("{texto}")]
    Modelo { texto: String },
    #[error("O pedido foi cancelado.")]
    Cancelado,
    #[error("A tarefa ainda está respondendo à leitura anterior.")]
    Ocupada,
    #[error("Este passo já foi executado ou a tela foi lida de novo depois dele.")]
    PassoVencido,
    #[error("Algo deu errado dentro da assistente. Tente de novo.")]
    Interno,
}

impl From<Falha> for ErroCerebro {
    fn from(falha: Falha) -> Self {
        let texto = falha.to_string();
        Self::Modelo { texto }
    }
}

/// Os modelos do Claude em cada papel.
#[derive(Clone, Debug, uniffi::Record)]
pub struct ConfiguracaoDoCerebro {
    /// Quem decide a próxima ação, a cada tela.
    pub modelo_da_decisao: String,
    /// Quem confere se a tarefa terminou.
    pub modelo_da_conferencia: String,
    /// A menor confiança aceita para dizer "concluído", acima de 0,5. Vazio, a tarefa nunca termina
    /// como `Concluido`. É o que o app usa até a issue 114 aprovar um valor.
    pub limite_da_conferencia: Option<f64>,
}

/// Quantas ações a tarefa faz antes de perguntar à pessoa se continua.
const PASSOS: u32 = 40;

/// Cancela um pedido em andamento. Vale para um pedido só, e não tem volta.
#[derive(uniffi::Object)]
pub struct Cancelamento {
    aviso: watch::Sender<bool>,
    depois: Box<dyn Fn() + Send + Sync>,
}

impl Cancelamento {
    /// `depois` roda a cada cancelamento, já com ele marcado.
    pub(crate) fn com(depois: impl Fn() + Send + Sync + 'static) -> Arc<Self> {
        let depois = Box::new(depois);
        let aviso = watch::Sender::new(false);
        Arc::new(Self { aviso, depois })
    }
}

#[uniffi::export]
impl Cancelamento {
    #[uniffi::constructor]
    pub fn new() -> Result<Arc<Self>, ErroCerebro> {
        Ok(Self::com(|| {}))
    }

    pub fn cancelar(&self) -> Result<(), ErroCerebro> {
        self.aviso.send_replace(true);
        (self.depois)();
        Ok(())
    }

    pub fn cancelado(&self) -> Result<bool, ErroCerebro> {
        Ok(*self.aviso.borrow())
    }
}

/// Roda `pedido` fora da thread de quem chama. Cancelar, ou soltar este futuro, solta o pedido,
/// o que fecha a conexão com o provedor. Um pânico vira erro.
pub(crate) async fn fora_da_tela<T: Send + 'static>(
    cancelamento: &Cancelamento,
    pedido: impl Future<Output = Result<T, ErroCerebro>> + Send + 'static,
) -> Result<T, ErroCerebro> {
    // Sem isto, o pedido poderia começar antes de ser solto.
    if cancelamento.cancelado()? {
        return Err(ErroCerebro::Cancelado);
    }
    let runtime = RUNTIME.as_ref().map_err(|_| ErroCerebro::Interno)?;
    let mut cancelado = cancelamento.aviso.subscribe();
    let mut tarefas = JoinSet::new();
    tarefas.spawn_on(pedido, runtime.handle());
    tokio::select! {
        biased;
        _ = cancelado.wait_for(|cancelado| *cancelado) => Err(ErroCerebro::Cancelado),
        fim = tarefas.join_next() => fim.and_then(Result::ok).unwrap_or(Err(ErroCerebro::Interno)),
    }
}

/// A ligação com os modelos. A chave fica dentro dela, só na memória.
#[derive(uniffi::Object)]
pub struct Cerebro {
    provedores: Vec<Arc<dyn Provedor>>,
    conducao: ConfiguracaoDaConducao,
    conferencia: risco::Configuracao,
}

#[uniffi::export]
impl Cerebro {
    /// Não usa a rede, e por isso cancelar a `Task` não o interrompe. Configuração que não serve
    /// é recusada aqui, e não no meio da tarefa.
    #[uniffi::constructor]
    pub async fn ligar(
        chave: String,
        configuracao: ConfiguracaoDoCerebro,
    ) -> Result<Arc<Self>, ErroCerebro> {
        let ligar = async move {
            let claude = Claude::novo(&Chave::nova(&chave)?)?;
            Self::com(vec![Arc::new(claude)], configuracao)
        };
        fora_da_tela(&*Cancelamento::new()?, ligar).await
    }

    /// Abre a conexão e confere a chave, sem custo. Chame quando a pessoa começar a falar. No
    /// Swift, use `preparar()`, que cancela junto com a `Task`.
    pub async fn preparar_ate(&self, cancelamento: Arc<Cancelamento>) -> Result<(), ErroCerebro> {
        let condutor = self.condutor(Usos::default().medidor(false))?;
        let preparar = async move { Ok(condutor.preparar().await?) };
        fora_da_tela(&cancelamento, preparar).await
    }
}

impl Cerebro {
    pub fn com(
        provedores: Vec<Arc<dyn Provedor>>,
        configuracao: ConfiguracaoDoCerebro,
    ) -> Result<Arc<Self>, ErroCerebro> {
        let ConfiguracaoDoCerebro {
            modelo_da_decisao,
            modelo_da_conferencia,
            limite_da_conferencia,
        } = configuracao;
        let conferencia = risco::Configuracao {
            modelo: modelo_da_conferencia,
            limite: limite_da_conferencia,
        };
        let valido = |limite: f64| limite > 0.5 && limite <= 1.0;
        if !conferencia.limite.is_none_or(valido) {
            let modelo = conferencia.modelo;
            return Err(ErroCerebro::LimiteDoFimInvalido { modelo });
        }
        let conducao = ConfiguracaoDaConducao {
            modelo: ModeloEscolhido {
                provedor: "claude".into(),
                modelo: modelo_da_decisao,
            },
            prazos: Prazos::default(),
            passos: PASSOS,
        };
        let cerebro = Self {
            provedores,
            conducao,
            conferencia,
        };
        cerebro.condutor(Usos::default().medidor(false))?;
        cerebro.conferencia(Usos::default().medidor(true))?;
        Ok(Arc::new(cerebro))
    }

    /// Um novo para cada tarefa, com o medidor dela. A conexão é a mesma.
    pub(crate) fn condutor(&self, medidor: Medidor) -> Result<Condutor, ErroCerebro> {
        let regras = Arc::new(RegrasComMascara::default());
        let conducao = self.conducao.clone();
        Ok(Condutor::ligar(
            conducao,
            &self.provedores,
            medidor,
            regras,
        )?)
    }

    pub(crate) fn conferencia(&self, medidor: Medidor) -> Result<Conferencia, ErroCerebro> {
        let configuracao = self.conferencia.clone();
        Ok(Conferencia::ligar(configuracao, &self.provedores, medidor)?)
    }
}
