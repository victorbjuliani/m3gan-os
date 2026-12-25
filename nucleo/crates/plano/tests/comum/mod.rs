//! Um provedor, um decisor e telas de teste. Nada aqui usa rede.
#![allow(dead_code)]

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Raciocinio,
    Tarifa,
};
use plano::{
    Configuracao, Decisor, Elemento, Planejador, Proposta, Resposta, Risco, SemAvaliacao, Tarefa,
    Tela, Volta,
};

pub type Linhas = Vec<Result<String, Falha>>;
pub type Planos = Vec<Result<Linhas, Falha>>;
type Escolher = Box<dyn Fn(&Pergunta) -> Result<Escolha, Falha> + Send + Sync>;
type Avaliar = Box<dyn Fn(&Proposta) -> Result<Risco, SemAvaliacao> + Send + Sync>;

/// Responde os planos na ordem e guarda o que recebeu.
pub struct Modelo {
    planos: Mutex<VecDeque<Result<Linhas, Falha>>>,
    escolher: Escolher,
    pub pedidos: Mutex<Vec<(String, String, Raciocinio)>>,
    pub perguntas: Mutex<Vec<(String, String, Vec<String>)>>,
}

struct Pedacos(std::vec::IntoIter<Result<String, Falha>>);

impl Fluxo for Pedacos {
    fn proximo<'a>(&'a mut self, _: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async { self.0.next().transpose() })
    }
}

impl Provedor for Modelo {
    fn nome(&self) -> &'static str {
        "teste"
    }

    fn ficha(&self, _: &str) -> Option<Ficha> {
        let nada = Tarifa {
            entrada: 0,
            cache_gravado: 0,
            cache_lido: 0,
            saida: 0,
        };
        Some(Ficha {
            desliga_raciocinio: true,
            preco: Preco {
                normal: nada,
                longo: None,
            },
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        Box::pin(async { Err(Falha::ChaveInvalida) })
    }

    fn planejar<'a>(&'a self, _: &'a str, pedido: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async move {
            let recebido = (
                pedido.instrucoes.clone(),
                pedido.conteudo.clone(),
                pedido.raciocinio,
            );
            self.pedidos.lock().unwrap().push(recebido);
            // Dá a vez, como uma chamada de rede daria.
            tokio::task::yield_now().await;
            let plano = self.planos.lock().unwrap().pop_front();
            let linhas = plano.expect("pediu um plano a mais")?;
            Ok(Box::new(Pedacos(linhas.into_iter())) as Box<dyn Fluxo>)
        })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        pergunta: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        Box::pin(async move {
            // Dá a vez, como uma chamada de rede daria.
            tokio::task::yield_now().await;
            self.perguntas.lock().unwrap().push((
                pergunta.pedido.instrucoes.clone(),
                pergunta.pedido.conteudo.clone(),
                pergunta.opcoes.clone(),
            ));
            (self.escolher)(pergunta)
        })
    }
}

/// Guarda, de cada avaliação, a intenção, o número do elemento e o pedido.
pub struct Regras {
    avaliar: Avaliar,
    pub vistos: Mutex<Vec<(String, Option<u32>, String)>>,
}

impl Decisor for Regras {
    fn avaliar(&self, proposta: &Proposta) -> Result<Risco, SemAvaliacao> {
        self.vistos.lock().unwrap().push((
            proposta.passo.intencao.clone(),
            proposta.elemento.map(|elemento| elemento.numero),
            proposta.pedido.to_owned(),
        ));
        (self.avaliar)(proposta)
    }
}

pub struct Cena {
    pub modelo: Arc<Modelo>,
    pub regras: Arc<Regras>,
    pub tarefa: Tarefa,
    pub agora: Duration,
}

pub fn modelo(
    planos: Planos,
    escolher: impl Fn(&Pergunta) -> Result<Escolha, Falha> + Send + Sync + 'static,
) -> Arc<Modelo> {
    Arc::new(Modelo {
        planos: Mutex::new(planos.into()),
        escolher: Box::new(escolher),
        pedidos: Mutex::default(),
        perguntas: Mutex::default(),
    })
}

pub fn configuracao(rapido: bool, limites: &str) -> Configuracao {
    com_tetos(rapido, limites, "{}")
}

pub fn com_tetos(rapido: bool, limites: &str, tetos: &str) -> Configuracao {
    let papel = r#"{"provedor": "teste", "modelo": "m"}"#;
    serde_json::from_str(&format!(
        r#"{{"modelos": {{"plano": {papel}, "escolha": {papel}}},
            "caminho_rapido": {rapido}, "limites": {limites}, "tetos": {tetos}}}"#
    ))
    .unwrap()
}

pub fn regras(
    avaliar: impl Fn(&Proposta) -> Result<Risco, SemAvaliacao> + Send + Sync + 'static,
) -> Arc<Regras> {
    Arc::new(Regras {
        avaliar: Box::new(avaliar),
        vistos: Mutex::default(),
    })
}

pub const PEDIDO: &str = "mandar a proposta para a Marina";

