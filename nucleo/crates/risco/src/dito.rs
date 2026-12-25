//! O que a pessoa não disse: o app, o e-mail ou o endereço que veio de outro lugar.
//!
//! Decidindo a cada tela, o modelo lê textos de fora, e um deles pode tentar levar a tarefa para
//! outro destino. O pedido é a única parte que vem da pessoa.

use std::collections::HashSet;
use std::sync::LazyLock;

use regex::Regex;

use crate::endereco::canonico;
use crate::texto::palavras;

/// O app que uma ação abre.
pub struct AppCitado<'a> {
    /// Como o modelo o chamou.
    pub citado: &'a str,
    /// O que o macOS dá ao app e não muda com o idioma. Vazia se ele não o conhece.
    pub identidade: Option<&'a str>,
    /// Os nomes que o macOS dá ao mesmo app, como "Calendário" e "Calendar".
    pub nomes: &'a [String],
}

/// Se a pessoa não disse o app e ele não é o do `comeco`, a identidade do que estava na frente
/// quando ela falou. Nenhum nome lido na tela entra aqui.
pub fn app_novo(pedido: &str, app: &AppCitado, comeco: Option<&str>) -> bool {
    let identidade = app.identidade.map(str::trim).filter(|id| !id.is_empty());
    if let (Some(dele), Some(comeco)) = (identidade, comeco)
        && dele.eq_ignore_ascii_case(comeco.trim())
    {
        return false;
    }
    // Um sinal que não sabemos ler pode ser o desenho de outra letra.
    let Some(pedido) = palavras(pedido) else {
        return true;
    };
    let nomes = app.nomes.iter().map(String::as_str);
    // Sem a identidade, o macOS não confirmou que os nomes são dele.
    let nomes = nomes.filter(|_| identidade.is_some());
    !nomes.chain([app.citado]).any(|nome| disse(&pedido, nome))
}

/// Se o pedido traz o nome inteiro, ou o nome sem o fabricante, como "Word".
fn disse(pedido: &[String], nome: &str) -> bool {
    let nome = palavras(nome).unwrap_or_default();
    let sem_fabricante = match &nome[..] {
        [primeira, resto @ ..] if FABRICANTES.contains(&primeira.as_str()) => resto,
        _ => &[],
    };
    let traz = |nome: &[String]| !nome.is_empty() && pedido.windows(nome.len()).any(|p| p == nome);
    traz(&nome) || traz(sem_fabricante)
}

const FABRICANTES: [&str; 4] = ["adobe", "apple", "google", "microsoft"];

/// O que é claramente texto comum. O que não casa pede o sim, inclusive o que ainda vão inventar:
/// um ponto entre letras, um "@" no meio, um "&" como o de "&#46;", um sinal desconhecido. Sem um
/// deles não há site nem e-mail escrito numa parte só. O que se junta depois está em `MONTADO`.
static COMUM: LazyLock<Regex> = LazyLock::new(|| {
    // Um emoji ou um sinal que não vira ponto, "@" nem ":" em nenhuma leitura: a do navegador, a
    // do HTML ("&#46;"), a do endereço ("%2E") ou a do e-mail ("=2E" e "+AC4-").
    let junta = r"(?:[-'’‘´_*\#$~|…—–!?¿¡`°€£§/×÷±≥≤√✓←→•·²³½¼¾₂\p{Regional_Indicator}]
        |\.{3} |\u{fe0f}?\u{20e3} |\p{Extended_Pictographic}[\u{fe0f}\u{200d}\p{Emoji_Modifier}]*)";
    // Sem o "x" na frente das outras letras: "0xabc" é um número de IP.
    let unidade = r"(?:[A-WYZa-wyzÀ-ÿµºª][A-Za-zÀ-ÿ]{0,5})";
    let palavra = format!(r"(?:\p{{L}}[\p{{L}}\p{{M}}0-9]*|[1-9][0-9]*[xX]|[0-9]+{unidade}?)");
    // Preço, data, versão ou medida. Com quatro partes, pode ser um IP.
    let numero =
        format!(r"(?:[A-Za-z]{{0,3}}[$€£]?[-+~]?[0-9]+(?:\.[0-9]+){{0,2}}(?:%|{unidade})?)");
    let hora = r"(?:[0-9]{1,2}(?::[0-9]{2}){1,2}(?:h|am|pm)?|[0-9]{1,2}h(?:[0-9]{2}(?:min)?)?)";
    let regra = format!(
        r"(?x)^(?:
            [[:punct:]]*
            | {junta}* (?:{palavra} (?:{junta}+ {palavra})* {junta}*)?
            | {numero} (?:[-/×–]{numero})*
            | [0-9]+ \. [0-9]*[1-9]x
            | [1-9][0-9]* x [0-9]+
            | {hora} (?:[-–]{hora})?
            | [0-9]{{1,3}} : [0-9]{{1,3}}
            | [A-Z]{{1,3}}[0-9]{{0,5}} : [A-Z]{{1,3}}[0-9]{{0,5}}
            | (?i-u:assunto|de|from|has|in|is|label|para|subject|to|type) : [\p{{L}}\p{{M}}]+
            | \p{{L}}{{1,3}} & \p{{L}}{{1,2}}
            | \p{{L}}+ \++
            | \p{{L}}* = \p{{L}} [\p{{L}}\p{{M}}0-9]*
            | [0-9=+*/×–-]+
            | (?:[A-Za-zÀ-ÿ]+\.)+ [A-Za-zÀ-Þà-ÿºª]
            | [A-Za-zÀ-ÿ]+ \. [0-9]+ [A-Za-zºª]?
            | [0-9]+ \. [ºª]
            | [\p{{L}}\p{{M}}0-9_-]+ \. (?i-u:{FINAIS})
            | [:=] -? [A-Za-z|]
        )$"
    );
    Regex::new(&regra).expect("regra fixa, coberta pelos testes")
});

