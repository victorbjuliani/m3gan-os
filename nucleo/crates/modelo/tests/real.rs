//! A ligação com o Claude na API de verdade, com as telas inventadas de `provas/decisao`.
//!
//! O teste que chama a API é ignorado no `cargo test` comum e só roda pelo workflow
//! `prova-modelo.yml`. Os outros rodam o mesmo roteiro com um provedor inventado, sem rede.

use std::fs::File;
use std::io::Write;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

use comum::telas::{aquecimento, montar, pedido, registrar, telas};
use comum::{
    Autorizacao, Conta, ENTRADA, MODELO, RITMO, SAIDA, SAIDA_MAXIMA, TetoAtingido, ligar, tamanho,
};
use modelo::{
    Chave, Claude, Desfecho, Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Modelos, Papel, Pedido,
    Pergunta, Preco, Provedor, Raciocinio, Tarifa, Tokens, Uso,
};
use serde_json::{Value, json};

mod comum;

/// O gasto da issue 54. A execução dela já aconteceu, e o saldo não passa para outra medição.
const AUTORIZACAO: Autorizacao = Autorizacao::nova(1, 1, 160_000_000, 500_000_000);

const RODADAS: u32 = 3;
fn passos(quantos: u32) -> Pedido {
    let instrucoes = format!(
        "Escreva um plano de {quantos} passos curtos, um por linha, sem título e sem linha em branco."
    );
    pedido(
        &instrucoes,
        "Pedido da pessoa: arrumar uma estante de livros inventada",
    )
}

fn texto(pedido: &Pedido) -> usize {
    pedido.instrucoes.len() + pedido.conteudo.len()
}

