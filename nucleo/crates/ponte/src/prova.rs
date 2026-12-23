//! Um provedor de mentira, para o Swift provar o cancelamento e os erros sem usar a rede.

use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};

use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa,
};

use crate::cerebro::{Cerebro, ConfiguracaoDoCerebro, ErroCerebro};

/// O que o provedor faz quando o cérebro prepara a conexão.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum Preparo {
    Responder,
    RecusarChave,
    /// Nunca responde.
    Prender,
    EntrarEmPanico,
}

#[derive(uniffi::Object)]
pub struct ProvedorDeProva {
    preparo: Preparo,
    abertos: Arc<AtomicU32>,
}

#[uniffi::export]
impl ProvedorDeProva {
    #[uniffi::constructor]
    pub fn new(preparo: Preparo) -> Result<Arc<Self>, ErroCerebro> {
        let abertos = Arc::default();
        Ok(Arc::new(Self { preparo, abertos }))
    }

    pub fn cerebro(
        self: Arc<Self>,
        configuracao: ConfiguracaoDoCerebro,
    ) -> Result<Arc<Cerebro>, ErroCerebro> {
        Cerebro::com(vec![self], configuracao)
    }

    /// Quantos pedidos ainda não foram fechados.
    pub fn abertos(&self) -> Result<u32, ErroCerebro> {
        Ok(self.abertos.load(Ordering::SeqCst))
    }
}

struct Aberto(Arc<AtomicU32>);

impl Drop for Aberto {
    fn drop(&mut self) {
        self.0.fetch_sub(1, Ordering::SeqCst);
    }
}

impl Provedor for ProvedorDeProva {
    fn nome(&self) -> &'static str {
        "claude"
    }

    fn ficha(&self, _: &str) -> Option<Ficha> {
        let normal = Tarifa {
            entrada: 0,
            cache_gravado: 0,
            cache_lido: 0,
            saida: 0,
        };
        Some(Ficha {
            desliga_raciocinio: true,
            preco: Preco {
                normal,
                longo: None,
            },
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        self.abertos.fetch_add(1, Ordering::SeqCst);
        let aberto = Aberto(self.abertos.clone());
        Box::pin(async move {
            let _aberto = aberto;
            match self.preparo {
                Preparo::Responder => Ok(()),
                Preparo::RecusarChave => Err(Falha::ChaveInvalida),
                Preparo::Prender => std::future::pending().await,
                Preparo::EntrarEmPanico => panic!("falha proposital"),
            }
        })
    }

    fn planejar<'a>(&'a self, _: &'a str, _: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async { Err(Falha::SemRede) })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        Box::pin(async { Err(Falha::SemRede) })
    }
}
