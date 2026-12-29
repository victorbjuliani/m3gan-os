//! O registro local do que a pessoa pediu. Quem recebe um pedido tira dele uma [`Anotacao`], e a
//! tarefa ou o comando entra no registro uma vez, quando acaba.
//!
//! O Swift só informa o meio, a hora e o app. O texto guardado é o do pedido, e nunca o da tela nem
//! o que a assistente escreveu.

use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{Instant, SystemTime};

use interacoes::{App, CanalDaPessoa, CanalDeFora, Dados, Erro, Marca, Resultado};
use tokio::sync::watch;

use crate::cerebro::RUNTIME;
use crate::uso::{UsoDaChamada, Usos};

mod ordens;
#[cfg(doctest)]
mod so_da_pessoa;
#[cfg(test)]
mod testes;

pub use ordens::Leitura;

#[uniffi::remote(Enum)]
pub enum Meio {
    Voz,
    Texto,
}
use interacoes::Meio;

#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error, uniffi::Error)]
#[uniffi::export(Display)]
pub enum ErroRegistro {
    #[error("Não consegui abrir o registro. Ele pode estar aberto em outra cópia do app.")]
    SemAcesso,
    #[error("Este registro é de uma versão mais nova do app.")]
    VersaoMaisNova,
    // A pessoa não lê os três textos seguintes. Quem escolhe o que dizer é a janela.
    #[error("o arquivo do registro está danificado")]
    Danificado,
    #[error("os pedidos não são mais os que a pessoa viu")]
    Mudou,
    #[error("a leitura ou a gravação falhou")]
    Falhou,
}

impl From<Erro> for ErroRegistro {
    fn from(erro: Erro) -> Self {
        match erro {
            Erro::VersaoMaisNova => Self::VersaoMaisNova,
            Erro::Mudou => Self::Mudou,
            _ => Self::Falhou,
        }
    }
}

/// Espera o disco fora da thread de quem chama.
async fn no_disco<T: Send + 'static>(
    ordem: impl FnOnce() -> Result<T, Erro> + Send + 'static,
) -> Result<T, ErroRegistro> {
    let runtime = RUNTIME.as_ref().map_err(|_| ErroRegistro::Falhou)?;
    let feita = runtime.spawn_blocking(ordem).await;
    Ok(feita.map_err(|_| ErroRegistro::Falhou)??)
}

/// Quantas ordens dadas e tarefas canceladas ainda não acabaram.
#[derive(Clone)]
struct EmCurso(Arc<watch::Sender<usize>>);

impl EmCurso {
    fn mais_uma(&self) -> Falta {
        self.0.send_modify(|quantas| *quantas += 1);
        Falta(self.clone())
    }
}

/// Uma delas. Ao ser solta, sai da conta.
struct Falta(EmCurso);

impl Drop for Falta {
    fn drop(&mut self) {
        self.0.0.send_modify(|quantas| *quantas -= 1);
    }
}

/// O registro inteiro. Só a voz e a caixa de texto do app o recebem. Ao soltar o último, o que
/// estava na fila é gravado: solte-o antes de fechar o app.
#[derive(uniffi::Object)]
pub struct Registro(CanalDaPessoa, EmCurso);

/// Para os pedidos de outros programas. Só anota, e a origem sai sempre como outro programa.
#[derive(uniffi::Object)]
pub struct RegistroDeFora(CanalDeFora, EmCurso);

#[uniffi::export]
impl Registro {
    /// `pasta` é a pasta de dados do app e já existe. Espera o disco, fora da thread de quem chama.
    #[uniffi::constructor]
    pub async fn abrir(pasta: String) -> Result<Arc<Self>, ErroRegistro> {
        Self::com(move || CanalDaPessoa::abrir(Path::new(&pasta))).await
    }

