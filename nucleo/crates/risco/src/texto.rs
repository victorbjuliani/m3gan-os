//! Como as regras leem um nome: em palavras, sem caixa e sem acento.

use std::collections::HashSet;

/// As palavras do texto, ou vazio se ele tem uma letra que não é do nosso alfabeto. Ela pode
/// ser só o desenho de outra, como o "е" russo ou o "Ⓔ", e aí ninguém sabe o que o nome diz.
/// O que não é letra nem número separa palavras, inclusive uma marca que não aparece.
pub fn palavras(texto: &str) -> Option<Vec<String>> {
    let mut lidas = String::new();
    for letra in texto.chars().flat_map(char::to_lowercase) {
        lidas.push(match letra {
            'a'..='z' | '0'..='9' => letra,
            'á' | 'à' | 'â' | 'ã' | 'ä' | 'å' | 'ª' => 'a',
            'é' | 'è' | 'ê' | 'ë' => 'e',
            'í' | 'ì' | 'î' | 'ï' => 'i',
            'ó' | 'ò' | 'ô' | 'õ' | 'ö' | 'º' => 'o',
            'ú' | 'ù' | 'û' | 'ü' => 'u',
            'ç' => 'c',
            'ñ' => 'n',
            // Letras dentro de círculos, quadros e parênteses, e as das bandeiras.
            '\u{2460}'..='\u{24ff}' | '\u{1f100}'..='\u{1f1ff}' => return None,
            _ if letra.is_alphanumeric() => return None,
            _ => ' ',
        });
    }
    Some(lidas.split_whitespace().map(str::to_owned).collect())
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
            .filter_map(palavras)
            .map(|partes| partes.concat())
            .filter(|expressao| !expressao.is_empty())
            .collect();
        Self {
            maior: expressoes.iter().map(String::len).max().unwrap_or(0),
            expressoes,
        }
    }

    /// Diz se o texto tem algo da lista ou não dá para ler. Junta os pedaços vizinhos, porque
    /// "E n v i a r" e "En-viar" são a mesma palavra para quem lê.
    pub fn suspeita(&self, texto: &str) -> bool {
        let Some(palavras) = palavras(&separar(texto)) else {
            return true;
        };
        for inicio in 0..palavras.len() {
            let mut junto = String::new();
            for palavra in &palavras[inicio..] {
                junto.push_str(palavra);
                if junto.len() > self.maior {
                    break;
                }
                if self.expressoes.contains(&junto) {
                    return true;
                }
            }
        }
        false
    }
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