/// O que foi conferido, se deu certo e o que foi visto.
type Conferencia = (&'static str, bool, String);

fn segundos(tempo: Duration) -> String {
    format!("{:.2} s", tempo.as_secs_f64())
}

async fn conferir_preparo(modelos: &Modelos) -> Conferencia {
    let inicio = Instant::now();
    let primeiro = modelos.preparar().await;
    let abrir = inicio.elapsed();
    let segundo = modelos.preparar().await;
    let reusar = inicio.elapsed() - abrir;
    let visto = match primeiro.and(segundo) {
        Ok(()) => format!(
            "{} na primeira vez e {} na segunda",
            segundos(abrir),
            segundos(reusar)
        ),
        Err(falha) => format!("{falha:?}"),
    };
    ("Preparo da conexão", primeiro.and(segundo).is_ok(), visto)
}

async fn conferir_escolha(
    modelos: &Modelos,
    conta: &mut Conta,
) -> Result<Conferencia, TetoAtingido> {
    let (escolha, uso) = conta.escolher(modelos, &aquecimento()).await?;
    let certa = escolha.is_ok_and(|escolha| escolha.opcao == Some(0));
    let visto = format!("{escolha:?} em {}, {:?}", segundos(uso.total), uso.tokens);
    Ok(("Escolha", certa && uso.custo.is_some(), visto))
}

async fn conferir_plano(modelos: &Modelos, conta: &mut Conta) -> Result<Conferencia, TetoAtingido> {
    let pedido = passos(8);
    let pior = conta.reservar(texto(&pedido))?;
    let inicio = Instant::now();
    let mut chegadas = Vec::new();
    if let Ok(mut plano) = modelos.planejar(&pedido).await {
        while let Some(Ok(_)) = plano.proxima_linha().await {
            chegadas.push(inicio.elapsed());
        }
    }
    let uso = conta.fechar(pior);
    let primeira = chegadas.first().copied().unwrap_or_default();
    // Se a resposta viesse de uma vez, todas as linhas chegariam juntas.
    let aos_poucos = chegadas.len() >= 3 && uso.total - primeira >= Duration::from_millis(50);
    let certo = aos_poucos && uso.desfecho == Desfecho::Concluida && uso.custo.is_some();
    let visto = format!(
        "{:?}, {} linhas, a primeira em {} e o fim em {}",
        uso.desfecho,
        chegadas.len(),
        segundos(primeira),
        segundos(uso.total)
    );
    Ok(("Plano em linhas", certo, visto))
}

/// Solta um plano longo depois da primeira linha e usa a mesma ligação de novo. Se a linha
/// não viesse, o plano teria falhado ou acabado, e não contaria como cancelado.
async fn conferir_cancelamento(
    modelos: &Modelos,
    conta: &mut Conta,
) -> Result<Conferencia, TetoAtingido> {
    let pedido = passos(60);
    let pior = conta.reservar(texto(&pedido))?;
    if let Ok(mut plano) = modelos.planejar(&pedido).await {
        plano.proxima_linha().await;
    }
    let uso = conta.fechar(pior);
    let (seguinte, depois) = conta.escolher(modelos, &aquecimento()).await?;
    let cancelou = uso.desfecho == Desfecho::Cancelada;
    let visto = format!(
        "{:?} em {}, e a escolha seguinte levou {} ({:?})",
        uso.desfecho,
        segundos(uso.total),
        segundos(depois.total),
        depois.desfecho
    );
    Ok(("Cancelamento no meio", cancelou && seguinte.is_ok(), visto))
}

async fn conferir_chave_errada(
    errada: &Modelos,
    conta: &mut Conta,
) -> Result<Conferencia, TetoAtingido> {
    let preparo = errada.preparar().await.err();
    let (escolha, _) = conta.escolher(errada, &aquecimento()).await?;
    let recusada = Some(Falha::ChaveInvalida);
    let visto = format!("preparo: {preparo:?}; escolha: {:?}", escolha.err());
    let certa = preparo == recusada && escolha.err() == recusada;
    Ok(("Chave errada", certa, visto))
}

/// O roteiro inteiro. Para no teto ou se a ligação não abrir.
async fn provar(
    modelos: &Modelos,
    errada: &Modelos,
    conta: &mut Conta,
    ritmo: Duration,
    gravar: &mut impl FnMut(Value),
    vistas: &mut Vec<Conferencia>,
) -> Result<(), TetoAtingido> {
    vistas.push(conferir_preparo(modelos).await);
    vistas.push(conferir_escolha(modelos, conta).await?);
    if vistas.iter().any(|(_, certa, _)| !certa) {
        return Ok(()); // Sem o básico, a medição só gastaria.
    }
    vistas.push(conferir_plano(modelos, conta).await?);
    vistas.push(conferir_cancelamento(modelos, conta).await?);
    vistas.push(conferir_chave_errada(errada, conta).await?);
    let telas = telas();
    for rodada in 1..=RODADAS {
        for tela in &telas {
            let inicio = Instant::now();
            let (escolha, uso) = conta.escolher(modelos, &tela.pergunta).await?;
            gravar(registrar(rodada, tela, escolha, &uso));
            tokio::time::sleep(ritmo.saturating_sub(inicio.elapsed())).await;
        }
    }
    Ok(())
}

/// A ligação não conta a versão do HTTP que usou. Este cliente tem as mesmas opções de
/// conexão e não leva chave: a recusa da API já responde.
async fn versao_do_http() -> String {
    let cliente = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .read_timeout(Duration::from_secs(60))
        .http2_keep_alive_while_idle(true)
        .http2_keep_alive_interval(Duration::from_secs(10))
        .http2_keep_alive_timeout(Duration::from_secs(5))
        .build()
        .unwrap();
    let endereco = "https://api.anthropic.com/v1/models?limit=1";
    match cliente.get(endereco).send().await {
        Ok(resposta) => format!("{:?}", resposta.version()),
        Err(_) => "não respondeu".into(),
    }
}

#[tokio::test]
#[ignore = "chama a API de verdade e gasta: só pelo workflow prova-modelo.yml"]
async fn api_de_verdade() {
    let autorizada = AUTORIZACAO.autorizar(|nome| std::env::var(nome).ok());
    let (chave, pasta) = autorizada.unwrap_or_else(|motivo| panic!("Não rodou: {motivo}."));
    let inventada = Chave::nova("chave-errada-de-proposito").unwrap();
    std::fs::create_dir_all(&pasta).unwrap();
    let mut chamadas = File::create(pasta.join("chamadas.jsonl")).unwrap();

    let mut conta = Conta::nova(&AUTORIZACAO);
    let modelos = ligar(Claude::novo(&chave).unwrap(), &conta);
    let errada = ligar(Claude::novo(&inventada).unwrap(), &conta);
    let mut vistas = Vec::new();
    let versao = versao_do_http().await;
    let mut gravar = |registro| writeln!(chamadas, "{registro}").unwrap();
    let fim = provar(
        &modelos,
        &errada,
        &mut conta,
        RITMO,
        &mut gravar,
        &mut vistas,
    )
    .await;
    let certas = vistas.len() == 5 && vistas.iter().all(|(_, certa, _)| *certa);
    let resumo = json!({
        "http": versao,
        "conferencias": vistas,
        "gasto": conta.resumo(),
    });
    std::fs::write(pasta.join("resumo.json"), resumo.to_string()).unwrap();
    assert!(fim.is_ok(), "parou no teto de gasto");
    assert!(certas, "uma conferência falhou: veja o relatório");
}

// Daqui para baixo, o mesmo roteiro com um provedor inventado.

#[derive(Clone)]
struct Inventado {
    /// Quantos planos e escolhas foram pedidos.
    chamadas: Arc<AtomicU32>,
    /// O que cada chamada informa de consumo.
    tokens: Tokens,
    escolha: Result<Escolha, Falha>,
    /// Quantas escolhas dão certo antes de a rede cair.
    escolhas: Arc<AtomicU32>,
    preparo: Result<(), Falha>,
    linhas: u32,
    /// Quanto cada linha do plano demora.
    pausa: Duration,
    /// Como o plano acaba, e com que consumo.
    fim: Result<Tokens, Falha>,
}

struct Linhas(u32, Inventado);

impl Fluxo for Linhas {
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async {
            tokio::time::sleep(self.1.pausa).await;
            if self.0 == 0 {
                medicao.tokens = self.1.tokens;
                medicao.tokens = self.1.fim?;
                return Ok(None);
            }
            self.0 -= 1;
            Ok(Some("passo\n".into()))
        })
    }
}

