//! O relógio que aparece no texto da tela e anda sozinho.

use std::time::Duration;

/// Se o texto é o que a pessoa viu. A única diferença aceita é uma hora que andou o mesmo que
/// o tempo que `passou`. Sem esta tolerância, a comparação volta a ser `texto == visto`.
pub(crate) fn mesmo_texto(texto: &str, visto: &str, passou: Duration) -> bool {
    let (texto, horas) = separar_horas(texto);
    let (visto, vistas) = separar_horas(visto);
    let andou = |((a, passo), (b, outro)): (&(u64, u64), &(u64, u64))| {
        let andou = a.abs_diff(*b);
        passo == outro && (andou == 0 || andou.abs_diff(passou.as_secs()) <= *passo)
    };
    texto == visto && horas.len() == vistas.len() && horas.iter().zip(&vistas).all(andou)
}

/// O texto com uma marca no lugar de cada hora, e as horas em segundos, com o menor passo de
/// cada uma: um minuto em "14:32" e um segundo em "14:32:05".
fn separar_horas(texto: &str) -> (String, Vec<(u64, u64)>) {
    let da_hora = |letra: char| letra.is_ascii_digit() || letra == ':';
    let (mut resto, mut horas) = (String::new(), Vec::new());
    for trecho in texto.split_inclusive(|letra| !da_hora(letra)) {
        let numero = trecho.trim_end_matches(|letra| !da_hora(letra));
        match hora(numero) {
            Some(hora) => {
                horas.push(hora);
                resto.push('\0');
            }
            None => resto.push_str(numero),
        }
        resto.push_str(&trecho[numero.len()..]);
    }
    (resto, horas)
}

fn hora(texto: &str) -> Option<(u64, u64)> {
    let partes: Vec<_> = texto.split(':').collect();
    let menores = partes[1..]
        .iter()
        .all(|parte| parte.len() == 2 && *parte < "60");
    if !(2..=3).contains(&partes.len()) || partes[0].len() > 2 || !menores {
        return None;
    }
    let passo = if partes.len() == 3 { 1 } else { 60 };
    let numeros = partes.iter().map(|parte| parte.parse::<u64>().ok());
    let total = numeros.reduce(|total, parte| Some(total? * 60 + parte?))??;
    Some((total * passo, passo))
}