    /// Depois de `abrir` dizer `Danificado` e a pessoa confirmar: apaga o arquivo e abre outro, vazio e
    /// sem a resposta dela. Se ele abrir, nada é apagado, e o erro é `Mudou`.
    #[uniffi::constructor]
    pub async fn recomecar(pasta: String) -> Result<Arc<Self>, ErroRegistro> {
        Self::com(move || CanalDaPessoa::recomecar(Path::new(&pasta))).await
    }

    /// Chame quando a pessoa faz o pedido, e não quando ele começa a ser atendido.
    pub fn anotar(
        self: Arc<Self>,
        meio: Meio,
        quando: SystemTime,
    ) -> Result<Arc<Anotacao>, ErroRegistro> {
        let marca = self.0.marcar();
        let em_curso = self.1.clone();
        let canal = Canal::DaPessoa(self, meio);
        Ok(Anotacao::nova(canal, marca, quando, em_curso))
    }

    pub fn de_fora(&self) -> Result<Arc<RegistroDeFora>, ErroRegistro> {
        let canal = self.0.canal_de_fora();
        Ok(Arc::new(RegistroDeFora(canal, self.1.clone())))
    }

    /// Quantas gravações falharam desde a abertura.
    pub fn falhas(&self) -> Result<u64, ErroRegistro> {
        Ok(self.0.falhas())
    }
}

impl Registro {
    async fn com(
        abrir: impl FnOnce() -> Result<CanalDaPessoa, Erro> + Send + 'static,
    ) -> Result<Arc<Self>, ErroRegistro> {
        let aberto = no_disco(move || {
            Ok(abrir().map_err(|erro| match erro {
                Erro::VersaoMaisNova | Erro::Mudou => erro.into(),
                erro if erro.danificado() => ErroRegistro::Danificado,
                _ => ErroRegistro::SemAcesso,
            }))
        });
        let canal = aberto.await.map_err(|_| ErroRegistro::SemAcesso)??;
        let em_curso = EmCurso(Arc::new(watch::Sender::new(0)));
        Ok(Arc::new(Self(canal, em_curso)))
    }
}

#[uniffi::export]
impl RegistroDeFora {
    pub fn anotar(&self, quando: SystemTime) -> Result<Arc<Anotacao>, ErroRegistro> {
        let canal = self.0.clone();
        let marca = canal.marcar();
        let canal = Canal::DeFora(canal);
        Ok(Anotacao::nova(canal, marca, quando, self.1.clone()))
    }
}

enum Canal {
    DaPessoa(Arc<Registro>, Meio),
    DeFora(CanalDeFora),
}

/// Um pedido que ainda não acabou. Vale para uma tarefa ou um comando, e entra no registro uma vez.
#[derive(uniffi::Object)]
pub struct Anotacao {
    canal: Canal,
    marca: Marca,
    quando: SystemTime,
    inicio: Instant,
    feita: AtomicBool,
    em_curso: EmCurso,
    /// Cheia entre o cancelamento e o registro, se há uma leitura no meio.
    falta: Mutex<Option<Falta>>,
}

#[uniffi::export]
impl Anotacao {
    /// O comando simples acabou. `pedido` é a fala da pessoa. `app` é o identificador do app em que
    /// ele agiu, como `com.apple.mail`. `feito` é falso se ele não pôde ser executado.
    pub fn comando(
        &self,
        pedido: String,
        app: Option<String>,
        feito: bool,
    ) -> Result<(), ErroRegistro> {
        let acabou = Acabou {
            apps: app.as_deref().and_then(App::novo).into_iter().collect(),
            passos: feito.into(),
            // O comando saiu, e ninguém olhou a tela para saber o que ele fez.
            resultado: if feito {
                Resultado::SemConfirmacao
            } else {
                Resultado::Travou
            },
            custo: Some(0),
            leu_de_fora: false,
        };
        self.registrar(pedido, acabou);
        Ok(())
    }
}

impl Anotacao {
    fn nova(canal: Canal, marca: Marca, quando: SystemTime, em_curso: EmCurso) -> Arc<Self> {
        Arc::new(Self {
            canal,
            marca,
            quando,
            inicio: Instant::now(),
            feita: AtomicBool::new(false),
            em_curso,
            falta: Mutex::default(),
        })
    }

