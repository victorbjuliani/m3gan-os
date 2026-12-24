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

/// Quanto uma hora andou entre dois textos que só diferem nela.
struct Andou {
    /// Lida como um cronômetro: "1:07" são minutos e segundos.
    cronometro: u64,
    /// Lida como a hora do dia, em segundos. Do meio-dia para a uma, andou uma hora.
    do_dia: u64,
    /// Um minuto em "14:32" e um segundo em "14:32:05".
    passo: u64,
}

/// Se o texto só mudou por um relógio que andou no máximo `segundos`, e pode ter parado. Um áudio
/// acelerado anda até o dobro.
pub(crate) fn relogio_andou_ate(texto: &str, visto: &str, segundos: u64) -> bool {
    so_a_hora(texto, visto, |andou| {
        andou.cronometro <= 2 * (segundos + 1) || andou.do_dia <= segundos + andou.passo
    })
}

/// Se o texto só mudou por um cronômetro, como o tempo de uma música, que andou os `segundos`.
pub(crate) fn cronometro_andou(texto: &str, visto: &str, segundos: u64) -> bool {
    so_a_hora(texto, visto, |andou| {
        andou.cronometro.abs_diff(segundos) <= 1
    })
}

fn so_a_hora(texto: &str, visto: &str, certo: impl Fn(Andou) -> bool) -> bool {
    const VOLTA: u64 = 12 * 60 * 60;
    let ((texto, horas), (visto, vistas)) = (separar_horas(texto), separar_horas(visto));
    let andou = |((a, passo), (b, outro)): (&(u64, u64), &(u64, u64))| {
        let do_dia = a.abs_diff(*b) % VOLTA;
        certo(Andou {
            cronometro: (a / passo).abs_diff(b / outro),
            do_dia: do_dia.min(VOLTA - do_dia),
            passo: *passo,
        })
    };
    texto == visto && horas.len() == vistas.len() && horas.iter().zip(&vistas).all(andou)
}

/// As horas do texto, em segundos.
pub(crate) fn horas(texto: &str) -> Vec<u64> {
    let (_, horas) = separar_horas(texto);
    horas.into_iter().map(|(hora, _)| hora).collect()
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