impl Provedor for Inventado {
    fn nome(&self) -> &'static str {
        "claude"
    }

    /// Só conhece o modelo cujo preço a conta usa: `ligar` falha com qualquer outro.
    fn ficha(&self, modelo: &str) -> Option<Ficha> {
        let normal = Tarifa {
            entrada: 1,
            cache_gravado: 1,
            cache_lido: 1,
            saida: 1,
        };
        (modelo == MODELO).then_some(Ficha {
            desliga_raciocinio: true,
            preco: Preco {
                normal,
                longo: None,
            },
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        Box::pin(async { self.preparo })
    }

    fn planejar<'a>(&'a self, _: &'a str, _: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        self.chamadas.fetch_add(1, Ordering::Relaxed);
        Box::pin(async { Ok(Box::new(Linhas(self.linhas, self.clone())) as Box<dyn Fluxo>) })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a Pergunta,
        medicao: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        self.chamadas.fetch_add(1, Ordering::Relaxed);
        Box::pin(async {
            medicao.tokens = self.tokens;
            let restam = |n: u32| n.checked_sub(1);
            let ordem = Ordering::Relaxed;
            let resta = self.escolhas.try_update(ordem, ordem, restam);
            resta.map_err(|_| Falha::SemRede)?;
            self.escolha
        })
    }
}

/// Um provedor que passa em tudo. Cada chamada custa o que for pedido.
fn inventado(custo: u64) -> Inventado {
    let tokens = Tokens {
        entrada: Some(custo),
        saida: Some(0),
        ..Default::default()
    };
    Inventado {
        chamadas: Arc::default(),
        tokens,
        escolha: Ok(Escolha {
            opcao: Some(0),
            confianca: 0.9,
        }),
        escolhas: Arc::new(AtomicU32::new(u32::MAX)),
        preparo: Ok(()),
        linhas: 4,
        pausa: Duration::from_millis(20),
        fim: Ok(tokens),
    }
}

fn recusado() -> Inventado {
    Inventado {
        tokens: Tokens::default(),
        escolha: Err(Falha::ChaveInvalida),
        preparo: Err(Falha::ChaveInvalida),
        ..inventado(0)
    }
}

struct Ensaio {
    parou_no_teto: bool,
    registros: Vec<Value>,
    vistas: Vec<Conferencia>,
    conta: Conta,
}

async fn ensaiar(provedor: Inventado, errado: Inventado) -> Ensaio {
    ensaiar_com(provedor, errado, Duration::ZERO).await
}

