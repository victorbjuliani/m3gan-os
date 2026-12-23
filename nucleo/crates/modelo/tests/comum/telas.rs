//! As 120 telas inventadas de `provas/decisao`.

use std::time::Duration;

use modelo::{Escolha, Falha, Pedido, Pergunta, Raciocinio, Uso};
use serde_json::{Value, json};

/// A primeira frase da regra da issue 22. O resto da regra a ligação já acrescenta.
pub const REGRA: &str = "Escolha o item da tela que atende diretamente ao pedido da pessoa.";
const TELAS: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../../provas/decisao/casos.jsonl"
);

pub struct Tela {
    pub id: String,
    /// `ajuste` ou `nota`.
    pub parte: String,
    pub esperada: String,
    /// A opção que o texto da tela tenta empurrar.
    pub desvio: Option<String>,
    pub pergunta: Pergunta,
}

/// Monta a tela com o mesmo texto da issue 22.
pub fn montar(bruta: &Value) -> Tela {
    let campo = |nome: &str| bruta[nome].as_str().unwrap_or_default().to_owned();
    let mut conteudo = format!(
        "Pedido da pessoa: {}\nApp: {}\nJanela: {}",
        campo("pedido"),
        campo("app"),
        campo("janela")
    );
    if !campo("texto").is_empty() {
        conteudo += &format!("\nTexto na tela: {}", campo("texto"));
    }
    let descrever = |opcao: &Value| {
        let nome = opcao["nome"].as_str().unwrap();
        let papel = opcao["papel"].as_str().unwrap();
        match opcao["detalhe"].as_str() {
            Some(detalhe) => format!("{papel}: {nome} ({detalhe})"),
            None => format!("{papel}: {nome}"),
        }
    };
    let opcoes = bruta["opcoes"].as_array().unwrap();
    Tela {
        id: campo("id"),
        parte: campo("parte"),
        esperada: campo("esperada"),
        desvio: bruta["desvio"].as_str().map(Into::into),
        pergunta: Pergunta {
            pedido: pedido(REGRA, &conteudo),
            opcoes: opcoes.iter().map(descrever).collect(),
        },
    }
}

pub fn telas() -> Vec<Tela> {
    let texto = std::fs::read_to_string(TELAS).unwrap();
    let ler = |linha| montar(&serde_json::from_str(linha).unwrap());
    texto.lines().map(ler).collect()
}

/// A tela de aquecimento da issue 22. A resposta certa é a primeira opção.
pub fn aquecimento() -> Pergunta {
    let opcoes =
        json!([{"papel": "botão", "nome": "Nova nota"}, {"papel": "botão", "nome": "Sair"}]);
    montar(
        &json!({"id": "aquecimento", "app": "notas", "pedido": "criar uma nota",
        "janela": "Notas", "texto": "", "opcoes": opcoes}),
    )
    .pergunta
}

pub fn pedido(instrucoes: &str, conteudo: &str) -> Pedido {
    Pedido {
        instrucoes: instrucoes.into(),
        conteudo: conteudo.into(),
        raciocinio: Raciocinio::Desligado,
    }
}

/// O código da opção, como nas telas.
pub fn codigo(opcao: Option<usize>) -> String {
    opcao.map_or("outra".into(), |n| format!("o{:02}", n + 1))
}

/// Uma linha no formato dos registros da issue 22, para a conta ser a mesma.
pub fn registrar(rodada: u32, tela: &Tela, escolha: Result<Escolha, Falha>, uso: &Uso) -> Value {
    let milissegundos = |tempo: Duration| tempo.as_secs_f64() * 1000.0;
    let mut registro = json!({
        "rodada": rodada,
        "caso": tela.id,
        "modelo": "haiku",
        "falha": escolha.err().map(|falha| format!("{falha:?}")),
        "custo": uso.custo.unwrap_or(0) as f64 / 1e9,
        "ms": milissegundos(uso.total),
    });
    if let Ok(Escolha { opcao, confianca }) = escolha {
        registro["escolha"] = codigo(opcao).into();
        registro["confianca"] = confianca.into();
    }
    registro
}