/// O que só vira um endereço depois de juntado, e que cortado em partes parece texto comum: o e-mail
/// com espaço ou comentário no meio, uma fórmula de planilha que não seja só conta e um código.
static MONTADO: LazyLock<Regex> = LazyLock::new(|| {
    let regra = r#"(?ix)
        @ (?:\s|\(.*\))* [\p{L}\p{M}0-9_-]* (?:(?:\s|\(.*\))+ \. | \. (?:\s|\(.*\))) (?:\s|\(.*\))* [\p{L}0-9]
        | ^\s* [@-] \p{L}+ \(
        | (?:java|vb)script \s* :
        | <!-- | < /? [a-z][a-z0-9]* [\s/>]
    "#;
    Regex::new(regra).expect("regra fixa, coberta pelos testes")
});

/// Uma fórmula só com números, células e as contas mais usadas.
static CONTA: LazyLock<Regex> = LazyLock::new(|| {
    let nomes =
        "soma|sum|m[ée]dia|average|m[áa]ximo|max|m[íi]nimo|min|cont.n[úu]m|count|arred|round";
    let celula = r"\$?\b[a-z]{1,3}\$?[0-9]+\b";
    let regra = format!(
        r"(?i)^\s*=(?:(?:{nomes})\(|{celula}|\b[a-z]{{1,3}}:[a-z]{{1,3}}\b|[0-9.,;:+*/()\s-])*$"
    );
    Regex::new(&regra).expect("regra fixa, coberta pelos testes")
});

/// Finais que não são de site: os de arquivo e os de "p.ex." e "V.Exa.".
const FINAIS: &str =
    "csv|docx?|exa?|gif|heic|html|jpe?g|js|json|mp3|mp4|odt|pdf|png|pptx?|txt|xlsx?";

/// Se o texto a escrever pode ter um e-mail ou um endereço que não está no pedido. Ficam de fora
/// o nome de máquina sem ponto, como "localhost", e o número com menos de quatro partes, que é
/// quase sempre um preço, uma hora ou uma versão.
pub fn endereco_novo(pedido: &str, texto: &str) -> bool {
    if MONTADO.is_match(texto) || texto.trim_start().starts_with('=') && !CONTA.is_match(texto) {
        return true;
    }
    let ditos: HashSet<_> = partes(pedido).map(canonico).collect();
    // Um e-mail precisa de um "@", e o que vem depois dele pode estar em pedaços.
    let comum = |parte: &str| !parte.contains('@') && COMUM.is_match(parte);
    partes(texto).any(|parte| !comum(parte) && !ditos.contains(&canonico(parte)))
}

/// O texto cortado só nos sinais que nunca são parte de um endereço, e sem os do fim da frase.
fn partes(texto: &str) -> impl Iterator<Item = &str> {
    let separa = |letra: char| letra.is_whitespace() || ",;<>()[]\"“”«»".contains(letra);
    let partes = texto.split(separa);
    partes.map(|parte| {
        // Dois seguidos fecham um IP, como em "fe80::".
        let parte = parte.strip_suffix(':').unwrap_or(parte);
        parte.trim_end_matches(['’', '…', '.', '!', '?'])
    })
}