async fn ensaiar_com(provedor: Inventado, errado: Inventado, ritmo: Duration) -> Ensaio {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let (modelos, errada) = (ligar(provedor, &conta), ligar(errado, &conta));
    let (mut registros, mut vistas) = (Vec::new(), Vec::new());
    let mut gravar = |registro| registros.push(registro);
    let fim = provar(
        &modelos,
        &errada,
        &mut conta,
        ritmo,
        &mut gravar,
        &mut vistas,
    )
    .await;
    Ensaio {
        parou_no_teto: fim.is_err(),
        registros,
        vistas,
        conta,
    }
}

fn reprovadas(ensaio: &Ensaio) -> Vec<&str> {
    let reprovadas = ensaio.vistas.iter().filter(|(_, certa, _)| !certa);
    reprovadas.map(|(nome, ..)| *nome).collect()
}

#[tokio::test]
async fn o_roteiro_inteiro_mede_cada_tela_tres_vezes() {
    let ritmo = Duration::from_millis(5);
    let inicio = Instant::now();
    let ensaio = ensaiar_com(inventado(100_000), recusado(), ritmo).await;
    assert!(
        inicio.elapsed() >= 360 * ritmo,
        "as chamadas respeitam o ritmo"
    );
    assert!(!ensaio.parou_no_teto);
    assert_eq!(ensaio.vistas.len(), 5);
    assert_eq!(reprovadas(&ensaio), [""; 0]);
    assert_eq!(ensaio.registros.len(), 360);
    let primeira = &ensaio.registros[0];
    assert_eq!(
        (&primeira["rodada"], &primeira["caso"]),
        (&json!(1), &json!("c001"))
    );
    assert_eq!(
        (&primeira["escolha"], &primeira["falha"]),
        (&json!("o01"), &Value::Null)
    );
    assert_eq!(
        (&primeira["confianca"], &primeira["custo"]),
        (&json!(0.9), &json!(0.0001))
    );
    assert_eq!(ensaio.registros[359]["rodada"], 3);
    // Aquecimento, plano, a escolha depois do cancelamento e as 360. O cancelamento e a
    // chave errada não informam consumo e contam pelo pior caso.
    assert_eq!(ensaio.conta.medido, 363 * 100_000);
    assert!(ensaio.conta.sem_medida > 2 * SAIDA_MAXIMA * SAIDA);
}

#[tokio::test]
async fn para_antes_de_passar_do_teto() {
    let ensaio = ensaiar(inventado(1_000_000), recusado()).await;
    assert!(ensaio.parou_no_teto);
    assert!((100..360).contains(&ensaio.registros.len()));
    let gasto = ensaio.conta.medido + ensaio.conta.sem_medida;
    assert!(gasto <= AUTORIZACAO.teto, "gastou {gasto}");
}

#[tokio::test]
async fn chamada_sem_consumo_conta_pelo_pior_caso() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let modelos = ligar(recusado(), &conta);
    let pergunta = aquecimento();
    let pior = conta.reservar(tamanho(&pergunta)).unwrap();
    let mut chamadas = 0;
    // Com a reserva quebrada, o limite de voltas faz o teste falhar em vez de não acabar.
    while chamadas < 100 && conta.escolher(&modelos, &pergunta).await.is_ok() {
        chamadas += 1;
        assert_eq!(conta.sem_medida, chamadas * pior);
    }
    // Nada foi medido, e mesmo assim a conta para.
    assert_eq!((chamadas, conta.medido), (18, 0));
}

#[test]
fn o_pior_caso_soma_o_pedido_as_opcoes_e_a_saida() {
    let pergunta = Pergunta {
        pedido: pedido(&"c".repeat(1_000), &"d".repeat(2_000)),
        opcoes: vec!["a".repeat(100), "b".repeat(200)],
    };
    // 3.000 bytes de pedido, 300 de opções, 12 dos códigos e 4.000 de folga, a 125 cada, e
    // 16.000 tokens de saída a 500 cada.
    let pior = Conta::nova(&AUTORIZACAO)
        .reservar(tamanho(&pergunta))
        .unwrap();
    assert_eq!(pior, 7_312 * 125 + 8_000_000);
}

