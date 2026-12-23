//! Um provedor de mentira, para o Swift provar o cancelamento e os erros sem usar a rede.

use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};

use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa,
};
use tokio::sync::Notify;

use crate::cerebro::{Cerebro, ConfiguracaoDoCerebro, ErroCerebro};

/// O que o provedor faz quando o cérebro prepara a conexão ou pede uma escolha. Ao responder,
/// escolhe sempre a primeira opção. `Prender` vale também para o plano, que para depois das
/// linhas dadas.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum Preparo {
    Responder,
    /// Só responde depois de `liberar`.
    ResponderDepois,
    RecusarChave,
    /// Nunca responde.
    Prender,
    EntrarEmPanico,
}

#[derive(uniffi::Object)]
pub struct ProvedorDeProva {
    preparo: Preparo,
    /// As linhas de todo plano.
    plano: Vec<String>,
    abertos: Arc<AtomicU32>,
    liberado: Notify,
}

#[uniffi::export]
impl ProvedorDeProva {
    #[uniffi::constructor(default(plano = []))]
    pub fn new(preparo: Preparo, plano: Vec<String>) -> Result<Arc<Self>, ErroCerebro> {
        let abertos = Arc::default();
        Ok(Arc::new(Self {
            preparo,
            plano,
            abertos,
            liberado: Notify::new(),
        }))
    }

    pub fn cerebro(
        self: Arc<Self>,
        configuracao: ConfiguracaoDoCerebro,
    ) -> Result<Arc<Cerebro>, ErroCerebro> {
        Cerebro::com(vec![self], configuracao)
    }

    pub fn liberar(&self) -> Result<(), ErroCerebro> {
        self.liberado.notify_one();
        Ok(())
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

impl ProvedorDeProva {
    async fn reagir(&self) -> Result<(), Falha> {
        let _aberto = self.abrir();
        match self.preparo {
            Preparo::Responder => Ok(()),
            Preparo::ResponderDepois => {
                self.liberado.notified().await;
                Ok(())
            }
            Preparo::RecusarChave => Err(Falha::ChaveInvalida),
            Preparo::Prender => std::future::pending().await,
            Preparo::EntrarEmPanico => panic!("falha proposital"),
        }
    }

    fn abrir(&self) -> Aberto {
        self.abertos.fetch_add(1, Ordering::SeqCst);
        Aberto(self.abertos.clone())
    }
}

struct Linhas {
    linhas: std::vec::IntoIter<String>,
    preso: bool,
    _aberto: Aberto,
}

impl Fluxo for Linhas {
    fn proximo<'a>(&'a mut self, _: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async {
            let linha = self.linhas.next();
            if linha.is_none() && self.preso {
                std::future::pending::<()>().await;
            }
            Ok(linha.map(|linha| linha + "\n"))
        })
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
        Box::pin(self.reagir())
    }

    fn planejar<'a>(&'a self, _: &'a str, _: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async {
            Ok(Box::new(Linhas {
                linhas: self.plano.clone().into_iter(),
                preso: matches!(self.preparo, Preparo::Prender),
                _aberto: self.abrir(),
            }) as Box<dyn Fluxo>)
        })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        Box::pin(async {
            self.reagir().await?;
            Ok(Escolha {
                opcao: Some(0),
                confianca: 1.0,
            })
        })
    }
}
