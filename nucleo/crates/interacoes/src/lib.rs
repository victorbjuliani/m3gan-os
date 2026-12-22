//! Registro local de interações: o que a pessoa pediu e como terminou. Fica só no
//! computador dela.
//!
//! Não há campo para texto que a assistente digitou, texto lido na tela, imagem, áudio ou
//! conteúdo de e-mail e documento. Os textos livres são o pedido e o nome do trabalho, e
//! os dois passam por [`mascarar`] antes de gravar.
//!
//! Ainda não use no app: faltam a pausa e o prazo de 90 dias, que vêm na issue 14.

mod banco;
mod canal;
mod dados;
mod mascara;
#[cfg(test)]
mod testes;

pub use canal::{CanalDaPessoa, CanalDeFora, Erro};
pub use dados::*;
pub use mascara::{LIMITE, MARCA, mascarar};