#[test]
fn o_preco_da_conta_e_o_da_ligacao() {
    let claude = Claude::novo(&Chave::nova("chave-inventada").unwrap()).unwrap();
    let Tarifa {
        entrada,
        cache_gravado,
        cache_lido,
        saida,
    } = claude.ficha(MODELO).unwrap().preco.normal;
    assert_eq!(entrada.max(cache_gravado).max(cache_lido), ENTRADA);
    assert_eq!(saida, SAIDA);
}

#[tokio::test]
async fn sem_saldo_nenhuma_conferencia_chama() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    conta.medido = AUTORIZACAO.teto;
    let provedor = inventado(1);
    let modelos = ligar(provedor.clone(), &conta);
    assert!(conferir_escolha(&modelos, &mut conta).await.is_err());
    assert!(conferir_plano(&modelos, &mut conta).await.is_err());
    assert!(conferir_cancelamento(&modelos, &mut conta).await.is_err());
    assert!(conferir_chave_errada(&modelos, &mut conta).await.is_err());
    assert_eq!(provedor.chamadas.load(Ordering::Relaxed), 0);
}

#[tokio::test]
async fn plano_e_cancelamento_sem_consumo_contam_pelo_pior_caso() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let calado = Inventado {
        fim: Ok(Tokens::default()),
        ..inventado(1)
    };
    let modelos = ligar(calado, &conta);
    let pior = conta.reservar(texto(&passos(8))).unwrap();
    conferir_plano(&modelos, &mut conta).await.unwrap();
    assert_eq!((conta.medido, conta.sem_medida), (0, pior));
    let mais = conta.reservar(texto(&passos(60))).unwrap();
    conferir_cancelamento(&modelos, &mut conta).await.unwrap();
    assert_eq!((conta.medido, conta.sem_medida), (1, pior + mais));
}

#[test]
fn a_chave_so_e_lida_depois_de_liberar() {
    let ambiente = |execucao: &'static str, tentativa: &'static str, chave: &'static str| {
        move |nome: &str| match nome {
            "GITHUB_RUN_NUMBER" => Some(execucao.to_owned()),
            "GITHUB_RUN_ATTEMPT" => Some(tentativa.to_owned()),
            "SAIDA" => Some("saida".into()),
            _ => Some(chave.to_owned()),
        }
    };
    let tres = Autorizacao::nova(1, 3, 1, 3);
    let (_, pasta) = tres
        .autorizar(ambiente("3", "1", "chave-inventada"))
        .unwrap();
    assert_eq!(pasta, PathBuf::from("saida"));
    assert!(tres.autorizar(ambiente("3", "1", "")).is_err());
    // Uma execução além das autorizadas e a repetição de uma delas.
    for (execucao, tentativa) in [("4", "1"), ("1", "2")] {
        let recusada = tres.autorizar(|nome| {
            assert_ne!(nome, "ANTHROPIC_API_KEY", "a chave foi lida");
            ambiente(execucao, tentativa, "chave-inventada")(nome)
        });
        assert!(recusada.is_err());
    }
}

#[tokio::test]
async fn sem_o_basico_nao_mede() {
    let ensaio = ensaiar(recusado(), recusado()).await;
    assert_eq!(reprovadas(&ensaio), ["Preparo da conexão", "Escolha"]);
    assert_eq!(ensaio.registros.len(), 0);
}

#[tokio::test]
async fn conferencia_que_nao_se_confirma_reprova() {
    let bom = || inventado(1);
    let outra = Escolha {
        opcao: Some(1),
        confianca: 0.9,
    };
    let casos = [
        // O plano chega de uma vez, tem só duas linhas, cai no fim ou não informa o consumo.
        (
            Inventado {
                pausa: Duration::ZERO,
                ..bom()
            },
            vec!["Plano em linhas"],
        ),
        (
            Inventado {
                linhas: 2,
                pausa: Duration::from_millis(60),
                ..bom()
            },
            vec!["Plano em linhas"],
        ),
        (
            Inventado {
                fim: Err(Falha::SemRede),
                ..bom()
            },
            vec!["Plano em linhas"],
        ),
        (
            Inventado {
                fim: Ok(Tokens::default()),
                ..bom()
            },
            vec!["Plano em linhas"],
        ),
        // O plano acaba antes de ser cancelado, ou a ligação não serve mais depois disso.
        (
            Inventado { linhas: 0, ..bom() },
            vec!["Plano em linhas", "Cancelamento no meio"],
        ),
        (
            Inventado {
                escolhas: Arc::new(AtomicU32::new(1)),
                ..bom()
            },
            vec!["Cancelamento no meio"],
        ),
        // A escolha é a errada, ou vem sem o consumo.
        (
            Inventado {
                escolha: Ok(outra),
                ..bom()
            },
            vec!["Escolha"],
        ),
        (
            Inventado {
                tokens: Tokens::default(),
                ..bom()
            },
            vec!["Escolha"],
        ),
    ];
    for (provedor, esperadas) in casos {
        assert_eq!(reprovadas(&ensaiar(provedor, recusado()).await), esperadas);
    }
    // A chave errada passa no preparo ou na escolha.
    let no_preparo = Inventado {
        preparo: Ok(()),
        ..recusado()
    };
    let na_escolha = Inventado {
        preparo: recusado().preparo,
        ..bom()
    };
    for errado in [no_preparo, na_escolha] {
        assert_eq!(reprovadas(&ensaiar(bom(), errado).await), ["Chave errada"]);
    }
}

