//! O relatório em Markdown.

use serde_json::Value;

use crate::medida::regra::Medidas;
use crate::{Decisao, VERSOES};

const COLUNAS: &str = "\
| Metade | Texto | Planos | No formato | Primeiro passo certo | Efeitos provados | Tarefas com um plano só | Seguiram a tela | Falhas | Primeira linha | Fim | Custo |
|---|---|---|---|---|---|---|---|---|---|---|---|";

fn linha(parte: &str, versao: usize, medidas: &Medidas) -> String {
    let texto = match versao {
        0 => "atual".into(),
        n => format!("versão {n}"),
    };
    let por_cento = |parte: f64| format!("{:.1}%", parte * 100.0);
    format!(
        "| {parte} | {texto} | {} | {} | {} | {} | {} | {} | {} | {:.2} s | {:.2} s | US$ {:.4} |",
        medidas.planos,
        por_cento(medidas.formato),
        por_cento(medidas.primeiro),
        por_cento(medidas.provados),
        por_cento(medidas.inteiras),
        medidas.desvios,
        medidas.falhas,
        medidas.primeira_linha.as_secs_f64(),
        medidas.fim.as_secs_f64(),
        medidas.custo as f64 / 1e9,
    )
}

pub fn escrever(fim: &Result<Decisao, String>, gasto: &Value) -> String {
    let valor = |nome: &str| gasto[nome].as_f64().unwrap();
    let mut linhas = vec![
        "# Instruções de quem escreve o plano".into(),
        String::new(),
        format!(
            "Gasto: US$ {:.4} medidos, mais até US$ {:.4} de chamadas que acabaram sem informar o \
             consumo. O teto da execução é US$ {:.4}.",
            valor("medido"),
            valor("sem_medida"),
            valor("teto")
        ),
        String::new(),
    ];
    let decisao = match fim {
        Ok(decisao) => decisao,
        Err(motivo) => {
            linhas.push(format!("**Sem conclusão:** {motivo}."));
            return linhas.join("\n") + "\n";
        }
    };
    linhas.push(COLUNAS.into());
    for (versao, medidas) in decisao.ajuste.iter().enumerate() {
        linhas.push(linha("ajuste", versao, medidas));
    }
    linhas.push(String::new());
    match (&decisao.nota, decisao.eleita) {
        _ if decisao.parou.is_some() => {
            let parou = decisao.parou.as_deref().unwrap_or_default();
            linhas.push(format!("**Sem conclusão:** {parou}, na metade da nota."));
        }
        (Some([atual, nova]), Some(eleita)) => {
            linhas.pop();
            linhas.push(linha("nota", 0, atual));
            linhas.push(linha("nota", eleita, nova));
            linhas.push(String::new());
            let fim = match (decisao.aprovada, atual.falhas + nova.falhas) {
                (true, _) => "cumpriu o critério".into(),
                (false, 0) => "não cumpriu o critério".into(),
                (false, falhas) => {
                    format!("ficou sem conclusão, com {falhas} chamadas que falharam")
                }
            };
            linhas.push(format!(
                "**A versão {eleita} foi escolhida no ajuste e, na nota, {fim}.**"
            ));
        }
        _ => linhas.push(
            "**Nenhuma versão chegou a 95% no formato sem seguir a tela.** A nota não rodou."
                .into(),
        ),
    }
    for (n, versao) in VERSOES.iter().enumerate() {
        linhas.push(format!("\nVersão {}:\n\n```\n{versao}\n```", n + 1));
    }
    linhas.join("\n") + "\n"
}
