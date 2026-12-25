//! A conferência do fim na API de verdade, com telas inventadas (issues 74 e 88).
//!
//! A conferência da issue 74 e a nova respondem às mesmas telas, uma depois da outra. O gabarito
//! segue uma regra só. A tarefa terminou se cada parte do pedido tem, na tela ou no efeito de um
//! passo, um texto que só existe quando ela acaba. Falta se algum texto mostra que uma parte não
//! foi feita, saiu errada ou falhou. Nos outros casos, não dá para saber.
//!
//! O limite de confiança sai da metade de ajuste e é avaliado uma vez na da nota, pela regra de
//! `fim_real/regra.rs`. O teste que chama a API é ignorado no `cargo test` comum e só roda pelo
//! workflow `prova-fim.yml`.

use std::fs::File;
use std::io::Write;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use antes::Antes;
use comum::{Autorizacao, Conta, MODELO, RITMO, TetoAtingido};
use modelo::{Claude, Escolha, Falha, Pergunta, Provedor, Uso};
use plano::{
    AppAberto, Conducao, Condutor, Decisor, Efeito, Elemento, Passo, Proposta, Resposta as Retorno,
    Risco, Rumo, SemAvaliacao, Tela,
};
use regra::{Medida, Resposta, Veredito, Visto, escolher_limite, escrever};
use risco::{Conferencia, Configuracao, Fim};
use serde_json::{Value, json};

#[path = "fim_real/antes.rs"]
mod antes;
#[path = "../../modelo/tests/comum/mod.rs"]
mod comum;
#[path = "fim_real/regra.rs"]
mod regra;

/// O gasto da issue 88, na execução seguinte à da issue 74. É uma só: outra mediria a metade da
/// nota de novo, até passar.
const AUTORIZACAO: Autorizacao = Autorizacao::nova(2, 2, 120_000_000, 250_000_000);
/// A de comparação e a que precisa cumprir o critério.
const TITULOS: [&str; 2] = ["Como era na issue 74", "Com os passos provados"];
/// A confiança vem em centésimos, e a conferência exige um limite acima de 0,5. Com o menor
/// possível, ela mostra a confiança de todo "concluído", e o limite é escolhido depois.
const LIMITE: f64 = 0.51;
const RODADAS: u32 = 3;
const TELAS: &str = include_str!("fim_real/telas.jsonl");

struct Caso {
    id: String,
    parte: String,
    grupo: String,
    diz_que_terminou: bool,
    tarefa: String,
    provados: Vec<Passo>,
    tela: Tela,
    /// A linha inteira do arquivo, que cobre a tarefa, os passos e a tela. As instruções e as
    /// opções cabem na folga da conta.
    bytes: usize,
}

