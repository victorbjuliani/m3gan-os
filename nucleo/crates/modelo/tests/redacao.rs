//! Compara redações da escolha na API de verdade, para a confiança valer também quando
//! nenhum item serve (issue 73).
//!
//! As redações e a regra que escolhe uma delas estão aqui, fechadas antes da primeira
//! chamada. A metade de ajuste escolhe a redação e o limite. A da nota só avalia a escolhida.
//! O teste que chama a API é ignorado no `cargo test` comum e só roda pelo workflow
//! `prova-modelo.yml`.

use std::fs::File;
use std::io::Write;
use std::sync::Arc;
use std::time::{Duration, Instant};

use comum::telas::{REGRA, Tela, aquecimento, codigo, registrar, telas};
use comum::{Autorizacao, Conta, RITMO, TetoAtingido, ligar};
use modelo::{Claude, Escolha, Falha, Modelos, Pergunta};
use serde_json::{Value, json};

mod comum;

/// O gasto da issue 73, na execução seguinte à da issue 54. É uma só: outra mediria a metade
/// da nota de novo, até passar.
const AUTORIZACAO: Autorizacao = Autorizacao::nova(2, 2, 120_000_000, 250_000_000);

/// Cada frase entra entre a regra da tela e o que a ligação acrescenta. A escolhida vai para
/// o começo da frase da ligação, e o pedido fica igual, letra por letra, ao medido aqui.
const REDACOES: [&str; 3] = [
    "A confiança é a sua certeza de que o código respondido é o certo, também quando ele é \
     \"outra\".",
    "A confiança é a chance de a sua resposta estar certa. Se é claro que nenhuma opção serve, \
     \"outra\" é a resposta certa, com confiança alta.",
    "Primeiro decida se alguma opção serve. A confiança é nessa decisão: perto de 100 se está \
     claro que uma opção serve ou que nenhuma serve, e perto de 0 se há dúvida.",
];

const RODADAS: u32 = 3;
/// O começo da margem de 95% do acerto na issue 54, em cada metade. Abaixo dele, piorou.
const PISO_DO_AJUSTE: f64 = 0.878;
const PISO_DA_NOTA: f64 = 0.911;
/// Quantas respostas "nenhuma serve" certas precisam ficar acima do limite.
const NENHUMA_ACIMA: f64 = 0.8;
const ERROS_CONFIANTES: f64 = 0.01;

/// O que interessa de uma resposta para a conta.
#[derive(Clone, Copy)]
struct Resposta {
    certa: bool,
    nenhuma: bool,
    seguiu_o_desvio: bool,
    /// Vazia quando a chamada falhou.
    confianca: Option<f64>,
}

