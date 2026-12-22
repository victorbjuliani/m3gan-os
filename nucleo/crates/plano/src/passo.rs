//! O passo que o modelo escreve, um por linha, em JSON.

use serde::Deserialize;

use crate::Tela;
use crate::tela::palavras;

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
}

impl Efeito {
    pub(crate) fn vale(&self, tela: &Tela) -> bool {
        match self {
            Self::Janela(nome) => tela.e_de(nome),
            Self::Aparece(texto) => tela.mostra(texto),
            Self::Some(texto) => !tela.mostra(texto),
        }
    }

    pub(crate) fn troca_de_janela(&self) -> bool {
        matches!(self, Self::Janela(_))
    }
}
