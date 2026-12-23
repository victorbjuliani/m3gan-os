//! Quanto uma tarefa pode gastar antes de perguntar à pessoa se continua.

use std::collections::BTreeMap;

use serde::Deserialize;

/// Contados desde o pedido da pessoa ou do último sim dela para continuar. Um passo que dá
/// certo não zera a conta.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Tetos {
    pub planos: u32,
    pub passos: u32,
}

impl Default for Tetos {
    fn default() -> Self {
        Self {
            planos: 6,
            passos: 40,
        }
    }
}

/// O teto que a tarefa atingiu, com a quantidade.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Teto {
    Planos(u32),
    Passos(u32),
    MesmoPasso,
}

const FALHAS: u32 = 3;

/// O passo e, se o alvo foi achado, a descrição do elemento.
pub(crate) type Chave = (String, Option<String>);

/// O que a tarefa já gastou.
#[derive(Default)]
pub(crate) struct Contas {
    pub planos: u32,
    pub passos: u32,
    /// Quantas vezes cada passo falhou.
    falhas: BTreeMap<Chave, u32>,
}

impl Contas {
    /// Só para o passo feito sem o efeito ou sem o alvo na tela. Os que nem foram tentados,
    /// porque a tela mudou antes, não entram.
    pub fn falhou(&mut self, chave: Chave) {
        *self.falhas.entry(chave).or_default() += 1;
    }

    /// `sem_plano` diz se o próximo passo depende de um plano novo.
    pub fn teto(&self, tetos: Tetos, sem_plano: bool) -> Option<Teto> {
        // Quando o alvo faltou, ele pode ser qualquer elemento achado depois com aquele nome.
        let faltou = |(passo, elemento): &Chave| {
            let faltou = elemento
                .as_ref()
                .and_then(|_| self.falhas.get(&(passo.clone(), None)));
            faltou.copied().unwrap_or(0)
        };
        let mut falhas = self.falhas.iter();
        if falhas.any(|(chave, falhas)| falhas + faltou(chave) >= FALHAS) {
            Some(Teto::MesmoPasso)
        } else if self.passos >= tetos.passos {
            Some(Teto::Passos(tetos.passos))
        } else if sem_plano && self.planos >= tetos.planos {
            Some(Teto::Planos(tetos.planos))
        } else {
            None
        }
    }
}

impl Teto {
    /// O que a pessoa lê. Dos passos feitos, só os últimos, porque o texto também é falado.
    pub(crate) fn texto(self, feitos: &[String], travou: Option<&String>) -> String {
        let mut texto = match self {
            Self::Planos(1) => "Já tentei 1 caminho, e a tarefa não terminou.".into(),
            Self::Planos(n) => format!("Já tentei {n} caminhos, e a tarefa não terminou."),
            Self::Passos(1) => "Já fiz 1 passo, e a tarefa não terminou.".into(),
            Self::Passos(n) => format!("Já fiz {n} passos, e a tarefa não terminou."),
            Self::MesmoPasso => format!("O mesmo passo falhou {FALHAS} vezes."),
        };
        let ultimos = &feitos[feitos.len().saturating_sub(3)..];
        if !ultimos.is_empty() {
            texto += &format!(" Por último, fiz: {}.", ultimos.join("; "));
        }
        match travou {
            Some(passo) => texto += &format!(" Travei neste passo: {passo}."),
            None if feitos.is_empty() => texto += " Não consegui planejar nenhum passo.",
            None => {}
        }
        texto + " Quer que eu continue?"
    }
}