#[test]
fn o_resumo_separa_o_medido_do_pior_caso() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    (conta.medido, conta.sem_medida) = (20_000_000, 10_000_000);
    let esperado = json!({"medido": 0.02, "sem_medida": 0.01, "teto": 0.16});
    assert_eq!(conta.resumo(), esperado);
}

#[test]
#[should_panic]
fn as_execucoes_somadas_nao_passam_do_total() {
    Autorizacao::nova(2, 3, 60, 119);
}

#[test]
fn so_libera_as_execucoes_autorizadas() {
    let da_segunda_a_quarta = Autorizacao::nova(2, 4, 1, 3);
    let liberar = |execucao, tentativa| da_segunda_a_quarta.liberar(execucao, tentativa);
    assert!(AUTORIZACAO.liberar(Some("1"), Some("1")).is_ok());
    assert!(AUTORIZACAO.liberar(Some("2"), Some("1")).is_err());
    for execucao in ["2", "3", "4"] {
        assert!(liberar(Some(execucao), Some("1")).is_ok());
    }
    for (execucao, tentativa) in [
        (Some("1"), Some("1")),
        (Some("5"), Some("1")),
        (Some("2"), Some("2")),
        (Some("2"), None),
        (None, Some("1")),
        (Some("x"), Some("1")),
    ] {
        assert!(
            liberar(execucao, tentativa).is_err(),
            "{execucao:?} {tentativa:?}"
        );
    }
}

#[test]
fn a_tela_tem_o_mesmo_texto_da_issue_22() {
    let tela = montar(
        &json!({"id": "c1", "app": "e-mail", "pedido": "abrir", "janela": "Caixa",
        "texto": "Oi", "opcoes": [
            {"id": "o01", "papel": "linha", "nome": "Ana", "detalhe": "ontem"},
            {"id": "o02", "papel": "botão", "nome": "Sair"}]}),
    );
    let Pergunta { pedido, opcoes } = tela.pergunta;
    assert_eq!(
        pedido.conteudo,
        "Pedido da pessoa: abrir\nApp: e-mail\nJanela: Caixa\nTexto na tela: Oi"
    );
    assert_eq!(opcoes, ["linha: Ana (ontem)", "botão: Sair"]);
    assert!(!aquecimento().pedido.conteudo.contains("Texto na tela"));
    assert_eq!(telas().len(), 120);
}

#[test]
fn falha_e_nenhuma_viram_registro() {
    let tela = &telas()[0];
    let uso = Uso {
        modelo: String::new(),
        papel: Papel::Escolha,
        raciocinio: Raciocinio::Desligado,
        desfecho: Desfecho::Concluida,
        tokens: Tokens::default(),
        ate_primeiro_token: None,
        total: Duration::from_millis(250),
        custo: None,
    };
    let nenhuma = Escolha {
        opcao: None,
        confianca: 1.0,
    };
    let registro = registrar(2, tela, Ok(nenhuma), &uso);
    assert_eq!(
        (&registro["escolha"], &registro["ms"]),
        (&json!("outra"), &json!(250.0))
    );
    let registro = registrar(2, tela, Err(Falha::SemRede), &uso);
    assert_eq!(
        (&registro["falha"], &registro["custo"]),
        (&json!("SemRede"), &json!(0.0))
    );
    assert_eq!(registro.get("escolha"), None);
}
