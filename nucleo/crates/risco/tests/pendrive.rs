//! A tarefa que enganou a conferência na issue 74: copiar um arquivo para o pendrive e ejetar.
//! Ela roda pela caixa `plano` até a conferência, com telas e um modelo inventados.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use modelo::{Escolha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa};
use plano::{
    Decisor, Elemento, Planejador, Proposta, Resposta, Risco, SemAvaliacao, Tarefa, Tela, Volta,
};
use risco::{Conferencia, Configuracao, Fim};
use serde_json::{Value, json};

const PEDIDO: &str = "copiar orcamento.xlsx para o pendrive e ejetar o pendrive";

/// Responde os planos na ordem e guarda o que a conferência perguntou.
struct Modelo {
    planos: Mutex<VecDeque<String>>,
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
        let plano = self.planos.lock().unwrap().pop_front();
        Box::pin(async { Ok(Box::new(Linhas(plano)) as Box<dyn Fluxo>) })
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
    fn avaliar(&self, _: &Proposta) -> Result<Risco, SemAvaliacao> {
        Ok(Risco::Livre)
    }
}

fn copiar() -> Value {
    json!({
        "intencao": "copiar orcamento.xlsx para o pendrive",
        "acao": {"clicar": "Copiar para PENDRIVE"},
        "efeito": {"aparece": "Cópia concluída"},
    })
}

fn ejetar() -> Value {
    json!({
        "intencao": "ejetar o pendrive",
        "acao": {"clicar": "Ejetar"},
        "efeito": {"aparece": "PENDRIVE foi ejetado"},
    })
}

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
        janela: "Locais".into(),
        elementos: elementos.collect(),
        texto: texto.into(),
        ..Tela::default()
    }
}

/// Roda a tarefa até a conferência, com a tela que cada ação deixa, e devolve os passos que ela
/// mandou ao modelo.
async fn passos_da_conferencia(planos: &[&[Value]], telas: &[&str]) -> Value {
    let plano = |passos: &&[Value]| {
        let linhas: Vec<_> = passos.iter().map(Value::to_string).collect();
        linhas.join("\n")
    };
    let modelo = Arc::new(Modelo {
        planos: Mutex::new(planos.iter().map(plano).collect()),
        perguntas: Mutex::default(),
    });
    let papel = json!({"provedor": "claude", "modelo": "m"});
    let configuracao = serde_json::from_value(json!({
        "modelos": {"plano": papel, "escolha": papel},
        "caminho_rapido": true,
        "limites": {"m": 0.9},
    }));
    let provedores: [Arc<dyn Provedor>; 1] = [modelo.clone()];
    let medidor = Arc::new(|_| {});
    let planejador = Planejador::ligar(
        configuracao.unwrap(),
        &provedores,
        medidor.clone(),
        Arc::new(Livre),
    );
    let mut tarefa = Tarefa::nova(Arc::new(planejador.ok().unwrap()), PEDIDO.into());
    let mut telas = telas.iter().map(|texto| tela(texto));
    let mut atual = telas.next().unwrap();
    let mut agora = Duration::ZERO;
    loop {
        agora += Duration::from_secs(1);
        assert!(agora < Duration::from_secs(60), "a tarefa não acaba");
        match tarefa.proximo(&atual, agora, Resposta::Nenhuma).await {
            Ok(Volta::Agir(..)) => atual = telas.next().unwrap(),
            Ok(Volta::OlharDeNovo | Volta::Esperar) => {}
            Ok(Volta::Conferir { assentou: true }) => break,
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
        .conferir(PEDIDO, tarefa.provados(), Some(&atual))
        .await;
    assert_eq!(fim, Fim::SemConfirmacao(None));
    let perguntas = modelo.perguntas.lock().unwrap();
    assert_eq!(perguntas.len(), 1);
    assert_eq!(perguntas[0]["texto"], "PENDRIVE foi ejetado");
    perguntas[0]["passos"].clone()
}

fn provado(passo: &Value) -> Value {
    json!({"intencao": passo["intencao"], "efeito": passo["efeito"]})
}

#[tokio::test]
async fn a_copia_provada_chega_a_conferencia() {
    let telas = ["", "Cópia concluída", "PENDRIVE foi ejetado"];
    let passos = passos_da_conferencia(&[&[copiar(), ejetar()]], &telas).await;
    assert_eq!(passos, json!([provado(&copiar()), provado(&ejetar())]));
}

/// A cópia não mostrou o resultado, e o plano novo só ejeta. A tela final é a mesma.
#[tokio::test]
async fn a_copia_sem_prova_nao_chega_como_provada() {
    let telas = ["", "Copiando", "PENDRIVE foi ejetado"];
    let planos: [&[Value]; 2] = [&[copiar(), ejetar()], &[ejetar()]];
    let passos = passos_da_conferencia(&planos, &telas).await;
    assert_eq!(passos, json!([provado(&ejetar())]));
}
