//! Fica num executável próprio, para nenhum outro teste atrasar as medidas.

mod comum;

use std::env::current_exe;
use std::hint::black_box;
use std::process::Command;
use std::time::{Duration, Instant};

use comandos::reconhecer;
use comum::{frases, pares};

fn medir(frase: &str) -> Duration {
    let inicio = Instant::now();
    black_box(reconhecer(black_box(frase), Some("Safari")));
    inicio.elapsed()
}

/// Insiste por até 10 segundos, para a máquina ocupada não reprovar. Quem mede devolve o menor tempo.
fn cabe_em(teto: Duration, nome: &str, medida: impl Fn() -> Duration) {
    let inicio = Instant::now();
    loop {
        let menor = medida();
        println!("{nome}: {menor:?}, com teto de {teto:?}");
        if menor < teto {
            break;
        }
        assert!(
            inicio.elapsed() < Duration::from_secs(10),
            "{nome}: não coube em {teto:?}"
        );
    }
}

#[test]
fn cada_frase_leva_menos_de_1_milissegundo() {
    let frases = frases();
    let ditado = "abre o Outlook e responde a Marina. ".repeat(1000);
    for frase in pares(&frases.em_qualquer_app)
        .chain(pares(&frases.no_navegador))
        .chain(pares(&frases.negativas))
        .map(|(_, frase)| frase)
        .chain([ditado.as_str()])
    {
        let nome: String = frase.chars().take(40).collect();
        cabe_em(Duration::from_millis(1), &nome, || {
            (0..51).map(|_| medir(frase)).min().unwrap()
        });
    }
}

#[test]
fn a_primeira_frase_leva_menos_de_20_milissegundos() {
    cabe_em(Duration::from_millis(20), "primeira frase", || {
        let processo = Command::new(current_exe().unwrap())
            .args(["--ignored", "--exact", "--nocapture", "so_a_primeira"])
            .output()
            .unwrap();
        let saida = String::from_utf8(processo.stdout).unwrap();
        let (_, resto) = saida.split_once("nanos=").expect("não mediu");
        Duration::from_nanos(resto.lines().next().unwrap().parse().unwrap())
    });
}

#[test]
#[ignore = "roda num processo novo, chamado pelo teste da primeira frase, porque só a primeira carrega os nomes"]
fn so_a_primeira() {
    println!("nanos={}", medir("abre o Outlook").as_nanos());
}