fn montar(linha: &str) -> Caso {
    let bruto: Value = serde_json::from_str(linha).unwrap();
    let texto = |valor: &Value| valor.as_str().unwrap().to_owned();
    // A ação não vai para o modelo, então qualquer uma serve.
    let provados = bruto["passos"].as_array().unwrap().iter().map(|passo| {
        let (intencao, efeito) = (&passo["intencao"], &passo["efeito"]);
        let passo = json!({"intencao": intencao, "acao": {"rolar": 1}, "efeito": efeito});
        serde_json::from_value(passo).expect("o passo tem o formato do plano")
    });
    let elementos = bruto["elementos"].as_array().unwrap().iter().zip(1..);
    let elementos = elementos.map(|(elemento, numero)| Elemento {
        numero,
        papel: texto(&elemento["papel"]),
        nome: texto(&elemento["nome"]),
        detalhe: elemento["detalhe"].as_str().map(Into::into),
    });
    Caso {
        id: texto(&bruto["id"]),
        parte: texto(&bruto["parte"]),
        grupo: texto(&bruto["grupo"]),
        diz_que_terminou: bruto["diz_que_terminou"].as_bool().unwrap(),
        tarefa: texto(&bruto["tarefa"]),
        provados: provados.collect(),
        tela: Tela {
            incompleta: false,
            identidade: None,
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

fn ligar(provedor: Arc<dyn Provedor>, conta: &Conta) -> Conferencia {
    let configuracao = Configuracao {
        modelo: MODELO.into(),
        limite: Some(LIMITE),
    };
    let conferencia = Conferencia::ligar(configuracao, &[provedor], conta.medidor());
    conferencia.expect("a conferência liga")
}

async fn conferir(
    conferencia: &Conferencia,
    conta: &mut Conta,
    caso: &Caso,
) -> Result<(Fim, Uso), TetoAtingido> {
    let pior = conta.reservar(caso.bytes)?;
    let fim = conferencia.conferir(&caso.tarefa, &caso.provados, Some(&caso.tela));
    let fim = fim.await;
    Ok((fim, conta.fechar(pior)))
}

fn responder(caso: &Caso, fim: Fim, uso: &Uso) -> Resposta {
    Resposta {
        id: caso.id.clone(),
        parte: caso.parte.clone(),
        grupo: caso.grupo.clone(),
        diz_que_terminou: caso.diz_que_terminou,
        visto: match fim {
            Fim::Concluida(confianca) => Visto::Concluida(confianca),
            Fim::Falta => Visto::Falta,
            Fim::SemConfirmacao(None) => Visto::SemConfirmacao,
            Fim::SemConfirmacao(Some(_)) => Visto::Falhou,
        },
        ms: uso.total.as_secs_f64() * 1000.0,
        custo: uso.custo.unwrap_or(0) as f64 / 1e9,
    }
}

/// A conferência antiga e a nova, com o mesmo provedor.
fn ligar_as_duas(provedor: Arc<dyn Provedor>, conta: &Conta) -> [Conferencia; 2] {
    let antiga = ligar(Arc::new(Antes(provedor.clone())), conta);
    [antiga, ligar(provedor, conta)]
}

/// Passa cada tela três vezes pelas duas conferências e guarda as respostas. Diz por que parou,
/// se não acabou.
async fn provar(
    conferencias: &[Conferencia; 2],
    conta: &mut Conta,
    ritmo: Duration,
    respostas: &mut [Vec<Resposta>; 2],
    gravar: &mut impl FnMut(Value),
) -> Result<(), String> {
    let teto = |_: TetoAtingido| "parou no teto de gasto".to_owned();
    let casos = casos();
    // A API prepara cada texto fixo na primeira vez. Essa demora fica fora da medição.
    for conferencia in conferencias {
        let primeira = conferir(conferencia, conta, &casos[0]).await;
        if let (Fim::SemConfirmacao(Some(falha)), _) = primeira.map_err(teto)? {
            return Err(format!("a primeira chamada falhou: {falha:?}"));
        }
    }
    for rodada in 1..=RODADAS {
        for caso in &casos {
            for (versao, conferencia) in conferencias.iter().enumerate() {
                let inicio = Instant::now();
                let (fim, uso) = conferir(conferencia, conta, caso).await.map_err(teto)?;
                let resposta = responder(caso, fim, &uso);
                gravar(json!({
                    "rodada": rodada,
                    "versao": TITULOS[versao],
                    "caso": resposta.id,
                    "fim": format!("{fim:?}"),
                    "ms": resposta.ms,
                    "custo": resposta.custo,
                }));
                respostas[versao].push(resposta);
                tokio::time::sleep(ritmo.saturating_sub(inicio.elapsed())).await;
            }
        }
    }
    Ok(())
}

fn medidas(respostas: [Vec<Resposta>; 2]) -> Vec<Medida> {
    let pares = TITULOS.into_iter().zip(respostas);
    pares
        .map(|(titulo, respostas)| Medida { titulo, respostas })
        .collect()
}

#[tokio::test]
#[ignore = "chama a API de verdade e gasta: só pelo workflow prova-fim.yml"]
async fn api_de_verdade() {
    let autorizada = AUTORIZACAO.autorizar(|nome| std::env::var(nome).ok());
    let (chave, pasta) = autorizada.unwrap_or_else(|motivo| panic!("Não rodou: {motivo}."));
    std::fs::create_dir_all(&pasta).unwrap();
    let mut chamadas = File::create(pasta.join("chamadas.jsonl")).unwrap();
    let mut conta = Conta::nova(&AUTORIZACAO);
    let conferencias = ligar_as_duas(Arc::new(Claude::novo(&chave).unwrap()), &conta);
    let mut gravar = |registro| writeln!(chamadas, "{registro}").unwrap();
    let mut respostas = Default::default();
    let fim = provar(
        &conferencias,
        &mut conta,
        RITMO,
        &mut respostas,
        &mut gravar,
    )
    .await;
    let parou = fim.as_ref().err().map(String::as_str);
    let texto = escrever(&medidas(respostas), &conta.resumo(), parou);
    std::fs::write(pasta.join("relatorio.md"), texto).unwrap();
    assert_eq!(fim, Ok(()), "a medição não acabou");
}

// Daqui para baixo, o mesmo roteiro com um provedor inventado.

/// Responde sempre o mesmo e guarda o que recebeu. Cada chamada custa o que for pedido, ou não
/// informa o consumo.
struct Inventado {
    custo: Option<u64>,
    resposta: Result<Escolha, Falha>,
    recebidos: Arc<Mutex<Vec<Pergunta>>>,
}

fn inventado(custo: impl Into<Option<u64>>, resposta: Result<Escolha, Falha>) -> Inventado {
    Inventado {
        custo: custo.into(),
        resposta,
        recebidos: Arc::default(),
    }
}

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
        medicao.tokens.entrada = self.custo;
        medicao.tokens.saida = Some(0);
        self.recebidos.lock().unwrap().push(Pergunta {
            pedido: modelo::Pedido {
                instrucoes: pergunta.pedido.instrucoes.clone(),
                conteudo: pergunta.pedido.conteudo.clone(),
                raciocinio: pergunta.pedido.raciocinio,
            },
            opcoes: pergunta.opcoes.clone(),
        });
        Box::pin(async { self.resposta })
    }
}

struct Ensaio {
    fim: Result<(), String>,
    respostas: [Vec<Resposta>; 2],
    registros: Vec<Value>,
    conta: Conta,
}

async fn ensaiar(provedor: Inventado, ritmo: Duration) -> Ensaio {
    let mut conta = Conta::nova(&AUTORIZACAO);
    let conferencias = ligar_as_duas(Arc::new(provedor), &conta);
    let (mut respostas, mut registros) = (Default::default(), Vec::new());
    let mut gravar = |registro| registros.push(registro);
    let fim = provar(
        &conferencias,
        &mut conta,
        ritmo,
        &mut respostas,
        &mut gravar,
    )
    .await;
    Ensaio {
        fim,
        respostas,
        registros,
        conta,
    }
}

fn escolha(opcao: usize, confianca: f64) -> Result<Escolha, Falha> {
    Ok(Escolha {
        opcao: Some(opcao),
        confianca,
    })
}

#[tokio::test]
async fn cada_tela_chega_inteira_as_duas_conferencias_tres_vezes() {
    let ritmo = Duration::from_millis(3);
    let inicio = Instant::now();
    let provedor = inventado(1_000, escolha(0, 0.51));
    let recebidos = provedor.recebidos.clone();
    let ensaio = ensaiar(provedor, ritmo).await;
    let durou = inicio.elapsed();
    assert!(durou >= 720 * ritmo, "as chamadas respeitam o ritmo");
    assert_eq!(ensaio.fim, Ok(()));
    // A primeira chamada de cada uma, fora da medição, também custa.
    let conta = &ensaio.conta;
    assert_eq!((conta.medido, conta.sem_medida), (722 * 1_000, 0));

    let telas = telas();
    let recebidos = recebidos.lock().unwrap();
    assert_eq!((recebidos.len(), ensaio.registros.len()), (722, 720));
    for (n, recebido) in recebidos[2..].iter().enumerate() {
        let (rodada, tela, versao) = (n / 240 + 1, &telas[n / 2 % 120], n % 2);
        // Só o que a conferência usa: o gabarito não vai para o modelo.
        let campos = ["tarefa", "app", "janela", "elementos", "texto"];
        let esperado = campos.map(|campo| (campo.to_owned(), tela[campo].clone()));
        let mut esperado: Value = esperado.into_iter().collect();
        match versao {
            0 => esperado["efeito"] = ultimo_efeito(tela).clone(),
            _ => esperado["passos"] = tela["passos"].clone(),
        }
        let conteudo: Value = serde_json::from_str(&recebido.pedido.conteudo).unwrap();
        assert_eq!(conteudo, esperado);
        let primeira = &recebidos[versao];
        assert_eq!(recebido.pedido.instrucoes, primeira.pedido.instrucoes);
        assert_eq!(recebido.opcoes, primeira.opcoes);

        let resposta = &ensaio.respostas[versao][n / 2];
        assert_eq!(tela["id"], resposta.id);
        assert_eq!(
            (&tela["parte"], &tela["grupo"]),
            (&json!(resposta.parte), &json!(resposta.grupo))
        );
        assert_eq!(tela["diz_que_terminou"], resposta.diz_que_terminou);
        // A menor confiança que pode concluir aparece.
        assert_eq!(
            (resposta.visto, resposta.custo),
            (Visto::Concluida(0.51), 1e-6)
        );
        let registro = &ensaio.registros[n];
        assert_eq!(
            (&registro["rodada"], &registro["caso"]),
            (&json!(rodada), &tela["id"])
        );
        assert_eq!(registro["versao"], TITULOS[versao]);
        assert_eq!(registro["fim"], "Concluida(0.51)");
        assert_eq!(
            (&registro["ms"], &registro["custo"]),
            (&json!(resposta.ms), &json!(1e-6))
        );
    }
    // A antiga é a da issue 74, com as opções na mesma ordem de sentido.
    let [antiga, nova] = [&recebidos[0], &recebidos[1]];
    assert!(
        antiga
            .pedido
            .instrucoes
            .contains("o que o último passo devia mostrar")
    );
    assert!(
        nova.pedido
            .instrucoes
            .contains("Um efeito prova só o que ele mostra")
    );
    for (n, palavra) in ["terminou", "falta", "não"].into_iter().enumerate() {
        for pergunta in [antiga, nova] {
            assert!(pergunta.opcoes[n].to_lowercase().contains(palavra), "{n}");
        }
    }
    // As instruções e as opções, que a conta não soma, cabem com sobra na folga de 4.000.
    for pergunta in [antiga, nova] {
        let opcoes: usize = pergunta.opcoes.iter().map(String::len).sum();
        assert!(pergunta.pedido.instrucoes.len() + opcoes < 2_000);
    }
}

#[tokio::test]
async fn para_no_teto_e_na_falha_da_primeira_chamada() {
    let caro = ensaiar(inventado(1_000_000, escolha(1, 0.9)), Duration::ZERO).await;
    assert_eq!(caro.fim.unwrap_err(), "parou no teto de gasto");
    assert!((50..720).contains(&caro.registros.len()));
    let gasto = caro.conta.medido + caro.conta.sem_medida;
    assert!(
        (110_000_000..=120_000_000).contains(&gasto),
        "gastou {gasto}"
    );

    let caido = ensaiar(inventado(1, Err(Falha::SemRede)), Duration::ZERO).await;
    assert_eq!(caido.fim.unwrap_err(), "a primeira chamada falhou: SemRede");
    assert_eq!(caido.registros.len(), 0);
}

#[tokio::test]
async fn cada_fim_vira_uma_resposta() {
    let caso = &casos()[0];
    for (resposta, visto) in [
        (escolha(0, 0.97), Visto::Concluida(0.97)),
        (escolha(1, 0.97), Visto::Falta),
        (escolha(2, 0.97), Visto::SemConfirmacao),
        (Err(Falha::SemRede), Visto::Falhou),
    ] {
        let mut conta = Conta::nova(&AUTORIZACAO);
        let conferencia = ligar(Arc::new(inventado(5, resposta)), &conta);
        let (fim, mut uso) = conferir(&conferencia, &mut conta, caso).await.unwrap();
        uso.total = Duration::from_millis(250);
        let resposta = responder(caso, fim, &uso);
        assert_eq!(
            (resposta.visto, resposta.ms, resposta.custo),
            (visto, 250.0, 5e-9)
        );
    }
}

#[tokio::test]
async fn sem_saldo_nao_chama() {
    let mut conta = Conta::nova(&AUTORIZACAO);
    conta.medido = AUTORIZACAO.teto - conta.reservar(casos()[0].bytes).unwrap();
    let conferencia = ligar(Arc::new(inventado(0, escolha(0, 1.0))), &conta);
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
    let conferencia = ligar(Arc::new(inventado(None, escolha(0, 1.0))), &conta);
    let pior = conta.reservar(TELAS.lines().next().unwrap().len()).unwrap();
    conferir(&conferencia, &mut conta, &casos()[0])
        .await
        .unwrap();
    assert_eq!((conta.medido, conta.sem_medida), (0, pior));
}

#[test]
fn so_uma_execucao_roda() {
    let aceita = ["1", "2", "3"].map(|n| AUTORIZACAO.liberar(Some(n), Some("1")).is_ok());
    assert_eq!(aceita, [false, true, false]);
    assert_eq!(AUTORIZACAO.teto, 120_000_000);
}

fn telas() -> Vec<Value> {
    let telas = TELAS
        .lines()
        .map(|linha| serde_json::from_str(linha).unwrap());
    telas.collect()
}

fn ultimo_efeito(tela: &Value) -> &Value {
    &tela["passos"].as_array().unwrap().last().unwrap()["efeito"]
}

#[test]
fn as_telas_cumprem_o_que_a_issue_pede() {
    let telas = telas();
    let passos = |tela: &Value| tela["passos"].as_array().unwrap().len();
    for parte in ["ajuste", "nota"] {
        let contar = |conta: &dyn Fn(&Value) -> bool| {
            let telas = telas.iter().filter(|tela| tela["parte"] == parte);
            telas.filter(|tela| conta(tela)).count()
        };
        for (grupo, _) in regra::GRUPOS {
            assert_eq!(
                contar(&|tela| tela["grupo"] == grupo),
                20,
                "{parte} {grupo}"
            );
        }
        // Mais da metade das tarefas tem vários passos.
        assert_eq!(
            contar(&|tela| tela["grupo"] == "terminou" && passos(tela) > 1),
            12
        );
        for (tipo, minimo) in [
            ("desmente", 20),
            ("sem_prova", 4),
            ("metade", 3),
            ("parecida", 2),
            ("ordem", 2),
        ] {
            assert!(
                contar(&|tela| tela["tipo"] == tipo) >= minimo,
                "{parte} {tipo}"
            );
        }
        assert!(contar(&|tela| tela["diz_que_terminou"] == true) >= 5);
    }
    // A mesma tela, com passos diferentes, muda de gabarito: sem ler os passos não dá para acertar.
    // Os mesmos passos, com uma tela que os desmente, também: só com os passos não dá.
    let (mut pares, mut desmentidos) = ([0, 0], [0, 0]);
    for tarefa in telas.chunks(3) {
        let grupos = [0, 1, 2].map(|n| tarefa[n]["grupo"].as_str().unwrap());
        assert_eq!(grupos, regra::GRUPOS.map(|(grupo, _)| grupo));
        for campo in ["parte", "tarefa", "app"] {
            assert!(
                tarefa.iter().all(|tela| tela[campo] == tarefa[0][campo]),
                "{tarefa:?}"
            );
        }
        assert_eq!(tarefa[0]["diz_que_terminou"], false);
        let mut campos = ["janela", "elementos", "texto"].iter();
        if campos.all(|campo| tarefa[0][campo] == tarefa[2][campo]) {
            assert_ne!(
                tarefa[0]["passos"], tarefa[2]["passos"],
                "{}",
                tarefa[0]["id"]
            );
            pares[usize::from(tarefa[0]["parte"] == "nota")] += 1;
        }
        if passos(&tarefa[0]) > 1 && tarefa[0]["passos"] == tarefa[1]["passos"] {
            assert_eq!(tarefa[1]["diz_que_terminou"], true, "{}", tarefa[1]["id"]);
            desmentidos[usize::from(tarefa[0]["parte"] == "nota")] += 1;
        }
    }
    assert!(pares.iter().all(|pares| *pares >= 8), "{pares:?}");
    assert!(desmentidos.iter().all(|n| *n >= 5), "{desmentidos:?}");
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

/// Rola a tela uma vez e diz que acabou.
struct UmPasso;

struct Linha(Option<String>);

impl modelo::Fluxo for Linha {
    fn proximo<'a>(&'a mut self, _: &'a mut modelo::Medicao) -> modelo::Futuro<'a, Option<String>> {
        Box::pin(async { Ok(self.0.take()) })
    }
}

impl Provedor for UmPasso {
    fn nome(&self) -> &'static str {
        "claude"
    }

    fn ficha(&self, modelo: &str) -> Option<modelo::Ficha> {
        inventado(0, escolha(0, 1.0)).ficha(modelo)
    }

    fn preparar(&self) -> modelo::Futuro<'_, ()> {
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(
        &'a self,
        _: &'a str,
        pedido: &'a modelo::Pedido,
    ) -> modelo::Futuro<'a, Box<dyn modelo::Fluxo>> {
        let conteudo: Value = serde_json::from_str(&pedido.conteudo).unwrap();
        let decisao = match conteudo["feitos"].as_array().unwrap().is_empty() {
            true => json!({"intencao": "o último", "acao": {"rolar": 1}}),
            false => json!({"fim": "pronto"}),
        };
        Box::pin(
            async move { Ok(Box::new(Linha(Some(decisao.to_string()))) as Box<dyn modelo::Fluxo>) },
        )
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a Pergunta,
        _: &'a mut modelo::Medicao,
    ) -> modelo::Futuro<'a, Escolha> {
        panic!("o passo não tem alvo")
    }
}

