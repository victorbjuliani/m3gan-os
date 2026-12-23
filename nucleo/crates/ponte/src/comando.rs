//! O comando simples, que roda no próprio computador e não chama o modelo.

use comandos::{Comando, Rolagem, reconhecer};

use crate::ErroPonte;

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FalaReconhecida {
    Comando(ComandoSimples),
    /// O pedido não é um comando simples. Quem entende é o modelo.
    PrecisaDoModelo,
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum ComandoSimples {
    /// O nome do app em inglês, como no arquivo dele no macOS. Nunca é um endereço.
    AbrirApp {
        nome: String,
    },
    /// Positivo desce e negativo sobe.
    RolarLinhas {
        linhas: i32,
    },
    RolarPaginas {
        paginas: i32,
    },
    /// As teclas, apertadas juntas.
    Apertar {
        teclas: Vec<String>,
    },
}

/// Diz qual comando simples a pessoa pediu à assistente.
///
/// `fala_final` é a fala já completa, dita à assistente. **Nunca passe aqui o texto que a pessoa
/// está ditando para um documento**: uma frase dele poderia virar comando. `app_ativo` é o nome
/// inteiro do app que recebe as teclas, como "Google Chrome".
#[uniffi::export]
pub fn reconhecer_fala_a_assistente(
    fala_final: &str,
    app_ativo: Option<String>,
) -> Result<FalaReconhecida, ErroPonte> {
    let Some(comando) = reconhecer(fala_final, app_ativo.as_deref()) else {
        return Ok(FalaReconhecida::PrecisaDoModelo);
    };
    Ok(FalaReconhecida::Comando(match comando {
        Comando::Open(nome) => ComandoSimples::AbrirApp { nome: nome.into() },
        Comando::Scroll(Rolagem::Linhas(linhas)) => ComandoSimples::RolarLinhas { linhas },
        Comando::Scroll(Rolagem::Paginas(paginas)) => ComandoSimples::RolarPaginas { paginas },
        Comando::Press(teclas) => ComandoSimples::Apertar {
            teclas: teclas.iter().map(ToString::to_string).collect(),
        },
    }))
}
