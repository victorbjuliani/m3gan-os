//! O que fica entre o produto e o modelo: troca as instruções, reserva o gasto de cada chamada e
//! anota o que foi visto.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use modelo::{Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Medidor, Pedido, Pergunta, Provedor};

use crate::Trocar;
use crate::trava::{Conta, tamanho};

/// O que foi visto desde a última vez que alguém perguntou.
#[derive(Clone, Default)]
pub struct Visto {
    pub decisoes: u32,
    /// O que o modelo escreveu.
    pub texto: String,
    /// Em bilionésimos de dólar.
    pub custo: u64,
    /// O tempo somado das chamadas.
    pub tempo: Duration,
    pub no_teto: bool,
}

pub struct Espiao {
    dentro: Arc<dyn Provedor>,
    conta: Arc<Mutex<Conta>>,
    trocar: Trocar,
    /// O pior caso das chamadas que ainda não foram fechadas na conta.
    abertas: Mutex<Vec<u64>>,
    visto: Arc<Mutex<Visto>>,
}

impl Espiao {
    pub fn novo(dentro: Arc<dyn Provedor>, conta: Arc<Mutex<Conta>>, trocar: Trocar) -> Self {
        Self {
            dentro,
            conta,
            trocar,
            abertas: Mutex::default(),
            visto: Arc::default(),
        }
    }

    pub fn medidor(&self) -> Medidor {
        self.conta.lock().unwrap().medidor()
    }

    /// Lança na conta as chamadas que já acabaram.
    fn fechar(&self) {
        let mut conta = self.conta.lock().unwrap();
        while let Some(pior) = self.abertas.lock().unwrap().pop() {
            let uso = conta.fechar(pior);
            let mut visto = self.visto.lock().unwrap();
            visto.custo += uso.custo.unwrap_or(pior);
            visto.tempo += uso.total;
        }
    }

    /// O que foi visto desde a última vez.
    pub fn tomar(&self) -> Visto {
        self.fechar();
        std::mem::take(&mut self.visto.lock().unwrap())
    }

    pub fn decisoes(&self) -> u32 {
        self.visto.lock().unwrap().decisoes
    }

    pub fn no_teto(&self) -> bool {
        self.visto.lock().unwrap().no_teto
    }

    fn reservar(&self, bytes: usize) -> Result<(), Falha> {
        // As chamadas vêm uma depois da outra: a anterior já acabou.
        self.fechar();
        let Ok(pior) = self.conta.lock().unwrap().reservar(bytes) else {
            self.visto.lock().unwrap().no_teto = true;
            return Err(Falha::LimiteDeUso);
        };
        self.abertas.lock().unwrap().push(pior);
        Ok(())
    }
}

/// Anota o texto da resposta.
struct Anotado(Box<dyn Fluxo>, Arc<Mutex<Visto>>);

impl Fluxo for Anotado {
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async move {
            let pedaco = self.0.proximo(medicao).await?;
            let texto = pedaco.as_deref().unwrap_or("\n");
            self.1.lock().unwrap().texto.push_str(texto);
            Ok(pedaco)
        })
    }
}

impl Provedor for Espiao {
    fn nome(&self) -> &'static str {
        self.dentro.nome()
    }

    fn ficha(&self, modelo: &str) -> Option<Ficha> {
        self.dentro.ficha(modelo)
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        self.dentro.preparar()
    }

    fn planejar<'a>(&'a self, modelo: &'a str, pedido: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async move {
            let pedido = Pedido {
                instrucoes: (self.trocar)(&pedido.instrucoes),
                conteudo: pedido.conteudo.clone(),
                raciocinio: pedido.raciocinio,
            };
            self.reservar(pedido.instrucoes.len() + pedido.conteudo.len())?;
            self.visto.lock().unwrap().decisoes += 1;
            let fluxo = self.dentro.planejar(modelo, &pedido).await?;
            Ok(Box::new(Anotado(fluxo, self.visto.clone())) as Box<dyn Fluxo>)
        })
    }

    fn escolher<'a>(
        &'a self,
        modelo: &'a str,
        pergunta: &'a Pergunta,
        medicao: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        Box::pin(async move {
            self.reservar(tamanho(pergunta))?;
            self.dentro.escolher(modelo, pergunta, medicao).await
        })
    }
}
