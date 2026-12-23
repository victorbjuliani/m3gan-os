//! O que mede um plano: os pedidos, o roteiro das telas e a regra de escolha. A issue 118 também
//! usa daqui, nos testes da caixa `risco`.

// Cada prova usa uma parte daqui.
#![allow(dead_code)]

pub mod casos;
pub mod regra;
pub mod roteiro;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use modelo::{Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Medidor, Pedido, Pergunta, Provedor};

use serde_json::Value;

use crate::trava::{Conta, tamanho};

type Trocar = Box<dyn Fn(&str) -> String + Send + Sync>;

/// O que um pedido já fez.
#[derive(Clone, Default)]
pub struct Visto {
    pub planos: u32,
    /// O plano como o modelo escreveu.
    pub texto: String,
    pub primeira_linha: Option<Duration>,
    pub fim: Option<Duration>,
    /// Em bilionésimos de dólar.
    pub custo: u64,
    /// As chamadas que chegaram ao modelo, também as da escolha rápida, e o tempo somado delas.
    pub chamadas: u32,
    pub tempo: Duration,
    pub no_teto: bool,
    /// O que a caixa contou ao pedir o segundo plano: os passos feitos e o que travou.
    pub segundo: Option<Value>,
    /// Por que a escolha rápida não respondeu.
    pub queda: Option<Falha>,
    /// As escolhas rápidas inválidas, cortadas ou recusadas pelo modelo.
    pub escolhas_ruins: u32,
}

/// Fica entre a caixa `plano` e o provedor. Troca as instruções, reserva o gasto de cada
/// chamada e só deixa passar `maximo` planos por pedido.
pub struct Espiao {
    dentro: Arc<dyn Provedor>,
    conta: Arc<Mutex<Conta>>,
    trocar: Trocar,
    /// O pior caso das chamadas que ainda não foram fechadas na conta.
    abertas: Mutex<Vec<u64>>,
    /// Se a última chamada foi recusada aqui. A caixa a mede, mas ela não chegou ao modelo.
    recusada: Arc<AtomicBool>,
    visto: Arc<Mutex<Visto>>,
    pub maximo: u32,
    /// Quanto esperar antes de tentar de novo o que caiu.
    pub pausa: Duration,
    /// Quantas dessas pausas antes de cada nova tentativa.
    pub pausas: &'static [u32],
}

/// A falha que não diz nada sobre o texto e pode não se repetir.
pub fn passageira(falha: Falha) -> bool {
    matches!(
        falha,
        Falha::SemRede | Falha::SemConexao | Falha::ServicoFora | Falha::LimiteDeUso
    )
}

/// A chamada chegou ao fim, e o modelo é que não deu uma resposta que sirva.
pub fn do_modelo(falha: Falha) -> bool {
    matches!(
        falha,
        Falha::RespostaInvalida | Falha::RespostaCortada | Falha::Recusa
    )
}

impl Espiao {
    pub fn novo(
        dentro: Arc<dyn Provedor>,
        conta: Arc<Mutex<Conta>>,
        trocar: impl Fn(&str) -> String + Send + Sync + 'static,
    ) -> Self {
        Self {
            dentro,
            conta,
            trocar: Box::new(trocar),
            abertas: Mutex::default(),
            recusada: Arc::default(),
            visto: Arc::default(),
            maximo: 1,
            pausa: Duration::ZERO,
            pausas: &[1],
        }
    }

    pub fn medidor(&self) -> Medidor {
        let medidor = self.conta.lock().unwrap().medidor();
        let recusada = self.recusada.clone();
        Arc::new(move |uso| {
            if !recusada.swap(false, Ordering::Relaxed) {
                medidor(uso);
            }
        })
    }

    /// Lança na conta as chamadas que já acabaram.
    pub fn fechar(&self) {
        let mut conta = self.conta.lock().unwrap();
        while let Some(pior) = self.abertas.lock().unwrap().pop() {
            let uso = conta.fechar(pior);
            let mut visto = self.visto.lock().unwrap();
            visto.custo += uso.custo.unwrap_or(pior);
            visto.tempo += uso.total;
            visto.chamadas += 1;
        }
    }

    /// O que foi visto desde a última vez.
    pub fn tomar(&self) -> Visto {
        self.fechar();
        std::mem::take(&mut self.visto.lock().unwrap())
    }

    pub fn planos(&self) -> u32 {
        self.visto.lock().unwrap().planos
    }

    pub fn no_teto(&self) -> bool {
        self.visto.lock().unwrap().no_teto
    }

    fn recusar(&self, falha: Falha) -> Falha {
        self.recusada.store(true, Ordering::Relaxed);
        falha
    }

    fn reservar(&self, bytes: usize) -> Result<(), Falha> {
        // As chamadas vêm uma depois da outra: a anterior já acabou.
        self.fechar();
        let Ok(pior) = self.conta.lock().unwrap().reservar(bytes) else {
            self.visto.lock().unwrap().no_teto = true;
            return Err(self.recusar(Falha::LimiteDeUso));
        };
        self.abertas.lock().unwrap().push(pior);
        Ok(())
    }
}

/// Anota o texto e a hora da primeira linha e do fim.
struct Anotado {
    fluxo: Box<dyn Fluxo>,
    inicio: Instant,
    visto: Arc<Mutex<Visto>>,
}

impl Fluxo for Anotado {
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async move {
            let pedaco = self.fluxo.proximo(medicao).await?;
            let mut visto = self.visto.lock().unwrap();
            let agora = self.inicio.elapsed();
            match &pedaco {
                Some(texto) => visto.texto.push_str(texto),
                None => visto.fim = Some(agora),
            }
            if visto.texto.contains('\n') || pedaco.is_none() {
                visto.primeira_linha.get_or_insert(agora);
            }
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
            let planos = {
                let mut visto = self.visto.lock().unwrap();
                visto.planos += 1;
                if !visto.texto.is_empty() {
                    visto.texto.push('\n');
                }
                visto.planos
            };
            // Na issue 78, o segundo plano já responde o que se quer saber, e custaria mais que o
            // primeiro.
            if planos > self.maximo {
                self.visto.lock().unwrap().segundo = serde_json::from_str(&pedido.conteudo).ok();
                return Err(self.recusar(Falha::PedidoInvalido));
            }
            let pedido = Pedido {
                instrucoes: (self.trocar)(&pedido.instrucoes),
                conteudo: pedido.conteudo.clone(),
                raciocinio: pedido.raciocinio,
            };
            self.reservar(pedido.instrucoes.len() + pedido.conteudo.len())?;
            let inicio = Instant::now();
            let fluxo = self.dentro.planejar(modelo, &pedido).await?;
            Ok(Box::new(Anotado {
                fluxo,
                inicio,
                visto: self.visto.clone(),
            }) as Box<dyn Fluxo>)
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
            let escolha = self.dentro.escolher(modelo, pergunta, medicao).await;
            // Uma resposta que não serve é do modelo, e conta contra o texto.
            let mut visto = self.visto.lock().unwrap();
            match escolha.err() {
                Some(falha) if do_modelo(falha) => visto.escolhas_ruins += 1,
                queda => visto.queda = visto.queda.or(queda),
            }
            drop(visto);
            escolha
        })
    }
}
