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
    Antigo, AppAberto, Conducao, Condutor, ConfiguracaoDaConducao, Decisor, Duvida, Elemento,
    Proposta, Resposta, Risco, Rumo, SemAvaliacao, Tela,
};
use serde_json::Value;

pub type Linhas = Vec<Result<String, Falha>>;
pub type Planos = Vec<Result<Linhas, Falha>>;

/// Responde as decisões na ordem e guarda o que recebeu.
pub struct Modelo {
    planos: Mutex<VecDeque<Result<Linhas, Falha>>>,
    pub pedidos: Mutex<Vec<(String, String, Raciocinio)>>,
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
        _: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        panic!("a condução não usa a escolha")
    }
}

pub fn modelo(planos: Planos) -> Arc<Modelo> {
    Arc::new(Modelo {
        planos: Mutex::new(planos.into()),
        pedidos: Mutex::default(),
    })
}

pub const PEDIDO: &str = "mandar a proposta para a Marina";

/// Pede o sim para "Enviar" e recusa "Terminal". Guarda o começo e a identidade do que se abre.
#[derive(Default)]
pub struct Regras(pub Mutex<Vec<(Option<String>, Option<String>)>>);

impl Decisor for Regras {
    fn avaliar(
        &self,
        proposta: &Proposta,
        comeco: Option<&str>,
        aberto: Option<&AppAberto>,
    ) -> Result<Risco, SemAvaliacao> {
        assert_eq!(proposta.pedido, PEDIDO);
        let aberto = aberto.map(|app| format!("{} {:?}", app.identidade, app.nomes));
        let visto = (comeco.map(Into::into), aberto);
        self.0.lock().unwrap().push(visto);
        let intencao = &proposta.passo.intencao;
        let nome = proposta.elemento.map(|elemento| elemento.nome.as_str());
        Ok(match (intencao.as_str(), nome) {
            ("abrir Terminal", _) => Risco::Recusar("mexer no Terminal".into()),
            ("sem resposta", _) => return Err(SemAvaliacao),
            ("enviar", _) | (_, Some("Enviar" | "Senha")) => {
                Risco::Confirmar("isto envia algo".into())
            }
            _ => Risco::Livre,
        })
    }
}

pub struct Cena {
    pub modelo: Arc<Modelo>,
    pub regras: Arc<Regras>,
    pub conducao: Conducao,
    pub agora: Duration,
}