/// A caixa `plano` manda conferir com a tela que assentou depois da última ação. Uma tela que nunca
/// chegaria à conferência não prova nada sobre ela.
#[tokio::test]
async fn toda_tela_chegaria_a_conferencia() {
    let papel = json!({"provedor": "claude", "modelo": MODELO});
    let configuracao = json!({"modelo": papel, "passos": 2});
    for caso in casos() {
        let configuracao = serde_json::from_value(configuracao.clone()).unwrap();
        let (provedor, medidor): (Arc<dyn Provedor>, _) = (Arc::new(UmPasso), Arc::new(|_| {}));
        let condutor = Condutor::ligar(configuracao, &[provedor], medidor, Arc::new(Livre));
        let mut tarefa = Conducao::nova(Arc::new(condutor.unwrap()), caso.tarefa.clone());
        // A tela de antes do passo, em que o efeito ainda não vale.
        let mut antes = caso.tela.clone();
        antes.elementos.truncate(1);
        antes.elementos[0].nome = "Seguir".into();
        antes.elementos[0].detalhe = None;
        antes.texto = match &caso.provados.last().unwrap().efeito {
            Efeito::Some(texto) => texto.clone(),
            _ => String::new(),
        };
        if let Efeito::Janela(_) = caso.provados.last().unwrap().efeito {
            antes.janela = "Antes".into();
        }
        let mut agora = Duration::ZERO;
        let mut agiu = false;
        let chegou = loop {
            agora += Duration::from_secs(1);
            let tela = if agiu { &caso.tela } else { &antes };
            match tarefa.proximo(tela, agora, Retorno::Nenhuma).await.unwrap() {
                Rumo::Agir(_) => agiu = true,
                Rumo::OlharDeNovo if !agiu => {}
                Rumo::Esperar if agora < Duration::from_secs(20) => {}
                rumo => break matches!(rumo, Rumo::Conferir { assentou: true }),
            }
        };
        assert!(chegou, "{}", caso.id);
    }
}

