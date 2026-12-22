mod comum;

use comandos::{Comando, Rolagem, reconhecer};
use comum::{frases, pares};

const FORA_DO_NAVEGADOR: [Option<&str>; 4] = [
    None,
    Some("Microsoft Excel"),
    Some("Microsoft Outlook"),
    Some("App desconhecido"),
];

/// O comando escrito como em `frases.json`.
fn linha(frase: &str, app: Option<&str>) -> Option<String> {
    reconhecer(frase, app).map(|comando| match comando {
        Comando::Open(nome) => format!("open {nome}"),
        Comando::Scroll(Rolagem::Linhas(n)) => format!("scroll {n} linhas"),
        Comando::Scroll(Rolagem::Paginas(n)) => format!("scroll {n} paginas"),
        Comando::Press(teclas) => format!("press {}", teclas.join("+")),
    })
}

/// A mesma frase como outro reconhecedor de fala poderia escrever.
fn variantes(frase: &str) -> Vec<String> {
    let trocar = |para: fn(usize) -> &'static str| {
        frase.chars().fold(String::new(), |mut texto, c| {
            match "áâãçéêíóôõú".chars().position(|a| a == c) {
                Some(i) => texto.push_str(para(i)),
                None => texto.push(c),
            }
            texto
        })
    };
    let sem_acento = trocar(|i| ["a", "a", "a", "c", "e", "e", "i", "o", "o", "o", "u"][i]);
    let decomposta = trocar(|i| {
        [
            "a\u{301}", "a\u{302}", "a\u{303}", "c\u{327}", "e\u{301}", "e\u{302}", "i\u{301}",
            "o\u{301}", "o\u{302}", "o\u{303}", "u\u{301}",
        ][i]
    });
    vec![
        frase.into(),
        sem_acento,
        decomposta,
        frase.to_uppercase(),
        format!("{frase}."),
        format!("{frase}!"),
        format!("{frase}? "),
        format!("  {} ", frase.replace(' ', "  ")),
    ]
}

#[test]
fn o_conjunto_tem_o_tamanho_pedido() {
    let frases = frases();
    let positivas = pares(&frases.em_qualquer_app).count() + pares(&frases.no_navegador).count();
    assert!(positivas >= 60, "{positivas}");
    assert!(pares(&frases.negativas).count() >= 40);
}

#[test]
fn cada_frase_vira_o_comando_esperado_em_qualquer_app() {
    let frases = frases();
    for (comando, frase) in pares(&frases.em_qualquer_app) {
        for variante in variantes(frase) {
            for app in FORA_DO_NAVEGADOR.into_iter().chain([Some("Safari")]) {
                assert_eq!(
                    linha(&variante, app).as_deref(),
                    Some(comando),
                    "{variante:?} em {app:?}"
                );
            }
        }
    }
}

#[test]
fn atalho_de_navegador_so_vale_no_navegador() {
    let frases = frases();
    for (comando, frase) in pares(&frases.no_navegador) {
        for variante in variantes(frase) {
            for app in ["Safari", "Google Chrome", "google chrome", "Microsoft Edge"] {
                assert_eq!(
                    linha(&variante, Some(app)).as_deref(),
                    Some(comando),
                    "{variante:?} em {app}"
                );
            }
            for app in FORA_DO_NAVEGADOR {
                assert_eq!(linha(&variante, app), None, "{variante:?} em {app:?}");
            }
        }
    }
}

#[test]
fn o_que_nao_e_comando_segue_para_o_modelo() {
    let frases = frases();
    for (motivo, frase) in pares(&frases.negativas) {
        for app in FORA_DO_NAVEGADOR.into_iter().chain([Some("Safari")]) {
            assert_eq!(linha(frase, app), None, "{frase:?} em {app:?}: {motivo}");
        }
    }
}

#[test]
fn nenhuma_frase_dispara_dentro_de_outra() {
    let frases = frases();
    for (_, frase) in pares(&frases.em_qualquer_app).chain(pares(&frases.no_navegador)) {
        for maior in [
            format!("escreve {frase}"),
            format!("não {frase}"),
            format!("\"{frase}\""),
            format!("{frase} e responde a Marina"),
            format!("{frase}, depois {frase}"),
            format!("{frase}. {frase}"),
        ] {
            assert_eq!(linha(&maior, Some("Safari")), None, "{maior:?}");
        }
    }
}

#[test]
fn frase_longa_demais_nem_e_analisada() {
    let com_espacos = |n: usize| format!("abre{}o Outlook", " ".repeat(n));
    assert!(linha(&com_espacos(100), None).is_some());
    assert_eq!(linha(&com_espacos(1000), None), None);
}

#[test]
fn cada_nome_do_arquivo_abre_o_seu_app_ou_e_ambiguo() {
    let apps: Vec<serde_json::Value> =
        serde_json::from_str(include_str!("../dados/apps.json")).unwrap();
    let nomes = |app: &serde_json::Value| -> Vec<String> {
        let apelidos = app["apelidos"].as_array().cloned().unwrap_or_default();
        let todos = apelidos.iter().chain([&app["nome"]]);
        todos.map(|n| n.as_str().unwrap().to_lowercase()).collect()
    };
    for app in &apps {
        for nome in nomes(app) {
            let donos = apps.iter().filter(|a| nomes(a).contains(&nome)).count();
            let esperado = (donos == 1).then(|| format!("open {}", app["nome"].as_str().unwrap()));
            assert_eq!(linha(&format!("abre o {nome}"), None), esperado, "{nome}");
        }
    }
    let navegadores: Vec<_> = apps
        .iter()
        .filter_map(|app| app["nome"].as_str())
        .filter(|nome| linha("nova aba", Some(nome)).is_some())
        .collect();
    let esperados = [
        "Arc",
        "Brave Browser",
        "ChatGPT Atlas",
        "Comet",
        "Firefox",
        "Google Chrome",
        "Microsoft Edge",
        "Opera",
        "Safari",
        "Vivaldi",
    ];
    assert_eq!(navegadores, esperados);
}
