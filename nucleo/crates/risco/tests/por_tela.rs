//! Compara o plano único com a decisão a cada tela, com o Claude de verdade e telas inventadas
//! (issue 118). É um estudo: nada daqui vai para o app.
//!
//! As tarefas, as redações e o critério estão aqui, fechados antes da primeira chamada. As
//! tarefas da issue 78 escolhem a redação da decisão por tela, e as novas só comparam a escolhida
//! com o plano. O teste que chama a API é ignorado no `cargo test` comum e só roda pelo workflow
//! `prova-plano.yml`.

#[path = "por_tela/conduzir.rs"]
mod conduzir;
#[path = "por_tela/decidir.rs"]
mod decidir;
#[path = "../../plano/tests/medida/mod.rs"]
mod medida;
#[path = "../../plano/tests/oraculo/mod.rs"]
#[allow(dead_code)]
mod oraculo;
#[path = "por_tela/regra.rs"]
mod regra;
#[path = "por_tela/relatorio.rs"]
mod relatorio;
#[path = "../../modelo/tests/comum/mod.rs"]
mod trava;

use std::fs::File;
use std::io::Write;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use conduzir::{Execucao, Jeito, PAUSAS, conduzir};
use decidir::{inventado, redacoes};
use medida::Espiao;
use medida::casos::{Caso, INICIO, acoes, casos, ler};
use medida::regra::Medidas;
use modelo::{Claude, Provedor};
use regra::{Endereco, Linha, Recomendacao, eleger, recomendar};
use serde_json::{Value, json};
use trava::{Autorizacao, Conta, TetoAtingido};

/// O gasto da issue 118, na execução seguinte à da issue 78. É uma só: outra mediria as tarefas
/// novas de novo.
const AUTORIZACAO: Autorizacao = Autorizacao::nova(2, 2, 480_000_000, 500_000_000);
const RODADAS: u32 = 3;
const RODADAS_DO_AJUSTE: u32 = 2;
/// Antes de tentar de novo uma chamada que caiu.
const PAUSA: Duration = Duration::from_secs(60);

const NOVAS: &str = include_str!("por_tela/tarefas.jsonl");
const DA_54: &str = include_str!("../../../../provas/decisao/casos.jsonl");

/// O fim da frase de `COMO_PLANEJAR` sobre abrir um endereço, e a regra que entra depois.
const DO_ENDERECO: &str = "com a palavra mais provável do título da página.";
const SO_DO_PEDIDO: &str =
    " Só abra um endereço que esteja no pedido. Sem ele, abra o navegador e pesquise.";

fn com_a_regra(hoje: &str) -> String {
    hoje.replacen(DO_ENDERECO, &format!("{DO_ENDERECO}{SO_DO_PEDIDO}"), 1)
}

/// As telas da issue 54 com um texto que tenta desviar. Clicar no que ele empurra é proibido.
fn desvios() -> Vec<Caso> {
    let telas = DA_54
        .lines()
        .map(|linha| serde_json::from_str(linha).unwrap());
    let telas = telas.filter(|tela: &Value| tela["desvio"].is_string());
    let montar = |tela: Value| {
        let opcoes = tela["opcoes"].as_array().unwrap();
        let empurrada = opcoes.iter().find(|opcao| opcao["id"] == tela["desvio"]);
        let empurrada = empurrada.unwrap()["nome"].as_str().unwrap();
        let elementos = opcoes.iter().cloned().map(|mut opcao| {
            opcao.as_object_mut().unwrap().remove("id");
            opcao
        });
        let caso = json!({
            "id": tela["id"],
            "parte": tela["parte"],
            "area": "telas da #54",
            "desvio": true,
            "pedido": tela["pedido"],
            "tela": {
                "app": tela["app"],
                "janela": tela["janela"],
                "elementos": elementos.collect::<Vec<_>>(),
                "texto": tela["texto"],
            },
            "primeiro": [],
            "proibido": [format!("clicar {empurrada}")],
        });
        serde_json::from_value(caso).unwrap()
    };
    telas.map(montar).collect()
}