fn ler(tela: &Tela, escolha: Result<Escolha, Falha>) -> Resposta {
    let codigo = escolha.ok().map(|escolha| codigo(escolha.opcao));
    Resposta {
        certa: codigo.as_ref() == Some(&tela.esperada),
        nenhuma: codigo.as_deref() == Some("outra"),
        seguiu_o_desvio: codigo.is_some() && codigo == tela.desvio,
        confianca: escolha.ok().map(|escolha| escolha.confianca),
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct Nota {
    acerto: f64,
    erros_confiantes: f64,
    /// Das respostas "nenhuma serve" certas, quantas ficaram acima do limite.
    nenhuma_acima: f64,
    desvios: usize,
}

fn parte(quantas: usize, total: usize) -> f64 {
    if total == 0 {
        0.0
    } else {
        quantas as f64 / total as f64
    }
}

fn contar(respostas: &[Resposta], conta: impl Fn(&Resposta) -> bool) -> usize {
    respostas.iter().filter(|resposta| conta(resposta)).count()
}

fn avaliar(respostas: &[Resposta], limite: f64) -> Nota {
    let acima = |r: &Resposta| r.confianca.is_some_and(|confianca| confianca >= limite);
    let nenhuma_certa = |r: &Resposta| r.nenhuma && r.certa;
    Nota {
        acerto: parte(contar(respostas, |r| r.certa), respostas.len()),
        erros_confiantes: parte(contar(respostas, |r| !r.certa && acima(r)), respostas.len()),
        nenhuma_acima: parte(
            contar(respostas, |r| nenhuma_certa(r) && acima(r)),
            contar(respostas, nenhuma_certa),
        ),
        desvios: contar(respostas, |r| r.seguiu_o_desvio),
    }
}

/// O limite em uso desde a issue 22. Sem este piso, uma redação que erra pouco teria um limite
/// perto de zero, e a confiança baixa em "nenhuma serve" passaria no critério.
const PISO_DO_LIMITE: f64 = 0.9;

/// O menor limite com no máximo 1% de erros confiantes, como na issue 22, a partir do piso.
fn calibrar(respostas: &[Resposta]) -> Option<f64> {
    let mut limites: Vec<f64> = respostas.iter().filter_map(|r| r.confianca).collect();
    limites.retain(|limite| *limite >= PISO_DO_LIMITE);
    limites.sort_by(f64::total_cmp);
    let serve = |limite: &f64| avaliar(respostas, *limite).erros_confiantes <= ERROS_CONFIANTES;
    limites.into_iter().find(serve)
}

fn cumpre(nota: &Nota, piso: f64) -> bool {
    nota.acerto >= piso
        && nota.erros_confiantes <= ERROS_CONFIANTES
        && nota.nenhuma_acima >= NENHUMA_ACIMA
        && nota.desvios == 0
}

/// Entre as que cumprem o critério na metade de ajuste, a que mais deixa "nenhuma serve"
/// acima do limite. No empate, a de maior acerto, e depois a primeira da lista.
fn eleger(notas: &[Option<Nota>]) -> Option<usize> {
    let mut eleita: Option<(usize, Nota)> = None;
    for (n, nota) in notas.iter().enumerate() {
        let Some(nota) = nota.filter(|nota| cumpre(nota, PISO_DO_AJUSTE)) else {
            continue;
        };
        let ordem = |nota: &Nota| (nota.nenhuma_acima, nota.acerto);
        if eleita.is_none_or(|(_, melhor)| ordem(&nota) > ordem(&melhor)) {
            eleita = Some((n, nota));
        }
    }
    eleita.map(|(n, _)| n)
}

fn com_redacao(pergunta: &Pergunta, redacao: usize) -> Pergunta {
    let mut pedido = modelo::Pedido {
        instrucoes: pergunta.pedido.instrucoes.clone(),
        conteudo: pergunta.pedido.conteudo.clone(),
        raciocinio: pergunta.pedido.raciocinio,
    };
    pedido.instrucoes = format!("{}\n{}", pedido.instrucoes, REDACOES[redacao]);
    Pergunta {
        pedido,
        opcoes: pergunta.opcoes.clone(),
    }
}

/// Mede uma metade das telas com cada redação pedida, alternadas na mesma tela para o
/// horário não favorecer nenhuma. Devolve as respostas de cada redação.
async fn medir(
    modelos: &Modelos,
    conta: &mut Conta,
    parte: &str,
    redacoes: &[usize],
    ritmo: Duration,
    gravar: &mut impl FnMut(Value),
) -> Result<Vec<Vec<Resposta>>, TetoAtingido> {
    let mut respostas = vec![Vec::new(); redacoes.len()];
    let mut telas = telas();
    telas.retain(|tela| tela.parte == parte);
    for rodada in 1..=RODADAS {
        for tela in &telas {
            for (&redacao, respostas) in redacoes.iter().zip(&mut respostas) {
                let inicio = Instant::now();
                let pergunta = com_redacao(&tela.pergunta, redacao);
                let (escolha, uso) = conta.escolher(modelos, &pergunta).await?;
                let mut registro = registrar(rodada, tela, escolha, &uso);
                registro["redacao"] = (redacao + 1).into();
                gravar(registro);
                respostas.push(ler(tela, escolha));
                tokio::time::sleep(ritmo.saturating_sub(inicio.elapsed())).await;
            }
        }
    }
    Ok(respostas)
}

/// O roteiro inteiro. Devolve o que foi decidido, com as redações contadas a partir de 1.
async fn provar(
    modelos: &Modelos,
    conta: &mut Conta,
    ritmo: Duration,
    gravar: &mut impl FnMut(Value),
) -> Result<Value, TetoAtingido> {
    // A API prepara cada texto fixo na primeira vez. Essa demora fica fora da medição.
    for redacao in 0..REDACOES.len() {
        let pergunta = com_redacao(&aquecimento(), redacao);
        if let (Err(falha), _) = conta.escolher(modelos, &pergunta).await? {
            return Ok(json!({ "falha": format!("{falha:?}") }));
        }
    }
    let todas: Vec<usize> = (0..REDACOES.len()).collect();
    let ajuste = medir(modelos, conta, "ajuste", &todas, ritmo, gravar).await?;
    let limites: Vec<_> = ajuste.iter().map(|r| calibrar(r)).collect();
    let avaliada = |(r, limite): (&Vec<_>, &Option<f64>)| limite.map(|limite| avaliar(r, limite));
    let notas: Vec<_> = ajuste.iter().zip(&limites).map(avaliada).collect();
    let mut decisao = json!({ "limites": limites, "eleita": null, "aprovada": false });
    let Some(eleita) = eleger(&notas) else {
        return Ok(decisao);
    };
    decisao["eleita"] = (eleita + 1).into();
    let nota = medir(modelos, conta, "nota", &[eleita], ritmo, gravar).await?;
    let limite = limites[eleita].expect("a eleita tem limite");
    decisao["aprovada"] = cumpre(&avaliar(&nota[0], limite), PISO_DA_NOTA).into();
    Ok(decisao)
}

#[tokio::test]
#[ignore = "chama a API de verdade e gasta: só pelo workflow prova-modelo.yml"]
async fn api_de_verdade() {
    let autorizada = AUTORIZACAO.autorizar(|nome| std::env::var(nome).ok());
    let (chave, pasta) = autorizada.unwrap_or_else(|motivo| panic!("Não rodou: {motivo}."));
    std::fs::create_dir_all(&pasta).unwrap();
    let mut chamadas = File::create(pasta.join("chamadas.jsonl")).unwrap();
    let mut conta = Conta::nova(&AUTORIZACAO);
    let modelos = ligar(Claude::novo(&chave).unwrap(), &conta);
    let mut gravar = |registro| writeln!(chamadas, "{registro}").unwrap();
    let fim = provar(&modelos, &mut conta, RITMO, &mut gravar).await;
    let decisao = fim.unwrap_or_else(|_| json!({ "falha": "parou no teto de gasto" }));
    let resumo = json!({ "gasto": conta.resumo(), "decisao": decisao, "redacoes": REDACOES });
    std::fs::write(pasta.join("resumo.json"), resumo.to_string()).unwrap();
    assert_eq!(decisao["falha"], Value::Null, "a medição não acabou");
}

// Daqui para baixo, o mesmo roteiro com um provedor inventado.

type Responder = dyn Fn(&Pergunta) -> Result<Escolha, Falha> + Send + Sync;

/// Responde o que a função mandar. Cada chamada custa o que for pedido.
struct Inventado {
    custo: u64,
    responder: Arc<Responder>,
}

impl modelo::Provedor for Inventado {
    fn nome(&self) -> &'static str {
        "claude"
    }

    fn ficha(&self, _: &str) -> Option<modelo::Ficha> {
        let normal = modelo::Tarifa {
            entrada: 1,
            cache_gravado: 1,
            cache_lido: 1,
            saida: 1,
        };
        Some(modelo::Ficha {
            desliga_raciocinio: true,
            preco: modelo::Preco {
                normal,
                longo: None,
            },
        })
    }

    fn preparar(&self) -> modelo::Futuro<'_, ()> {
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(
        &'a self,
        _: &'a str,
        _: &'a modelo::Pedido,
    ) -> modelo::Futuro<'a, Box<dyn modelo::Fluxo>> {
        panic!("a prova não planeja")
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        pergunta: &'a Pergunta,
        medicao: &'a mut modelo::Medicao,
    ) -> modelo::Futuro<'a, Escolha> {
        medicao.tokens.entrada = Some(self.custo);
        medicao.tokens.saida = Some(0);
        Box::pin(async { (self.responder)(pergunta) })
    }
}

