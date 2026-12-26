//! Uma tarefa conduzida por uma decisão do modelo a cada tela.
//!
//! Quem chama lê a tela e a entrega a [`Conducao::proximo`], que diz o que fazer. Nada aqui
//! clica nem fala. Nenhum tipo com texto da pessoa ou da tela tem `Debug`, para ele não ir
//! parar num log.

mod conducao;
mod decisao;
mod espera;
mod feito;
mod passo;
mod relogio;
mod risco;
mod tela;

pub use conducao::{
    Antigo, Conducao, Condutor, ConfiguracaoDaConducao, Duvida, Esconder, JaFeita, Motivo, Origem,
    Resposta, Rumo,
};
pub use decisao::{Decisao, Escolhida, pedir_decisao, provou};
pub use espera::Prazos;
pub use passo::{Acao, Efeito, Passo};
pub use risco::{AppAberto, Decisor, Proposta, Risco, SemAvaliacao};
pub use tela::{Elemento, Tela};
