//! Uma ação, por que ela é feita e o que ela mudou na tela.

use freefall_gate::keys::reported_name;
use serde::Deserialize;

use crate::tela::sem_caixa;

/// Não guarda o número do elemento, que muda a cada tela.
#[derive(Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Passo {
    /// O que o passo faz, em palavras.
    pub intencao: String,
    pub acao: Acao,
    pub efeito: Efeito,
}

/// O alvo é sempre o nome do elemento.
#[derive(Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase", deny_unknown_fields)]
pub enum Acao {
    /// Um app ou um endereço.
    Abrir(String),
    Clicar(String),
    Escrever {
        alvo: String,
        texto: String,
    },
    /// As teclas, apertadas juntas.
    Apertar(Vec<String>),
    /// Em linhas. Positivo desce.
    Rolar(i32),
}

/// O que a tela mostrou depois da ação, e que não mostrava antes dela.
#[derive(Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Efeito {
    /// O app ou a janela da frente passa a ter este nome.
    Janela(String),
    Aparece(String),
    Some(String),
}

impl Acao {
    pub fn alvo(&self) -> Option<&str> {
        match self {
            Self::Clicar(alvo) | Self::Escrever { alvo, .. } => Some(alvo),
            Self::Abrir(_) | Self::Apertar(_) | Self::Rolar(_) => None,
        }
    }

    /// O que faz duas ações serem a mesma, com o alvo de nome `achado` ou o que ela cita: não entram
    /// a caixa, a ordem das teclas nem o outro nome de uma tecla.
    pub(crate) fn chave(&self, achado: Option<&str>) -> String {
        let alvo = achado.or(self.alvo()).unwrap_or_default();
        match self {
            Self::Abrir(nome) => format!("abrir {}", sem_caixa(nome)),
            Self::Clicar(_) => format!("clicar {}", sem_caixa(alvo)),
            Self::Escrever { texto, .. } => format!("escrever {}: {texto}", sem_caixa(alvo)),
            Self::Apertar(teclas) => {
                // Os mesmos nomes que as regras de risco usam: "backspace" e "delete" são a mesma.
                let nomes = teclas.iter().map(|tecla| reported_name(tecla, false));
                let mut teclas: Vec<_> = nomes.collect();
                teclas.sort();
                format!("apertar {}", teclas.join(" "))
            }
            Self::Rolar(linhas) => format!("rolar {}", linhas.signum()),
        }
    }
}
