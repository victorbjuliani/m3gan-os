//! Um modelo e telas de teste. Nada aqui usa rede.
#![allow(dead_code)]

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use m3gan_ponte::{Agora, Cerebro, ConfiguracaoDoCerebro, TarefaEmAndamento, Tela};
use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa,
};
use plano::Elemento;
use tokio::sync::mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel};

pub const PRAZO: Duration = Duration::from_secs(5);

/// O que a conferência do fim responde: a posição da opção, com a confiança.
#[derive(Clone, Copy, Debug)]
pub enum Resposta {
    Diz(usize, f64),
    Falha(Falha),
    Presa,
}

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
    fins: Mutex<VecDeque<Resposta>>,
    escolhas: Arc<Mutex<Vec<String>>>,
    conferencias: Arc<Mutex<Vec<String>>>,
    planos: Mutex<VecDeque<Plano>>,
    pedidos: Arc<Mutex<Vec<String>>>,
    comecou: UnboundedSender<()>,
    soltou: UnboundedSender<()>,
}

/// O que o modelo de mentira conta: os planos pedidos, a resposta que ficou presa e a que foi
/// solta.
pub struct Modelo {
    pub pedidos: Arc<Mutex<Vec<String>>>,
    /// O que cada escolha rápida recebeu.
    pub escolhas: Arc<Mutex<Vec<String>>>,
    /// O modelo e o conteúdo de cada conferência do fim.
    pub conferencias: Arc<Mutex<Vec<String>>>,
    pub comecou: UnboundedReceiver<()>,
    pub soltou: UnboundedReceiver<()>,
}

/// Cada chamada gasta mil tokens de entrada e dez de saída, fora os do cache.
fn medir(medicao: &mut Medicao) {
    medicao.tokens.entrada = Some(1000);
    medicao.tokens.saida = Some(10);
    medicao.tokens.cache_gravado = Some(200);
    medicao.tokens.cache_lido = Some(300);
}

struct Solto(UnboundedSender<()>);

impl Drop for Solto {
    fn drop(&mut self) {
        let _ = self.0.send(());
    }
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
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        medir(medicao);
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
            entrada: 2,
            cache_gravado: 0,
            cache_lido: 0,
            saida: 3,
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
        modelo: &'a str,
        pergunta: &'a Pergunta,
        medicao: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        medir(medicao);
        Box::pin(async move {
            if !pergunta.opcoes[0].starts_with("Cada parte da tarefa") {
                let visto = format!("{} {}", pergunta.pedido.conteudo, pergunta.opcoes.join(" "));
                self.escolhas.lock().unwrap().push(visto);
            } else {
                let conferencia = format!("{modelo} {}", pergunta.pedido.conteudo);
                self.conferencias.lock().unwrap().push(conferencia);
                let fim = self.fins.lock().unwrap().pop_front();
                return match fim.expect("conferiu uma vez a mais") {
                    Resposta::Diz(opcao, confianca) => Ok(Escolha {
                        opcao: Some(opcao),
                        confianca,
                    }),
                    Resposta::Falha(falha) => Err(falha),
                    Resposta::Presa => {
                        let _solto = Solto(self.soltou.clone());
                        let _ = self.comecou.send(());
                        std::future::pending().await
                    }
                };
            }
            Ok(Escolha {
                opcao: self.escolha.map(|(opcao, _)| opcao),
                confianca: self.escolha.map_or(0.1, |(_, confianca)| confianca),
            })
        })
    }
}

/// O modelo nunca sabe escolher, e a pessoa é quem escolhe. A conferência também não sabe.
pub fn tarefa(pedido: &str, planos: Vec<Plano>) -> (Arc<TarefaEmAndamento>, Modelo) {
    tarefa_com(pedido, planos, None, &[Resposta::Diz(2, 0.99)])
}

pub fn tarefa_com(
    pedido: &str,
    planos: Vec<Plano>,
    escolha: Option<(usize, f64)>,
    fins: &[Resposta],
) -> (Arc<TarefaEmAndamento>, Modelo) {
    let (cerebro, modelo) = cerebro_com(planos, escolha, fins);
    (cerebro.nova_tarefa(pedido.into()).unwrap(), modelo)
}

/// Para a conferência do fim, que não tem limite aprovado.
pub const LIMITE_DE_TESTE: f64 = 0.8;

pub fn cerebro_com(
    planos: Vec<Plano>,
    escolha: Option<(usize, f64)>,
    fins: &[Resposta],
) -> (Arc<Cerebro>, Modelo) {
    cerebro_com_limite(planos, escolha, fins, Some(LIMITE_DE_TESTE))
}

pub fn cerebro_com_limite(
    planos: Vec<Plano>,
    escolha: Option<(usize, f64)>,
    fins: &[Resposta],
    limite_da_conferencia: Option<f64>,
) -> (Arc<Cerebro>, Modelo) {
    let (comecou, comecos) = unbounded_channel();
    let (soltou, soltos) = unbounded_channel();
    let modelo = Modelo {
        pedidos: Arc::default(),
        conferencias: Arc::default(),
        escolhas: Arc::default(),
        comecou: comecos,
        soltou: soltos,
    };
    let falso = Falso {
        escolha,
        fins: Mutex::new(fins.iter().copied().collect()),
        conferencias: modelo.conferencias.clone(),
        escolhas: modelo.escolhas.clone(),
        pedidos: modelo.pedidos.clone(),
        planos: Mutex::new(planos.into()),
        comecou,
        soltou,
    };
    let configuracao = ConfiguracaoDoCerebro {
        modelo_do_plano: "m".into(),
        modelo_da_escolha: "m".into(),
        limites: [("m".to_string(), 0.9)].into(),
        modelo_da_conferencia: "fim".into(),
        limite_da_conferencia,
    };
    let cerebro = Cerebro::com(vec![Arc::new(falso)], configuracao).unwrap();
    (cerebro, modelo)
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
        mensagens: vec![],
        incompleta: false,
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
        Agora::Concluido => "concluído",
        Agora::SemConfirmacao { .. } => "sem confirmação",
        Agora::Parar { .. } => "parar",
    }
}
