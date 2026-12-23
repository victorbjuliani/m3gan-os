//! O passo que o modelo escreve, um por linha, em JSON.

use serde::Deserialize;

use crate::tela::{palavras, sem_caixa};
use crate::tetos::Falha;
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

    /// O que identifica o passo que falhou em `app`: não entram a intenção, a caixa do alvo
    /// nem a ordem das teclas. `achado` é o elemento em que ele foi feito.
    pub(crate) fn falha(&self, app: &str, achado: Option<&Elemento>) -> Falha {
        let com = |alvo: &str| match &self.acao {
            Acao::Abrir(nome) => format!("abrir {}", sem_caixa(nome)),
            Acao::Clicar(_) => format!("{app}: clicar {}", sem_caixa(alvo)),
            Acao::Escrever { texto, .. } => format!("{app}: escrever {}: {texto}", sem_caixa(alvo)),
            Acao::Apertar(teclas) => {
                let mut teclas: Vec<_> = teclas.iter().map(|tecla| sem_caixa(tecla)).collect();
                teclas.sort();
                format!("{app}: apertar {}", teclas.join(" "))
            }
            Acao::Rolar(linhas) => format!("{app}: rolar {}", linhas.signum()),
        };
        Falha {
            escrito: com(self.acao.alvo().unwrap_or_default()),
            achado: achado.map(|achado| (com(&achado.nome), achado.descricao())),
        }
    }
}

impl Efeito {
    /// `identidade` é a do app que o efeito cita, se é conhecida.
    pub(crate) fn vale(&self, tela: &Tela, identidade: Option<&str>) -> bool {
        match self {
            Self::Janela(nome) => tela.e_o_app(nome, identidade) || tela.tem_titulo(nome),
            Self::Aparece(texto) => tela.mostra(texto),
            Self::Some(texto) => !tela.mostra(texto),
        }
    }
}
