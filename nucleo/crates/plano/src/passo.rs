//! O passo que o modelo escreve, um por linha, em JSON.

use serde::Deserialize;

use crate::tela::{palavras, sem_caixa};
use crate::tetos::Chave;
use crate::{Elemento, Tela};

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

/// O que a tela precisa mostrar depois do passo, e que ainda não mostra antes dele.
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
}

impl Passo {
    pub(crate) fn ler(linha: &str) -> Option<Self> {
        let passo: Self = serde_json::from_str(linha).ok()?;
        let cheio = |texto: &String| !texto.trim().is_empty();
        let acao = match &passo.acao {
            Acao::Abrir(texto) | Acao::Clicar(texto) => cheio(texto),
            Acao::Escrever { alvo, .. } => cheio(alvo),
            Acao::Apertar(teclas) => !teclas.is_empty() && teclas.iter().all(cheio),
            Acao::Rolar(linhas) => *linhas != 0,
        };
        let (Efeito::Janela(efeito) | Efeito::Aparece(efeito) | Efeito::Some(efeito)) =
            &passo.efeito;
        // Um efeito sem palavra estaria em qualquer tela.
        let efeito = !palavras(efeito).trim().is_empty();
        (cheio(&passo.intencao) && acao && efeito).then_some(passo)
    }

    /// A mesma para o mesmo passo, seja qual for a intenção, a caixa, a ordem das teclas ou o
    /// nome que levou ao `achado`, o elemento em que ele foi feito.
    pub(crate) fn chave(&self, app: &str, achado: Option<&Elemento>) -> Chave {
        let alvo = |nome| sem_caixa(achado.map_or(nome, |achado| &achado.nome));
        let passo = match &self.acao {
            Acao::Abrir(nome) => format!("abrir {}", sem_caixa(nome)),
            Acao::Clicar(nome) => format!("{app}: clicar {}", alvo(nome)),
            Acao::Escrever { alvo: nome, texto } => {
                format!("{app}: escrever {}: {texto}", alvo(nome))
            }
            Acao::Apertar(teclas) => {
                let mut teclas: Vec<_> = teclas.iter().map(|tecla| sem_caixa(tecla)).collect();
                teclas.sort();
                format!("{app}: apertar {}", teclas.join(" "))
            }
            Acao::Rolar(linhas) => format!("{app}: rolar {}", linhas.signum()),
        };
        (passo, achado.map(Elemento::descricao))
    }
}

impl Efeito {
    pub(crate) fn vale(&self, tela: &Tela) -> bool {
        match self {
            Self::Janela(nome) => tela.e_de(nome),
            Self::Aparece(texto) => tela.mostra(texto),
            Self::Some(texto) => !tela.mostra(texto),
        }
    }
}
