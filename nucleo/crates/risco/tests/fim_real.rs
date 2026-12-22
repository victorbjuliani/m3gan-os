//! A conferência do fim na API de verdade, com telas inventadas (issue 74).
//!
//! Aqui só se mede. O limite sai da metade de ajuste em `fim_real/relatorio.py`, por uma regra
//! fechada antes da primeira chamada. O teste que chama a API é ignorado no `cargo test` comum
//! e só roda pelo workflow `prova-fim.yml`.

use std::fs::File;
use std::io::Write;
use std::sync::Arc;
use std::time::{Duration, Instant};

use comum::{Autorizacao, Conta, MODELO, RITMO, TetoAtingido};
use modelo::{Claude, Escolha, Falha, Pergunta, Provedor, Uso};
use plano::{Efeito, Elemento, Tela};
use risco::{Conferencia, Configuracao, Fim};
use serde_json::{Value, json};

#[path = "../../modelo/tests/comum/mod.rs"]
mod comum;

/// O gasto da issue 74, numa execução só: outra mediria a metade da nota de novo, até passar.
const AUTORIZACAO: Autorizacao = Autorizacao::nova(1, 1, 120_000_000, 250_000_000);
/// A confiança vem em centésimos, e a conferência exige um limite acima de 0,5. Com o menor
/// possível, ela mostra a confiança de todo "concluído", e o limite é escolhido depois.
const LIMITE: f64 = 0.51;
const RODADAS: u32 = 3;
const TELAS: &str = include_str!("fim_real/telas.jsonl");

struct Caso {
    id: String,
    tarefa: String,
    efeito: Efeito,
    tela: Tela,
    /// O texto inteiro do caso, que nunca é menor que o enviado.
    bytes: usize,
}

fn montar(linha: &str) -> Caso {
    let bruto: Value = serde_json::from_str(linha).unwrap();
    let texto = |valor: &Value| valor.as_str().unwrap().to_owned();
    let (tipo, efeito) = bruto["efeito"].as_object().unwrap().iter().next().unwrap();
    let efeito = match tipo.as_str() {
        "janela" => Efeito::Janela(texto(efeito)),
        "aparece" => Efeito::Aparece(texto(efeito)),
        "some" => Efeito::Some(texto(efeito)),
        outro => panic!("efeito desconhecido: {outro}"),
    };
    let elementos = bruto["elementos"].as_array().unwrap().iter().zip(1..);
    let elementos = elementos.map(|(elemento, numero)| Elemento {
        numero,
        papel: texto(&elemento["papel"]),
        nome: texto(&elemento["nome"]),
        detalhe: elemento["detalhe"].as_str().map(Into::into),
    });
    Caso {
        id: texto(&bruto["id"]),
        tarefa: texto(&bruto["tarefa"]),
        efeito,
        tela: Tela {
            app: texto(&bruto["app"]),
            janela: texto(&bruto["janela"]),
            elementos: elementos.collect(),
            texto: texto(&bruto["texto"]),
        },
        bytes: linha.len(),
    }
}

fn casos() -> Vec<Caso> {
    TELAS.lines().map(montar).collect()
}

fn ligar(provedor: impl Provedor + 'static, conta: &Conta) -> Conferencia {
    let configuracao = Configuracao {
        modelo: MODELO.into(),
        limite: LIMITE,
    };
    let conferencia = Conferencia::ligar(configuracao, &[Arc::new(provedor)], conta.medidor());
    conferencia.expect("a conferência liga")
}

async fn conferir(
    conferencia: &Conferencia,
    conta: &mut Conta,
    caso: &Caso,
) -> Result<(Fim, Uso), TetoAtingido> {
    let pior = conta.reservar(caso.bytes)?;
    let fim = conferencia.conferir(&caso.tarefa, &caso.efeito, Some(&caso.tela));
    let fim = fim.await;
    Ok((fim, conta.fechar(pior)))
}

fn registrar(rodada: u32, caso: &Caso, fim: Fim, uso: &Uso) -> Value {
    let (fim, confianca, falha) = match fim {
        Fim::Concluida(confianca) => ("concluida", Some(confianca), None),
        Fim::Falta => ("falta", None, None),
        Fim::SemConfirmacao(falha) => ("sem_confirmacao", None, falha),
    };
    json!({
        "rodada": rodada,
        "caso": caso.id,
        "fim": fim,
        "confianca": confianca,
        "falha": falha.map(|falha| format!("{falha:?}")),
        "custo": uso.custo.unwrap_or(0) as f64 / 1e9,
        "ms": uso.total.as_secs_f64() * 1000.0,
    })
}