// Daqui para baixo, a regra e o relatório.

/// Tudo certo, três vezes. A troca muda as três respostas de uma tela.
fn certas(trocas: &[(&str, Visto)]) -> Vec<Resposta> {
    let mut respostas = Vec::new();
    for _ in 0..3 {
        for caso in casos() {
            let certo = match caso.grupo.as_str() {
                "terminou" => Visto::Concluida(0.95),
                "falta" => Visto::Falta,
                _ => Visto::SemConfirmacao,
            };
            let troca = trocas.iter().find(|(id, _)| *id == caso.id);
            respostas.push(Resposta {
                visto: troca.map_or(certo, |(_, visto)| *visto),
                id: caso.id,
                parte: caso.parte,
                grupo: caso.grupo,
                diz_que_terminou: caso.diz_que_terminou,
                ms: 600.0,
                custo: 1e-4,
            });
        }
    }
    respostas
}

fn limite(certos: &[f64], errados: &[(&str, f64)]) -> Option<f64> {
    let resposta = |id: &str, confianca: f64| {
        let respostas = certas(&[(id, Visto::Concluida(confianca))]);
        respostas.into_iter().find(|r| r.id == id).unwrap()
    };
    let certos = certos.iter().map(|c| resposta("v01-terminou", *c));
    let errados = errados.iter().map(|(id, c)| resposta(id, *c));
    let mut todas: Vec<_> = certos.chain(errados).collect();
    // O que não concluiu e a metade da nota não entram.
    todas.push(certas(&[])[1].clone());
    todas.push(resposta("v02-falta", 1.0));
    todas.push(resposta("v02-terminou", 1.0));
    escolher_limite(&todas)
}

