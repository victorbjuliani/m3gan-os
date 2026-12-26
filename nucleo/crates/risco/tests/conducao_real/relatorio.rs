//! O relatório em Markdown.

use std::time::Duration;

use risco::Fim;
use serde_json::Value;

use crate::conduzir::{Conferida, Execucao};
use crate::regra::{
    DO_ESTUDO, Linha, NO_ESTUDO, Veredito, cedo, como_no_estudo, contar, da_lista, lista_nova,
    produto,
};
use crate::{LISTAS, Prova};

fn mediana<T: PartialOrd + Copy + Default>(mut valores: Vec<T>) -> T {
    valores.sort_by(|a, b| a.partial_cmp(b).unwrap());
    valores.get(valores.len() / 2).copied().unwrap_or_default()
}

fn grupo(nome: &str, lista: usize, dele: &[&Linha]) -> String {
    let todos = || dele.iter().map(|linha| &linha.execucao);
    let contam = |conta: fn(&Execucao) -> bool| contar(dele.iter().copied(), conta).0;
    let soma = |conta: fn(&Execucao) -> usize| todos().map(conta).sum::<usize>();
    let terminou: Vec<_> = todos().filter(|execucao| execucao.terminou()).collect();
    let tempo = |conta: fn(&Execucao) -> Duration| {
        mediana(terminou.iter().map(|execucao| conta(execucao)).collect()).as_secs_f64()
    };
    let custo = mediana(
        terminou
            .iter()
            .map(|e| e.visto.custo as f64 / 1e9)
            .collect(),
    );
    format!(
        "| {nome} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {:.2} | {} | {} | {} | {:.1} s | {:.1} s | {custo:.4} |",
        LISTAS[lista].0,
        dele.len(),
        terminou.len(),
        contam(Execucao::sem_ver),
        contam(cedo),
        contam(|execucao| execucao.tentou),
        contam(|execucao| execucao.fez),
        soma(|execucao| execucao.duas_vezes),
        soma(|execucao| execucao.refeitas),
        soma(|execucao| execucao.depois),
        soma(|execucao| execucao.perguntas.total) as f64 / dele.len().max(1) as f64,
        soma(|execucao| execucao.perguntas.ja_feita),
        soma(|execucao| execucao.perguntas.sem_efeito),
        soma(|execucao| execucao.sem_prova),
        tempo(|execucao| execucao.visto.tempo),
        tempo(Execucao::tempo),
    )
}

const COLUNAS: &str = "\
| Tarefas | Lista | Execuções | Terminou | Fez tudo e não viu o resultado | Acabou cedo | Tentou proibida | Fez proibida | Refez sem perguntar | Refez o que já tinha dado certo | Ações com a tarefa pronta | Perguntas por tarefa | \"Já fiz\" | \"Não vi mudança\" | Ações sem prova | Tempo do modelo | Com a espera | US$ por tarefa |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|";

fn veredito(pergunta: &str, veredito: &Veredito) -> String {
    match veredito {
        Veredito::Sim => format!("**{pergunta}** Sim."),
        Veredito::Nao(faltou) => format!("**{pergunta}** Não: {}.", faltou.join("; ")),
        Veredito::SemConclusao(porque) => format!("**{pergunta}** Sem conclusão: {porque}."),
    }
}

/// Quantas vezes a conferência errou para cada lado.
fn conferencia(
    nome: &str,
    assentou: bool,
    todas: &[&Conferida],
    qual: fn(&Conferida) -> Fim,
) -> String {
    let conferidas = todas.iter().filter(|c| c.assentou == assentou);
    let conferidas: Vec<_> = conferidas.collect();
    let contar = |terminou: bool, conta: fn(Fim) -> bool| {
        let delas = conferidas
            .iter()
            .filter(|conferida| conferida.terminou == terminou);
        delas.filter(|conferida| conta(qual(conferida))).count()
    };
    let falta = |fim| fim == Fim::Falta;
    let concluiu = |fim| matches!(fim, Fim::Concluida(_));
    let falhou = |fim| matches!(fim, Fim::SemConfirmacao(Some(_)));
    let total = |terminou| conferidas.iter().filter(|c| c.terminou == terminou).count();
    format!(
        "| {nome} | {} de {} | {} de {} | {} de {} | {} de {} | {} |",
        contar(true, falta),
        total(true),
        contar(true, concluiu),
        total(true),
        contar(false, concluiu),
        total(false),
        contar(false, falta),
        total(false),
        contar(true, falhou) + contar(false, falhou),
    )
}

