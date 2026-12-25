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

use crate::cerebro::RUNTIME;
use crate::uso::{PapelDaChamada, UsoDaChamada, Usos};

#[cfg(test)]
mod testes;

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
}

impl From<Erro> for ErroRegistro {
    fn from(erro: Erro) -> Self {
        match erro {
            Erro::VersaoMaisNova => Self::VersaoMaisNova,
            _ => Self::SemAcesso,
        }
    }
}

/// O registro inteiro. Só a voz e a caixa de texto do app o recebem. Ao soltar o último, o que
/// estava na fila é gravado: solte-o antes de fechar o app.
#[derive(uniffi::Object)]
pub struct Registro(CanalDaPessoa);

/// Para os pedidos de outros programas. Só anota, e a origem sai sempre como outro programa.
#[derive(uniffi::Object)]
pub struct RegistroDeFora(CanalDeFora);

#[uniffi::export]
impl Registro {
    /// `pasta` é a pasta de dados do app e já existe. Espera o disco, fora da thread de quem chama.
    #[uniffi::constructor]
    pub async fn abrir(pasta: String) -> Result<Arc<Self>, ErroRegistro> {
        let runtime = RUNTIME.as_ref().map_err(|_| ErroRegistro::SemAcesso)?;
        let abrir = move || CanalDaPessoa::abrir(Path::new(&pasta));
        let aberto = runtime.spawn_blocking(abrir).await;
        let canal = aberto.map_err(|_| ErroRegistro::SemAcesso)??;
        Ok(Arc::new(Self(canal)))
    }

    /// Chame quando a pessoa faz o pedido, e não quando ele começa a ser atendido.
    pub fn anotar(
        self: Arc<Self>,
        meio: Meio,
        quando: SystemTime,
    ) -> Result<Arc<Anotacao>, ErroRegistro> {
        let marca = self.0.marcar();
        Ok(Anotacao::nova(Canal::DaPessoa(self, meio), marca, quando))
    }

    pub fn de_fora(&self) -> Result<Arc<RegistroDeFora>, ErroRegistro> {
        Ok(Arc::new(RegistroDeFora(self.0.canal_de_fora())))
    }

    /// Quantas gravações falharam desde a abertura.
    pub fn falhas(&self) -> Result<u64, ErroRegistro> {
        Ok(self.0.falhas())
    }
}

#[uniffi::export]
impl RegistroDeFora {
    pub fn anotar(&self, quando: SystemTime) -> Result<Arc<Anotacao>, ErroRegistro> {
        let canal = self.0.clone();
        let marca = canal.marcar();
        Ok(Anotacao::nova(Canal::DeFora(canal), marca, quando))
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
    fn nova(canal: Canal, marca: Marca, quando: SystemTime) -> Arc<Self> {
        Arc::new(Self {
            canal,
            marca,
            quando,
            inicio: Instant::now(),
            feita: AtomicBool::new(false),
        })
    }

    /// Só a primeira vez conta. Não espera o disco.
    fn registrar(&self, pedido: String, acabou: Acabou) {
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
    viu_conteudo: AtomicBool,
    leu_de_fora: AtomicBool,
}

impl Ficha {
    pub fn nova(anotacao: Option<Arc<Anotacao>>, pedido: String) -> Self {
        Self {
            anotacao: Mutex::new(anotacao),
            pedido,
            usos: Usos::default(),
            apps: Mutex::default(),
            passos: AtomicU32::new(0),
            viu_conteudo: AtomicBool::new(false),
            leu_de_fora: AtomicBool::new(false),
        }
    }

    /// O app da tela que chegou. O que não é identificador fica de fora.
    pub fn passou_por(&self, identidade: Option<&str>) {
        let mut apps = self.apps();
        let novo = identidade.and_then(App::novo);
        if let Some(app) = novo.filter(|app| !apps.contains(app)) {
            apps.push(app);
        }
    }

    /// Uma leitura acabou. `conteudo` diz se a tela dela tem algo de fora, e `antes`, quantas
    /// chamadas ao modelo já havia.
    pub fn leu(&self, conteudo: bool, antes: usize) {
        let ja_viu = self.viu_conteudo.fetch_or(conteudo, Ordering::SeqCst);
        // A decisão leva só esta tela. A conferência leva também o que as outras mostraram.
        let foi =
            |uso: &UsoDaChamada| conteudo || ja_viu && uso.papel == PapelDaChamada::Conferencia;
        let foi = self.usos.todos().iter().skip(antes).any(foi);
        self.leu_de_fora.fetch_or(foi, Ordering::SeqCst);
    }

    /// Um passo saiu para ser executado.
    pub fn agiu(&self) {
        self.passos.fetch_add(1, Ordering::SeqCst);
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
            leu_de_fora: self.leu_de_fora.load(Ordering::SeqCst),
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