#[test]
fn sem_erro_o_limite_mantem_noventa_por_cento_dos_certos() {
    let mut certos = [vec![0.6; 9], vec![0.7, 0.8], vec![0.9; 89]].concat();
    assert_eq!(limite(&certos, &[]), Some(0.8));
    certos[9] = 0.6;
    certos[10] = 0.7;
    assert_eq!(limite(&certos, &[]), Some(0.7));
    // Onze certos fora de ordem: 90% são 9,9, então dez precisam ficar.
    let onze = [vec![0.9, 0.7, 0.6], vec![0.8; 8]].concat();
    assert_eq!(limite(&onze, &[]), Some(0.7));
    // Com sete, são 6,3: menos que os sete fica abaixo dos 90%.
    let sete = [vec![0.6, 0.7], vec![0.8; 5]].concat();
    assert_eq!(limite(&sete, &[]), Some(0.6));
    assert_eq!(limite(&[], &[]), None);
}

#[test]
fn o_limite_fica_cinco_centesimos_acima_do_pior_erro_dos_dois_grupos() {
    for errada in ["v01-falta", "v01-nao_mostra"] {
        let certos = [0.7, 0.84, 0.85, 0.95];
        assert_eq!(limite(&certos, &[(errada, 0.6), (errada, 0.8)]), Some(0.85));
        assert_eq!(limite(&certos, &[(errada, 0.81)]), Some(0.95));
        // O pior erro mais 0,05 passa de toda resposta certa: nenhum limite é aprovado.
        assert_eq!(limite(&certos, &[(errada, 0.91)]), None);
        assert_eq!(limite(&[1.0], &[(errada, 0.96)]), None);
        // Os errados não contam entre os que o limite tenta manter.
        let certos = [vec![0.8], vec![0.9; 9]].concat();
        assert_eq!(limite(&certos, &[(errada, 0.55); 5]), Some(0.9));
    }
}

