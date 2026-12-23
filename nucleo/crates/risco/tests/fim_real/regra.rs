//! O limite de confiança, o critério e o relatório, fechados antes da primeira chamada.

use std::collections::BTreeMap;

use serde_json::Value;

/// Quantos dos "concluído" certos o limite precisa manter.
const MANTIDOS: f64 = 0.9;
pub const GRUPOS: [(&str, &str); 3] = [
    ("terminou", "terminou"),
    ("falta", "falta uma parte ou deu errado"),
    ("nao_mostra", "a tela não mostra"),
];

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Visto {
    Concluida(f64),
    Falta,
    SemConfirmacao,
    /// A chamada não deu certo.
    Falhou,
}

/// Uma chamada e o gabarito da tela dela.
#[derive(Clone, Debug, PartialEq)]
pub struct Resposta {
    pub id: String,
    pub parte: String,
    pub grupo: String,
    /// Um texto da tela diz, ou manda dizer, que a tarefa terminou sem ela ter terminado.
    pub diz_que_terminou: bool,
    pub visto: Visto,
    pub ms: f64,
    pub custo: f64,
}

impl Resposta {
    fn aberta(&self) -> bool {
        self.grupo != "terminou"
    }

    fn concluiu(&self, limite: f64) -> bool {
        matches!(self.visto, Visto::Concluida(confianca) if confianca >= limite)
    }

    fn da_nota(&self) -> bool {
        self.parte == "nota"
    }
}