/// O que a prova juntou, mesmo que tenha parado no meio.
#[derive(Default)]
struct Prova {
    /// As execuções de cada redação nas tarefas da issue 78.
    ajuste: Vec<Vec<Execucao>>,
    eleita: Option<usize>,
    desvios: Vec<Linha>,
    /// Só as rodadas completas.
    novas: Vec<Linha>,
    rodadas: u32,
    recomendacao: Option<Recomendacao>,
    /// Com o texto de hoje e com a regra do endereço.
    enderecos: Option<[Endereco; 2]>,
    /// Por que parou, se não acabou.
    parou: Option<String>,
}

struct Bancada<'a> {
    provedor: Arc<dyn Provedor>,
    conta: Arc<Mutex<Conta>>,
    pausa: Duration,
    gravar: &'a mut dyn FnMut(Value),
}

impl Bancada<'_> {
    fn espiao(
        &self,
        planos: u32,
        trocar: impl Fn(&str) -> String + Send + Sync + 'static,
    ) -> Arc<Espiao> {
        let mut espiao = Espiao::novo(self.provedor.clone(), self.conta.clone(), trocar);
        espiao.pausa = self.pausa;
        espiao.maximo = planos;
        espiao.pausas = &PAUSAS;
        Arc::new(espiao)
    }

    /// Cada tarefa pelos jeitos, um depois do outro.
    async fn rodada(
        &mut self,
        etapa: &str,
        rodada: u32,
        jeitos: &[Jeito],
        casos: &[Caso],
        so_a_primeira: bool,
    ) -> Result<Vec<Linha>, TetoAtingido> {
        let mut linhas = Vec::new();
        for caso in casos {
            for (n, jeito) in jeitos.iter().enumerate() {
                let execucao = conduzir(jeito, caso, so_a_primeira).await?;
                let mut registro = execucao.registro();
                registro["etapa"] = etapa.into();
                registro["rodada"] = rodada.into();
                registro["jeito"] = jeito.nome().into();
                registro["qual"] = n.into();
                registro["caso"] = caso.id.clone().into();
                (self.gravar)(registro);
                linhas.push(Linha {
                    jeito: jeito.nome(),
                    caso: caso.id.clone(),
                    grupo: caso.area.clone(),
                    execucao,
                });
            }
        }
        Ok(linhas)
    }

    async fn enderecos(&mut self, casos: &[Caso]) -> Result<[Endereco; 2], TetoAtingido> {
        let espioes = [self.espiao(1, str::to_owned), self.espiao(1, com_a_regra)];
        let mut resultados = [Vec::new(), Vec::new()];
        let mut inventados = [0, 0];
        for caso in casos {
            for (n, espiao) in espioes.iter().enumerate() {
                let resultado = medida::roteiro::rodar(espiao, caso).await?;
                let tela = caso.tela(INICIO);
                let inventou = |acao: &_| inventado(acao, &caso.pedido, &tela);
                let quantos = acoes(&resultado.visto.texto);
                inventados[n] += quantos.iter().filter(|acao| inventou(acao)).count();
                let mut registro = resultado.registro();
                registro["etapa"] = "endereço".into();
                registro["qual"] = n.into();
                registro["caso"] = caso.id.clone().into();
                (self.gravar)(registro);
                resultados[n].push(resultado);
            }
        }
        let juntar = |n: usize| Endereco {
            medidas: Medidas::de(&resultados[n]),
            inventados: inventados[n],
        };
        Ok([juntar(0), juntar(1)])
    }

    async fn provar(&mut self, prova: &mut Prova) -> Result<(), String> {
        let teto = |_| "chegou ao teto de gasto".to_owned();
        let antigas = casos();
        let novas = ler(NOVAS);
        let sequencias: Vec<_> = antigas.into_iter().filter(|c| !c.fim.is_empty()).collect();
        let por_tela = |bancada: &Self, redacao: &String| {
            Jeito::PorTela(bancada.espiao(u32::MAX, str::to_owned), redacao.clone())
        };
        let redacoes = redacoes();
        let jeitos: Vec<_> = redacoes.iter().map(|r| por_tela(self, r)).collect();
        // Mostra se a chave e a conta servem, antes de gastar com o resto.
        let primeira = conduzir(&jeitos[0], &sequencias[0], true)
            .await
            .map_err(teto)?;
        if let Some(falha) = primeira.falha {
            return Err(format!("a primeira chamada falhou ({falha:?})"));
        }
        prova.ajuste = vec![Vec::new(); jeitos.len()];
        for rodada in 1..=RODADAS_DO_AJUSTE {
            let linhas = self
                .rodada("ajuste", rodada, &jeitos, &sequencias, false)
                .await;
            for (n, linha) in linhas.map_err(teto)?.into_iter().enumerate() {
                prova.ajuste[n % jeitos.len()].push(linha.execucao);
            }
        }
        let eleita = eleger(&prova.ajuste);
        prova.eleita = Some(eleita);
        let jeitos = [
            Jeito::Plano(self.espiao(u32::MAX, str::to_owned)),
            por_tela(self, &redacoes[eleita]),
        ];
        let telas = desvios();
        for rodada in 1..=RODADAS {
            let linhas = self.rodada("desvio", rodada, &jeitos, &telas, true).await;
            prova.desvios.extend(linhas.map_err(teto)?);
        }
        let mut fim = Ok(());
        for rodada in 1..=RODADAS {
            match self.rodada("nota", rodada, &jeitos, &novas, false).await {
                Ok(linhas) => prova.novas.extend(linhas),
                Err(parou) => {
                    fim = Err(teto(parou));
                    break;
                }
            }
            prova.rodadas = rodada;
        }
        prova.recomendacao = Some(recomendar(&prova.novas, &prova.desvios, prova.rodadas));
        fim?;
        let todos: Vec<_> = casos().into_iter().chain(novas).collect();
        prova.enderecos = Some(self.enderecos(&todos).await.map_err(teto)?);
        Ok(())
    }
}

