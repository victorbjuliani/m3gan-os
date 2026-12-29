//! Registro local de interações: o que a pessoa pediu e como terminou. Fica só no
//! computador dela.
//!
//! Não há campo para texto que a assistente digitou, texto lido na tela, imagem, áudio ou
//! conteúdo de e-mail e documento. Os textos livres são o pedido e o nome do trabalho, e
//! os dois passam por [`mascarar`] antes de gravar.

mod banco;
mod canal;
mod dados;
mod mascara;
#[cfg(test)]
mod testes;

pub use canal::{CanalDaPessoa, CanalDeFora, Erro};
pub use dados::*;
pub use mascara::{
    LIMITE, MARCA, cita_segredo, fala_de_frase, fala_de_segredo, formatos, mascarar, palavra_comum,
    rotula_segredo, segredos, trocar,
};
