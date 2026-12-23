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

impl Falha {
    /// Uma falha sem identidade não junta dois apps que a têm: só quem tem serve de `referencia`
    /// para quem não tem. Abrir é de qualquer app, mas não junta as falhas dos outros.
    fn no_app_de(&self, referencia: &Self) -> bool {
        let (Some((nome, dela)), Some((outro, dele))) = (&self.app, &referencia.app) else {
            return self.app.is_none();
        };
        let (dela, dele) = (dela.as_deref(), dele.as_deref());
        let junta = conhecida(dele).is_some() || conhecida(dela).is_none();
        junta && mesmo_app((nome, dela), (outro, dele))
    }

    /// No mesmo elemento ou, se o alvo faltou, com o nome que levou a ele ou que é o dele.
    fn no_alvo_de(&self, referencia: &Self) -> bool {
        match &self.achado {
            Some(_) => self.achado == referencia.achado,
            None => {
                let dele = referencia.achado.as_ref().map(|(dele, _)| dele);
                self.escrito == referencia.escrito || Some(&self.escrito) == dele
            }
        }
    }
}

impl Contas {
    /// `sem_plano` diz se o próximo passo depende de um plano novo.
    pub fn teto(&self, tetos: Tetos, sem_plano: bool) -> Option<Teto> {
        if self.repetiu() {
            Some(Teto::MesmoPasso)
        } else if self.passos >= tetos.passos {
            Some(Teto::Passos(tetos.passos))
        } else if sem_plano && self.planos >= tetos.planos {
            Some(Teto::Planos(tetos.planos))
        } else {
            None
        }
    }

    /// O app pode ser conhecido por uma falha, e o elemento, por outra.
    fn repetiu(&self) -> bool {
        let falhas = || self.falhas.iter();
        falhas().any(|app| {
            let no_app = || falhas().filter(|falha| falha.no_app_de(app));
            no_app().any(|alvo| no_app().filter(|falha| falha.no_alvo_de(alvo)).count() >= FALHAS)
        })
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
