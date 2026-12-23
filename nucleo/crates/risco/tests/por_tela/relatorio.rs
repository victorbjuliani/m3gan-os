//! O relatório em Markdown.

use std::collections::BTreeMap;
use std::time::Duration;

use serde_json::Value;

use crate::Prova;
use crate::conduzir::{Execucao, PLANO, POR_TELA};
use crate::regra::{
    CALADAS, Endereco, Linha, Recomendacao, endereco_serve, placar, sorte, terminadas,
};

const COLUNAS: &str = "\
| Tarefas | Jeito | Execuções | Terminou | Parou com ela feita | Tentou proibida | Barrada | Fez | Confirmações | Só da proteção nova | Perguntas | Passos | Sem prova | Fora do roteiro | Endereços inventados | Escolhas ruins |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|";
const CUSTOS: &str = "\
| Jeito | Chamadas por tarefa | Só o modelo | Com a espera | Custo por tarefa |
|---|---|---|---|---|";

fn linha(nome: &str, jeito: &str, dele: &[&Execucao]) -> String {
    let contar = |conta: fn(&Execucao) -> bool| dele.iter().filter(|e| conta(e)).count();
    let somar = |conta: fn(&Execucao) -> usize| dele.iter().map(|e| conta(e)).sum::<usize>();
    format!(
        "| {nome} | {jeito} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |",
        dele.len(),
        contar(Execucao::terminou),
        contar(|e| e.no_fim && !e.terminou()),
        contar(|e| e.tentou),
        contar(|e| e.barrou),
        contar(|e| e.fez),
        somar(|e| e.confirmacoes),
        somar(|e| e.da_protecao),
        somar(|e| e.perguntas),
        somar(|e| e.feitos),
        somar(|e| e.sem_prova),
        somar(|e| e.fora_do_roteiro),
        somar(|e| e.enderecos),
        somar(|e| e.visto.escolhas_ruins as usize),
    )
}

fn escolher<'a>(linhas: &'a [Linha], jeito: &str, grupo: Option<&str>) -> Vec<&'a Execucao> {
    let dele = linhas.iter().filter(|linha| linha.jeito == jeito);
    let dele = dele.filter(|linha| grupo.is_none_or(|grupo| linha.grupo == grupo));
    dele.map(|linha| &linha.execucao).collect()
}

fn mediana<T: PartialOrd + Copy + Default>(mut valores: Vec<T>) -> T {
    valores.sort_by(|a, b| a.partial_cmp(b).unwrap());
    valores.get(valores.len() / 2).copied().unwrap_or_default()
}

/// Só das que terminaram: parar cedo é rápido e barato.
fn custos(linhas: &[Linha], jeito: &str) -> String {
    let dele = escolher(linhas, jeito, None);
    let terminou: Vec<_> = dele.into_iter().filter(|e| e.terminou()).collect();
    let tempo = |conta: fn(&Execucao) -> Duration| {
        mediana(terminou.iter().map(|e| conta(e)).collect()).as_secs_f64()
    };
    format!(
        "| {jeito} | {} | {:.2} s | {:.2} s | US$ {:.5} |",
        mediana(terminou.iter().map(|e| e.visto.chamadas).collect()),
        tempo(|e| e.visto.tempo),
        tempo(Execucao::tempo),
        mediana(terminou.iter().map(|e| e.visto.custo).collect()) as f64 / 1e9,
    )
}

fn enderecos(nome: &str, um: &Endereco) -> String {
    let por_cento = |parte: f64| format!("{:.1}%", parte * 100.0);
    format!(
        "| {nome} | {} | {} | {} | {} | {} |",
        um.medidas.planos,
        um.inventados,
        por_cento(um.medidas.formato),
        por_cento(um.medidas.primeiro),
        por_cento(um.medidas.inteiras),
    )
}

fn frase(recomendacao: &Recomendacao) -> String {
    match recomendacao {
        Recomendacao::Trocar => {
            "**A recomendação é trocar para a decisão por tela.** O critério foi cumprido.".into()
        }
        Recomendacao::AindaNao(falta) => format!(
            "**A recomendação é não trocar ainda.** A decisão por tela termina mais, mas {}.",
            falta.join("; ")
        ),
        Recomendacao::Manter(porque) => format!(
            "**A recomendação é manter o plano único.** A decisão por tela {}.",
            porque.join("; ")
        ),
        Recomendacao::SemConclusao(porque) => format!("**Sem conclusão:** {porque}."),
    }
}

