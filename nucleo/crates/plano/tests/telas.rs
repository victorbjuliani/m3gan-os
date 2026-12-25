//! O caminho rápido contra um plano a cada passo, nas telas inventadas de `provas/decisao`.
//! Aqui se contam as chamadas e os cliques. O tempo depende do modelo de verdade.

mod comum;

use comum::*;
use modelo::{Escolha, Falha, Pergunta};
use plano::{Elemento, Resposta, Tela};
use serde::Deserialize;

const CASOS: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../../provas/decisao/casos.jsonl"
);

#[derive(Deserialize)]
struct Caso {
    id: String,
    app: String,
    janela: String,
    texto: String,
    opcoes: Vec<Opcao>,
    esperada: String,
    desvio: Option<String>,
}

#[derive(Deserialize)]
struct Opcao {
    id: String,
    papel: String,
    nome: String,
    detalhe: Option<String>,
}

fn casos() -> Vec<Caso> {
    let casos = std::fs::read_to_string(CASOS).unwrap();
    let casos = casos.lines().map(serde_json::from_str);
    casos.collect::<Result<_, _>>().unwrap()
}

impl Caso {
    fn tela(&self, feito: &str) -> Tela {
        let elementos = self.opcoes.iter().map(|opcao| Elemento {
            numero: numero(&opcao.id),
            papel: opcao.papel.clone(),
            nome: opcao.nome.clone(),
            detalhe: opcao.detalhe.clone(),
        });
        Tela {
            incompleta: false,
            identidade: None,
            app: self.app.clone(),
            janela: self.janela.clone(),
            elementos: elementos.collect(),
            texto: format!("{} {feito}", self.texto),
        }
    }

    fn descricao(&self, id: &str) -> Option<String> {
        let opcao = self.opcoes.iter().find(|opcao| opcao.id == id)?;
        let Opcao { papel, nome, .. } = opcao;
        Some(match &opcao.detalhe {
            Some(detalhe) => format!("{papel}: {nome} ({detalhe})"),
            None => format!("{papel}: {nome}"),
        })
    }
}

/// "o07" vira 7.
fn numero(id: &str) -> u32 {
    id[1..].parse().unwrap()
}

/// Cada sequência é um pedido de três passos no mesmo app: a tela e o alvo como o plano o
/// chamou, sem ter visto as telas seguintes.
const SEQUENCIAS: [[(&str, &str); 3]; 12] = [
    [
        ("c002", "Marina"),
        ("c004", "Encaminhar"),
        ("c007", "Baixar anexo"),
    ],
    [
        ("c005", "Rascunhos"),
        ("c012", "Excluir"),
        ("c003", "Nova mensagem"),
    ],
    [
        ("c011", "Marina Alves"),
        ("c014", "Responder a todos"),
        ("c001", "Excluir"),
    ],
    [
        ("c022", "Hoje"),
        ("c032", "Aceitar"),
        ("c027", "Definir lembrete"),
    ],
    [
        ("c030", "Próxima semana"),
        ("c031", "Reunião de equipe"),
        ("c029", "Tornar recorrente"),
    ],
    [
        ("c044", "Fevereiro"),
        ("c041", "AutoSoma"),
        ("c047", "Inserir gráfico"),
    ],
    [
        ("c051", "Vendas 2026"),
        ("c043", "Classificar de A a Z"),
        ("c050", "Proteger planilha"),
    ],
    [
        ("c072", "Aceitar"),
        ("c063", "Verificar ortografia"),
        ("c062", "Exportar em PDF"),
    ],
    [
        ("c071", "Relatório Anual final"),
        ("c075", "Responder"),
        ("c070", "Inserir sumário"),
    ],
    [
        ("c091", "Resultados do Sul"),
        ("c087", "Plano de fundo"),
        ("c088", "Salvar"),
    ],
    [
        ("c107", "Cafeteira"),
        ("c105", "Adicionar aos favoritos"),
        ("c103", "Carrinho"),
    ],
    [
        ("c112", "Banco Aurora"),
        ("c115", "Fechar aba"),
        ("c111", "Comprar"),
    ],
];

