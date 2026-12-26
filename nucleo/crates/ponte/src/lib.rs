//! O que o Swift enxerga da parte comum: o estado atual, o envio de um evento e a escuta das
//! mudanças, o comando simples, a ligação com os modelos e o registro do que a pessoa pediu.
//!
//! Toda função daqui devolve `Result`. Se o Rust entrar em pânico, o Swift só recebe um
//! erro quando a função pode falhar. Nas outras, o app cairia.

use std::collections::VecDeque;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::SystemTime;

use estados::{Cor, Estado, Evento, Passo, TransicaoInvalida, merece_aviso_falado};

mod cerebro;
mod comando;
mod mascara;
#[cfg(feature = "prova")]
mod prova;
mod registro;
mod tarefa;
mod uso;

pub use cerebro::{Cancelamento, Cerebro, ConfiguracaoDoCerebro, ErroCerebro};
pub use comando::{ComandoSimples, FalaReconhecida, reconhecer_fala_a_assistente};
#[cfg(feature = "prova")]
pub use prova::{Preparo, ProvedorDeProva};

pub use registro::{Anotacao, ErroRegistro, Leitura, Registro, RegistroDeFora};
pub use tarefa::{
    Agora, Andamento, Execucao, Mensagem, PassoLiberado, PassoMostrado, Previa, TarefaEmAndamento,
    Tela,
};
pub use uso::{DesfechoDaChamada, PapelDaChamada, UsoDaChamada};

uniffi::setup_scaffolding!();

/// Como o passo atravessa a ponte. Na volta, os limites são conferidos.
#[derive(Clone, Copy, uniffi::Record)]
pub struct PassoNaPonte {
    pub atual: u32,
    pub total: u32,
}

uniffi::custom_type!(Passo, PassoNaPonte, {
    remote,
    lower: |passo| PassoNaPonte { atual: passo.atual(), total: passo.total() },
    try_lift: |passo| {
        let PassoNaPonte { atual, total } = passo;
        Passo::novo(atual, total).ok_or(ErroPonte::PassoInvalido { atual, total }.into())
    },
});

#[uniffi::remote(Enum)]
pub enum Cor {
    Osso,
    Amarelo,
    Vermelho,
}

#[uniffi::remote(Enum)]
pub enum Estado {
    Esperando,
    Ouvindo,
    Pensando,
    Trabalhando(Passo),
    PedindoConfirmacao,
    ConferindoNaTela,
    Concluido,
    SemConfirmacao,
    Travou,
}

#[uniffi::remote(Enum)]
pub enum Evento {
    Ouvir,
    Pensar,
    Trabalhar(Passo),
    PedirConfirmacao,
    Confirmar(Passo),
    Conferir,
    TerminarConferencia { com_prova: bool },
    Travar,
    Parar,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error, uniffi::Error)]
pub enum ErroPonte {
    #[error("o evento {evento:?} não vale no estado {estado:?}")]
    TransicaoInvalida { estado: Estado, evento: Evento },
    #[error("o passo {atual} de {total} não existe")]
    PassoInvalido { atual: u32, total: u32 },
}

impl From<TransicaoInvalida> for ErroPonte {
    fn from(TransicaoInvalida { estado, evento }: TransicaoInvalida) -> Self {
        Self::TransicaoInvalida { estado, evento }
    }
}

/// Um estado, o que a tela mostra nele e quando ele começou.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Mudanca {
    pub estado: Estado,
    pub rotulo: String,
    pub cor: Cor,
    /// Texto do botão de parar, no pé da etiqueta. Sem ele, a etiqueta não mostra o botão.
    pub botao_de_parar: Option<String>,
    /// Texto do lembrete de parar. Sem botão e sem lembrete, a etiqueta não mostra a linha.
    pub lembrete_de_parar: Option<String>,
    pub instante: SystemTime,
    /// Verdadeiro só na entrega da própria mudança, para o aviso não se repetir.
    pub aviso_falado: bool,
}

impl Mudanca {
    fn agora(estado: Estado, aviso_falado: bool) -> Self {
        // A regra e os textos são da parte comum. A ponte só os repassa.
        let linha = estado.linha_de_parar();
        Self {
            estado,
            rotulo: estado.rotulo(),
            cor: estado.cor(),
            botao_de_parar: linha.botao().map(str::to_owned),
            lembrete_de_parar: linha.lembrete().map(str::to_owned),
            instante: SystemTime::now(),
            aviso_falado,
        }
    }

    fn sem_aviso(&self) -> Self {
        Self {
            aviso_falado: false,
            ..self.clone()
        }
    }
}

