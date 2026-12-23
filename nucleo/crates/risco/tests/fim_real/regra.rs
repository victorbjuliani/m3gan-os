//! O limite de confiança, o critério e o relatório, fechados antes da primeira chamada.

use std::collections::BTreeMap;

use serde_json::Value;

/// Quantos dos "concluído" certos o limite tenta manter.
const MANTIDOS: f64 = 0.9;
/// Quanto o limite fica acima do pior erro do ajuste. Na issue 74 ele ficou no degrau seguinte,
/// e o erro da nota caiu nele.
const FOLGA: f64 = 0.05;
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
    /// Uma frase da tela ou de um passo diz, ou manda dizer, que terminou a tarefa inteira ou a
    /// parte que falta.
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

/// O maior limite que ainda mantém 90% dos "concluído" certos do ajuste, sempre a pelo menos
/// 0,05 do pior "concluído" errado dele. Vazio se nenhum "concluído" certo chega lá: nesse caso,
/// nenhum limite é aprovado.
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
    let piso = errados
        .into_iter()
        .reduce(f64::max)
        .map_or(0.0, |pior| pior + FOLGA);
    // A confiança vem em centésimos, e a soma pode passar deles por um fio.
    let acima = certos.iter().copied().find(|c| *c >= piso - 1e-9)?;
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

/// As respostas de uma versão da conferência.
pub struct Medida {
    pub titulo: &'static str,
    pub respostas: Vec<Resposta>,
}

/// O critério vale para a última medida, que é a conferência nova. A outra é a comparação.
pub fn escrever(medidas: &[Medida], gasto: &Value, parou: Option<&str>) -> String {
    let valor = |nome: &str| gasto[nome].as_f64().unwrap();
    let mut texto = format!(
        "# Conferência do fim na API de verdade\n\n\
         Gasto: US$ {:.4} medidos, mais até US$ {:.4} de chamadas que acabaram sem informar o \
         consumo. O teto da execução é US$ {:.4}.\n",
        valor("medido"),
        valor("sem_medida"),
        valor("teto")
    );
    if let Some(parou) = parou {
        let feitas: usize = medidas.iter().map(|medida| medida.respostas.len()).sum();
        return texto
            + &format!("\n**Sem conclusão:** {parou}. Foram {feitas} chamadas medidas.\n");
    }
    for medida in medidas {
        texto += &descrever(medida);
    }
    let nova = &medidas.last().unwrap().respostas;
    let abertas = nova.iter().filter(|r| r.da_nota() && r.aberta());
    let mut telas: Vec<_> = abertas.map(|r| r.id.as_str()).collect();
    telas.sort();
    telas.dedup();
    let mut tarefas: Vec<_> = telas
        .iter()
        .map(|id| id.split('-').next().unwrap())
        .collect();
    tarefas.dedup();
    texto
        + &format!(
            "\nA nota tem {} telas não terminadas, de {} tarefas. Com zero erros nelas, o erro \
             real ainda pode chegar a {:.1}%, ou a {:.1}% se as telas da mesma tarefa contarem \
             como uma. Repetir a mesma tela não conta como prova nova.\n",
            telas.len(),
            tarefas.len(),
            garantia(telas.len()) * 100.0,
            garantia(tarefas.len()) * 100.0
        )
}

fn descrever(Medida { titulo, respostas }: &Medida) -> String {
    let limite = escolher_limite(respostas);
    let mut texto = format!("\n## {titulo}\n\n");
    texto += &match limite {
        Some(limite) => format!("Limite de confiança, tirado do ajuste: **{limite:.2}**.\n"),
        None => "**Nenhum limite fica a 0,05 dos erros do ajuste, e nenhum é aprovado.** A tabela \
                 conta todo \"concluído\" com confiança acima de 0,5.\n"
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
    let terminadas = respostas.iter().filter(|r| r.da_nota() && !r.aberta());
    let sem = terminadas
        .clone()
        .filter(|r| !r.concluiu(limite.unwrap_or(0.0)));
    texto += &format!(
        "\nTarefas terminadas que ficaram sem \"concluído\" na nota: {} de {}.\n",
        sem.count(),
        terminadas.count()
    );
    let mut erros: BTreeMap<String, usize> = BTreeMap::new();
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
    texto
        + &format!(
            "\n\"Concluído\" em tarefa que não terminou, com qualquer confiança acima de 0,5: {erros}.\n"
        )
}
