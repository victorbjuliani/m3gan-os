//! Fica num executável próprio para medir também a primeira frase, que carrega os nomes de apps.

mod comum;

use std::hint::black_box;
use std::time::{Duration, Instant};

use comandos::reconhecer;
use comum::{frases, pares};

fn medir(frase: &str) -> Duration {
    let inicio = Instant::now();
    black_box(reconhecer(black_box(frase), Some("Safari")));
    inicio.elapsed()
}

#[test]
fn cada_frase_leva_menos_de_1_milissegundo() {
    let primeira = medir("abre o Outlook");
    let frases = frases();
    let ditado = "abre o Outlook e responde a Marina. ".repeat(1000);
    let mais_lenta = pares(&frases.em_qualquer_app)
        .chain(pares(&frases.no_navegador))
        .chain(pares(&frases.negativas))
        .map(|(_, frase)| frase)
        .chain([ditado.as_str()])
        .map(|frase| {
            let mut tempos: Vec<_> = (0..51).map(|_| medir(frase)).collect();
            tempos.sort();
            tempos[25]
        })
        .max()
        .unwrap();
    println!("primeira frase: {primeira:?}; maior mediana: {mais_lenta:?}");
    // É uma medida só, então o limite é folgado. A espera de verdade fica bem abaixo dele.
    assert!(primeira < Duration::from_millis(20), "{primeira:?}");
    assert!(mais_lenta < Duration::from_millis(1), "{mais_lenta:?}");
}
