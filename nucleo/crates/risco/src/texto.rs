//! Como as regras leem um nome: em palavras, sem caixa e sem acento.

use std::collections::HashSet;

/// As palavras do texto, ou vazio se ele tem uma letra que não é do nosso alfabeto. Ela pode
/// ser só o desenho de outra, como o "е" russo, e aí ninguém sabe o que o nome diz.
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
            _ if invisivel(letra) => continue,
            _ if letra.is_alphanumeric() => return None,
            _ => ' ',
        });
    }
    Some(lidas.split_whitespace().map(str::to_owned).collect())
}

/// Acento solto e marca que não aparece. No meio de uma palavra, esconderiam ela das regras.
/// A lista parte da do Freefall, em `src/freefall/decide/local.py`.
pub fn invisivel(letra: char) -> bool {
    matches!(letra,
        '\u{300}'..='\u{36f}' | '\u{483}'..='\u{489}' | '\u{1ab0}'..='\u{1aff}'
        | '\u{1dc0}'..='\u{1dff}' | '\u{20d0}'..='\u{20ff}' | '\u{fe20}'..='\u{fe2f}'
        | '\u{ad}' | '\u{61c}' | '\u{115f}' | '\u{1160}' | '\u{17b4}' | '\u{17b5}'
        | '\u{180b}'..='\u{180f}' | '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}'
        | '\u{2060}'..='\u{206f}' | '\u{3164}' | '\u{fe00}'..='\u{fe0f}' | '\u{feff}'
        | '\u{ffa0}' | '\u{e0000}'..='\u{e0fff}')
        || letra.is_control() && !letra.is_whitespace()
}

/// As palavras e expressões que pedem confirmação, sem os espaços. Assim, "Signin" e um
/// "En viar" partido ao meio também são achados.
pub struct Lista {
    expressoes: HashSet<String>,
    maior: usize,
}

impl Lista {
    pub fn nova() -> Self {
        let linhas = include_str!("../dados/palavras.txt").lines();
        let expressoes: Vec<_> = linhas
            .filter(|linha| !linha.starts_with('#'))
            .filter_map(palavras)
            .filter(|expressao| !expressao.is_empty())
            .collect();
        Self {
            maior: expressoes.iter().map(Vec::len).max().unwrap_or(0),
            expressoes: expressoes.iter().map(|partes| partes.concat()).collect(),
        }
    }

    /// Diz se o texto tem algo da lista ou não dá para ler.
    pub fn suspeita(&self, texto: &str) -> bool {
        self.tem(texto) || self.tem(&separar(texto))
    }

    fn tem(&self, texto: &str) -> bool {
        palavras(texto).is_none_or(|palavras| {
            (1..=self.maior).any(|tamanho| {
                let mut trechos = palavras.windows(tamanho);
                trechos.any(|trecho| self.expressoes.contains(&trecho.concat()))
            })
        })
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