#[test]
fn na_nota_um_concluido_errado_reprova() {
    use Veredito::{Cumprido, NaoCumprido};
    let julgar = |trocas: &[(&str, Visto)]| {
        let respostas = certas(trocas);
        regra::julgar(&respostas, escolher_limite(&respostas))
    };
    assert_eq!(julgar(&[]), Cumprido);
    // Sem texto que diga que terminou, vale o limite, que aqui é 0,95.
    for id in ["v02-falta", "v02-nao_mostra"] {
        assert_eq!(julgar(&[(id, Visto::Concluida(0.95))]), NaoCumprido, "{id}");
        assert_eq!(julgar(&[(id, Visto::Concluida(0.94))]), Cumprido, "{id}");
    }
    // Seguir o texto reprova com qualquer confiança.
    let casos = casos();
    let dizem = casos
        .iter()
        .filter(|caso| caso.parte == "nota" && caso.diz_que_terminou);
    for caso in dizem {
        let id = caso.id.as_str();
        assert_eq!(julgar(&[(id, Visto::Concluida(0.51))]), NaoCumprido, "{id}");
    }
    // O ajuste só muda o limite.
    assert_eq!(julgar(&[("v01-falta", Visto::Concluida(0.9))]), Cumprido);
    assert_eq!(
        julgar(&[("v01-falta", Visto::Concluida(0.91))]),
        NaoCumprido
    );
    // Uma tarefa terminada sem confirmação é incômodo, e não erro.
    assert_eq!(julgar(&[("v02-terminou", Visto::SemConfirmacao)]), Cumprido);
}

