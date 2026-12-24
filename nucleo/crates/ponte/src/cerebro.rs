//! O cérebro ligado: a chave, os modelos e o lugar onde as chamadas de rede rodam.

use std::collections::HashMap;
use std::io;
use std::sync::{Arc, LazyLock};

use modelo::{Chave, Claude, Falha, Medidor, ModeloEscolhido, Provedor};
use plano::{Configuracao, Planejador, Prazos, Tetos};
use risco::Conferencia;
use tokio::runtime::{Builder, Runtime};
use tokio::sync::watch;
use tokio::task::JoinSet;

use crate::mascara::RegrasComMascara;
use crate::uso::Usos;

pub(crate) const THREADS: &str = "m3gan-cerebro";

/// Um só para o app inteiro. As threads dele esperam a rede no lugar da thread da tela.
static RUNTIME: LazyLock<io::Result<Runtime>> = LazyLock::new(|| {
    let mut construtor = Builder::new_multi_thread();
    construtor.worker_threads(2).thread_name(THREADS);
    construtor.enable_all().build()
});

/// Nenhuma traz a chave, o pedido nem o que o provedor respondeu.
#[derive(Clone, Debug, PartialEq, Eq, thiserror::Error, uniffi::Error)]
#[uniffi::export(Display)]
pub enum ErroCerebro {
    #[error("O modelo {modelo} está sem um limite de confiança entre 0 e 1 na configuração.")]
    SemLimite { modelo: String },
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
    pub modelo_do_plano: String,
    /// Quem escolhe onde clicar.
    pub modelo_da_escolha: String,
    /// A menor confiança aceita na escolha, pelo nome do modelo. O de quem escolhe é
    /// obrigatório e precisa ter sido medido.
    pub limites: HashMap<String, f64>,
    /// Quem confere se a tarefa terminou.
    pub modelo_da_conferencia: String,
    /// A menor confiança aceita para dizer "concluído", acima de 0,5. Não é o limite da escolha.
    /// Vazio, a tarefa nunca termina como `Concluido`. É o que o app usa até a issue 114 aprovar
    /// um valor.
    pub limite_da_conferencia: Option<f64>,
}

/// Cancela um pedido em andamento. Vale para um pedido só, e não tem volta.
#[derive(uniffi::Object)]
pub struct Cancelamento(watch::Sender<bool>);

#[uniffi::export]
impl Cancelamento {
    #[uniffi::constructor]
    pub fn new() -> Result<Arc<Self>, ErroCerebro> {
        Ok(Arc::new(Self(watch::Sender::new(false))))
    }

    pub fn cancelar(&self) -> Result<(), ErroCerebro> {
        self.0.send_replace(true);
        Ok(())
    }

    pub fn cancelado(&self) -> Result<bool, ErroCerebro> {
        Ok(*self.0.borrow())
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
    let mut cancelado = cancelamento.0.subscribe();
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
    configuracao: Configuracao,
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
        let planejador = self.planejador(Usos::default().medidor(false))?;
        let preparar = async move { Ok(planejador.preparar().await?) };
        fora_da_tela(&cancelamento, preparar).await
    }
}

impl Cerebro {
    pub fn com(
        provedores: Vec<Arc<dyn Provedor>>,
        configuracao: ConfiguracaoDoCerebro,
    ) -> Result<Arc<Self>, ErroCerebro> {
        let ConfiguracaoDoCerebro {
            modelo_do_plano,
            modelo_da_escolha,
            limites,
            modelo_da_conferencia,
            limite_da_conferencia,
        } = configuracao;
        let limite = limites.get(&modelo_da_escolha);
        if !limite.is_some_and(|limite| *limite > 0.0 && *limite <= 1.0) {
            let modelo = modelo_da_escolha;
            return Err(ErroCerebro::SemLimite { modelo });
        }
        let conferencia = risco::Configuracao {
            modelo: modelo_da_conferencia,
            limite: limite_da_conferencia,
        };
        let valido = |limite: f64| limite > 0.5 && limite <= 1.0;
        if !conferencia.limite.is_none_or(valido) {
            let modelo = conferencia.modelo;
            return Err(ErroCerebro::LimiteDoFimInvalido { modelo });
        }
        let do_claude = |modelo| ModeloEscolhido {
            provedor: "claude".into(),
            modelo,
        };
        let configuracao = Configuracao {
            modelos: modelo::Configuracao {
                plano: do_claude(modelo_do_plano),
                escolha: do_claude(modelo_da_escolha),
            },
            caminho_rapido: true,
            limites: limites.into_iter().collect(),
            prazos: Prazos::default(),
            tetos: Tetos::default(),
        };
        let cerebro = Self {
            provedores,
            configuracao,
            conferencia,
        };
        cerebro.planejador(Usos::default().medidor(false))?;
        cerebro.conferencia(Usos::default().medidor(true))?;
        Ok(Arc::new(cerebro))
    }

    /// Um novo para cada tarefa, com o medidor dela. A conexão é a mesma.
    pub(crate) fn planejador(&self, medidor: Medidor) -> Result<Planejador, ErroCerebro> {
        let regras = Arc::new(RegrasComMascara::default());
        let configuracao = self.configuracao.clone();
        let planejador = Planejador::ligar(configuracao, &self.provedores, medidor, regras)?;
        Ok(planejador)
    }

    pub(crate) fn conferencia(&self, medidor: Medidor) -> Result<Conferencia, ErroCerebro> {
        let configuracao = self.conferencia.clone();
        Ok(Conferencia::ligar(configuracao, &self.provedores, medidor)?)
    }
}