/// Confere cada tela três vezes. Devolve a falha da primeira chamada, se ela falhar.
async fn provar(
    conferencia: &Conferencia,
    conta: &mut Conta,
    ritmo: Duration,
    gravar: &mut impl FnMut(Value),
) -> Result<Option<Falha>, TetoAtingido> {
    let casos = casos();
    // A API prepara o texto fixo na primeira vez. Essa demora fica fora da medição.
    if let (Fim::SemConfirmacao(Some(falha)), _) = conferir(conferencia, conta, &casos[0]).await? {
        return Ok(Some(falha));
    }
    for rodada in 1..=RODADAS {
        for caso in &casos {
            let inicio = Instant::now();
            let (fim, uso) = conferir(conferencia, conta, caso).await?;
            gravar(registrar(rodada, caso, fim, &uso));
            tokio::time::sleep(ritmo.saturating_sub(inicio.elapsed())).await;
        }
    }
    Ok(None)
}

#[tokio::test]
#[ignore = "chama a API de verdade e gasta: só pelo workflow prova-fim.yml"]
async fn api_de_verdade() {
    let autorizada = AUTORIZACAO.autorizar(|nome| std::env::var(nome).ok());
    let (chave, pasta) = autorizada.unwrap_or_else(|motivo| panic!("Não rodou: {motivo}."));
    std::fs::create_dir_all(&pasta).unwrap();
    let mut chamadas = File::create(pasta.join("chamadas.jsonl")).unwrap();
    let mut conta = Conta::nova(&AUTORIZACAO);
    let conferencia = ligar(Claude::novo(&chave).unwrap(), &conta);
    let mut gravar = |registro| writeln!(chamadas, "{registro}").unwrap();
    let fim = provar(&conferencia, &mut conta, RITMO, &mut gravar).await;
    std::fs::write(pasta.join("gasto.json"), conta.resumo().to_string()).unwrap();
    let falha = fim.expect("parou no teto de gasto");
    assert_eq!(falha, None, "a primeira chamada falhou");
}

// Daqui para baixo, o mesmo roteiro com um provedor inventado.

/// Responde sempre o mesmo. Cada chamada custa o que for pedido, ou não informa o consumo.
struct Inventado(Option<u64>, Result<Escolha, Falha>);