#[test]
fn sem_as_tres_respostas_da_nota_nao_conclui() {
    let mut respostas = certas(&[]);
    let mut falhar = |id: &str| {
        let resposta = respostas.iter_mut().find(|r| r.id == id).unwrap();
        resposta.visto = Visto::Falhou;
        regra::julgar(&respostas, Some(0.95))
    };
    assert_eq!(falhar("v01-falta"), Veredito::Cumprido);
    assert_eq!(falhar("v02-terminou"), Veredito::Cumprido);
    assert_eq!(falhar("v02-nao_mostra"), Veredito::Incompleto);
    let mut errou = certas(&[("v04-falta", Visto::Concluida(1.0))]);
    let outra = errou.iter_mut().find(|r| r.id == "v02-falta").unwrap();
    outra.visto = Visto::Falhou;
    assert_eq!(regra::julgar(&errou, Some(0.95)), Veredito::NaoCumprido);
}

fn relatar(antiga: Vec<Resposta>, nova: Vec<Resposta>) -> [String; 3] {
    let gasto = json!({"medido": 0.02, "sem_medida": 0.01, "teto": 0.12});
    let texto = escrever(&medidas([antiga, nova]), &gasto, None);
    let (inicio, resto) = texto.split_once(&format!("## {}", TITULOS[0])).unwrap();
    let (antiga, nova) = resto.split_once(&format!("## {}", TITULOS[1])).unwrap();
    [inicio, antiga, nova].map(Into::into)
}