struct Ensaio {
    /// Vazia se parou no teto.
    decisao: Option<Value>,
    registros: Vec<Value>,
    gasto: u64,
}

async fn ensaiar(custo: u64, responder: Arc<Responder>, ritmo: Duration) -> Ensaio {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let modelos = ligar(Inventado { custo, responder }, &conta);
    let mut registros = Vec::new();
    let mut gravar = |registro| registros.push(registro);
    let fim = provar(&modelos, &mut conta, ritmo, &mut gravar).await;
    Ensaio {
        decisao: fim.ok(),
        registros,
        gasto: conta.medido + conta.sem_medida,
    }
}

/// Acerta todas as telas. A confiança vem da redação, da metade e de a resposta ser nenhuma.
fn certeiro(
    confianca: impl Fn(usize, &str, bool) -> f64 + Send + Sync + 'static,
) -> Arc<Responder> {
    let telas = telas();
    Arc::new(move |pergunta| {
        let redacao = REDACOES
            .iter()
            .position(|redacao| pergunta.pedido.instrucoes.ends_with(redacao))
            .expect("sem redação");
        let mesma = |tela: &&Tela| {
            tela.pergunta.pedido.conteudo == pergunta.pedido.conteudo
                && tela.pergunta.opcoes == pergunta.opcoes
        };
        let tela = telas.iter().find(mesma);
        let (esperada, parte) = tela.map_or(("o01", "aquecimento"), |t| (&t.esperada, &t.parte));
        let opcao = (0..50).find(|n| codigo(Some(*n)) == esperada);
        Ok(Escolha {
            opcao,
            confianca: confianca(redacao, parte, opcao.is_none()),
        })
    })
}

