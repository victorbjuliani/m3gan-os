//! Os estados da assistente, as mudanças permitidas e o que cada uma mostra ou fala.

#[cfg(test)]
mod testes;

/// Em que parte da tarefa a assistente está. Só existe com `1 <= atual <= total`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Passo {
    atual: u32,
    total: u32,
}

impl Passo {
    pub fn novo(atual: u32, total: u32) -> Option<Self> {
        (1..=total)
            .contains(&atual)
            .then_some(Self { atual, total })
    }

    pub fn atual(self) -> u32 {
        self.atual
    }

    pub fn total(self) -> u32 {
        self.total
    }
}

/// Cor única dos olhos e da etiqueta.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Cor {
    /// À disposição da pessoa.
    Osso,
    /// Trabalhando.
    Amarelo,
    /// Precisa da pessoa.
    Vermelho,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Estado {
    Esperando,
    Ouvindo,
    Pensando,
    Trabalhando(Passo),
    PedindoConfirmacao,
    ConferindoNaTela,
    Concluido,
    SemConfirmacao,
    Travou,
}

/// O que pode acontecer com a assistente.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Evento {
    Ouvir,
    Pensar,
    /// Começa a trabalhar ou passa para outro passo.
    Trabalhar(Passo),
    PedirConfirmacao,
    /// A pessoa disse sim, e o trabalho segue neste passo.
    Confirmar(Passo),
    Conferir,
    TerminarConferencia {
        com_prova: bool,
    },
    Travar,
    /// Volta a esperar. Vale para a interrupção, para o "não" a um pedido de
    /// confirmação e para o descanso depois que a tarefa termina.
    Parar,
}

/// O que o pé da etiqueta mostra sobre parar.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum LinhaDeParar {
    /// O botão de parar e o lembrete do Esc.
    BotaoELembrete,
    /// Só o lembrete: os botões da etiqueta já são o sim e o não.
    SoLembrete,
    /// Sem linha: não há o que interromper, ou a etiqueta já traz a saída.
    Nenhuma,
}

impl LinhaDeParar {
    /// Texto do botão, quando ele aparece.
    pub fn botao(self) -> Option<&'static str> {
        matches!(self, Self::BotaoELembrete).then_some("Parar")
    }

    /// Texto do lembrete, quando ele aparece. Na tela, "esc" é desenhado como tecla.
    pub fn lembrete(self) -> Option<&'static str> {
        match self {
            Self::BotaoELembrete => Some("ou aperte esc duas vezes"),
            Self::SoLembrete => Some("esc duas vezes também cancela"),
            Self::Nenhuma => None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct TransicaoInvalida {
    pub estado: Estado,
    pub evento: Evento,
}

impl Estado {
    /// Texto da etiqueta e da barra de menus.
    pub fn rotulo(self) -> String {
        match self {
            Self::Esperando => "Esperando uma tarefa".into(),
            Self::Ouvindo => "Ouvindo você".into(),
            Self::Pensando => "Pensando".into(),
            Self::Trabalhando(Passo { atual, total }) => {
                format!("Trabalhando, passo {atual} de {total}")
            }
            Self::PedindoConfirmacao => "Esperando a sua resposta".into(),
            Self::ConferindoNaTela => "Conferindo na tela".into(),
            Self::Concluido => "Tarefa concluída".into(),
            Self::SemConfirmacao => "Não consegui confirmar".into(),
            Self::Travou => "Travei, preciso de você".into(),
        }
    }

    pub fn cor(self) -> Cor {
        match self {
            Self::Esperando | Self::Ouvindo | Self::Concluido => Cor::Osso,
            Self::Pensando | Self::Trabalhando(_) | Self::ConferindoNaTela => Cor::Amarelo,
            Self::PedindoConfirmacao | Self::SemConfirmacao | Self::Travou => Cor::Vermelho,
        }
    }

    /// O que o pé da etiqueta mostra sobre parar. Há linha em todo estado com algo em andamento.
    pub fn linha_de_parar(self) -> LinhaDeParar {
        match self {
            Self::Ouvindo | Self::Pensando | Self::Trabalhando(_) | Self::ConferindoNaTela => {
                LinhaDeParar::BotaoELembrete
            }
            Self::PedindoConfirmacao => LinhaDeParar::SoLembrete,
            Self::Esperando | Self::Concluido | Self::SemConfirmacao | Self::Travou => {
                LinhaDeParar::Nenhuma
            }
        }
    }

    /// Única fonte das transições válidas. O que não está aqui é erro.
    pub fn depois(self, evento: Evento) -> Result<Self, TransicaoInvalida> {
        use Estado as E;
        use Evento as V;

        Ok(match (self, evento) {
            (
                E::Ouvindo
                | E::Pensando
                | E::Trabalhando(_)
                | E::PedindoConfirmacao
                | E::ConferindoNaTela
                | E::Concluido
                | E::SemConfirmacao
                | E::Travou,
                V::Parar,
            ) => E::Esperando,

            (
                E::Esperando | E::Pensando | E::Concluido | E::SemConfirmacao | E::Travou,
                V::Ouvir,
            ) => E::Ouvindo,

            (E::Ouvindo | E::Travou, V::Pensar) => E::Pensando,

            (E::Pensando | E::Trabalhando(_), V::Trabalhar(passo))
            | (E::PedindoConfirmacao, V::Confirmar(passo)) => E::Trabalhando(passo),

            (E::Pensando | E::Trabalhando(_), V::PedirConfirmacao) => E::PedindoConfirmacao,

            (E::Trabalhando(_) | E::SemConfirmacao, V::Conferir) => E::ConferindoNaTela,

            (E::ConferindoNaTela, V::TerminarConferencia { com_prova: true }) => E::Concluido,
            (E::ConferindoNaTela, V::TerminarConferencia { com_prova: false }) => E::SemConfirmacao,

            (
                E::Ouvindo
                | E::Pensando
                | E::Trabalhando(_)
                | E::PedindoConfirmacao
                | E::ConferindoNaTela,
                V::Travar,
            ) => E::Travou,

            (estado, evento) => return Err(TransicaoInvalida { estado, evento }),
        })
    }
}

/// Diz se a mudança merece aviso em voz alta. As outras ficam só na etiqueta.
pub fn merece_aviso_falado(anterior: Estado, atual: Estado) -> bool {
    match (anterior, atual) {
        // Outro passo da mesma tarefa.
        (Estado::Trabalhando(_), Estado::Trabalhando(_)) => false,
        (
            _,
            Estado::Trabalhando(_)
            | Estado::PedindoConfirmacao
            | Estado::Concluido
            | Estado::SemConfirmacao
            | Estado::Travou,
        ) => anterior != atual,
        (_, Estado::Esperando | Estado::Ouvindo | Estado::Pensando | Estado::ConferindoNaTela) => {
            false
        }
    }
}
