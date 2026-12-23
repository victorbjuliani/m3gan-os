//! Quem pode registrar e a fila até a thread que grava.

use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::thread::{self, JoinHandle};
use std::time::Duration;

use serde::Serialize;

use crate::banco::Banco;
use crate::dados::{Ajustes, Avaliacao, Dados, Id, Interacao, Meio, Origem, Total};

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
}

type Gravacao = Box<dyn FnOnce(&Banco) -> Result<(), Erro> + Send>;
type Controle = Box<dyn FnOnce(&mut Banco) + Send>;

pub(crate) enum Ordem {
    /// Guarda algo sobre a pessoa. Em pausa, é descartada. Ninguém espera, e a falha só é
    /// contada.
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

    fn registrar(&self, origem: Origem, pedido: String, dados: Dados, corrige: Option<Id>) -> Id {
        let id = Id(self.proximo.fetch_add(1, Ordering::Relaxed));
        self.gravar(move |banco| banco.inserir(id, origem, &pedido, &dados, corrige));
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
    loop {
        let ordem = ordens.recv_timeout(intervalo);
        // Antes da ordem, para nenhuma lista mostrar interação vencida.
        contar(banco.vencer());
        match ordem {
            Ok(Ordem::Gravar(tarefa)) if !banco.pausado => contar(tarefa(&banco)),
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

    pub(crate) fn abrir_com(pasta: &Path, intervalo: Duration) -> Result<Self, Erro> {
        let banco = Banco::abrir(pasta)?;
        let (fila, ordens) = channel();
        let porta = Arc::new(Porta {
            fila,
            proximo: AtomicI64::new(banco.proximo_id()?),
            falhas: AtomicU64::new(0),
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

    /// Chamada no fim da tarefa. O número volta na hora, antes de gravar.
    pub fn registrar(&self, meio: Meio, pedido: String, dados: Dados) -> Id {
        self.porta.registrar(meio.into(), pedido, dados, None)
    }

    /// Registra um pedido que corrige outro.
    pub fn corrigir(&self, corrigida: Id, meio: Meio, pedido: String, dados: Dados) -> Id {
        self.porta
            .registrar(meio.into(), pedido, dados, Some(corrigida))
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

    /// Tudo o que está guardado, em JSON.
    pub fn exportar(&self) -> Result<String, Erro> {
        #[derive(Serialize)]
        struct Tudo {
            interacoes: Vec<Interacao>,
            totais: Vec<Total>,
            ajustes: Ajustes,
        }
        let tudo = self.porta.pedir(|banco| {
            Ok(Tudo {
                interacoes: banco.listar()?,
                totais: banco.totais()?,
                ajustes: banco.ajustes()?,
            })
        })?;
        Ok(serde_json::to_string_pretty(&tudo)?)
    }

    /// Remove do arquivo. Devolve falso se a interação já não existia.
    pub fn apagar(&self, id: Id) -> Result<bool, Erro> {
        self.porta.pedir(move |banco| banco.apagar(id))
    }

    /// Remove do arquivo as interações e os totais. A pausa e o prazo ficam.
    pub fn apagar_tudo(&self) -> Result<(), Erro> {
        self.porta.pedir(|banco| banco.apagar_tudo())
    }

    /// Nada entra no registro até `retomar`, nem depois de reabrir o app.
    pub fn pausar(&self) -> Result<(), Erro> {
        self.porta.pedir(|banco| banco.pausar(true))
    }

    /// Pedido feito antes deste momento e ainda não registrado fica de fora, mesmo depois de
    /// reabrir o app. Vale a hora do sistema: se ela estiver adiantada e for corrigida, os
    /// pedidos novos ficam de fora até o app reabrir.
    pub fn retomar(&self) -> Result<(), Erro> {
        self.porta.pedir(|banco| banco.pausar(false))
    }

    /// Passado o prazo, a interação é apagada e entra só nos totais do mês. Vale a hora do
    /// sistema: com ela adiantada, as interações vencem antes. Em caso de erro, o prazo
    /// anterior continua.
    pub fn definir_prazo(&self, dias: u16) -> Result<(), Erro> {
        self.porta.pedir(move |banco| banco.definir_prazo(dias))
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
    pub fn registrar(&self, pedido: String, dados: Dados) -> Id {
        self.porta
            .registrar(Origem::OutroPrograma, pedido, dados, None)
    }
}