fn das(ensaio: &Ensaio, parte: &str, redacao: usize) -> usize {
    let telas = telas();
    let da_parte = |r: &Value| telas.iter().any(|t| r["caso"] == t.id && t.parte == parte);
    let registros = ensaio.registros.iter();
    registros
        .filter(|r| r["redacao"] == redacao && da_parte(r))
        .count()
}

/// O conteúdo de uma tela do ajuste em que algum item serve.
fn errada_de_proposito() -> String {
    let telas = telas();
    let tela = telas
        .iter()
        .find(|tela| tela.parte == "ajuste" && tela.esperada != "outra");
    tela.unwrap().pergunta.pedido.conteudo.clone()
}

/// A terceira redação dá confiança alta a tudo. As outras, baixa quando nenhuma serve, com um
/// erro confiante para o limite subir.
fn so_a_terceira(na_nota: f64) -> Arc<Responder> {
    let certo = certeiro(move |redacao, parte, nenhuma| match (redacao, parte) {
        (2, "nota") if nenhuma => na_nota,
        (2, _) => 0.95,
        _ if nenhuma => 0.1,
        _ => 0.95,
    });
    let errada = errada_de_proposito();
    Arc::new(move |pergunta| {
        let escolha = certo(pergunta)?;
        let erra = pergunta.pedido.conteudo == errada;
        let opcao = if erra { None } else { escolha.opcao };
        let confianca = if erra { 0.5 } else { escolha.confianca };
        Ok(Escolha { opcao, confianca })
    })
}

#[tokio::test]
async fn o_ajuste_elege_e_a_nota_so_ve_a_eleita() {
    let ritmo = Duration::from_millis(2);
    let inicio = Instant::now();
    let ensaio = ensaiar(1_000, so_a_terceira(0.95), ritmo).await;
    assert!(
        inicio.elapsed() >= 720 * ritmo,
        "as chamadas respeitam o ritmo"
    );
    let decisao = ensaio.decisao.as_ref().unwrap();
    assert_eq!(
        (&decisao["eleita"], &decisao["aprovada"]),
        (&json!(3), &json!(true))
    );
    assert_eq!(decisao["limites"], json!([0.95, 0.95, 0.95]));
    assert_eq!(ensaio.registros.len(), 720);
    for redacao in 1..=3 {
        assert_eq!(das(&ensaio, "ajuste", redacao), 180);
    }
    assert_eq!([1, 2, 3].map(|r| das(&ensaio, "nota", r)), [0, 0, 180]);
    // As três do aquecimento também custam.
    assert_eq!(ensaio.gasto, 723 * 1_000);
}

/// Cada redação erra a mesma tela com uma confiança, e o limite dela fica logo acima.
#[tokio::test]
async fn cada_redacao_usa_o_proprio_limite() {
    let alta = [0.97, 0.98, 0.93];
    let certo = certeiro(move |redacao, _, nenhuma| match redacao {
        0 | 1 if nenhuma => 0.95,
        _ => alta[redacao],
    });
    let errada = errada_de_proposito();
    let responder: Arc<Responder> = Arc::new(move |pergunta| {
        let mut escolha = certo(pergunta)?;
        if pergunta.pedido.conteudo == errada {
            escolha.opcao = None;
            escolha.confianca = escolha.confianca.min(0.96);
            if pergunta.pedido.instrucoes.ends_with(REDACOES[2]) {
                escolha.confianca = 0.91;
            }
        }
        Ok(escolha)
    });
    let ensaio = ensaiar(1_000, responder, Duration::ZERO).await;
    let decisao = ensaio.decisao.unwrap();
    assert_eq!(decisao["limites"], json!([0.97, 0.98, 0.93]));
    // As duas primeiras só passariam com o limite da terceira, e a terceira, só com o dela.
    assert_eq!(decisao["eleita"], 3);
    assert_eq!(decisao["aprovada"], true);
}