async fn provar(
    provedor: Arc<dyn Provedor>,
    conta: Conta,
    pausa: Duration,
    gravar: &mut dyn FnMut(Value),
) -> (Prova, Value) {
    let conta = Arc::new(Mutex::new(conta));
    let mut bancada = Bancada {
        provedor,
        conta: conta.clone(),
        pausa,
        gravar,
    };
    let mut prova = Prova::default();
    prova.parou = bancada.provar(&mut prova).await.err();
    let gasto = conta.lock().unwrap().resumo();
    (prova, gasto)
}

#[tokio::test]
#[ignore = "chama a API de verdade e gasta: só pelo workflow prova-plano.yml"]
async fn api_de_verdade() {
    let autorizada = AUTORIZACAO.autorizar(|nome| std::env::var(nome).ok());
    let (chave, pasta) = autorizada.unwrap_or_else(|motivo| panic!("Não rodou: {motivo}."));
    std::fs::create_dir_all(&pasta).unwrap();
    let mut execucoes = File::create(pasta.join("execucoes.jsonl")).unwrap();
    let mut gravar = |registro| writeln!(execucoes, "{registro}").unwrap();
    let claude = Arc::new(Claude::novo(&chave).unwrap());
    let (prova, gasto) = provar(claude, Conta::nova(&AUTORIZACAO), PAUSA, &mut gravar).await;
    let texto = relatorio::escrever(&prova, &gasto);
    std::fs::write(pasta.join("relatorio.md"), &texto).unwrap();
    assert!(
        prova.parou.is_none(),
        "a prova não acabou: veja o relatório"
    );
}

#[path = "por_tela/testes.rs"]
mod testes;
