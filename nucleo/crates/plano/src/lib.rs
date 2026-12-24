//! O plano de uma tarefa. O modelo planeja uma vez, e cada passo acha o alvo na tela do
//! momento, sem pedir um plano novo.
//!
//! Quem chama lê a tela e a entrega a [`Tarefa::proximo`], que diz o que fazer. Nada aqui
//! clica nem fala. Nenhum tipo com texto da pessoa ou da tela tem `Debug`, para ele não ir
//! parar num log.

mod conducao;
mod decisao;
mod espera;
mod passo;
mod relogio;
mod risco;
mod tarefa;
mod tela;
mod tetos;

pub use conducao::{Conducao, Condutor, ConfiguracaoDaConducao, Duvida, JaFeita, Rumo};
pub use decisao::{Decisao, Escolhida, pedir_decisao, provou};
pub use espera::Prazos;
pub use passo::{Acao, Efeito, Passo};
pub use risco::{AppAberto, Decisor, Proposta, Risco, SemAvaliacao};
pub use tarefa::{Configuracao, Motivo, Planejador, Resposta, Tarefa, Volta};
pub use tela::{Elemento, Tela};
pub use tetos::{Teto, Tetos};
