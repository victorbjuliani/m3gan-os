//! O que cada chamada ao modelo gastou.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::Duration;

use modelo::{Desfecho, Falha, Medidor, Uso};

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum PapelDaChamada {
    /// A próxima ação, a cada tela.
    Decisao,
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
pub(crate) struct Usos(Arc<Mutex<Vec<UsoDaChamada>>>, Arc<AtomicBool>);

impl Usos {
    pub fn medidor(&self, conferencia: bool) -> Medidor {
        let usos = self.clone();
        Arc::new(move |uso: Uso| {
            if !matches!(uso.desfecho, Desfecho::Falhou(Falha::SemConexao)) {
                usos.1.store(true, Ordering::SeqCst);
            }
            let papel = if conferencia {
                PapelDaChamada::Conferencia
            } else {
                PapelDaChamada::Decisao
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

    /// Se algum pedido pode ter saído deste computador. Só não saiu o que não abriu a conexão.
    pub fn enviou(&self) -> bool {
        self.1.load(Ordering::SeqCst)
    }

    pub fn todos(&self) -> Vec<UsoDaChamada> {
        self.abrir().clone()
    }

    fn abrir(&self) -> MutexGuard<'_, Vec<UsoDaChamada>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}
