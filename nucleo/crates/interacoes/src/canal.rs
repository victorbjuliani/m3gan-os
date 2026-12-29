//! Quem pode registrar e a fila até a thread que grava.

use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::thread::{self, JoinHandle};
use std::time::Duration;

use rusqlite::ErrorCode;

use crate::banco::{Banco, do_arquivo};
use crate::dados::{
    Ajustes, Avaliacao, Dados, Estrago, Id, Interacao, Marca, Meio, Origem, Registro, Total,
};

/// Com o app parado, de quanto em quanto tempo o prazo é conferido.
pub(crate) const INTERVALO: Duration = Duration::from_secs(60 * 60);

/// As mensagens não levam o conteúdo do registro.
#[derive(Debug, thiserror::Error)]
pub enum Erro {
    #[error("não consegui abrir o arquivo do registro: {0}")]
    Arquivo(#[from] std::io::Error),
    #[error("falha no banco do registro: {0}")]
    Banco(#[from] rusqlite::Error),
    #[error("falha ao converter o registro: {0}")]
    Json(#[from] serde_json::Error),
    #[error("o registro foi criado por uma versão mais nova do app")]
    VersaoMaisNova,
    #[error("o registro já foi fechado")]
    Fechado,
    #[error("os pedidos mudaram desde que a pessoa os viu")]
    Mudou,
}

impl Erro {
    /// Se o que está escrito no arquivo não deixa ler. Preso por outra cópia do app, sem permissão ou
    /// com falha do disco, ele pode estar bom.
    pub fn danificado(&self) -> bool {
        match self {
            Self::Json(_) => true,
            Self::Banco(erro) => {
                do_arquivo(erro) || erro.sqlite_error_code() == Some(ErrorCode::NotADatabase)
            }
            _ => false,
        }
    }
}

type Gravacao = Box<dyn FnOnce(&Banco) -> Result<(), Erro> + Send>;
type Controle = Box<dyn FnOnce(&mut Banco) + Send>;

pub(crate) enum Ordem {
    /// Guarda algo sobre a pessoa. Em pausa, ou antes de ela responder, é descartada. Ninguém
    /// espera, e a falha só é contada.
    Gravar(Gravacao),
    /// Controle da pessoa sobre o registro. Vale também em pausa, e quem pede espera a
    /// resposta.
    Controlar(Controle),
    Fechar,
}

/// A fila até a thread que grava, na ordem em que as ordens chegam.
pub(crate) struct Porta {
    fila: Sender<Ordem>,
    proximo: AtomicI64,
    fase: Arc<AtomicU64>,
    pub(crate) falhas: AtomicU64,
}

impl Porta {
    pub(crate) fn mandar(&self, ordem: Ordem) {
        if self.fila.send(ordem).is_err() {
            self.falhas.fetch_add(1, Ordering::Relaxed);
        }
    }

    fn gravar(&self, tarefa: impl FnOnce(&Banco) -> Result<(), Erro> + Send + 'static) {
        self.mandar(Ordem::Gravar(Box::new(tarefa)));
    }

    fn marcar(&self) -> Marca {
        Marca(self.fase.load(Ordering::SeqCst))
    }

    fn registrar(
        &self,
        marca: Marca,
        origem: Origem,
        pedido: String,
        dados: Dados,
        corrige: Option<Id>,
    ) -> Id {
        let id = Id(self.proximo.fetch_add(1, Ordering::Relaxed));
        self.gravar(move |banco| banco.inserir(marca, id, origem, &pedido, &dados, corrige));
        id
    }

    pub(crate) fn pedir<T: Send + 'static>(
        &self,
        tarefa: impl FnOnce(&mut Banco) -> Result<T, Erro> + Send + 'static,
    ) -> Result<T, Erro> {
        let (responder, resposta) = channel();
        let controlar = move |banco: &mut Banco| {
            let _ = responder.send(tarefa(banco));
        };
        let ordem = Ordem::Controlar(Box::new(controlar));
        self.fila.send(ordem).map_err(|_| Erro::Fechado)?;
        resposta.recv().map_err(|_| Erro::Fechado)?
    }
}

fn trabalhar(mut banco: Banco, ordens: Receiver<Ordem>, porta: &Porta, intervalo: Duration) {
    let contar = |feito: Result<(), Erro>| {
        if feito.is_err() {
            porta.falhas.fetch_add(1, Ordering::Relaxed);
        }
    };
    // O que venceu com o app fechado não espera uma ordem.
    contar(banco.vencer());
    loop {
        let ordem = ordens.recv_timeout(intervalo);
        // Antes da ordem, para nenhuma lista mostrar interação vencida depois da resposta.
        contar(banco.vencer());
        match ordem {
            Ok(Ordem::Gravar(tarefa)) if banco.guarda() => contar(tarefa(&banco)),
            Ok(Ordem::Gravar(_)) | Err(RecvTimeoutError::Timeout) => {}
            Ok(Ordem::Controlar(tarefa)) => tarefa(&mut banco),
            Ok(Ordem::Fechar) | Err(RecvTimeoutError::Disconnected) => return,
        }
    }
}

/// O canal de quem usa o computador, com todo o controle sobre o registro. Só a voz e a
/// caixa de texto do app o recebem. Os outros programas ficam com o [`CanalDeFora`].
///
/// `registrar`, `corrigir`, `avaliar` e `indicar_trabalho` só põem a ordem na fila: não
/// esperam o disco nem devolvem falha. As outras funções esperam a resposta, então não
/// devem ser chamadas no caminho de um pedido. Ao soltar o canal, a fila é gravada.
pub struct CanalDaPessoa {
    pub(crate) porta: Arc<Porta>,
    gravacao: Option<JoinHandle<()>>,
}

impl CanalDaPessoa {
    /// `pasta` é a pasta de dados do app e já existe. Se o banco estiver aberto em outra
    /// cópia do app, espera até 1 segundo e devolve erro.
    pub fn abrir(pasta: &Path) -> Result<Self, Erro> {
        Self::abrir_com(pasta, INTERVALO)
    }

    /// Apaga o registro que não abre por dano e abre outro, vazio e sem a resposta da pessoa. Se ele
    /// abrir, nada é apagado, e o erro é [`Erro::Mudou`]. Nenhuma outra falha apaga nada.
    pub fn recomecar(pasta: &Path) -> Result<Self, Erro> {
        Banco::recomecar_fechado(pasta)?;
        Self::abrir(pasta)
    }

    pub(crate) fn abrir_com(pasta: &Path, intervalo: Duration) -> Result<Self, Erro> {
        let banco = Banco::abrir(pasta)?;
        let (fila, ordens) = channel();
        let porta = Arc::new(Porta {
            fila,
            proximo: AtomicI64::new(banco.proximo_id()?),
            fase: banco.fase.clone(),
            falhas: AtomicU64::new((!banco.inteiro).into()),
        });
        let da_thread = porta.clone();
        let gravacao = thread::Builder::new()
            .name("interacoes".into())
            .spawn(move || trabalhar(banco, ordens, &da_thread, intervalo))?;
        Ok(Self {
            porta,
            gravacao: Some(gravacao),
        })
    }

    pub fn canal_de_fora(&self) -> CanalDeFora {
        CanalDeFora {
            porta: self.porta.clone(),
        }
    }

    /// Chamada quando a pessoa faz o pedido. O número da marca vai junto no fim da tarefa.
    pub fn marcar(&self) -> Marca {
        self.porta.marcar()
    }

    /// Chamada no fim da tarefa. O número volta na hora, antes de gravar.
    pub fn registrar(&self, marca: Marca, meio: Meio, pedido: String, dados: Dados) -> Id {
        self.porta
            .registrar(marca, meio.into(), pedido, dados, None)
    }

    /// Registra um pedido que corrige outro.
    pub fn corrigir(
        &self,
        corrigida: Id,
        marca: Marca,
        meio: Meio,
        pedido: String,
        dados: Dados,
    ) -> Id {
        self.porta
            .registrar(marca, meio.into(), pedido, dados, Some(corrigida))
    }

    pub fn avaliar(&self, id: Id, avaliacao: Avaliacao) {
        self.porta.gravar(move |banco| banco.avaliar(id, avaliacao));
    }

    /// `trabalho` é o nome que a pessoa deu, e nunca um título de janela ou documento.
    pub fn indicar_trabalho(&self, id: Id, trabalho: String) {
        self.porta
            .gravar(move |banco| banco.indicar_trabalho(id, &trabalho));
    }

    /// Da mais nova para a mais antiga.
    pub fn listar(&self) -> Result<Vec<Interacao>, Erro> {
        self.porta.pedir(|banco| banco.listar())
    }

    /// O que sobrou das interações vencidas, por mês, origem e resultado.
    pub fn totais(&self) -> Result<Vec<Total>, Erro> {
        self.porta.pedir(|banco| banco.totais())
    }

    /// Os pedidos, os totais e os ajustes de um mesmo momento.
    pub fn ler(&self) -> Result<Registro, Erro> {
        self.porta.pedir(|banco| {
            Ok(Registro {
                interacoes: banco.listar()?,
                totais: banco.totais()?,
                ajustes: banco.ajustes()?,
                ilegiveis: banco.ilegiveis()?,
            })
        })
    }

    /// Vazio se o registro se lê inteiro. Uma falha do disco é erro, e não estrago.
    pub fn estrago(&self) -> Result<Option<Estrago>, Erro> {
        self.porta.pedir(|banco| banco.estrago())
    }

    /// Tudo o que está guardado, em JSON.
    pub fn exportar(&self) -> Result<String, Erro> {
        Ok(serde_json::to_string_pretty(&self.ler()?)?)
    }

    /// Se a pessoa deixa o registro guardar. Até a primeira resposta, nada entra nele, e o que ela
    /// pediu antes fica de fora. O não deixa o registro pausado. Em caso de erro, vale a resposta
    /// anterior, se havia uma, com o registro em pausa até fechar o app.
    pub fn responder(&self, guardar: bool) -> Result<(), Erro> {
        self.porta.pedir(move |banco| banco.responder(guardar))
    }

    /// Remove do arquivo. Devolve falso se a interação já não existia.
    pub fn apagar(&self, id: Id) -> Result<bool, Erro> {
        self.porta.pedir(move |banco| banco.apagar(id))
    }

    /// Remove do arquivo as interações, os totais e o que não deu para ler. A pausa e o prazo
    /// ficam, mas um prazo que não se lê volta a 90 dias. `vistas` são as interações que a pessoa viu
    /// que somem. Se não forem mais as mesmas, nada é apagado, e o erro é [`Erro::Mudou`]. Com outro
    /// erro, algum texto pode ter ficado no arquivo, mesmo que a lista venha vazia.
    pub fn apagar_tudo(&self, vistas: Vec<Id>) -> Result<(), Erro> {
        self.porta.pedir(move |banco| banco.apagar_tudo(vistas))
    }

    /// Como [`Self::apagar_tudo`], quando a lista não se lê e a pessoa não tem o que ver. Se ela se
    /// ler, nada é apagado, e o erro é [`Erro::Mudou`].
    pub fn apagar_sem_ver(&self) -> Result<(), Erro> {
        self.porta.pedir(|banco| banco.apagar_sem_ver())
    }

    /// Nada entra no registro até `retomar`, nem depois de reabrir o app.
    pub fn pausar(&self) -> Result<(), Erro> {
        self.porta.pedir(|banco| banco.pausar(true))
    }

    /// Não responde pela pessoa. Pedido marcado antes deste momento fica de fora.
    pub fn retomar(&self) -> Result<(), Erro> {
        self.porta.pedir(|banco| banco.pausar(false))
    }

    /// Passado o prazo, a interação é apagada e entra só nos totais do mês. Vale a hora do
    /// sistema: com ela adiantada, as interações vencem antes. `vistas` são as que a pessoa viu
    /// que vencem com o prazo novo, como em [`Self::apagar_tudo`], e `ilegiveis`, quantas das que
    /// não deu para ler saem com ele. Em caso de erro, o prazo anterior continua.
    pub fn definir_prazo(&self, dias: u16, vistas: Vec<Id>, ilegiveis: u32) -> Result<(), Erro> {
        self.porta
            .pedir(move |banco| banco.definir_prazo(dias, vistas, ilegiveis))
    }

    pub fn ajustes(&self) -> Result<Ajustes, Erro> {
        self.porta.pedir(|banco| banco.ajustes())
    }

    /// Quantas vezes gravar ou aplicar o prazo falhou desde a abertura.
    pub fn falhas(&self) -> u64 {
        self.porta.falhas.load(Ordering::Relaxed)
    }
}

impl Drop for CanalDaPessoa {
    fn drop(&mut self) {
        self.porta.mandar(Ordem::Fechar);
        if let Some(gravacao) = self.gravacao.take() {
            let _ = gravacao.join();
        }
    }
}

/// O canal de pedidos vindos de outros programas. Só registra, e a origem é sempre
/// [`Origem::OutroPrograma`].
#[derive(Clone)]
pub struct CanalDeFora {
    pub(crate) porta: Arc<Porta>,
}

impl CanalDeFora {
    /// Chamada quando o pedido chega, como em [`CanalDaPessoa::marcar`].
    pub fn marcar(&self) -> Marca {
        self.porta.marcar()
    }

    pub fn registrar(&self, marca: Marca, pedido: String, dados: Dados) -> Id {
        self.porta
            .registrar(marca, Origem::OutroPrograma, pedido, dados, None)
    }
}
