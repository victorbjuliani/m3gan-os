//! Um modelo e telas de teste. Nada aqui usa rede.
#![allow(dead_code)]

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use m3gan_ponte::{Agora, Cerebro, ConfiguracaoDoCerebro, TarefaEmAndamento};
use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa,
};
use plano::{Elemento, Tela};
use tokio::sync::mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel};

pub const PRAZO: Duration = Duration::from_secs(5);

/// As linhas de um plano, e se ele fica preso depois delas.
pub type Plano = Result<(Vec<String>, bool), Falha>;

pub fn plano(linhas: &[&str]) -> Plano {
    Ok((linhas.iter().map(ToString::to_string).collect(), false))
}

pub fn preso(linhas: &[&str]) -> Plano {
    plano(linhas).map(|(linhas, _)| (linhas, true))
}

struct Falso {
    /// A posição que ele escolhe, com a confiança.
    escolha: Option<(usize, f64)>,
    planos: Mutex<VecDeque<Plano>>,
    pedidos: Arc<Mutex<Vec<String>>>,
    comecou: UnboundedSender<()>,
    soltou: UnboundedSender<()>,
}

/// O que o modelo de mentira conta: os planos pedidos, a resposta que ficou presa e a que foi
/// solta.
pub struct Modelo {
    pub pedidos: Arc<Mutex<Vec<String>>>,
    pub comecou: UnboundedReceiver<()>,
    pub soltou: UnboundedReceiver<()>,
}

struct Linhas {
    linhas: VecDeque<String>,
    preso: bool,
    comecou: UnboundedSender<()>,
    soltou: UnboundedSender<()>,
}

impl Drop for Linhas {
    fn drop(&mut self) {
        let _ = self.soltou.send(());
    }
}

impl Fluxo for Linhas {
    fn proximo<'a>(&'a mut self, _: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async {
            let linha = self.linhas.pop_front();
            if linha.is_none() && self.preso {
                let _ = self.comecou.send(());
                std::future::pending::<()>().await;
            }
            Ok(linha.map(|linha| linha + "\n"))
        })
    }
}

impl Provedor for Falso {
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
        let preco = Preco {
            normal,
            longo: None,
        };
        Some(Ficha {
            desliga_raciocinio: true,
            preco,
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(&'a self, _: &'a str, pedido: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        self.pedidos.lock().unwrap().push(pedido.conteudo.clone());
        Box::pin(async {
            let plano = self.planos.lock().unwrap().pop_front();
            let (linhas, preso) = plano.expect("pediu um plano a mais")?;
            Ok(Box::new(Linhas {
                linhas: linhas.into(),
                preso,
                comecou: self.comecou.clone(),
                soltou: self.soltou.clone(),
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
            Ok(Escolha {
                opcao: self.escolha.map(|(opcao, _)| opcao),
                confianca: self.escolha.map_or(0.1, |(_, confianca)| confianca),
            })
        })
    }
}

/// O modelo nunca sabe escolher, e a pessoa é quem escolhe.
pub fn tarefa(pedido: &str, planos: Vec<Plano>) -> (Arc<TarefaEmAndamento>, Modelo) {
    tarefa_com(pedido, planos, None)
}

pub fn tarefa_com(
    pedido: &str,
    planos: Vec<Plano>,
    escolha: Option<(usize, f64)>,
) -> (Arc<TarefaEmAndamento>, Modelo) {
    let (comecou, comecos) = unbounded_channel();
    let (soltou, soltos) = unbounded_channel();
    let pedidos = Arc::default();
    let falso = Falso {
        escolha,
        pedidos: Arc::clone(&pedidos),
        planos: Mutex::new(planos.into()),
        comecou,
        soltou,
    };
    let configuracao = ConfiguracaoDoCerebro {
        modelo_do_plano: "m".into(),
        modelo_da_escolha: "m".into(),
        limites: [("m".to_string(), 0.9)].into(),
    };
    let cerebro = Cerebro::com(vec![Arc::new(falso)], configuracao).unwrap();
    let modelo = Modelo {
        pedidos,
        comecou: comecos,
        soltou: soltos,
    };
    (cerebro.nova_tarefa(pedido.into()).unwrap(), modelo)
}

pub fn tela(janela: &str, botoes: &[&str], texto: &str) -> Tela {
    let elemento = |(numero, nome): (u32, &&str)| Elemento {
        numero,
        papel: "botão".into(),
        nome: nome.to_string(),
        detalhe: None,
    };
    Tela {
        app: "Mail".into(),
        identidade: Some("com.apple.mail".into()),
        janela: janela.into(),
        elementos: (1..).zip(botoes).map(elemento).collect(),
        texto: texto.into(),
    }
}

pub fn nome(agora: &Agora) -> &'static str {
    match agora {
        Agora::OlharDeNovo => "olhar",
        Agora::Esperar => "esperar",
        Agora::Agir { .. } => "agir",
        Agora::Confirmar { .. } => "confirmar",
        Agora::Escolher { .. } => "escolher",
        Agora::Continuar { .. } => "continuar",
        Agora::SemConfirmacao => "sem confirmação",
        Agora::Parar { .. } => "parar",
    }
}
