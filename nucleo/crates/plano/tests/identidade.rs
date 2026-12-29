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
const CITADOS: [(&str, &str, App, bool); 21] = [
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
    // Falta a do que abriu: só o nome igual por inteiro.
    ("Calendar", "", FALSO, true),
    ("Calendar", "", CALENDARIO, false),
    // Faltam as duas: o macOS não sabe dizer qual é o app, e o nome igual é tudo o que há.
    ("Calendar", "", ("Calendar", ""), true),
    ("Calendar", " ", ("Calendar", ""), true),
    // Falta a do app da frente: nem o nome igual serve, porque ele pode ser outro.
    ("Calendar", "com.apple.iCal", ("Calendar", ""), false),
    ("Calendar", "com.apple.iCal", ("Calendar", " "), false),
    ("zoom.us", "us.zoom", ("zoom.us", ""), false),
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

/// A decisão não passa para outro app de mesmo nome.
#[tokio::test]
async fn a_decisao_so_vale_no_mesmo_app() {
    for (de, frente, mesmo) in VIZINHOS {
        let caso = format!("{de:?} {frente:?}");
        let mut cena = cena(&[clicar(1), clicar(1)]);
        cena.ler(&em(de, "Entrada", ""), 100, Nenhuma).await;
        let rumo = cena.ler(&em(frente, "Entrada", ""), 100, Nenhuma).await;
        assert_eq!(
            rumo,
            if mesmo { "agir: clicar no 1" } else { "olhar" },
            "{caso}"
        );
        assert_eq!(cena.pedidos(), if mesmo { 1 } else { 2 }, "{caso}");
    }
}

/// Para o sim, o nome não basta: sem a identidade de uma das leituras, sai outra decisão.
#[tokio::test]
async fn o_sim_so_vale_com_a_identidade_das_duas_leituras() {
    for (de, frente, mesmo) in VIZINHOS {
        let caso = format!("{de:?} {frente:?}");
        let (de, frente) = (em(de, "Entrada", ""), em(frente, "Entrada", ""));
        let mut cena = cena(&vec![clicar(2); 3]);
        cena.ler(&de, 100, Nenhuma).await;
        let perguntou = cena.ler(&de, 100, Nenhuma).await;
        let sabia = de.identidade.is_some();
        assert_eq!(perguntou, if sabia { PERGUNTA } else { "olhar" }, "{caso}");
        let rumo = cena.ler(&frente, 100, Sim).await;
        if sabia {
            let vale = mesmo && frente.identidade.is_some();
            assert_eq!(
                rumo,
                if vale { "agir: clicar no 2" } else { "olhar" },
                "{caso}"
            );
        } else {
            // O sim era para nada. A pergunta só sai quando se sabe de quem é o app.
            let sabe = frente.identidade.is_some();
            assert_eq!(rumo, if sabe { PERGUNTA } else { "olhar" }, "{caso}");
        }
    }
}

/// A identidade que chega depois vale, e a leitura velha, sem ela, não a apaga.
#[tokio::test]
async fn a_identidade_que_chega_depois_decide_o_sim() {
    let mut cena = cena(&vec![clicar(2); 2]);
    let sem = em(("Mail", ""), "Entrada", "");
    assert_eq!(cena.ler(&sem, 100, Nenhuma).await, "olhar");
    assert_eq!(
        cena.ler(&em(MAIL, "Entrada", ""), 100, Nenhuma).await,
        PERGUNTA
    );
    let outro = em(("Mail", "com.exemplo.mail"), "Entrada", "");
    assert_eq!(cena.ler(&outro, 100, Sim).await, "olhar");
}

/// Sem nunca saber de quem é o app, a tarefa para em vez de perguntar. A ação livre segue.
#[tokio::test]
async fn sem_a_identidade_a_tarefa_para_antes_da_pergunta() {
    for vazia in [None, Some(" ".to_owned())] {
        let mut sem = em(("Mail", ""), "Entrada", "");
        sem.identidade = vazia;
        let mut cena = cena(&vec![clicar(2); 3]);
        assert_eq!(cena.seguir(&sem).await, PAROU_SEM_O_APP);
        assert_eq!(cena.pedidos(), 3);
        let mut livre = self::cena(&[clicar(1)]);
        assert_eq!(livre.seguir(&sem).await, "agir: clicar no 1");
    }
}

/// Entre a ação e a pergunta aparece um aviso de outro app, e a leitura seguinte vem sem identidade.
#[tokio::test]
async fn um_aviso_de_outro_app_nao_faz_o_sim_valer_so_pelo_nome() {
    let mut cena = cena(&[clicar(1), clicar(2), clicar(2), clicar(2)]);
    assert_eq!(
        cena.seguir(&em(MAIL, "Entrada", "")).await,
        "agir: clicar no 1"
    );
    let mut aviso = tela("Aviso", &["Ok"], "");
    (aviso.app, aviso.identidade) = ("WhatsApp".into(), Some("net.whatsapp".into()));
    assert_eq!(cena.ler(&aviso, 100, Nenhuma).await, "esperar");
    let sem = em(("Mail", ""), "Entrada", "Pronto");
    for _ in 0..4 {
        let rumo = cena.ler(&sem, 100, Nenhuma).await;
        assert!(["esperar", "olhar"].contains(&rumo.as_str()), "{rumo}");
    }
    let outro = em(("Mail", "com.exemplo.mail"), "Entrada", "Pronto");
    assert_ne!(cena.ler(&outro, 100, Sim).await, "agir: clicar no 2");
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

const PAROU_SEM_O_APP: &str = "parar: Parei porque não consegui checar o risco do passo.";

/// Com a pergunta aberta, uma leitura sem identidade não a repete: o sim seguinte seria para ela.
#[tokio::test]
async fn uma_leitura_sem_identidade_desfaz_a_pergunta_aberta() {
    let sem = em(("Mail", ""), "Entrada", "");
    let mail = em(MAIL, "Entrada", "");
    let mut cena = cena(&vec![clicar(2); 3]);
    for vez in 1..=2 {
        assert_eq!(cena.seguir(&mail).await, PERGUNTA);
        assert_eq!(cena.pedidos(), vez);
        assert_eq!(cena.ler(&sem, 100, Nenhuma).await, "olhar");
    }
    // O sim chega com o app conhecido, e a pergunta dele já não existe.
    assert_eq!(cena.ler(&mail, 100, Sim).await, PERGUNTA);
    assert_eq!(cena.ler(&sem, 100, Nenhuma).await, PAROU_SEM_O_APP);
    // O motivo fica, mesmo que a identidade volte depois.
    assert_eq!(cena.ler(&mail, 100, Nenhuma).await, PAROU_SEM_O_APP);
}

/// O sim que chega numa leitura sem identidade se perde, e a tarefa para na terceira vez.
#[tokio::test]
async fn o_sim_sem_a_identidade_se_perde_ate_a_tarefa_parar() {
    let mut cena = cena(&vec![clicar(2); 3]);
    for rumo in ["olhar", "olhar", PAROU_SEM_O_APP] {
        assert_eq!(cena.seguir(&em(MAIL, "Entrada", "")).await, PERGUNTA);
        assert_eq!(cena.sim(&em(("Mail", ""), "Entrada", "")).await, rumo);
    }
}

/// A tela que não para de mudar tem o texto dela, também num app sem identidade.
#[tokio::test]
async fn a_acao_livre_sem_identidade_para_com_o_motivo_de_antes() {
    let mut cena = cena(&vec![clicar(1); 3]);
    let mut rumo = String::new();
    for n in 1..=4 {
        let mut tela = em(("Mail", ""), "Entrada", "");
        tela.elementos[1].nome = format!("Novo {n}");
        rumo = cena.ler(&tela, 100, Nenhuma).await;
    }
    let parou = "parar: Parei porque a tela não para de mudar. Espere ela parar e peça outra vez.";
    assert_eq!(rumo, parou);
    assert!(cena.regras.0.lock().unwrap().is_empty());
}

/// Uma leitura de outro app de mesmo nome não apaga o motivo da pergunta. A que vem sem identidade
/// pode ser de qualquer um dos dois.
#[tokio::test]
async fn outro_app_de_mesmo_nome_nao_tira_a_pergunta() {
    let outro: App = ("Mail", "com.exemplo.mail");
    let sem: App = ("Mail", "");
    for no_meio in [false, true] {
        // A ação já recebeu o sim. Da segunda vez, nenhuma regra de risco pede outro.
        let enviar = acao("enviar", r#"{"clicar": 1}"#);
        let mut cena = cena(&[&[enviar][..], &vec![clicar(1); 5]].concat());
        cena.seguir(&em(MAIL, "Entrada", "")).await;
        assert_eq!(cena.sim(&em(MAIL, "Entrada", "")).await, "agir: enviar");
        for rumo in ["esperar", "olhar"] {
            let pronto = em(MAIL, "Entrada", "Pronto");
            assert_eq!(cena.ler(&pronto, 100, Nenhuma).await, rumo);
        }
        if no_meio {
            cena.ler(&em(outro, "Entrada", "Pronto"), 100, Nenhuma)
                .await;
        }
        let rumo = cena.seguir(&em(sem, "Entrada", "Pronto")).await;
        assert_eq!(rumo, PAROU_SEM_O_APP, "já feita, {no_meio}");

        // A ação não mudou a tela.
        let mut cena = self::cena(&[&[clicar(1)][..], &vec![rolar(); 5]].concat());
        assert_eq!(
            cena.seguir(&em(MAIL, "Entrada", "")).await,
            "agir: clicar no 1"
        );
        while cena.ler(&em(MAIL, "Entrada", ""), 100, Nenhuma).await == "esperar" {}
        if no_meio {
            cena.ler(&em(outro, "Entrada", ""), 100, Nenhuma).await;
        }
        let rumo = cena.seguir(&em(sem, "Entrada", "")).await;
        assert_eq!(rumo, PAROU_SEM_O_APP, "sem efeito, {no_meio}");

        // A ação sem efeito foi feita sem a identidade, e ela aparece depois.
        let antes = if no_meio { 2 } else { 1 };
        let mut cena = self::cena(&[&vec![clicar(1); antes][..], &vec![rolar(); 5]].concat());
        if no_meio {
            cena.ler(&em(outro, "Entrada", ""), 100, Nenhuma).await;
        }
        let rumo = cena.seguir(&em(sem, "Entrada", "")).await;
        assert_eq!(rumo, "agir: clicar no 1");
        while cena.ler(&em(sem, "Entrada", ""), 100, Nenhuma).await == "esperar" {}
        let duvida = "confirmar: descer [sem efeito: clicar no 1]";
        assert_eq!(
            cena.seguir(&em(MAIL, "Entrada", "")).await,
            duvida,
            "{no_meio}"
        );
    }
}

/// O resultado da ação é comparado com a tela como ela veio. Se a identidade guardada fosse a de outro
/// app de mesmo nome, a mesma tela pareceria outra janela, e a ação sem efeito passaria por feita.
#[tokio::test]
async fn outro_app_de_mesmo_nome_nao_faz_a_acao_sem_efeito_passar_por_feita() {
    let sem = em(("Mail", ""), "Entrada", "");
    let mail = em(MAIL, "Entrada", "");
    let outro = em(("Mail", "com.exemplo.mail"), "Entrada", "");
    let mut vazia = mail.clone();
    vazia.elementos.clear();
    for no_meio in [false, true] {
        // A ação livre sai sem a identidade, e o resultado vem com ela, cheio ou vazio.
        for resultado in [&mail, &vazia] {
            let nao_repete = "parar: Tentei de dois jeitos e não consegui avançar. Parei neste passo: clicar no 1.";
            let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
            for (seguinte, rumo) in [(rolar(), pergunta), (clicar(1), nao_repete)] {
                let mut cena = cena(&[&[clicar(1)][..], &vec![seguinte; 5]].concat());
                if no_meio {
                    cena.ler(&outro, 100, Nenhuma).await;
                }
                assert_eq!(cena.seguir(&sem).await, "agir: clicar no 1");
                while cena.ler(resultado, 100, Nenhuma).await == "esperar" {}
                assert!(cena.conducao.provados(&mut igual).is_empty(), "{no_meio}");
                assert_eq!(cena.seguir(&mail).await, rumo, "{no_meio}");
            }
        }
        // A ação recebeu o sim, e o resultado vem sem a identidade.
        let mut cena = cena(&vec![clicar(2); 5]);
        cena.seguir(&mail).await;
        assert_eq!(cena.sim(&mail).await, "agir: clicar no 2");
        if no_meio {
            cena.ler(&outro, 100, Nenhuma).await;
        }
        let parou = cena.seguir(&sem).await;
        assert!(
            parou.starts_with("parar: Fiz isto e não vi o resultado"),
            "{parou}"
        );
    }
}

/// Sem saber que app abre o endereço, a prova é a tela que mudou, e ela também é a que veio.
#[tokio::test]
async fn outro_app_de_mesmo_nome_nao_faz_o_endereco_passar_por_aberto() {
    let mail = em(MAIL, "Entrada", "");
    let outro = em(("Mail", "com.exemplo.mail"), "Entrada", "");
    for no_meio in [false, true] {
        for (intencao, com_sim) in [("ver a página", false), ("enviar", true)] {
            let abrir = acao(intencao, r#"{"abrir": "exemplo.com"}"#);
            let mut cena = cena(&[&[abrir][..], &vec![rolar(); 5]].concat());
            let mut rumo = cena.seguir(&mail).await;
            if com_sim {
                rumo = cena.sim(&mail).await;
            }
            assert_eq!(rumo, format!("agir: {intencao}"));
            if no_meio {
                cena.ler(&outro, 100, Nenhuma).await;
            }
            let sem = em(("Mail", ""), "Entrada", "");
            while cena.ler(&sem, 100, Nenhuma).await == "esperar" {}
            assert!(cena.conducao.provados(&mut igual).is_empty(), "{no_meio}");
            let rumo = cena.seguir(&mail).await;
            let espera = match com_sim {
                true => "parar: Fiz isto e não vi o resultado",
                false => "confirmar: descer [sem efeito: ver a página]",
            };
            assert!(rumo.starts_with(espera), "{no_meio} {rumo}");
        }
    }
}

/// O que a ação abre e com que intenção. "Enviar" pede o sim, e o endereço abre no mesmo app.
const ABERTURAS: [(&str, &str); 4] = [
    ("Mail", "abrir o e-mail"),
    ("Mail", "enviar"),
    ("exemplo.com", "ver a página"),
    ("exemplo.com", "enviar"),
];

/// Uma cena que faz as ações de `antes` e abre o que é `citado`. O macOS diz que ele é do Mail.
fn cena_que_abre(antes: &[String], (citado, intencao): (&str, &str)) -> Cena {
    let abrir = acao(intencao, &format!(r#"{{"abrir": "{citado}"}}"#));
    let mut cena = cena(&[antes, &[abrir], &vec![rolar(); 5]].concat());
    let app = AppAberto {
        identidade: MAIL.1.into(),
        nomes: vec![],
    };
    cena.conducao.identificar(citado, Some(app));
    cena
}

/// Segue até a abertura sair, com o sim se ela pedir.
async fn abrir_em(cena: &mut Cena, tela: &Tela, intencao: &str) {
    let mut rumo = cena.seguir(tela).await;
    if rumo.starts_with("confirmar") {
        rumo = cena.sim(tela).await;
    }
    assert_eq!(rumo, format!("agir: {intencao}"));
}

/// O macOS disse que app ia abrir. Se nenhuma leitura depois da ação diz de quem é a janela, a que se
/// sabia antes não prova nada: o app da frente pode ser outro de mesmo nome.
#[tokio::test]
async fn abrir_so_se_prova_com_a_identidade_lida_depois_da_acao() {
    let outro: App = ("Mail", "com.exemplo.mail");
    let (sem, aviso): (App, App) = (("Mail", ""), ("WhatsApp", "net.whatsapp"));
    // O app antes da ação e nas leituras depois dela, a última até a espera acabar.
    for (antes, leituras, abriu) in [
        (MAIL, &[sem][..], false),
        (sem, &[sem], false),
        (MAIL, &[outro, sem], false),
        (MAIL, &[MAIL, sem], true),
        (sem, &[MAIL, sem], true),
        (MAIL, &[MAIL, outro, sem], false),
        (MAIL, &[MAIL, aviso, sem], true),
        (MAIL, &[aviso, sem], false),
    ] {
        for (citado, intencao) in ABERTURAS {
            // O sim só sai com a identidade lida.
            if intencao == "enviar" && antes == sem {
                continue;
            }
            let caso = format!("{citado} {intencao} {antes:?} {leituras:?}");
            let endereco = citado == "exemplo.com";
            let texto = if endereco { "Página" } else { "" };
            for vazia in [false, true] {
                let mut cena = cena_que_abre(&[], (citado, intencao));
                // A identidade de antes da ação é a que a condução já sabia.
                cena.ler(&em(MAIL, "Entrada", ""), 100, Nenhuma).await;
                abrir_em(&mut cena, &em(antes, "Entrada", ""), intencao).await;
                for (n, app) in leituras.iter().enumerate() {
                    let mut tela = em(*app, "Entrada", texto);
                    // A janela que abre vazia já diz de quem é.
                    if vazia && n + 1 < leituras.len() {
                        tela.elementos.clear();
                    }
                    cena.ler(&tela, 100, Nenhuma).await;
                }
                let fim = em(sem, "Entrada", texto);
                while cena.ler(&fim, 100, Nenhuma).await == "esperar" {}
                let provados = cena.conducao.provados(&mut igual).len();
                assert_eq!(provados, usize::from(abriu), "{caso} {vazia}");
                if !abriu && !endereco {
                    let espera = match intencao {
                        "enviar" => "parar: Fiz isto e não vi o resultado",
                        _ => "confirmar: descer [sem efeito: abrir o e-mail]",
                    };
                    let rumo = cena.seguir(&em(MAIL, "Entrada", "")).await;
                    assert!(rumo.starts_with(espera), "{caso} {vazia} {rumo}");
                }
            }
        }
    }
}

/// A identidade lida depois da ação anterior também é de antes desta.
#[tokio::test]
async fn a_identidade_da_acao_anterior_nao_prova_a_abertura() {
    for (citado, intencao) in ABERTURAS {
        let mut cena = cena_que_abre(&[clicar(1)], (citado, intencao));
        let rumo = cena.seguir(&em(MAIL, "Entrada", "")).await;
        assert_eq!(rumo, "agir: clicar no 1");
        let pronto = em(MAIL, "Entrada", "Pronto");
        while cena.ler(&pronto, 100, Nenhuma).await == "esperar" {}
        abrir_em(&mut cena, &pronto, intencao).await;
        let depois = em(("Mail", ""), "Entrada", "Página");
        while cena.ler(&depois, 100, Nenhuma).await == "esperar" {}
        let provados = cena.conducao.provados(&mut igual).len();
        assert_eq!(provados, 1, "{citado} {intencao}");
    }
}

/// Com as duas identidades conhecidas, são dois apps. O que houve num não vira motivo no outro.
#[tokio::test]
async fn o_que_houve_num_app_nao_passa_para_outro_de_mesmo_nome() {
    let outro: App = ("Mail", "com.exemplo.mail");
    let em_dois = |texto| [em(MAIL, "Entrada", texto), em(outro, "Entrada", texto)];
    // A pergunta traz o que o próprio app mostrou, e não a falha do outro.
    let mut cena = cena(&vec![clicar(2); 5]);
    let [mail, no_outro] = em_dois("");
    cena.seguir(&mail).await;
    cena.sim(&mail).await;
    let enviada = em(MAIL, "Entrada", "Mensagem enviada");
    while cena.ler(&enviada, 100, Nenhuma).await == "esperar" {}
    assert_eq!(cena.seguir(&no_outro).await, PERGUNTA);
    cena.sim(&no_outro).await;
    let sem_rede = em(outro, "Entrada", "Sem rede");
    while cena.ler(&sem_rede, 100, Nenhuma).await == "esperar" {}
    let pergunta = format!("{PERGUNTA} [já feita: clicar no 2 > Mensagem enviada]");
    assert_eq!(cena.seguir(&enviada).await, pergunta);

    // A ação que não mudou um deles sai no outro, a mesma ou uma diferente.
    for seguinte in [clicar(1), rolar()] {
        let mut cena = self::cena(&[&[clicar(1)][..], &vec![seguinte; 2]].concat());
        assert_eq!(cena.seguir(&mail).await, "agir: clicar no 1");
        while cena.ler(&mail, 100, Nenhuma).await == "esperar" {}
        let rumo = cena.seguir(&no_outro).await;
        assert!(rumo.starts_with("agir"), "{rumo}");
    }
}

/// O motivo da parada é o da última vez.
#[tokio::test]
async fn a_parada_diz_o_ultimo_motivo() {
    let mail = |texto| em(MAIL, "Entrada", texto);
    let sem = em(("Mail", ""), "Entrada", "");
    let mut cena = cena(&vec![clicar(2); 3]);
    for _ in 0..2 {
        assert_eq!(cena.seguir(&mail("")).await, PERGUNTA);
        assert_eq!(cena.sim(&sem).await, "olhar");
    }
    assert_eq!(cena.seguir(&mail("")).await, PERGUNTA);
    let parou = "parar: Parei porque a tela não para de mudar. Espere ela parar e peça outra vez.";
    assert_eq!(cena.sim(&mail("outra")).await, parou);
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
