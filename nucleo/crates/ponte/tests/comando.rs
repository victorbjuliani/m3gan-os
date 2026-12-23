use m3gan_ponte::{ComandoSimples, FalaReconhecida, reconhecer_fala_a_assistente};

use ComandoSimples::*;

fn reconhecer(fala: &str, app: Option<&str>) -> FalaReconhecida {
    reconhecer_fala_a_assistente(fala, app.map(Into::into)).unwrap()
}

#[test]
fn cada_comando_chega_pronto() {
    let teclas = |teclas: &[&str]| Apertar {
        teclas: teclas.iter().map(ToString::to_string).collect(),
    };
    let nome = "Google Chrome".to_string();
    for (fala, app, comando) in [
        ("Abre o Chrome, por favor.", None, AbrirApp { nome }),
        ("desce", None, RolarLinhas { linhas: 9 }),
        ("sobe um pouco", None, RolarLinhas { linhas: -3 }),
        ("desce uma página", None, RolarPaginas { paginas: 1 }),
        ("sobe uma página", None, RolarPaginas { paginas: -1 }),
        ("desfaz", None, teclas(&["cmd", "z"])),
        (
            "aba anterior",
            Some("Safari"),
            teclas(&["control", "shift", "tab"]),
        ),
    ] {
        assert_eq!(
            reconhecer(fala, app),
            FalaReconhecida::Comando(comando),
            "{fala}"
        );
    }
}

#[test]
fn o_resto_precisa_do_modelo() {
    for (fala, app) in [
        ("abre o Chrome e manda um e-mail", None),
        ("", None),
        // O atalho do navegador faz outra coisa nos outros apps.
        ("aba anterior", None),
        ("aba anterior", Some("Microsoft Excel")),
    ] {
        assert_eq!(
            reconhecer(fala, app),
            FalaReconhecida::PrecisaDoModelo,
            "{fala}"
        );
    }
}
