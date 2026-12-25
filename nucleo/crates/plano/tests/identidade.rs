//! Qual app está na frente, decidido pela identidade que o macOS dá a ele.

mod comum;

use comum::*;
use plano::{AppAberto, Resposta, Tela};

use Resposta::{Nenhuma, Sim};

/// O app e a identidade dele. Vazia quer dizer que não se sabe.
type App = (&'static str, &'static str);

const MAIL: App = ("Mail", "com.apple.mail");
const CALENDARIO: App = ("Calendário", "com.apple.iCal");
/// Um app de outro fabricante, com o nome do Calendário em inglês.
const FALSO: App = ("Calendar", "com.exemplo.calendar");

fn em((app, identidade): App, janela: &str, texto: &str) -> Tela {
    let mut tela = tela(janela, &["Abrir", "Enviar"], texto);
    tela.app = app.into();
    tela.identidade = (!identidade.is_empty()).then(|| identidade.into());
    tela
}

/// O que a ação cita, a identidade informada, o app que ficou na frente e se é ele.
const CITADOS: [(&str, &str, App, bool); 17] = [
    // As duas são conhecidas: só elas decidem.
    ("Calendar", "com.apple.iCal", CALENDARIO, true),
    (
        "Calendário",
        "com.apple.iCal",
        ("Calendar", "com.apple.iCal"),
        true,
    ),
    ("Calendar", "COM.APPLE.ICAL", CALENDARIO, true),
    ("Calendar", "com.apple.iCal", FALSO, false),
    (
        "Calendar",
        "com.apple.iCal",
        ("Calendar", "com.apple.iCal.beta"),
        false,
    ),
    (
        "Calendar",
        "com.apple.iCal.beta",
        ("Calendar", "com.apple.iCal"),
        false,
    ),
    // Um endereço, no navegador ou no app de reunião que o macOS escolhe.
    ("exemplo.com", "app.zen", ("Zen", "app.zen"), true),
    (
        "exemplo.com",
        "app.zen",
        ("Safari", "com.apple.Safari"),
        false,
    ),
    (
        "https://reuniao.exemplo/1",
        "us.zoom",
        ("zoom.us", "us.zoom"),
        true,
    ),
    // Falta uma: só o nome igual por inteiro.
    ("Calendar", "", FALSO, true),
    ("Calendar", "", CALENDARIO, false),
    ("Calendar", "com.apple.iCal", ("Calendar", ""), true),
    ("Calendar", "com.apple.iCal", ("Calendário", ""), false),
    ("Mail", "", ("Proton Mail", "ch.proton"), false),
    ("Agenda Nova", "", ("Agenda", ""), false),
    // O acento conta.
    ("Avô", "", ("Avó", ""), false),
    // Vazia não é igual a vazia.
    ("Calendar", " ", ("Agenda", " "), false),
];