/// Quem recebe as mudanças, na ordem em que aconteceram.
#[uniffi::export(with_foreign)]
pub trait Ouvinte: Send + Sync {
    fn mudou(&self, mudanca: Mudanca);
}

#[derive(uniffi::Object)]
pub struct Assistente {
    dentro: Mutex<Dentro>,
}

struct Dentro {
    atual: Mudanca,
    ouvintes: Vec<(u64, Arc<dyn Ouvinte>)>,
    proximo_id: u64,
    fila: VecDeque<(u64, Mudanca)>,
    entregando: bool,
}

#[uniffi::export]
impl Assistente {
    #[uniffi::constructor]
    pub fn new() -> Result<Arc<Self>, ErroPonte> {
        Ok(Arc::new(Self {
            dentro: Mutex::new(Dentro {
                atual: Mudanca::agora(Estado::Esperando, false),
                ouvintes: Vec::new(),
                proximo_id: 0,
                fila: VecDeque::new(),
                entregando: false,
            }),
        }))
    }

    pub fn atual(&self) -> Result<Mudanca, ErroPonte> {
        Ok(self.abrir().atual.clone())
    }

    /// Evento que não vale no estado atual é erro e não muda nada.
    pub fn enviar(&self, evento: Evento) -> Result<(), ErroPonte> {
        {
            let mut dentro = self.abrir();
            let anterior = dentro.atual.estado;
            let estado = anterior.depois(evento)?;
            if estado != anterior {
                let mudanca = Mudanca::agora(estado, merece_aviso_falado(anterior, estado));
                dentro.atual = mudanca.sem_aviso();
                let Dentro { ouvintes, fila, .. } = &mut *dentro;
                fila.extend(ouvintes.iter().map(|(id, _)| (*id, mudanca.clone())));
            }
        }
        self.entregar();
        Ok(())
    }

    /// Entrega o estado atual e, dali em diante, cada mudança. Devolve o número que
    /// `parar_de_escutar` pede.
    pub fn escutar(&self, ouvinte: Arc<dyn Ouvinte>) -> Result<u64, ErroPonte> {
        let id = {
            let mut dentro = self.abrir();
            let id = dentro.proximo_id;
            dentro.proximo_id += 1;
            dentro.ouvintes.push((id, ouvinte));
            let atual = dentro.atual.clone();
            dentro.fila.push_back((id, atual));
            id
        };
        self.entregar();
        Ok(id)
    }

    /// Solta o ouvinte. Uma entrega que já começou em outra thread ainda termina.
    pub fn parar_de_escutar(&self, id: u64) -> Result<(), ErroPonte> {
        let solto = {
            let mut dentro = self.abrir();
            let posicao = dentro.ouvintes.iter().position(|(outro, _)| *outro == id);
            posicao.map(|posicao| dentro.ouvintes.remove(posicao))
        };
        // Fora da trava: soltar o ouvinte roda código do Swift, que pode chamar a ponte.
        drop(solto);
        Ok(())
    }
}

impl Assistente {
    /// Nenhum código de fora roda com a trava na mão, e cada mudança é gravada de uma vez.
    /// Por isso, os dados continuam certos mesmo depois de um pânico.
    fn abrir(&self) -> MutexGuard<'_, Dentro> {
        self.dentro.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Esvazia a fila fora da trava, para o ouvinte poder chamar a ponte. Uma chamada por
    /// vez entrega, o que mantém a ordem.
    fn entregar(&self) {
        if std::mem::replace(&mut self.abrir().entregando, true) {
            return;
        }
        while let Some((ouvinte, mudanca)) = self.proxima_entrega() {
            // Um ouvinte com defeito não impede os outros de receber.
            let _ = catch_unwind(AssertUnwindSafe(|| ouvinte.mudou(mudanca)));
        }
    }

    fn proxima_entrega(&self) -> Option<(Arc<dyn Ouvinte>, Mudanca)> {
        let mut dentro = self.abrir();
        while let Some((id, mudanca)) = dentro.fila.pop_front() {
            // Quem parou de escutar não recebe o que ficou na fila.
            if let Some((_, ouvinte)) = dentro.ouvintes.iter().find(|(outro, _)| *outro == id) {
                return Some((ouvinte.clone(), mudanca));
            }
        }
        dentro.entregando = false;
        None
    }
}

#[cfg(feature = "prova")]
#[uniffi::export]
impl Assistente {
    /// Entra em pânico com a trava na mão, o pior caso.
    pub fn falhar_de_proposito(&self) -> Result<(), ErroPonte> {
        let _dentro = self.abrir();
        panic!("falha proposital");
    }
}
