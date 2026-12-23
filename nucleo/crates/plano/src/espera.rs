//! A espera pela reação do app depois de cada ação.

use std::time::Duration;

use serde::Deserialize;

use crate::Tela;

/// Quanto esperar pelo efeito de um passo, em milissegundos.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Prazos {
    /// Clicar, escrever, apertar teclas e rolar.
    pub acao: u64,
    /// Abrir um app ou um endereço.
    pub abrir: u64,
}

impl Default for Prazos {
    fn default() -> Self {
        Self {
            acao: 1500,
            abrir: 5000,
        }
    }
}

pub(crate) enum Reacao {
    LerDeNovo,
    Assentou,
    PrazoAcabou,
    JanelaInesperada,
}

/// As leituras feitas depois de uma ação. O prazo corre da primeira, porque a ação também
/// leva tempo.
pub(crate) struct Leituras {
    prazo: Duration,
    inicio: Option<Duration>,
    renovado: bool,
    com_efeito: u8,
    ultima: Option<(Tela, Duration)>,
}

impl Leituras {
    pub(crate) fn nova(prazo: u64) -> Self {
        Self {
            prazo: Duration::from_millis(prazo),
            inicio: None,
            renovado: false,
            com_efeito: 0,
            ultima: None,
        }
    }

    /// O prazo continua a contar de onde contava.
    pub(crate) fn alongar(&mut self, prazo: u64) {
        self.prazo = self.prazo.max(Duration::from_millis(prazo));
    }

    pub(crate) fn desde_a_ultima(&self, agora: Duration) -> Duration {
        let ultima = self.ultima.as_ref();
        ultima.map_or(Duration::ZERO, |(_, hora)| agora.saturating_sub(*hora))
    }

    /// `efeito` diz se a tela mostra o efeito esperado, e `outra`, se ela é de um app que não
    /// tem a ver com o passo.
    pub(crate) fn ler(
        &mut self,
        tela: &Tela,
        agora: Duration,
        efeito: bool,
        outra: bool,
    ) -> Reacao {
        let ultima = self.ultima.replace((tela.clone(), agora));
        let ultima = ultima.as_ref().map(|(ultima, _)| ultima);
        let mesma_lista = ultima.is_some_and(|ultima| ultima.elementos == tela.elementos);
        let mesma_janela = ultima.is_some_and(|ultima| ultima.lugar() == tela.lugar());
        // Cada janela assenta sozinha: a nova ainda pode estar pela metade.
        let anteriores = if mesma_janela { self.com_efeito } else { 0 };
        self.com_efeito = if efeito { anteriores + 1 } else { 0 };
        if self.com_efeito == 3 || self.com_efeito == 2 && mesma_lista {
            return Reacao::Assentou;
        }
        if outra && mesma_janela && mesma_lista {
            return Reacao::JanelaInesperada;
        }
        if agora < *self.inicio.get_or_insert(agora) + self.prazo {
            return Reacao::LerDeNovo;
        }
        if self.renovado || ultima == Some(tela) {
            return Reacao::PrazoAcabou;
        }
        self.renovado = true;
        self.inicio = Some(agora);
        Reacao::LerDeNovo
    }
}