#[tokio::test]
async fn abrir_so_da_certo_no_app_que_o_macos_abriu() {
    for (citado, identidade, frente, e_ele) in CITADOS {
        let caso = format!("{citado} {identidade} {frente:?}");
        let abrir = acao("abrir", &format!(r#"{{"abrir": "{citado}"}}"#));
        let mut cena = cena(&[abrir, fim()]);
        let app = AppAberto {
            identidade: identidade.into(),
            nomes: vec![],
        };
        cena.conducao.identificar(citado, Some(app));
        let notas = em(("Notas", "com.apple.Notes"), "Entrada", "");
        assert_eq!(cena.seguir(&notas).await, "agir: abrir", "{caso}");
        let tela = em(frente, "Dezembro", "");
        assert_eq!(cena.ler(&tela, 100, Nenhuma).await, "esperar", "{caso}");
        let rumo = cena.ler(&tela, 100, Nenhuma).await;
        if e_ele {
            assert_eq!(rumo, "conferir true", "{caso}");
            continue;
        }
        assert_eq!(rumo, "esperar", "{caso}");
        assert_eq!(cena.ler(&tela, 4899, Nenhuma).await, "esperar", "{caso}");
        let rumo = cena.ler(&tela, 1, Nenhuma).await;
        assert_eq!(rumo, "conferir false", "{caso}");
    }
}

/// O app em que a ação foi decidida, o que ficou na frente e se é o mesmo.
const VIZINHOS: [(App, App, bool); 7] = [
    (MAIL, ("Correio", "com.apple.mail"), true),
    (MAIL, ("Mail", "com.exemplo.mail"), false),
    (MAIL, ("Mail", ""), true),
    (("Mail", ""), MAIL, true),
    (("Mail", ""), ("mail ", ""), true),
    (MAIL, ("Correio", ""), false),
    (("Mail", ""), ("Mail Drop", ""), false),
];

/// Nem a decisão nem o sim passam para outro app de mesmo nome.
#[tokio::test]
async fn a_decisao_e_o_sim_so_valem_no_mesmo_app() {
    for (de, frente, mesmo) in VIZINHOS {
        let caso = format!("{de:?} {frente:?}");
        let (de, frente) = (em(de, "Entrada", ""), em(frente, "Entrada", ""));
        for (n, antes, resposta) in [(1, "olhar", Nenhuma), (2, PERGUNTA, Sim)] {
            let mut cena = cena(&[clicar(n), clicar(n)]);
            cena.ler(&de, 100, Nenhuma).await;
            if n == 2 {
                assert_eq!(cena.ler(&de, 100, Nenhuma).await, antes);
            }
            let rumo = cena.ler(&frente, 100, resposta).await;
            let agir = format!("agir: clicar no {n}");
            assert_eq!(rumo, if mesmo { &agir } else { "olhar" }, "{caso}");
            assert_eq!(cena.pedidos(), if mesmo { 1 } else { 2 }, "{caso}");
        }
    }
}

const PERGUNTA: &str = "confirmar: clicar no 2 [risco: isto envia algo]";

/// Um app sem nome e sem identidade não é o mesmo que nenhum, nem que outro igual a ele.
#[tokio::test]
async fn o_app_sem_nome_e_sem_identidade_nao_guarda_a_decisao() {
    let sem = em(("", ""), "Entrada", "");
    let mut cena = cena(&[clicar(1), clicar(1)]);
    assert_eq!(cena.ler(&sem, 100, Nenhuma).await, "olhar");
    assert_eq!(cena.ler(&sem, 100, Nenhuma).await, "olhar");
    assert_eq!(cena.pedidos(), 2);
}

/// A leitura sem identidade herda a da leitura anterior, do mesmo app.
#[tokio::test]
async fn o_sim_nao_passa_para_outro_app_depois_de_uma_leitura_sem_identidade() {
    let mut cena = cena(&[clicar(2), clicar(2)]);
    cena.ler(&em(MAIL, "Entrada", ""), 100, Nenhuma).await;
    let sem = em(("Mail", ""), "Entrada", "");
    assert_eq!(cena.ler(&sem, 100, Nenhuma).await, PERGUNTA);
    let outro = em(("Mail", "com.exemplo.mail"), "Entrada", "");
    assert_eq!(cena.ler(&outro, 100, Sim).await, "olhar");
}

/// A identidade serve para comparar. O modelo e a pessoa só leem o nome.
#[tokio::test]
async fn a_identidade_nao_vai_para_o_modelo_nem_para_o_texto() {
    let mut cena = cena(&[acao("abrir", r#"{"abrir": "Calendar"}"#), clicar(2)]);
    let app = AppAberto {
        identidade: "com.apple.iCal".into(),
        nomes: vec!["Calendário".into()],
    };
    cena.conducao.identificar("Calendar", Some(app));
    cena.seguir(&em(MAIL, "Entrada", "")).await;
    let rumo = cena.seguir(&em(CALENDARIO, "Dezembro", "")).await;
    assert_eq!(rumo, PERGUNTA);
    for (_, conteudo, _) in &*cena.modelo.pedidos.lock().unwrap() {
        assert!(!conteudo.contains("com.apple"), "{conteudo}");
    }
}
