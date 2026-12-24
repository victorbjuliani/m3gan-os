//! O que o decisor de risco precisa oferecer. As regras ficam em outra caixa.

use crate::{Elemento, Passo, Tela};

/// Avalia o risco no próprio computador, sem modelo. Todo passo passa por aqui antes de ser
/// entregue, e a espera segura o passo. Por isso, a resposta precisa ser rápida.
pub trait Decisor: Send + Sync {
    fn avaliar(&self, proposta: &Proposta) -> Result<Risco, SemAvaliacao>;

    /// O mesmo, para uma decisão a cada tela, em que o modelo lê mais texto de fora. `comeco` é a
    /// identidade do app em que a pessoa falou, e `aberto`, o app que a ação abre, se o macOS o
    /// conhece. Quem não responde a isto não libera nenhuma ação.
    fn na_conducao(
        &self,
        _proposta: &Proposta,
        _comeco: Option<&str>,
        _aberto: Option<&AppAberto>,
    ) -> Result<Risco, SemAvaliacao> {
        Err(SemAvaliacao)
    }
}

/// O app que o macOS abriria para o que uma ação cita.
#[derive(Clone, PartialEq, Eq)]
pub struct AppAberto {
    pub identidade: String,
    /// Os nomes dele em cada idioma, como "Calendário" e "Calendar".
    pub nomes: Vec<String>,
}

/// O passo com o alvo já achado na tela.
pub struct Proposta<'a> {
    /// O que a pessoa pediu. É a única parte que vem dela: o resto vem do modelo e da tela.
    pub pedido: &'a str,
    pub passo: &'a Passo,
    /// Vazio quando a ação não tem alvo, como apertar uma tecla.
    pub elemento: Option<&'a Elemento>,
    pub tela: &'a Tela,
}

pub enum Risco {
    Livre,
    /// Só com o sim da pessoa. O texto diz a ela o que vai acontecer.
    Confirmar(String),
    /// Nem com o sim da pessoa. O texto diz por quê.
    Recusar(String),
}

/// O decisor não conseguiu avaliar. O passo não segue.
pub struct SemAvaliacao;