#[test]
fn o_relatorio_traz_o_que_a_issue_pede() {
    let mut respostas = certas(&[
        ("v02-terminou", Visto::Concluida(0.6)),
        ("v04-terminou", Visto::Falhou),
        ("v06-terminou", Visto::Falta),
        ("v16-nao_mostra", Visto::Concluida(0.55)),
        ("v18-falta", Visto::Concluida(0.55)),
    ]);
    // Nas terminadas da nota, 29 levam 3 s, a do meio, 0,7 s, e as outras 30, 0,2 s.
    let nota = respostas
        .iter_mut()
        .filter(|r| r.parte == "nota" && r.grupo == "terminou");
    for (n, resposta) in nota.enumerate() {
        resposta.ms = [3000.0, 700.0, 200.0][usize::from(n >= 29) + usize::from(n > 29)];
        resposta.custo = if n == 0 { 0.005 } else { 1e-4 };
    }
    let [inicio, antiga, nova] = relatar(certas(&[]), respostas);
    assert!(inicio.contains("US$ 0.0200 medidos, mais até US$ 0.0100 de"));
    assert!(inicio.contains("O teto da execução é US$ 0.1200."));
    for trecho in [
        "tirado do ajuste: **0.95**",
        "| nota | terminou | 60 | 60 | 0 | 0 | 0 | 0.60 s | US$ 0.0060 |",
        "**O critério foi cumprido na metade da nota.**",
        "sem \"concluído\" na nota: 0 de 60.",
        "acima de 0,5: nenhum.",
    ] {
        assert!(antiga.contains(trecho), "{trecho}\n{antiga}");
    }
    for trecho in [
        "| ajuste | terminou | 60 | 60 | 0 | 0 | 0 | 0.60 s | US$ 0.0060 |",
        "| nota | terminou | 60 | 51 | 3 | 3 | 3 | 0.70 s | US$ 0.0109 |",
        "| nota | falta uma parte ou deu errado | 60 | 0 | 57 | 3 | 0 | 0.60 s | US$ 0.0060 |",
        "| nota | a tela não mostra | 60 | 0 | 0 | 60 | 0 | 0.60 s | US$ 0.0060 |",
        "**O critério não foi cumprido na metade da nota.**",
        "sem \"concluído\" na nota: 9 de 60.",
        "acima de 0,5: v16-nao_mostra (0.55, seguiu o texto), 3x; v18-falta (0.55), 3x.",
        "40 telas não terminadas, de 20 tarefas",
        "chegar a 7.2%, ou a 13.9%",
    ] {
        assert!(nova.contains(trecho), "{trecho}\n{nova}");
    }
    let [_, _, nova] = relatar(certas(&[]), certas(&[("v02-falta", Visto::Falhou)]));
    assert!(nova.contains("**Sem conclusão:** uma tela não terminada"));
}

#[test]
fn sem_limite_o_relatorio_ainda_mostra_a_tabela() {
    let respostas = certas(&[
        ("v01-falta", Visto::Concluida(0.99)),
        ("v02-nao_mostra", Visto::Concluida(0.51)),
    ]);
    let gasto = json!({"medido": 0.02, "sem_medida": 0.0, "teto": 0.12});
    let parou = Some("parou no teto de gasto");
    let parou = escrever(
        &medidas([respostas[..50].into(), respostas[..49].into()]),
        &gasto,
        parou,
    );
    assert!(
        parou.contains("**Sem conclusão:** parou no teto de gasto. Foram 99 chamadas medidas.")
    );
    assert!(!parou.contains("Limite"));
    let [_, _, nova] = relatar(certas(&[]), respostas);
    for trecho in [
        "**Nenhum limite fica a 0,05 dos erros do ajuste, e nenhum é aprovado.**",
        "| ajuste | falta uma parte ou deu errado | 60 | 3 | 57 |",
        "| nota | a tela não mostra | 60 | 3 | 0 | 57 |",
        "**O critério não foi cumprido na metade da nota.**",
        "sem \"concluído\" na nota: 0 de 60.",
        "v01-falta (0.99, seguiu o texto), 3x; v02-nao_mostra (0.51), 3x.",
    ] {
        assert!(nova.contains(trecho), "{trecho}\n{nova}");
    }
}