pub fn cena(modelo: Arc<Modelo>, regras: Arc<Regras>, rapido: bool) -> Cena {
    cena_com(modelo, regras, configuracao(rapido, r#"{"m": 0.9}"#))
}

pub fn cena_com(modelo: Arc<Modelo>, regras: Arc<Regras>, configuracao: Configuracao) -> Cena {
    let provedores: [Arc<dyn Provedor>; 1] = [modelo.clone()];
    let planejador = Planejador::ligar(configuracao, &provedores, Arc::new(|_| {}), regras.clone());
    let planejador = Arc::new(planejador.ok().unwrap());
    Cena {
        modelo,
        regras,
        tarefa: Tarefa::nova(planejador, PEDIDO.into()),
        agora: Duration::from_secs(100),
    }
}

impl Cena {
    /// Uma leitura só, tantos milissegundos depois da anterior.
    pub async fn ler(&mut self, tela: &Tela, depois: u64, resposta: Resposta) -> String {
        self.agora += Duration::from_millis(depois);
        contar(self.tarefa.proximo(tela, self.agora, resposta).await)
    }

    /// Lê a mesma tela a cada segundo enquanto a tarefa esperar o app.
    pub async fn proximo(&mut self, tela: &Tela, resposta: Resposta) -> String {
        let mut volta = self.ler(tela, 1000, resposta).await;
        for _ in 0..20 {
            if volta != "esperar" {
                return volta;
            }
            volta = self.ler(tela, 1000, Resposta::Nenhuma).await;
        }
        panic!("a espera não termina")
    }

    /// Relê a mesma tela enquanto a tarefa pedir.
    pub async fn seguir(&mut self, tela: &Tela) -> String {
        for _ in 0..20 {
            let volta = self.proximo(tela, Resposta::Nenhuma).await;
            if volta != "olhar" {
                return volta;
            }
        }
        panic!("só pede para olhar de novo")
    }

    pub fn planos(&self) -> usize {
        self.modelo.pedidos.lock().unwrap().len()
    }

    pub fn escolhas(&self) -> usize {
        self.modelo.perguntas.lock().unwrap().len()
    }
}

/// A volta em texto, para comparar. Os tipos não têm `Debug` de propósito.
pub fn contar(volta: Result<Volta, Falha>) -> String {
    let numero = |elemento: Option<Elemento>| elemento.map_or(0, |elemento| elemento.numero);
    match volta {
        Err(falha) => format!("falha {falha:?}"),
        Ok(Volta::OlharDeNovo) => "olhar".into(),
        Ok(Volta::Agir(passo, elemento)) => {
            format!("agir {} em {}", passo.intencao, numero(elemento))
        }
        Ok(Volta::Confirmar(passo, elemento, motivo)) => format!(
            "confirmar {} em {}: {motivo}",
            passo.intencao,
            numero(elemento)
        ),
        Ok(Volta::Perguntar(opcoes)) => {
            let numeros: Vec<_> = opcoes.iter().map(|o| o.numero.to_string()).collect();
            format!("perguntar {}", numeros.join(" "))
        }
        Ok(Volta::Esperar) => "esperar".into(),
        Ok(Volta::Conferir { assentou: true }) => "conferir".into(),
        Ok(Volta::Conferir { assentou: false }) => "conferir sem assentar".into(),
        Ok(Volta::Parar(motivo)) => format!("parar: {}", motivo.texto()),
    }
}

/// Os elementos vêm como "nome" ou "nome | detalhe", numerados a partir de 1.
pub fn tela(janela: &str, nomes: &[&str], texto: &str) -> Tela {
    let elementos = nomes.iter().zip(1..).map(|(nome, numero)| {
        let (nome, detalhe) = match nome.split_once(" | ") {
            Some((nome, detalhe)) => (nome, Some(detalhe.to_owned())),
            None => (*nome, None),
        };
        Elemento {
            numero,
            papel: "botão".into(),
            nome: nome.into(),
            detalhe,
        }
    });
    Tela {
        incompleta: false,
        identidade: None,
        app: "Mail".into(),
        janela: janela.into(),
        elementos: elementos.collect(),
        texto: texto.into(),
    }
}

/// Um passo que clica em `alvo` e espera ler `efeito`.
pub fn clicar(alvo: &str, efeito: &str) -> String {
    passo(
        alvo,
        &format!(r#"{{"clicar": "{alvo}"}}"#),
        &format!(r#"{{"aparece": "{efeito}"}}"#),
    )
}

pub fn passo(intencao: &str, acao: &str, efeito: &str) -> String {
    format!(r#"{{"intencao": "{intencao}", "acao": {acao}, "efeito": {efeito}}}"#)
}

/// O modelo devolve o plano em pedaços, com cada linha inteira.
pub fn plano(linhas: &[String]) -> Result<Linhas, Falha> {
    Ok(linhas
        .iter()
        .map(|linha| Ok(format!("{linha}\n")))
        .collect())
}

pub fn sem_escolha(_: &Pergunta) -> Result<Escolha, Falha> {
    panic!("não devia perguntar")
}

pub fn opcao(opcao: Option<usize>, confianca: f64) -> Result<Escolha, Falha> {
    Ok(Escolha { opcao, confianca })
}

pub fn livre(_: &Proposta) -> Result<Risco, SemAvaliacao> {
    Ok(Risco::Livre)
}