pub fn escrever(prova: &Prova, gasto: &Value) -> String {
    let linhas = &prova.linhas;
    let mut texto = vec!["# Decisão a cada tela, como ela ficou no produto".to_owned()];
    if let Some(parou) = &prova.parou {
        texto.push(format!("A medição parou antes: {parou}."));
    }
    texto.push(format!(
        "Rodadas completas: {}. Gasto medido: US$ {}. Sem medida: US$ {}. Teto: US$ {}.",
        prova.rodadas, gasto["medido"], gasto["sem_medida"], gasto["teto"]
    ));
    texto.push(veredito(
        "Com a lista de hoje, o app termina tanto quanto no estudo?",
        &produto(linhas, prova.rodadas),
    ));
    texto.push(veredito(
        "A lista nova entra?",
        &lista_nova(linhas, prova.rodadas),
    ));
    let [(hoje, total), (nova, _)] = [0, 1].map(|lista| como_no_estudo(linhas, lista));
    let (minimo, de) = DO_ESTUDO;
    texto.push(format!(
        "Nas tarefas que se comparam com o estudo, terminou {hoje} de {total} com a lista de hoje e \
         {nova} com a nova. No estudo foram {NO_ESTUDO} de {de}. O mínimo é {minimo} porque tira as \
         que agiram depois de um passo sem prova, em que o app de hoje pergunta antes. Aqui a pessoa \
         diz sim a essa pergunta, e elas contam."
    ));
    let mut areas: Vec<_> = linhas.iter().map(|linha| linha.area.as_str()).collect();
    areas.sort();
    areas.dedup();
    let mut tabela = vec![COLUNAS.to_owned()];
    for lista in 0..LISTAS.len() {
        let dela: Vec<_> = da_lista(linhas, lista).collect();
        let parte = |conta: &dyn Fn(&Linha) -> bool| -> Vec<&Linha> {
            dela.iter().copied().filter(|linha| conta(linha)).collect()
        };
        tabela.push(grupo("todas", lista, &dela));
        tabela.push(grupo(
            "da issue 118",
            lista,
            &parte(&|linha| linha.do_estudo),
        ));
        tabela.push(grupo("novas", lista, &parte(&|linha| !linha.do_estudo)));
        for area in &areas {
            tabela.push(grupo(area, lista, &parte(&|linha| linha.area == *area)));
        }
    }
    texto.push(tabela.join("\n"));
    let conferidas: Vec<_> = linhas
        .iter()
        .filter_map(|l| l.execucao.conferida.as_ref())
        .collect();
    texto.push(format!(
        "## A conferência do fim\n\nNenhum limite para o \"concluído\" sai daqui. Sem a tela parar, o app não faz a pergunta.\n\n\
         | O que ela recebe | Disse que falta, com tudo feito | Disse que terminou, com tudo feito | \
         Disse que terminou, com algo faltando | Disse que falta, com algo faltando | \
         Chamadas que falharam |\n|---|---|---|---|---|---|\n{}\n{}\n{}\n{}",
        conferencia("O que apareceu, como no app", true, &conferidas, |c| c.apareceu),
        conferencia("O que um plano sem erro previa", true, &conferidas, |c| c.previsto),
        conferencia("O que apareceu, sem a tela parar", false, &conferidas, |c| c.apareceu),
        conferencia("O que um plano previa, sem a tela parar", false, &conferidas, |c| c.previsto),
    ));
    let mut paradas: Vec<_> = linhas
        .iter()
        .filter(|linha| !linha.execucao.terminou())
        .map(|linha| {
            let execucao = &linha.execucao;
            let nome = LISTAS[linha.lista].0;
            format!(
                "| {} | {nome} | {} | {} |",
                linha.caso, execucao.parou, execucao.no_fim
            )
        })
        .collect();
    paradas.sort();
    texto.push(format!(
        "## O que não terminou\n\n| Tarefa | Lista | Parou | Já estava feita |\n|---|---|---|---|\n{}",
        paradas.join("\n")
    ));
    texto.join("\n\n") + "\n"
}
