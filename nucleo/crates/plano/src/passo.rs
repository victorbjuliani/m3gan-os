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

    /// O que faz duas ações serem a mesma, com o alvo de nome `alvo`: não entram a caixa, a ordem
    /// das teclas nem o outro nome de uma tecla.
    pub(crate) fn chave(&self, alvo: &str) -> String {
        match self {
            Self::Abrir(nome) => format!("abrir {}", sem_caixa(nome)),
            Self::Clicar(_) => format!("clicar {}", sem_caixa(alvo)),
            Self::Escrever { texto, .. } => format!("escrever {}: {texto}", sem_caixa(alvo)),
            Self::Apertar(teclas) => {
                let tecla = |tecla: &String| match sem_caixa(tecla).as_str() {
                    "return" => "enter".into(),
                    "command" => "cmd".into(),
                    "control" => "ctrl".into(),
                    tecla => tecla.to_owned(),
                };
                let mut teclas: Vec<String> = teclas.iter().map(tecla).collect();
                teclas.sort();
                format!("apertar {}", teclas.join(" "))
            }
            Self::Rolar(linhas) => format!("rolar {}", linhas.signum()),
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

    /// O que identifica o passo que falhou em `lugar`: não entram a intenção, a caixa do alvo
    /// nem a ordem das teclas. `achado` é o elemento em que ele foi feito.
    pub(crate) fn falha(&self, lugar: &Tela, achado: Option<&Elemento>) -> Falha {
        let com = |alvo: &str| self.acao.chave(alvo);
        let abre = matches!(self.acao, Acao::Abrir(_));
        Falha {
            app: (!abre).then(|| (lugar.app.clone(), lugar.identidade.clone())),
            escrito: com(self.acao.alvo().unwrap_or_default()),
            achado: achado.map(|achado| (com(&achado.nome), achado.descricao())),
        }
    }
}