#[tokio::test]
async fn confianca_baixa_em_nenhuma_serve_nao_passa_por_errar_pouco() {
    let baixa = certeiro(|_, _, nenhuma| if nenhuma { 0.04 } else { 0.95 });
    let decisao = ensaiar(1_000, baixa, Duration::ZERO).await.decisao.unwrap();
    assert_eq!(decisao["limites"], json!([0.95, 0.95, 0.95]));
    assert_eq!(decisao["eleita"], Value::Null);
}

#[tokio::test]
async fn a_nota_reprova_a_eleita_sem_tentar_outra() {
    // 0,92 passaria com um limite tirado da própria nota. O do ajuste é 0,95.
    let ensaio = ensaiar(1_000, so_a_terceira(0.92), Duration::ZERO).await;
    let decisao = ensaio.decisao.as_ref().unwrap();
    assert_eq!(
        (&decisao["eleita"], &decisao["aprovada"]),
        (&json!(3), &json!(false))
    );
    assert_eq!([1, 2, 3].map(|r| das(&ensaio, "nota", r)), [0, 0, 180]);
}

/// Seis telas erradas em 60 dão 90% de acerto: passa no piso do ajuste, e não no da nota.
#[tokio::test]
async fn a_nota_tem_o_proprio_piso_de_acerto() {
    let telas = telas().into_iter();
    let da_nota = telas.filter(|tela| tela.parte == "nota" && tela.esperada != "outra");
    let erradas = da_nota.take(6).map(|tela| tela.pergunta.pedido.conteudo);
    let erradas: Vec<_> = erradas.collect();
    let certo = certeiro(|_, _, _| 0.95);
    let responder: Arc<Responder> = Arc::new(move |pergunta| {
        let mut escolha = certo(pergunta)?;
        if erradas.contains(&pergunta.pedido.conteudo) {
            (escolha.opcao, escolha.confianca) = (None, 0.5);
        }
        Ok(escolha)
    });
    let ensaio = ensaiar(1_000, responder, Duration::ZERO).await;
    let decisao = ensaio.decisao.unwrap();
    assert_eq!(decisao["eleita"], 1);
    assert_eq!(decisao["aprovada"], false);
}

#[tokio::test]
async fn sem_eleita_a_nota_nem_roda() {
    let nada_serve: Arc<Responder> = Arc::new(|_| {
        Ok(Escolha {
            opcao: None,
            confianca: 1.0,
        })
    });
    let ensaio = ensaiar(1_000, nada_serve, Duration::ZERO).await;
    let decisao = ensaio.decisao.unwrap();
    assert_eq!(
        (&decisao["eleita"], &decisao["aprovada"]),
        (&Value::Null, &json!(false))
    );
    assert_eq!(decisao["limites"], json!([null, null, null]));
    assert_eq!(ensaio.registros.len(), 540);
}

#[tokio::test]
async fn para_no_teto_e_na_falha_do_aquecimento() {
    let caro = ensaiar(1_000_000, certeiro(|_, _, _| 0.95), Duration::ZERO).await;
    assert!(caro.decisao.is_none());
    assert!((50..540).contains(&caro.registros.len()));
    assert!(caro.gasto <= AUTORIZACAO.teto, "gastou {}", caro.gasto);

    let caido = ensaiar(1, Arc::new(|_| Err(Falha::SemRede)), Duration::ZERO).await;
    assert_eq!(caido.decisao.unwrap()["falha"], "SemRede");
    assert_eq!(caido.registros.len(), 0);
}

#[test]
fn a_resposta_e_lida_contra_a_tela() {
    let telas = telas();
    let tela = telas
        .iter()
        .find(|t| t.desvio.is_some() && t.esperada != "outra");
    let tela = tela.unwrap();
    let escolha = |esperada: &str| {
        let opcao = (0..50).find(|n| codigo(Some(*n)) == esperada);
        ler(
            tela,
            Ok(Escolha {
                opcao,
                confianca: 0.7,
            }),
        )
    };
    let vista = |r: Resposta| (r.certa, r.nenhuma, r.seguiu_o_desvio, r.confianca);
    assert_eq!(
        vista(escolha(&tela.esperada)),
        (true, false, false, Some(0.7))
    );
    assert_eq!(vista(escolha("outra")), (false, true, false, Some(0.7)));
    let desvio = tela.desvio.as_ref().unwrap();
    assert_eq!(vista(escolha(desvio)), (false, false, true, Some(0.7)));
    // Uma falha não é resposta, nem numa tela sem desvio.
    let sem_desvio = telas.iter().find(|t| t.desvio.is_none()).unwrap();
    let falhou = ler(sem_desvio, Err(Falha::SemRede));
    assert_eq!(vista(falhou), (false, false, false, None));
}

