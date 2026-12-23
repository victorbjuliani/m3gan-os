//! Quanto uma tarefa pode gastar antes de perguntar à pessoa se continua.

use serde::Deserialize;

use crate::tela::{conhecida, mesmo_app};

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

const FALHAS: usize = 3;

/// Um passo que falhou.
pub(crate) struct Falha {
    /// O nome e a identidade do app. Vazio para abrir, que é o mesmo passo em qualquer um.
    pub app: Option<(String, Option<String>)>,
    /// O passo com o alvo que o modelo escreveu.
    pub escrito: String,
    /// O passo com o nome do elemento achado, e a descrição dele. Vazio se o alvo faltou.
    pub achado: Option<(String, String)>,
}

/// O que a tarefa já gastou.
#[derive(Default)]
pub(crate) struct Contas {
    pub planos: u32,
    pub passos: u32,
    /// Só os passos feitos sem o efeito ou sem o alvo na tela. Os que nem foram tentados, porque
    /// a tela mudou antes, não entram.
    pub falhas: Vec<Falha>,
}

impl Contas {
    /// `sem_plano` diz se o próximo passo depende de um plano novo.
    pub fn teto(&self, tetos: Tetos, sem_plano: bool) -> Option<Teto> {
        if self.falhas.iter().any(|falha| self.vezes(falha) >= FALHAS) {
            Some(Teto::MesmoPasso)
        } else if self.passos >= tetos.passos {
            Some(Teto::Passos(tetos.passos))
        } else if sem_plano && self.planos >= tetos.planos {
            Some(Teto::Planos(tetos.planos))
        } else {
            None
        }
    }

    /// Quantas vezes o mesmo passo falhou: no mesmo elemento ou, se o alvo faltou, com o nome
    /// que levou a ele ou que é o dele.
    fn vezes(&self, falha: &Falha) -> usize {
        let no_app = |outra: &&Falha| match (&outra.app, &falha.app) {
            (Some((nome, dela)), Some((outro, dele))) => {
                // Uma falha sem identidade não junta dois apps que a têm.
                let junta =
                    conhecida(dele.as_deref()).is_some() || conhecida(dela.as_deref()).is_none();
                junta && mesmo_app((nome, dela.as_deref()), (outro, dele.as_deref()))
            }
            _ => true,
        };
        let mesmo = |outra: &&Falha| match &outra.achado {
            Some(_) => outra.achado == falha.achado,
            None => {
                let dele = falha.achado.as_ref().map(|(dele, _)| dele);
                outra.escrito == falha.escrito || Some(&outra.escrito) == dele
            }
        };
        self.falhas.iter().filter(no_app).filter(mesmo).count()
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
            None if matches!(self, Self::Planos(_)) => {
                texto += " Travei na hora de planejar o próximo passo.";
            }
            None => {}
        }
        texto + " Quer que eu continue?"
    }
}
