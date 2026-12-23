//! Como as regras leem um nome: em palavras, sem caixa e sem acento.

use std::collections::HashSet;

/// As palavras do texto, ou vazio se ele tem um sinal que não sabemos ler. O sinal pode ser só
/// o desenho de uma letra, como o "е" russo ou o "Ⓔ", e aí ninguém sabe o que o nome diz.
pub fn palavras(texto: &str) -> Option<Vec<String>> {
    let letras = texto.chars().flat_map(char::to_lowercase);
    let lidas: Option<String> = letras
        .map(|letra| nossa(letra).or(separa(letra).then_some(' ')))
        .collect();
    let palavras = lidas?.split_whitespace().map(str::to_owned).collect();
    Some(palavras)
}

/// A letra minúscula sem acento ou o número. Vazio para o resto.
pub fn nossa(letra: char) -> Option<char> {
    Some(match letra {
        'a'..='z' | '0'..='9' => letra,
        'á' | 'à' | 'â' | 'ã' | 'ä' | 'å' | 'ª' => 'a',
        'é' | 'è' | 'ê' | 'ë' => 'e',
        'í' | 'ì' | 'î' | 'ï' => 'i',
        'ó' | 'ò' | 'ô' | 'õ' | 'ö' | 'º' => 'o',
        'ú' | 'ù' | 'û' | 'ü' => 'u',
        'ç' => 'c',
        'ñ' => 'n',
        _ => return None,
    })
}

/// Espaço, pontuação, acento solto, seta e emoji. Fora daqui, tudo o que não é letra nossa
/// torna o texto ilegível, inclusive o que ainda vão inventar.
fn separa(letra: char) -> bool {
    letra.is_ascii()
        || matches!(letra,
            '\u{a0}'..='\u{b4}' | '\u{b6}'..='\u{bf}' | '×' | '÷' | '€' | '\u{300}'..='\u{362}'
            | '\u{2000}'..='\u{203f}' | '\u{20e3}' | '\u{2190}'..='\u{21ff}' | '⌘' | '\u{23e9}'..='\u{23fa}' | '\u{2500}'..='\u{27bf}' | '\u{2b05}'..='\u{2b50}'
            | '\u{fe0f}' | '\u{1f300}'..='\u{1faff}')
}

/// As palavras e expressões que pedem confirmação, sem os espaços.
pub struct Lista {
    expressoes: HashSet<String>,
    maior: usize,
}

impl Lista {
    pub fn nova() -> Self {
        let linhas = include_str!("../dados/palavras.txt").lines();
        let expressoes: HashSet<_> = linhas
            .filter(|linha| !linha.starts_with('#'))
            .filter_map(|linha| Some((linha.chars().next()?, palavras(linha)?)))
            .flat_map(|(marca, partes)| match (marca, partes.concat()) {
                ('~', palavra) => vec![format!("~{palavra}")],
                ('=', palavra) => vec![palavra],
                (_, expressao) => formas(&expressao),
            })
            .filter(|expressao| !expressao.is_empty())
            .collect();
        Self {
            maior: expressoes.iter().map(String::len).max().unwrap_or(0),
            expressoes,
        }
    }

    /// Diz se o texto tem algo da lista ou não dá para ler. Junta os pedaços vizinhos, porque
    /// "E n v i a r" e "En-viar" são a mesma palavra para quem lê. As marcadas com "~" não
    /// valem quando a junção começa em "do", como em "do e-mail".
    pub fn suspeita(&self, texto: &str) -> bool {
        let Some(palavras) = palavras(&separar(texto)) else {
            return true;
        };
        // Um trecho sem espaço é uma palavra só, mesmo com uma marca ou maiúscula no meio. O
        // parêntese e a barra também separam, por causa de "do(a) cliente" e "do/a cliente".
        let marcada = |palavra: &str| self.expressoes.contains(&format!("~{palavra}"));
        let mut trechos = texto
            .split(|letra: char| letra.is_whitespace() || "(/".contains(letra))
            .filter_map(self::palavras);
        if trechos.any(|trecho| marcada(&trecho.concat())) {
            return true;
        }
        for inicio in 0..palavras.len() {
            let mut junto = String::new();
            for palavra in &palavras[inicio..] {
                junto.push_str(palavra);
                if junto.len() > self.maior {
                    break;
                }
                let vale = palavras[inicio] != "do" && marcada(&junto);
                if vale || self.expressoes.contains(&junto) {
                    return true;
                }
            }
        }
        false
    }
}

/// A palavra, o plural e, se ela termina como um verbo no infinitivo, as formas que um botão
/// usa: "encaminha", "encaminhe", "encaminhando", "encaminhamento". Forma que não existe não
/// atrapalha.
fn formas(palavra: &str) -> Vec<String> {
    const AR: &[&str] = &["a", "am", "e", "em", "ue", "uem", "ando", "acao", "amento"];
    const ER_IR: &[&str] = &["e", "em", "a", "am", "endo", "indo", "imento"];
    let com = |raiz: &str, fins: &[&str]| -> Vec<String> {
        fins.iter().map(|fim| format!("{raiz}{fim}")).collect()
    };
    let mut formas = vec![palavra.to_owned()];
    if let Some(raiz) = palavra.strip_suffix("ar") {
        formas.extend(com(raiz, AR));
    }
    let raiz = palavra.strip_suffix("er").or(palavra.strip_suffix("ir"));
    formas.extend(raiz.map(|raiz| com(raiz, ER_IR)).unwrap_or_default());
    let plural = |forma: &String| {
        if let Some(raiz) = forma.strip_suffix("ao") {
            format!("{raiz}oes")
        } else if let Some(raiz) = forma.strip_suffix('m') {
            format!("{raiz}ns")
        } else {
            format!("{forma}s")
        }
    };
    let plurais: Vec<_> = formas.iter().map(plural).collect();
    formas.extend(plurais);
    formas
}

/// "sendButton", "SENDButton" e "enviar2" viram duas palavras. Um botão só com ícone às vezes
/// só tem o nome que o código deu a ele.
fn separar(texto: &str) -> String {
    let mut separado = String::new();
    let mut letras = texto.chars().peekable();
    while let Some(letra) = letras.next() {
        let anterior = separado.chars().next_back();
        let antes_de_minuscula = letras.peek().is_some_and(|letra| letra.is_lowercase());
        if anterior.is_some_and(|anterior| anterior.is_numeric() != letra.is_numeric())
            || letra.is_uppercase()
                && (antes_de_minuscula || anterior.is_some_and(char::is_lowercase))
        {
            separado.push(' ');
        }
        separado.push(letra);
    }
    separado
}

/// Diz se o nome chega para saber o que é o elemento. Um símbolo, uma letra só ou letras
/// soltas, como "×" e "S e n d", não chegam.
pub fn conhecido(nome: &str) -> bool {
    palavras(nome).is_some_and(|palavras| {
        let numero = |palavra: &String| palavra.bytes().all(|letra| letra.is_ascii_digit());
        palavras
            .iter()
            .any(|palavra| palavra.len() > 1 && !numero(palavra))
            || !palavras.is_empty() && palavras.iter().all(numero)
    })
}