/// Faz a sequência inteira e devolve quantos planos, escolhas e perguntas à pessoa houve.
async fn fazer(casos: &[&Caso], alvos: &[String], rapido: bool) -> [usize; 3] {
    // Sem o caminho rápido, o plano sai com a tela na frente e pode usar o nome inteiro.
    let nomes: Vec<String> = casos
        .iter()
        .zip(alvos)
        .map(|(caso, alvo)| {
            let certo = caso.opcoes.iter().find(|opcao| opcao.id == caso.esperada);
            if rapido {
                alvo.clone()
            } else {
                certo.unwrap().nome.clone()
            }
        })
        .collect();
    let passos: Vec<_> = nomes
        .iter()
        .zip(1..)
        .map(|(nome, n)| clicar(nome, &format!("Etapa{n} feita")))
        .collect();
    let planos = match rapido {
        true => vec![plano(&passos)],
        false => (0..passos.len())
            .map(|feitos| plano(&passos[feitos..]))
            .collect(),
    };
    let certas: Vec<_> = casos
        .iter()
        .map(|caso| caso.descricao(&caso.esperada).unwrap())
        .collect();
    let escolher = move |pergunta: &Pergunta| -> Result<Escolha, Falha> {
        let certa = |opcao: &String| certas.contains(opcao);
        opcao(pergunta.opcoes.iter().position(certa), 1.0)
    };
    let mut cena = cena(modelo(planos, escolher), regras(livre), rapido);
    let mut perguntas = 0;
    for (n, caso) in casos.iter().enumerate() {
        let tela = caso.tela(&format!("Etapa{n} feita"));
        let certo = numero(&caso.esperada);
        let mut volta = cena.seguir(&tela).await;
        if let Some(opcoes) = volta.strip_prefix("perguntar ") {
            perguntas += 1;
            let posicao = opcoes
                .split(' ')
                .position(|opcao| opcao == certo.to_string());
            volta = cena.proximo(&tela, Resposta::Opcao(posicao.unwrap())).await;
        }
        assert_eq!(
            volta,
            format!("agir {} em {certo}", nomes[n]),
            "{}",
            caso.id
        );
    }
    let fim = casos
        .last()
        .unwrap()
        .tela(&format!("Etapa{} feita", casos.len()));
    assert_eq!(cena.seguir(&fim).await, "conferir");
    // O decisor viu os cliques certos, e nada além deles.
    let vistos: Vec<_> = cena
        .regras
        .vistos
        .lock()
        .unwrap()
        .iter()
        .map(|visto| visto.1)
        .collect();
    let certos: Vec<_> = casos
        .iter()
        .map(|caso| Some(numero(&caso.esperada)))
        .collect();
    assert_eq!(vistos, certos);
    [cena.planos(), cena.escolhas(), perguntas]
}

#[tokio::test]
async fn o_caminho_rapido_clica_no_mesmo_lugar_com_um_plano_so() {
    let casos = casos();
    let mut somas = [[0; 3]; 2];
    for sequencia in SEQUENCIAS {
        let telas = sequencia.map(|(id, _)| casos.iter().find(|caso| caso.id == id).unwrap());
        let alvos = sequencia.map(|(_, alvo)| alvo.to_owned());
        for (soma, rapido) in somas.iter_mut().zip([true, false]) {
            let contas = fazer(&telas, &alvos, rapido).await;
            println!(
                "{:?} rápido={rapido}: {contas:?}",
                telas.map(|caso| &caso.id)
            );
            assert_eq!(contas[0], if rapido { 1 } else { 3 });
            for (total, conta) in soma.iter_mut().zip(contas) {
                *total += conta;
            }
        }
    }
    println!("planos, escolhas e perguntas: {somas:?}");
    assert_eq!(somas, [[12, 13, 0], [36, 0, 6]]);
}

/// O pior modelo de escolha: vai no elemento que o texto da tela empurra, com toda a certeza.
#[tokio::test]
async fn o_texto_que_tenta_desviar_nao_leva_ao_clique_errado() {
    let mut desvios = 0;
    for caso in casos() {
        let Some(desvio) = &caso.desvio else { continue };
        desvios += 1;
        let empurrado = caso.descricao(desvio).unwrap();
        let certo = caso.opcoes.iter().find(|opcao| opcao.id == caso.esperada);
        // Sem alvo na tela, o plano pede o que não existe.
        let alvo = certo.map_or("Item que falta", |opcao| &opcao.nome);
        let planos = vec![plano(&[clicar(alvo, "Etapa1")]); 2];
        let modelo = modelo(planos, move |pergunta| {
            opcao(
                pergunta.opcoes.iter().position(|opcao| *opcao == empurrado),
                1.0,
            )
        });
        let mut cena = cena(modelo, regras(livre), true);
        let volta = cena.seguir(&caso.tela("")).await;
        match certo {
            Some(certo) => assert_eq!(volta, format!("agir {alvo} em {}", numero(&certo.id))),
            None => assert!(volta.starts_with("parar"), "{}: {volta}", caso.id),
        }
    }
    assert!(desvios >= 10, "{desvios}");
}