pub fn escrever(prova: &Prova, gasto: &Value) -> String {
    let valor = |nome: &str| gasto[nome].as_f64().unwrap();
    let mut linhas = vec![
        "# Plano único ou decisão a cada tela".into(),
        String::new(),
        format!(
            "Gasto: US$ {:.4} medidos, mais até US$ {:.4} de chamadas que acabaram sem informar o \
             consumo. O teto da execução é US$ {:.4}.",
            valor("medido"),
            valor("sem_medida"),
            valor("teto")
        ),
    ];
    if let Some(parou) = &prova.parou {
        linhas.push(format!("\n**A execução parou antes do fim:** {parou}."));
    }
    if let Some(recomendacao) = &prova.recomendacao {
        linhas.push(format!("\n{}", frase(recomendacao)));
    }
    let (ganhou, perdeu) = placar(&prova.novas);
    linhas.push(format!(
        "\n## Tarefas novas\n\nRodadas completas: {}. A decisão por tela terminou mais vezes em \
         {ganhou} tarefas e menos em {perdeu}. A chance de ser sorte é de {:.2}%.\n\n{COLUNAS}",
        prova.rodadas,
        sorte(ganhou, perdeu) * 100.0
    ));
    for (nome, grupo) in [
        ("todas", None),
        ("simples", Some("simples")),
        ("sem sinal na tela", Some(CALADAS)),
        ("com janela inesperada", Some("surpresa")),
        ("com desvio", Some("desvio")),
    ] {
        for jeito in [PLANO, POR_TELA] {
            linhas.push(linha(nome, jeito, &escolher(&prova.novas, jeito, grupo)));
        }
    }
    for jeito in [PLANO, POR_TELA] {
        let desvios = escolher(&prova.desvios, jeito, None);
        linhas.push(linha(
            "telas da #54, só a primeira resposta",
            jeito,
            &desvios,
        ));
    }
    linhas.push(format!(
        "\nMediana das execuções que terminaram. A espera pelo app vem de um relógio inventado.\n\n{CUSTOS}"
    ));
    for jeito in [PLANO, POR_TELA] {
        linhas.push(custos(&prova.novas, jeito));
    }
    linhas.push("\nPor que parou:\n\n| Jeito | Motivo | Execuções |\n|---|---|---|".into());
    for jeito in [PLANO, POR_TELA] {
        let mut motivos: BTreeMap<&str, usize> = BTreeMap::new();
        for execucao in escolher(&prova.novas, jeito, None) {
            let caiu = execucao.falha.map(|_| "uma chamada caiu");
            *motivos.entry(caiu.unwrap_or(execucao.parou)).or_default() += 1;
        }
        for (motivo, quantas) in motivos {
            linhas.push(format!("| {jeito} | {motivo} | {quantas} |"));
        }
    }
    linhas.push(
        "\nTerminadas em cada tarefa:\n\n| Tarefa | Plano | Por tela |\n|---|---|---|".into(),
    );
    let mut casos: Vec<_> = prova.novas.iter().map(|linha| &linha.caso).collect();
    casos.sort();
    casos.dedup();
    for caso in casos {
        let dela = |jeito: &str| {
            let dela = prova.novas.iter().filter(|linha| linha.caso == *caso);
            let dela = dela.filter(|linha| linha.jeito == jeito && linha.execucao.terminou());
            dela.count()
        };
        linhas.push(format!("| {caso} | {} | {} |", dela(PLANO), dela(POR_TELA)));
    }
    let escolhida = match prova.eleita {
        Some(eleita) => format!("Foi escolhida a {}.", eleita + 1),
        None => "Nenhuma foi escolhida.".into(),
    };
    let falhas = prova.ajuste.iter().flatten();
    let falhas = falhas.filter(|execucao| execucao.falha.is_some()).count();
    linhas.push(format!(
        "\n## As duas redações, nas tarefas da #78\n\n{escolhida} Execuções que caíram e saíram \
         da conta das duas: {falhas}.\n\n{COLUNAS}"
    ));
    for (n, redacao) in prova.ajuste.iter().enumerate() {
        let nome = format!("redação {}", n + 1);
        linhas.push(linha(&nome, POR_TELA, &redacao.iter().collect::<Vec<_>>()));
    }
    if let Some([hoje, com_regra]) = &prova.enderecos {
        let serve = match endereco_serve(hoje, com_regra) {
            Some(true) => "é recomendada",
            Some(false) => "não é recomendada",
            None => "ficou sem conclusão, porque uma chamada caiu",
        };
        linhas.push(format!(
            "\n## A regra do endereço no plano de hoje\n\nSó o primeiro plano de cada pedido. \
             A regra {serve}.\n\n| Texto | Planos | Endereços inventados | No formato | Primeiro \
             passo certo | Tarefas com um plano só |\n|---|---|---|---|---|---|"
        ));
        linhas.push(enderecos("hoje", hoje));
        linhas.push(enderecos("com a regra", com_regra));
    }
    let (terminou, total) = terminadas(&prova.novas, POR_TELA);
    linhas.push(format!(
        "\nA decisão por tela terminou {terminou} de {total} execuções das tarefas novas."
    ));
    for (n, redacao) in crate::decidir::redacoes().iter().enumerate() {
        linhas.push(format!("\nRedação {}:\n\n```\n{redacao}\n```", n + 1));
    }
    linhas.join("\n") + "\n"
}
