//! A espera termina mesmo com a hora do dia andando para trás.
//!
//! Este programa de teste troca a função do sistema que dá a hora: a do dia recua uma hora a
//! cada consulta, e as outras seguem certas.
#![cfg(all(target_os = "linux", target_arch = "x86_64"))]

mod comum;

use std::ffi::{c_int, c_long};
use std::sync::atomic::{AtomicI64, Ordering};
use std::time::{Duration, Instant, SystemTime};

use comum::*;
use m3gan_ponte::Agora;

#[repr(C)]
struct Hora {
    segundos: i64,
    nanos: i64,
}

unsafe extern "C" {
    fn syscall(numero: c_long, ...) -> c_long;
}

const CLOCK_GETTIME: c_long = 228;
const HORA_DO_DIA: c_int = 0;
static RECUO: AtomicI64 = AtomicI64::new(0);

/// # Safety
/// A mesma da função do sistema: `hora` aponta para uma `timespec` que pode ser escrita.
#[unsafe(no_mangle)]
unsafe extern "C" fn clock_gettime(relogio: c_int, hora: *mut Hora) -> c_int {
    let volta = unsafe { syscall(CLOCK_GETTIME, relogio, hora) } as c_int;
    if relogio == HORA_DO_DIA && volta == 0 {
        unsafe { (*hora).segundos -= RECUO.fetch_add(3600, Ordering::SeqCst) };
    }
    volta
}

#[tokio::test]
async fn a_espera_termina_com_a_hora_do_dia_andando_para_tras() {
    let antes = SystemTime::now();
    assert!(SystemTime::now() < antes, "a troca do relógio não valeu");

    let clicar =
        r#"{"intencao": "abrir", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#;
    let (tarefa, _modelo) = tarefa("lê a mensagem", vec![plano(&[clicar]), plano(&[clicar])]);
    let entrada = |n: u32| tela("Entrada", &["Abrir"], &format!("{n}"));
    tarefa.clone().proximo_ate(entrada(0), None).await.unwrap();
    let andamento = tarefa.clone().proximo_ate(entrada(0), None).await.unwrap();
    assert_eq!(nome(&andamento.agora), "agir");

    // A tela muda sem parar, e o efeito não vem: só o prazo de 1,5 segundo acaba com a espera.
    let inicio = Instant::now();
    for n in 1.. {
        let andamento = tarefa.clone().proximo_ate(entrada(n), None).await.unwrap();
        if !matches!(andamento.agora, Agora::Esperar) {
            assert_eq!(nome(&andamento.agora), "olhar");
            break;
        }
        assert!(inicio.elapsed() < PRAZO, "a espera não acabou");
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    assert!(inicio.elapsed() > Duration::from_millis(1400));
}