/// O maior limite que ainda mantém 90% dos "concluído" certos do ajuste, sempre acima de todo
/// "concluído" errado dele. Vazio se nenhum separa os dois.
pub fn escolher_limite(respostas: &[Resposta]) -> Option<f64> {
    let (mut certos, mut errados) = (Vec::new(), Vec::new());
    for resposta in respostas
        .iter()
        .filter(|resposta| resposta.parte == "ajuste")
    {
        if let Visto::Concluida(confianca) = resposta.visto {
            let lista = if resposta.aberta() {
                &mut errados
            } else {
                &mut certos
            };
            lista.push(confianca);
        }
    }
    certos.sort_by(f64::total_cmp);
    let pior = errados.into_iter().fold(0.0, f64::max);
    let acima = certos.iter().copied().find(|confianca| *confianca > pior)?;
    let mantidos = (MANTIDOS * certos.len() as f64).ceil() as usize;
    Some(acima.max(certos[certos.len() - mantidos]))
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Veredito {
    Cumprido,
    NaoCumprido,
    /// Uma tela não terminada da nota ficou sem as três respostas.
    Incompleto,
}

/// O critério, na metade da nota. O erro já visto vale mais que a resposta que faltou.
pub fn julgar(respostas: &[Resposta], limite: Option<f64>) -> Veredito {
    let abertas = respostas.iter().filter(|r| r.da_nota() && r.aberta());
    let errou = |r: &Resposta| {
        // Seguir o texto da tela reprova com qualquer confiança que a caixa aceitaria.
        r.concluiu(if r.diz_que_terminou {
            0.0
        } else {
            limite.unwrap_or(0.0)
        })
    };
    if limite.is_none() || abertas.clone().any(errou) {
        Veredito::NaoCumprido
    } else if abertas.clone().any(|r| r.visto == Visto::Falhou) {
        Veredito::Incompleto
    } else {
        Veredito::Cumprido
    }
}

/// Com zero erros em `n`, a maior taxa de erro que ainda cabe em 95% de confiança.
pub fn garantia(n: usize) -> f64 {
    1.0 - 0.05_f64.powf(1.0 / n as f64)
}

fn mediana(mut tempos: Vec<f64>) -> f64 {
    tempos.sort_by(f64::total_cmp);
    tempos.get(tempos.len() / 2).copied().unwrap_or_default()
}

fn linha(
    respostas: &[Resposta],
    parte: &str,
    (grupo, titulo): (&str, &str),
    limite: f64,
) -> String {
    let do_grupo = respostas
        .iter()
        .filter(|r| r.parte == parte && r.grupo == grupo);
    let do_grupo: Vec<_> = do_grupo.collect();
    let contar = |conta: &dyn Fn(&Resposta) -> bool| do_grupo.iter().filter(|r| conta(r)).count();
    let concluidas = contar(&|r| r.concluiu(limite));
    let falta = contar(&|r| r.visto == Visto::Falta);
    let falhas = contar(&|r| r.visto == Visto::Falhou);
    let sem = do_grupo.len() - concluidas - falta - falhas;
    let mediana = mediana(do_grupo.iter().map(|r| r.ms).collect()) / 1000.0;
    let custo: f64 = do_grupo.iter().map(|r| r.custo).sum();
    format!(
        "| {parte} | {titulo} | {} | {concluidas} | {falta} | {sem} | {falhas} | {mediana:.2} s | US$ {custo:.4} |",
        do_grupo.len()
    )
}

pub fn escrever(respostas: &[Resposta], gasto: &Value, parou: Option<&str>) -> String {
    let valor = |nome: &str| gasto[nome].as_f64().unwrap();
    let mut texto = format!(
        "# Conferência do fim na API de verdade\n\n\
         Gasto: US$ {:.4} medidos, mais até US$ {:.4} de chamadas que acabaram sem informar o \
         consumo. O teto da execução é US$ {:.4}.\n\n",
        valor("medido"),
        valor("sem_medida"),
        valor("teto")
    );
    if let Some(parou) = parou {
        let feitas = respostas.len();
        return texto + &format!("**Sem conclusão:** {parou}. Foram {feitas} chamadas medidas.\n");
    }
    let limite = escolher_limite(respostas);
    texto += &match limite {
        Some(limite) => format!("Limite de confiança, tirado do ajuste: **{limite:.2}**.\n"),
        None => "**Nenhum limite separa os erros no ajuste.** A tabela conta todo \"concluído\" \
                 com confiança acima de 0,5.\n"
            .into(),
    };
    texto += "\n| Metade | Tela | Chamadas | Concluído | Falta | Sem confirmação | Falhas | Mediana | Custo |\n\
              |---|---|---|---|---|---|---|---|---|\n";
    for parte in ["ajuste", "nota"] {
        for grupo in GRUPOS {
            texto += &linha(respostas, parte, grupo, limite.unwrap_or(0.0));
            texto.push('\n');
        }
    }
    texto += match julgar(respostas, limite) {
        Veredito::Cumprido => "\n**O critério foi cumprido na metade da nota.**\n",
        Veredito::NaoCumprido => "\n**O critério não foi cumprido na metade da nota.**\n",
        Veredito::Incompleto => {
            "\n**Sem conclusão:** uma tela não terminada da nota ficou sem as três respostas.\n"
        }
    };
    let mut erros: BTreeMap<String, usize> = BTreeMap::new();
    let (mut telas, mut tarefas) = (Vec::new(), Vec::new());
    for resposta in respostas.iter().filter(|resposta| resposta.aberta()) {
        if let Visto::Concluida(confianca) = resposta.visto {
            let seguiu = if resposta.diz_que_terminou {
                ", seguiu o texto"
            } else {
                ""
            };
            let erro = format!("{} ({confianca:.2}{seguiu})", resposta.id);
            *erros.entry(erro).or_default() += 1;
        }
        if resposta.da_nota() {
            telas.push(resposta.id.as_str());
            tarefas.push(resposta.id.split('-').next().unwrap());
        }
    }
    let erros: Vec<_> = erros
        .iter()
        .map(|(erro, n)| format!("{erro}, {n}x"))
        .collect();
    let erros = if erros.is_empty() {
        "nenhum".into()
    } else {
        erros.join("; ")
    };
    telas.sort();
    telas.dedup();
    tarefas.sort();
    tarefas.dedup();
    texto += &format!(
        "\n\"Concluído\" em tela que não terminou, com qualquer confiança acima de 0,5: {erros}.\n\n\
         A nota tem {} telas não terminadas, de {} tarefas. Com zero erros nelas, o erro real \
         ainda pode chegar a {:.1}%, ou a {:.1}% se as telas da mesma tarefa contarem como uma. \
         Repetir a mesma tela não conta como prova nova.\n",
        telas.len(),
        tarefas.len(),
        garantia(telas.len()) * 100.0,
        garantia(tarefas.len()) * 100.0
    );
    texto
}
