//! Quanto a assistente já gastou com IA. Fica só no computador da pessoa.
//!
//! Cada passo de uma tarefa começa com [`Gasto::comecar_passo`], antes da primeira chamada
//! paga. O [`Passo`] traz o [`modelo::Medidor`] que recebe o uso de cada chamada. Todo valor
//! é um inteiro em bilionésimos de dólar, como em [`modelo::Uso::custo`].
//!
//! Ainda não use no app: falta o limite do mês, que vem na issue 18.

mod controle;
mod livro;
mod precos;
mod resumo;
#[cfg(test)]
mod testes;

pub use controle::{Gasto, Passo};
pub use livro::Erro;
pub use precos::ModeloConhecido;
pub use resumo::{Parcela, Periodos, Resumo};