pub fn acao(intencao: &str, acao: &str) -> String {
    format!(r#"{{"intencao": "{intencao}", "acao": {acao}}}"#)
}

pub fn clicar(n: u32) -> String {
    acao(&format!("clicar no {n}"), &format!(r#"{{"clicar": {n}}}"#))
}

pub fn rolar() -> String {
    acao("descer", r#"{"rolar": 3}"#)
}

pub fn fim() -> String {
    r#"{"fim": "pronto"}"#.into()
}

pub fn ligar(modelo: Arc<Modelo>, regras: Arc<dyn Decisor>, passos: u32) -> Conducao {
    ligar_com(sem_prazos(passos), modelo, regras)
}

fn sem_prazos(passos: u32) -> ConfiguracaoDaConducao {
    let papel = serde_json::json!({"provedor": "teste", "modelo": "m"});
    serde_json::from_value(serde_json::json!({"modelo": papel, "passos": passos})).unwrap()
}

fn ligar_com(
    configuracao: ConfiguracaoDaConducao,
    modelo: Arc<Modelo>,
    regras: Arc<dyn Decisor>,
) -> Conducao {
    let condutor = Condutor::ligar(configuracao, &[modelo], Arc::new(|_| {}), regras);
    Conducao::nova(Arc::new(condutor.ok().unwrap()), PEDIDO.into())
}

/// Como [`cena_de`], com a lista nova do que já foi feito, que só a medição liga.
pub fn cena_da_lista_nova(respostas: &[String], passos: u32) -> Cena {
    let respostas = respostas
        .iter()
        .map(|linha| plano(std::slice::from_ref(linha)));
    let mut cena = cena_de(respostas.collect(), passos);
    let provedor = [cena.modelo.clone() as Arc<dyn Provedor>];
    let regras = cena.regras.clone();
    let condutor = Condutor::ligar(sem_prazos(passos), &provedor, Arc::new(|_| {}), regras);
    let condutor = condutor.ok().unwrap().com_a_lista_nova();
    cena.conducao = Conducao::nova(Arc::new(condutor), PEDIDO.into());
    cena
}

pub fn cena_de(respostas: Planos, passos: u32) -> Cena {
    montar(sem_prazos(passos), respostas)
}

pub fn cena_com(configuracao: ConfiguracaoDaConducao, respostas: &[String]) -> Cena {
    let respostas = respostas
        .iter()
        .map(|linha| plano(std::slice::from_ref(linha)));
    montar(configuracao, respostas.collect())
}

fn montar(configuracao: ConfiguracaoDaConducao, respostas: Planos) -> Cena {
    let modelo = modelo(respostas);
    let regras = Arc::new(Regras::default());
    Cena {
        conducao: ligar_com(configuracao, modelo.clone(), regras.clone()),
        modelo,
        regras,
        agora: Duration::from_secs(100),
    }
}

pub fn cena(respostas: &[String]) -> Cena {
    cena_com(sem_prazos(40), respostas)
}

/// O rumo em texto. Os tipos não têm `Debug` de propósito.
pub fn contar(rumo: Result<Rumo, Falha>) -> String {
    match rumo {
        Err(falha) => format!("falha {falha:?}"),
        Ok(Rumo::OlharDeNovo) => "olhar".into(),
        Ok(Rumo::Esperar) => "esperar".into(),
        Ok(Rumo::Agir(escolhida)) => format!("agir: {}", escolhida.intencao),
        Ok(Rumo::Confirmar(escolhida, duvida)) => {
            let Duvida {
                risco,
                ja_feita,
                sem_efeito,
            } = duvida;
            let parte = |nome: &str, texto: Option<String>| {
                texto.map_or(String::new(), |texto| format!(" [{nome}: {texto}]"))
            };
            let porque = parte("risco", risco)
                + &parte(
                    "já feita",
                    ja_feita.map(|j| j.intencao + " > " + &j.mostrou),
                )
                + &parte("sem efeito", sem_efeito.map(|ultima| ultima.intencao));
            format!("confirmar: {}{porque}", escolhida.intencao)
        }
        Ok(Rumo::Conferir { assentou }) => format!("conferir {assentou}"),
        Ok(Rumo::Parar(motivo)) => format!("parar: {}", motivo.texto()),
    }
}

/// Quem não esconde nada.
pub fn igual(antigo: Antigo) -> String {
    antigo.texto.to_owned()
}

impl Cena {
    /// Uma leitura só, tantos milissegundos depois da anterior.
    pub async fn ler(&mut self, tela: &Tela, depois: u64, resposta: Resposta) -> String {
        self.agora += Duration::from_millis(depois);
        contar(
            self.conducao
                .proximo(tela, self.agora, resposta, &mut igual)
                .await,
        )
    }

    /// Lê a mesma tela até a condução pedir algo além de olhar ou esperar.
    pub async fn seguir(&mut self, tela: &Tela) -> String {
        for _ in 0..100 {
            let rumo = self.ler(tela, 100, Resposta::Nenhuma).await;
            if rumo != "olhar" && rumo != "esperar" {
                return rumo;
            }
        }
        panic!("a tarefa não sai do lugar")
    }

    pub async fn sim(&mut self, tela: &Tela) -> String {
        self.ler(tela, 100, Resposta::Sim).await
    }

    pub fn pedidos(&self) -> usize {
        self.modelo.pedidos.lock().unwrap().len()
    }

    /// O que o modelo leu em "feitos" no último pedido, e se ele pensou.
    pub fn feitos(&self) -> (Vec<String>, bool) {
        let pedidos = self.modelo.pedidos.lock().unwrap();
        let (_, conteudo, raciocinio) = pedidos.last().unwrap();
        let conteudo: Value = serde_json::from_str(conteudo).unwrap();
        let feitos = conteudo["feitos"].as_array().unwrap().iter().map(feito);
        (feitos.collect(), *raciocinio != Raciocinio::Desligado)
    }
}

/// Um aviso, ou uma ação como "clicar em botão: Abrir > janela: Mensagem (a tela não mudou)".
fn feito(feito: &Value) -> String {
    let Some(campos) = feito.as_object() else {
        return feito.as_str().unwrap().into();
    };
    let texto = |campo: &str| campos.get(campo).map(|texto| texto.as_str().unwrap());
    let mut linha = texto("fez").unwrap().to_owned();
    for campo in ["janela", "mostrou", "sumiu"] {
        if let Some(texto) = texto(campo) {
            linha += &format!(" > {campo}: {texto}");
        }
    }
    texto("resultado").map_or(linha.clone(), |resultado| format!("{linha} ({resultado})"))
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
        identidade: Some("com.apple.mail".into()),
        app: "Mail".into(),
        janela: janela.into(),
        elementos: elementos.collect(),
        texto: texto.into(),
    }
}

/// O modelo devolve o plano em pedaços, com cada linha inteira.
pub fn plano(linhas: &[String]) -> Result<Linhas, Falha> {
    Ok(linhas
        .iter()
        .map(|linha| Ok(format!("{linha}\n")))
        .collect())
}
