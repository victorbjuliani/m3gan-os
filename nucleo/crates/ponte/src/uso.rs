//! O que cada chamada ao modelo gastou.

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::Duration;

use modelo::{Desfecho, Medidor, Papel, Uso};

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum PapelDaChamada {
    Plano,
    /// A escolha rápida de onde clicar.
    Escolha,
    /// A conferência do fim.
    Conferencia,
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum DesfechoDaChamada {
    Concluida,
    /// O texto é o que a pessoa lê.
    Falhou {
        texto: String,
    },
    Cancelada,
}

/// Uma chamada medida. Não tem campo para texto do pedido, da tela ou da resposta. O que o
/// provedor não informou fica vazio.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct UsoDaChamada {
    pub papel: PapelDaChamada,
    pub modelo: String,
    pub desfecho: DesfechoDaChamada,
    /// Tokens de entrada fora do cache.
    pub entrada: Option<u64>,
    pub cache_gravado: Option<u64>,
    pub cache_lido: Option<u64>,
    pub saida: Option<u64>,
    pub ate_primeiro_texto: Option<Duration>,
    pub total: Duration,
    /// Estimativa em bilionésimos de dólar.
    pub custo: Option<u64>,
}

/// As chamadas de uma tarefa, na ordem em que acabaram.
#[derive(Clone, Default)]
pub(crate) struct Usos(Arc<Mutex<Vec<UsoDaChamada>>>);

impl Usos {
    /// A conferência do fim usa o papel de escolha da caixa `modelo`, e aqui ele se separa.
    pub fn medidor(&self, conferencia: bool) -> Medidor {
        let usos = self.clone();
        Arc::new(move |uso: Uso| {
            let papel = match uso.papel {
                _ if conferencia => PapelDaChamada::Conferencia,
                Papel::Plano => PapelDaChamada::Plano,
                Papel::Escolha => PapelDaChamada::Escolha,
            };
            let desfecho = match uso.desfecho {
                Desfecho::Concluida => DesfechoDaChamada::Concluida,
                Desfecho::Cancelada => DesfechoDaChamada::Cancelada,
                Desfecho::Falhou(falha) => DesfechoDaChamada::Falhou {
                    texto: falha.to_string(),
                },
            };
            usos.abrir().push(UsoDaChamada {
                papel,
                modelo: uso.modelo,
                desfecho,
                entrada: uso.tokens.entrada,
                cache_gravado: uso.tokens.cache_gravado,
                cache_lido: uso.tokens.cache_lido,
                saida: uso.tokens.saida,
                ate_primeiro_texto: uso.ate_primeiro_token,
                total: uso.total,
                custo: uso.custo,
            });
        })
    }

    pub fn todos(&self) -> Vec<UsoDaChamada> {
        self.abrir().clone()
    }

    fn abrir(&self) -> MutexGuard<'_, Vec<UsoDaChamada>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}