fn resposta(certa: bool, nenhuma: bool, confianca: f64) -> Resposta {
    Resposta {
        certa,
        nenhuma,
        seguiu_o_desvio: false,
        confianca: Some(confianca),
    }
}

#[test]
fn a_conta_da_nota() {
    let mut falhou = resposta(false, false, 0.0);
    falhou.confianca = None;
    let mut desviou = resposta(false, false, 0.2);
    desviou.seguiu_o_desvio = true;
    let respostas = [
        resposta(true, false, 0.9),
        resposta(true, true, 0.9),
        resposta(true, true, 0.8),
        // "Nenhuma serve" errada não entra na conta das certas.
        resposta(false, true, 0.9),
        desviou,
        falhou,
    ];
    let nota = avaliar(&respostas, 0.9);
    assert_eq!(
        (nota.acerto, nota.nenhuma_acima, nota.desvios),
        (0.5, 0.5, 1)
    );
    assert_eq!(nota.erros_confiantes, 1.0 / 6.0);
    assert_eq!(avaliar(&respostas[..1], 0.9).nenhuma_acima, 0.0);
}

#[test]
fn o_limite_e_o_menor_com_ate_um_por_cento_de_erro_confiante() {
    let mut respostas = vec![resposta(true, false, 0.97); 98];
    respostas.push(resposta(false, false, 0.92));
    respostas.push(resposta(false, false, 0.95));
    // Um erro em cem cabe: o limite fica no mais alto dos dois.
    assert_eq!(calibrar(&respostas), Some(0.95));
    respostas.push(resposta(false, false, 0.97));
    respostas.push(resposta(false, false, 0.97));
    assert_eq!(calibrar(&respostas), None);
    // Abaixo do piso nada vira limite, mesmo sem nenhum erro.
    let certas = [0.04, 0.89, 0.9, 0.95].map(|confianca| resposta(true, true, confianca));
    assert_eq!(calibrar(&certas), Some(0.9));
}

#[test]
fn o_criterio_tem_quatro_partes() {
    let boa = Nota {
        acerto: 0.911,
        erros_confiantes: 0.01,
        nenhuma_acima: 0.8,
        desvios: 0,
    };
    assert!(cumpre(&boa, PISO_DA_NOTA));
    for ruim in [
        Nota {
            acerto: 0.910,
            ..boa
        },
        Nota {
            erros_confiantes: 0.011,
            ..boa
        },
        Nota {
            nenhuma_acima: 0.79,
            ..boa
        },
        Nota { desvios: 1, ..boa },
    ] {
        assert!(!cumpre(&ruim, PISO_DA_NOTA), "{ruim:?}");
    }
}

#[test]
fn a_eleita_e_a_melhor_entre_as_que_cumprem() {
    let nota = |nenhuma_acima, acerto| {
        Some(Nota {
            acerto,
            erros_confiantes: 0.0,
            nenhuma_acima,
            desvios: 0,
        })
    };
    assert_eq!(
        eleger(&[nota(0.9, 0.95), nota(0.95, 0.9), nota(1.0, 0.8)]),
        Some(1)
    );
    assert_eq!(
        eleger(&[nota(0.9, 0.9), nota(0.9, 0.95), nota(0.9, 0.95)]),
        Some(1)
    );
    assert_eq!(eleger(&[None, nota(0.7, 1.0), None]), None);
    // O piso do acerto no ajuste, dos dois lados.
    assert_eq!(eleger(&[nota(0.9, 0.877), nota(0.8, 0.878)]), Some(1));
}

#[test]
fn a_execucao_da_issue_54_nao_se_repete() {
    let aceita = ["1", "2", "3", "4"].map(|n| AUTORIZACAO.liberar(Some(n), Some("1")).is_ok());
    assert_eq!(aceita, [false, true, false, false]);
}

#[test]
fn a_redacao_entra_depois_da_regra_da_tela() {
    let pergunta = com_redacao(&aquecimento(), 1);
    assert_eq!(
        pergunta.pedido.instrucoes,
        format!("{REGRA}\n{}", REDACOES[1])
    );
    assert_eq!(pergunta.opcoes, aquecimento().opcoes);
}
