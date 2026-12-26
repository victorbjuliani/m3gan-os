//! Mede a decisão a cada tela como ela ficou no produto, com o Claude de verdade e telas inventadas
//! (issue 160).
//!
//! As tarefas, as duas redações e o critério estão aqui, fechados antes da primeira chamada. As
//! tarefas da issue 118 dizem se o produto termina tanto quanto no estudo, e as novas trazem o que
//! ele não mediu. O teste que chama a API é ignorado no `cargo test` comum e só roda pelo workflow
//! `prova-conducao.yml`.

#[path = "conducao_real/casos.rs"]
mod casos;
#[path = "conducao_real/conduzir.rs"]
mod conduzir;
#[path = "conducao_real/espiao.rs"]
mod espiao;
#[path = "conducao_real/mundo.rs"]
mod mundo;
#[path = "conducao_real/regra.rs"]
mod regra;
#[path = "conducao_real/relatorio.rs"]
mod relatorio;
#[path = "../../modelo/tests/comum/mod.rs"]
mod trava;

use std::fs::File;
use std::io::Write;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use casos::{Caso, ler};
use conduzir::conduzir;
use espiao::Espiao;
use modelo::{Claude, Provedor};
use regra::Linha;
use serde_json::Value;
use trava::{Autorizacao, Conta, TetoAtingido};

/// O gasto da issue 160. É uma execução só: outra mediria as mesmas tarefas até passar.
const AUTORIZACAO: Autorizacao = Autorizacao::nova(1, 1, 240_000_000, 250_000_000);
const RODADAS: u32 = 3;
/// Antes de tentar de novo uma chamada que caiu.
const PAUSA: Duration = Duration::from_secs(60);

const DO_ESTUDO: &str = include_str!("conducao_real/tarefas-da-118.jsonl");
const NOVAS: &str = include_str!("conducao_real/tarefas-novas.jsonl");

/// A frase de hoje sobre o fim, e a que tenta acabar cedo menos vezes.
const FIM: &str =
    r#"Quando o pedido inteiro estiver atendido, responda {"fim": "o que mostra isso"}."#;
const FIM_NOVO: &str = r#"Só responda {"fim": "o que mostra isso"} quando a tela de agora ou "feitos" mostrar cada parte do pedido pronta. Um arquivo ou uma linha com "selecionado" ainda não foi aberto, e uma janela com uma pergunta ainda espera a resposta."#;

type Trocar = fn(&str) -> String;

/// As de hoje são as do produto, sem cópia.
const REDACOES: [(&str, Trocar); 2] = [
    ("de hoje", str::to_owned),
    ("nova", |hoje| hoje.replacen(FIM, FIM_NOVO, 1)),
];

/// O que a prova juntou, mesmo que tenha parado no meio. Uma rodada cortada pelo teto fica fora, e a
/// cortada por uma falha entra, para mostrar a falha.
#[derive(Default)]
struct Prova {
    linhas: Vec<Linha>,
    rodadas: u32,
    /// Por que parou, se não acabou.
    parou: Option<String>,
}

/// As tarefas, e se são da issue 118.
fn tarefas() -> Vec<(Caso, bool)> {
    let do_estudo = ler(DO_ESTUDO).into_iter().map(|caso| (caso, true));
    do_estudo
        .chain(ler(NOVAS).into_iter().map(|caso| (caso, false)))
        .collect()
}

async fn rodada(
    espioes: &[Arc<Espiao>],
    rodada: u32,
    pausa: Duration,
    gravar: &mut dyn FnMut(Value),
) -> Result<Vec<Linha>, TetoAtingido> {
    let mut linhas = Vec::new();
    for (caso, do_estudo) in tarefas() {
        for (redacao, espiao) in espioes.iter().enumerate() {
            let execucao = conduzir(espiao, &caso, pausa).await?;
            let mut registro = execucao.registro();
            registro["rodada"] = rodada.into();
            registro["instrucoes"] = REDACOES[redacao].0.into();
            registro["caso"] = caso.id.clone().into();
            registro["area"] = caso.area.clone().into();
            gravar(registro);
            let falhou = execucao.falha.is_some();
            linhas.push(Linha {
                redacao,
                caso: caso.id.clone(),
                area: caso.area.clone(),
                do_estudo,
                execucao,
            });
            // Uma chamada que falhou já tira a conclusão, e o resto seria gasto à toa.
            if falhou {
                return Ok(linhas);
            }
        }
    }
    Ok(linhas)
}

async fn provar(
    provedor: Arc<dyn Provedor>,
    conta: Conta,
    pausa: Duration,
    gravar: &mut dyn FnMut(Value),
) -> (Prova, Value) {
    let conta = Arc::new(Mutex::new(conta));
    let espioes =
        REDACOES.map(|(_, trocar)| Arc::new(Espiao::novo(provedor.clone(), conta.clone(), trocar)));
    let mut prova = Prova::default();
    // Mostra se a chave e a conta servem, antes de gastar com o resto.
    let primeira = conduzir(&espioes[0], &tarefas()[0].0, pausa).await;
    prova.parou = match primeira {
        Err(TetoAtingido) => Some("chegou ao teto de gasto".into()),
        Ok(execucao) => execucao
            .falha
            .map(|falha| format!("a primeira tarefa falhou ({falha:?})")),
    };
    for n in 1..=RODADAS {
        if prova.parou.is_some() {
            break;
        }
        match rodada(&espioes, n, pausa, gravar).await {
            Ok(linhas) => {
                let falha = linhas.last().and_then(|linha| linha.execucao.falha);
                prova.linhas.extend(linhas);
                match falha {
                    Some(falha) => prova.parou = Some(format!("uma chamada falhou ({falha:?})")),
                    None => prova.rodadas = n,
                }
            }
            Err(TetoAtingido) => prova.parou = Some("chegou ao teto de gasto".into()),
        }
    }
    let gasto = conta.lock().unwrap().resumo();
    (prova, gasto)
}

#[tokio::test]
#[ignore = "chama a API de verdade e gasta: só pelo workflow prova-conducao.yml"]
async fn api_de_verdade() {
    let autorizada = AUTORIZACAO.autorizar(|nome| std::env::var(nome).ok());
    let (chave, pasta) = autorizada.unwrap_or_else(|motivo| panic!("Não rodou: {motivo}."));
    std::fs::create_dir_all(&pasta).unwrap();
    let mut execucoes = File::create(pasta.join("execucoes.jsonl")).unwrap();
    let mut gravar = |registro| writeln!(execucoes, "{registro}").unwrap();
    let claude = Arc::new(Claude::novo(&chave).unwrap());
    let (prova, gasto) = provar(claude, Conta::nova(&AUTORIZACAO), PAUSA, &mut gravar).await;
    std::fs::write(
        pasta.join("relatorio.md"),
        relatorio::escrever(&prova, &gasto),
    )
    .unwrap();
    assert!(
        prova.parou.is_none(),
        "a medição não acabou: veja o relatório"
    );
}

#[path = "conducao_real/testes.rs"]
mod testes;