    fn falta(&self) -> MutexGuard<'_, Option<Falta>> {
        self.falta.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Só a primeira vez conta. Não espera o disco.
    fn registrar(&self, pedido: String, acabou: Acabou) {
        // Solta no fim, com a gravação já na fila.
        let _falta = self.falta().take();
        if self.feita.swap(true, Ordering::SeqCst) {
            return;
        }
        let dados = Dados {
            quando: self.quando,
            apps: acabou.apps,
            passos: acabou.passos,
            resultado: acabou.resultado,
            duracao: self.inicio.elapsed(),
            custo_em_microdolares: acabou.custo,
            leu_de_fora: acabou.leu_de_fora,
        };
        match &self.canal {
            Canal::DaPessoa(registro, meio) => {
                registro.0.registrar(self.marca, *meio, pedido, dados)
            }
            Canal::DeFora(canal) => canal.registrar(self.marca, pedido, dados),
        };
    }
}

struct Acabou {
    apps: Vec<App>,
    passos: u32,
    resultado: Resultado,
    /// Em milionésimos de dólar.
    custo: Option<u32>,
    leu_de_fora: bool,
}

/// O que a tarefa junta para o registro. Nenhum campo tem texto da tela.
pub(crate) struct Ficha {
    /// Vazia depois de registrar: ela mantém o arquivo aberto.
    anotacao: Mutex<Option<Arc<Anotacao>>>,
    /// Como a pessoa falou. Quem esconde segredo é o registro.
    pedido: String,
    pub usos: Usos,
    apps: Mutex<Vec<App>>,
    passos: AtomicU32,
}

impl Ficha {
    pub fn nova(anotacao: Option<Arc<Anotacao>>, pedido: String) -> Self {
        Self {
            anotacao: Mutex::new(anotacao),
            pedido,
            usos: Usos::default(),
            apps: Mutex::default(),
            passos: AtomicU32::new(0),
        }
    }

    /// O app de uma tela aceita. O que não é identificador fica de fora.
    pub fn passou_por(&self, identidade: Option<&str>) {
        let mut apps = self.apps();
        let novo = identidade.and_then(App::novo);
        if let Some(app) = novo.filter(|app| !apps.contains(app)) {
            apps.push(app);
        }
    }

    /// Um passo saiu para ser executado.
    pub fn agiu(&self) {
        self.passos.fetch_add(1, Ordering::SeqCst);
    }

    /// A tarefa foi cancelada no meio de uma leitura, e quem registra é a leitura, quando acabar.
    pub fn vai_acabar(&self) {
        let anotacao = self.anotacao.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(anotacao) = &*anotacao {
            let mut falta = anotacao.falta();
            falta.get_or_insert_with(|| anotacao.em_curso.mais_uma());
        }
    }

    /// Chame só depois que a última chamada ao modelo contou o próprio uso.
    pub fn acabar(&self, resultado: Resultado) {
        let mut anotacao = self.anotacao.lock().unwrap_or_else(PoisonError::into_inner);
        let Some(anotacao) = anotacao.take() else {
            return;
        };
        let acabou = Acabou {
            apps: self.apps().clone(),
            passos: self.passos.load(Ordering::SeqCst),
            resultado,
            custo: custo(&self.usos.todos()),
            // Toda chamada leva o texto de uma janela. Até o título e o nome de um botão podem ser de
            // quem fez a página.
            leu_de_fora: self.usos.enviou(),
        };
        anotacao.registrar(self.pedido.clone(), acabou);
    }

    fn apps(&self) -> MutexGuard<'_, Vec<App>> {
        self.apps.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Em milionésimos de dólar, arredondado para cima. Vazio se alguma chamada não disse o seu.
fn custo(usos: &[UsoDaChamada]) -> Option<u32> {
    let bilionesimos: u64 = usos.iter().map(|uso| uso.custo).sum::<Option<_>>()?;
    bilionesimos.div_ceil(1000).try_into().ok()
}