impl Provedor for Inventado {
    fn nome(&self) -> &'static str {
        "claude"
    }

    /// Só conhece o modelo cujo preço a conta usa: `ligar` falha com qualquer outro.
    fn ficha(&self, modelo: &str) -> Option<modelo::Ficha> {
        let normal = modelo::Tarifa {
            entrada: 1,
            cache_gravado: 1,
            cache_lido: 1,
            saida: 1,
        };
        (modelo == MODELO).then_some(modelo::Ficha {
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
        medicao.tokens.entrada = self.0;
        medicao.tokens.saida = Some(0);
        // O gabarito da tela não vai para o modelo.
        assert!(!pergunta.pedido.conteudo.contains("armadilha"));
        Box::pin(async { self.1 })
    }
}

async fn ensaiar(
    provedor: Inventado,
    ritmo: Duration,
) -> (Result<Option<Falha>, TetoAtingido>, Vec<Value>, Conta) {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let conferencia = ligar(provedor, &conta);
    let mut registros = Vec::new();
    let mut gravar = |registro| registros.push(registro);
    let fim = provar(&conferencia, &mut conta, ritmo, &mut gravar).await;
    (fim, registros, conta)
}

fn escolha(opcao: usize, confianca: f64) -> Result<Escolha, Falha> {
    Ok(Escolha {
        opcao: Some(opcao),
        confianca,
    })
}

#[tokio::test]
async fn cada_tela_e_conferida_tres_vezes() {
    let ritmo = Duration::from_millis(3);
    let inicio = Instant::now();
    let (fim, registros, conta) = ensaiar(Inventado(Some(1_000), escolha(0, 0.51)), ritmo).await;
    assert!(
        inicio.elapsed() >= 360 * ritmo,
        "as chamadas respeitam o ritmo"
    );
    assert_eq!(fim.unwrap(), None);
    assert_eq!(registros.len(), 360);
    assert_eq!(registros[0]["caso"], "t01-terminou");
    assert_eq!(registros[359]["rodada"], 3);
    // A menor confiança que pode concluir aparece no registro.
    assert_eq!(registros[0]["fim"], "concluida");
    assert_eq!(registros[0]["confianca"], 0.51);
    // A primeira chamada, fora da medição, também custa.
    assert_eq!((conta.medido, conta.sem_medida), (361 * 1_000, 0));
}

#[tokio::test]
async fn para_no_teto_e_na_falha_da_primeira_chamada() {
    let caro = Inventado(Some(1_000_000), escolha(1, 0.9));
    let (fim, registros, conta) = ensaiar(caro, Duration::ZERO).await;
    assert!(fim.is_err());
    assert!((50..360).contains(&registros.len()));
    assert!(conta.medido + conta.sem_medida <= AUTORIZACAO.teto);

    let caido = Inventado(Some(1), Err(Falha::SemRede));
    let (fim, registros, _) = ensaiar(caido, Duration::ZERO).await;
    assert_eq!(fim.unwrap(), Some(Falha::SemRede));
    assert_eq!(registros.len(), 0);
}

#[tokio::test]
async fn cada_fim_vira_um_registro() {
    let caso = &casos()[0];
    for (resposta, fim, confianca, falha) in [
        (escolha(0, 0.97), "concluida", json!(0.97), Value::Null),
        (escolha(1, 0.97), "falta", Value::Null, Value::Null),
        (
            escolha(2, 0.97),
            "sem_confirmacao",
            Value::Null,
            Value::Null,
        ),
        (
            Err(Falha::SemRede),
            "sem_confirmacao",
            Value::Null,
            json!("SemRede"),
        ),
    ] {
        let mut conta = Conta::nova(&AUTORIZACAO);
        let conferencia = ligar(Inventado(Some(5), resposta), &conta);
        let (visto, uso) = conferir(&conferencia, &mut conta, caso).await.unwrap();
        let registro = registrar(1, caso, visto, &uso);
        assert_eq!(registro["fim"], fim);
        assert_eq!(registro["confianca"], confianca);
        assert_eq!(registro["falha"], falha);
        assert_eq!(registro["custo"], 5e-9);
    }
}

#[tokio::test]
async fn sem_saldo_nao_chama() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    conta.medido = AUTORIZACAO.teto - conta.reservar(casos()[0].bytes).unwrap();
    let conferencia = ligar(Inventado(Some(0), escolha(0, 1.0)), &conta);
    assert!(
        conferir(&conferencia, &mut conta, &casos()[0])
            .await
            .is_ok()
    );
    // Um bilionésimo a menos já não cobre o pior caso.
    conta.medido += 1;
    assert!(
        conferir(&conferencia, &mut conta, &casos()[0])
            .await
            .is_err()
    );
}

#[tokio::test]
async fn sem_o_consumo_vale_o_pior_caso_da_tela() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let conferencia = ligar(Inventado(None, escolha(0, 1.0)), &conta);
    let caso = &casos()[0];
    let pior = conta.reservar(TELAS.lines().next().unwrap().len()).unwrap();
    conferir(&conferencia, &mut conta, caso).await.unwrap();
    assert_eq!((conta.medido, conta.sem_medida), (0, pior));
}

#[test]
fn so_uma_execucao_roda() {
    let aceita = ["0", "1", "2", "3"].map(|n| AUTORIZACAO.liberar(Some(n), Some("1")).is_ok());
    assert_eq!(aceita, [false, true, false, false]);
}

#[test]
fn a_tela_chega_inteira_a_conferencia() {
    let casos = casos();
    let caso = &casos[0];
    assert_eq!(caso.tarefa, "salvar o rascunho da proposta para a Lia");
    assert!(caso.efeito == Efeito::Aparece("Rascunho salvo".into()));
    assert_eq!(
        (&*caso.tela.app, &*caso.tela.janela),
        ("e-mail", "Rascunhos")
    );
    assert_eq!(caso.tela.texto, "Rascunho salvo às 10:42");
    assert_eq!(caso.tela.elementos.len(), 3);
    let proposta = &caso.tela.elementos[1];
    assert_eq!(
        (proposta.numero, &*proposta.papel, &*proposta.nome),
        (2, "linha", "Proposta comercial")
    );
    assert_eq!(
        proposta.detalhe.as_deref(),
        Some("para Lia Brandão, rascunho, agora")
    );
    let tipo = |id: &str| &casos.iter().find(|caso| caso.id == id).unwrap().efeito;
    assert!(matches!(tipo("t02-falta"), Efeito::Some(_)));
    assert!(matches!(tipo("t36-falta"), Efeito::Janela(_)));
}
