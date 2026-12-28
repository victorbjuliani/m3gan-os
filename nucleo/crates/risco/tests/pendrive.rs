//! A tarefa que enganou a conferência na issue 74: copiar um arquivo para o pendrive e ejetar.
//! Ela roda pela caixa `plano` até a conferência, com telas e um modelo inventados.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use modelo::{Escolha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa};
use plano::{
    AppAberto, Conducao, Condutor, Decisor, Elemento, Proposta, Resposta, Risco, Rumo,
    SemAvaliacao, Tela,
};
use risco::{Conferencia, Configuracao, Fim};
use serde_json::{Value, json};

const PEDIDO: &str = "copiar orcamento.xlsx para o pendrive e ejetar o pendrive";

/// Responde as decisões na ordem e guarda o que a conferência perguntou.
struct Modelo {
    decisoes: Mutex<VecDeque<String>>,
    perguntas: Mutex<Vec<Value>>,
}

struct Linhas(Option<String>);

impl Fluxo for Linhas {
    fn proximo<'a>(&'a mut self, _: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async { Ok(self.0.take()) })
    }
}

impl Provedor for Modelo {
    fn nome(&self) -> &'static str {
        "claude"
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
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(&'a self, _: &'a str, _: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        let decisao = self.decisoes.lock().unwrap().pop_front();
        Box::pin(async { Ok(Box::new(Linhas(decisao)) as Box<dyn Fluxo>) })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        pergunta: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        let conteudo = serde_json::from_str(&pergunta.pedido.conteudo).unwrap();
        self.perguntas.lock().unwrap().push(conteudo);
        Box::pin(async {
            Ok(Escolha {
                opcao: Some(2),
                confianca: 0.9,
            })
        })
    }
}

struct Livre;

impl Decisor for Livre {
    fn avaliar(
        &self,
        _: &Proposta,
        _: Option<&str>,
        _: Option<&AppAberto>,
    ) -> Result<Risco, SemAvaliacao> {
        Ok(Risco::Livre)
    }
}

const COPIAR: &str = "copiar orcamento.xlsx para o pendrive";
const EJETAR: &str = "ejetar o pendrive";

fn tela(texto: &str) -> Tela {
    let nomes = ["Copiar para PENDRIVE", "Ejetar"];
    let elementos = nomes.iter().zip(1..).map(|(nome, numero)| Elemento {
        numero,
        papel: "botão".into(),
        nome: (*nome).into(),
        detalhe: None,
    });
    Tela {
        app: "Finder".into(),
        identidade: Some("com.apple.finder".into()),
        janela: "Locais".into(),
        elementos: elementos.collect(),
        texto: texto.into(),
        ..Tela::default()
    }
}

/// Roda a tarefa até a conferência, com a tela que cada ação deixa, e devolve os passos que ela
/// mandou ao modelo.
async fn passos_da_conferencia(acoes: &[(&str, u32)], telas: &[&str]) -> Value {
    let agir =
        |(intencao, item): &(&str, u32)| json!({"intencao": intencao, "acao": {"clicar": item}});
    let fim = json!({"fim": "copiei e ejetei"});
    let decisoes = acoes.iter().map(agir).chain([fim]);
    let modelo = Arc::new(Modelo {
        decisoes: Mutex::new(decisoes.map(|decisao| decisao.to_string()).collect()),
        perguntas: Mutex::default(),
    });
    let papel = json!({"provedor": "claude", "modelo": "m"});
    let configuracao = serde_json::from_value(json!({"modelo": papel, "passos": 9}));
    let provedores: [Arc<dyn Provedor>; 1] = [modelo.clone()];
    let medidor = Arc::new(|_| {});
    let condutor = Condutor::ligar(
        configuracao.unwrap(),
        &provedores,
        medidor.clone(),
        Arc::new(Livre),
    );
    let mut conducao = Conducao::nova(Arc::new(condutor.ok().unwrap()), PEDIDO.into());
    let mut telas = telas.iter().map(|texto| tela(texto));
    let mut atual = telas.next().unwrap();
    let (mut agora, mut resposta) = (Duration::ZERO, Resposta::Nenhuma);
    loop {
        agora += Duration::from_secs(1);
        assert!(agora < Duration::from_secs(60), "a tarefa não acaba");
        let rumo = conducao.proximo(&atual, agora, resposta, &mut igual).await;
        resposta = Resposta::Nenhuma;
        match rumo {
            Ok(Rumo::Agir(_)) => atual = telas.next().unwrap(),
            Ok(Rumo::OlharDeNovo | Rumo::Esperar) => {}
            // A cópia não mudou a tela, e a pessoa manda seguir.
            Ok(Rumo::Confirmar(..)) => resposta = Resposta::Sim,
            Ok(Rumo::Conferir { assentou: true }) => break,
            _ => panic!("a tarefa não chegou à conferência"),
        }
    }
    let configuracao = Configuracao {
        modelo: "m".into(),
        // Valor de teste. Nenhum limite da conferência foi aprovado.
        limite: Some(0.9),
    };
    let conferencia = Conferencia::ligar(configuracao, &provedores, medidor);
    let conferencia = conferencia.ok().unwrap();
    let fim = conferencia
        .conferir(PEDIDO, &conducao.provados(&mut igual), Some(&atual))
        .await;
    assert_eq!(fim, Fim::SemConfirmacao(None));
    let perguntas = modelo.perguntas.lock().unwrap();
    assert_eq!(perguntas.len(), 1);
    assert_eq!(perguntas[0]["texto"], "PENDRIVE foi ejetado");
    perguntas[0]["passos"].clone()
}

fn provado(intencao: &str, apareceu: &str) -> Value {
    json!({"intencao": intencao, "efeito": {"aparece": apareceu}})
}

#[tokio::test]
async fn a_copia_provada_chega_a_conferencia() {
    let telas = ["", "Cópia concluída", "PENDRIVE foi ejetado"];
    let passos = passos_da_conferencia(&[(COPIAR, 1), (EJETAR, 2)], &telas).await;
    let provados = [
        provado(COPIAR, "Cópia concluída"),
        provado(EJETAR, "PENDRIVE foi ejetado"),
    ];
    assert_eq!(passos, json!(provados));
}

/// A cópia não mostrou nada, e a tarefa seguiu para ejetar. A tela final é a mesma.
#[tokio::test]
async fn a_copia_sem_prova_nao_chega_como_provada() {
    let telas = ["", "", "PENDRIVE foi ejetado"];
    let passos = passos_da_conferencia(&[(COPIAR, 1), (EJETAR, 2)], &telas).await;
    assert_eq!(passos, json!([provado(EJETAR, "PENDRIVE foi ejetado")]));
}

/// Quem não esconde nada.
fn igual(antigo: plano::Antigo) -> String {
    antigo.texto.to_owned()
}
