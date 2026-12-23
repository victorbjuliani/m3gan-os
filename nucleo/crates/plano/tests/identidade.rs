//! Qual app está na frente, decidido pela identidade que o macOS dá a ele.

mod comum;

use comum::*;
use plano::{Resposta, Risco, Tela};

use Resposta::{Nenhuma, Opcao, Sim};

/// O app e a identidade dele. Vazia quer dizer que não se sabe.
type App = (&'static str, &'static str);

const MAIL: App = ("Mail", "com.apple.mail");
const CALENDARIO: App = ("Calendário", "com.apple.iCal");
/// Um app de outro fabricante, com o nome do Calendário em inglês.
const FALSO: App = ("Calendar", "com.exemplo.calendar");

fn em((app, identidade): App, janela: &str, texto: &str) -> Tela {
    let mut tela = tela(janela, &["Abrir", "Seguir"], texto);
    tela.app = app.into();
    tela.identidade = (!identidade.is_empty()).then(|| identidade.into());
    tela
}

const ACOES: [&str; 4] = [
    r#"{"clicar": "Abrir"}"#,
    r#"{"escrever": {"alvo": "Abrir", "texto": "oi"}}"#,
    r#"{"apertar": ["enter"]}"#,
    r#"{"rolar": 3}"#,
];
const APARECE: &str = r#"{"aparece": "Pronto"}"#;
const SOME: &str = r#"{"some": "Rascunho"}"#;

/// O passo já foi entregue, a partir de uma janela "Entrada" do app `de`.
async fn depois_de(de: App, acao: &str, efeito: &str, citados: &[(&str, &str)]) -> Cena {
    let seguir = clicar("Seguir", "Fim");
    let outro = passo("outro", r#"{"rolar": 3}"#, r#"{"aparece": "Fim"}"#);
    let planos = vec![
        plano(&[passo("primeiro", acao, efeito), seguir]),
        plano(&[outro]),
    ];
    let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
    for (citado, identidade) in citados {
        cena.tarefa
            .identificar(citado, Some(identidade.to_string()));
    }
    let agir = cena.seguir(&em(de, "Entrada", "Rascunho")).await;
    assert!(agir.starts_with("agir primeiro"), "{agir}");
    cena
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Fim {
    /// Duas leituras iguais provam o efeito.
    Segue,
    /// Duas leituras iguais bastam para largar o plano.
    Larga,
    /// Só larga o plano nos 5 segundos.
    Prazo,
}

use Fim::{Larga, Prazo, Segue};

async fn conferir(mut cena: Cena, tela: &Tela, fim: Fim, caso: &str) {
    assert_eq!(cena.ler(tela, 100, Nenhuma).await, "esperar", "{caso}");
    let volta = cena.ler(tela, 100, Nenhuma).await;
    let esperada = match fim {
        Segue => "agir Seguir em 2",
        Larga => "olhar",
        Prazo => "esperar",
    };
    assert_eq!(volta, esperada, "{caso}");
    if fim == Prazo {
        assert_eq!(cena.ler(tela, 4899, Nenhuma).await, "esperar", "{caso}");
        assert_eq!(cena.ler(tela, 1, Nenhuma).await, "olhar", "{caso}");
    }
}

/// O que o passo cita, a identidade informada, o app que ficou na frente e se é ele.
const CITADOS: [(&str, &str, App, bool); 16] = [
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
    // Vazia não é igual a vazia.
    ("Calendar", " ", ("Agenda", " "), false),
];

#[tokio::test]
async fn abrir_so_da_certo_no_app_que_o_macos_abriu() {
    for (citado, identidade, frente, e_ele) in CITADOS {
        let caso = format!("{citado} {identidade} {frente:?}");
        let acao = format!(r#"{{"abrir": "{citado}"}}"#);
        let fim = if e_ele { Segue } else { Prazo };
        let citados = [(citado, identidade)].map(|(citado, id)| -> (&str, &str) { (citado, id) });
        let com = |efeito| depois_de_citar(MAIL, acao.clone(), efeito, citados);
        conferir(
            com(APARECE).await,
            &em(frente, "Dezembro", "Pronto"),
            fim,
            &caso,
        )
        .await;
        // O título combina, mas é o app que decide.
        let titulo = r#"{"janela": "Dezembro"}"#;
        conferir(com(titulo).await, &em(frente, "Dezembro", ""), fim, &caso).await;
        // A janela nova nunca prova que o texto sumiu.
        conferir(com(SOME).await, &em(frente, "Dezembro", ""), Prazo, &caso).await;
    }
}

async fn depois_de_citar(de: App, acao: String, efeito: &str, citados: [App; 1]) -> Cena {
    depois_de(de, &acao, efeito, &citados).await
}

#[tokio::test]
async fn a_janela_citada_vale_pela_identidade_depois_de_qualquer_acao() {
    for (citado, identidade, frente, e_ele) in CITADOS {
        if citado == "Mail" {
            // É o app de onde o passo sai.
            continue;
        }
        let efeito = format!(r#"{{"janela": "{citado}"}}"#);
        for acao in ACOES.into_iter().chain([r#"{"abrir": "Outra coisa"}"#]) {
            let errado = if acao.contains("abrir") { Prazo } else { Larga };
            // O título repete o que o plano citou, e isso não basta.
            for titulo in ["Dezembro", citado] {
                let caso = format!("{acao} {citado} {identidade} {frente:?} {titulo}");
                let cena = depois_de(MAIL, acao, &efeito, &[(citado, identidade)]).await;
                let fim = if e_ele { Segue } else { errado };
                conferir(cena, &em(frente, titulo, "Rascunho"), fim, &caso).await;
            }
        }
    }
}

/// O app de onde o passo sai, o que ficou na frente e se é o mesmo.
const VIZINHOS: [(App, App, bool); 7] = [
    (MAIL, ("Correio", "com.apple.mail"), true),
    (MAIL, ("Mail", "com.exemplo.mail"), false),
    (MAIL, ("Mail", ""), true),
    (("Mail", ""), MAIL, true),
    (("Mail", ""), ("mail ", ""), true),
    (MAIL, ("Correio", ""), false),
    (("Mail", ""), ("Mail Drop", ""), false),
];

#[tokio::test]
async fn o_mesmo_app_tambem_e_decidido_pela_identidade() {
    for (de, frente, mesmo) in VIZINHOS {
        for acao in ACOES {
            let caso = format!("{acao} {de:?} {frente:?}");
            let fim = if mesmo { Segue } else { Larga };
            let nova = em(frente, "Nova", "Pronto");
            conferir(depois_de(de, acao, APARECE, &[]).await, &nova, fim, &caso).await;
            let janela = r#"{"janela": "Nova"}"#;
            conferir(depois_de(de, acao, janela, &[]).await, &nova, fim, &caso).await;
            // Na janela de antes.
            let antiga = em(frente, "Entrada", "Pronto");
            conferir(depois_de(de, acao, SOME, &[]).await, &antiga, fim, &caso).await;
            // Sem o efeito, só a janela nova do mesmo app ganha o prazo maior.
            let carregando = em(frente, "Nova", "Rascunho");
            let fim = if mesmo { Prazo } else { Larga };
            conferir(
                depois_de(de, acao, APARECE, &[]).await,
                &carregando,
                fim,
                &caso,
            )
            .await;
        }
    }
}

#[tokio::test]
async fn cada_app_de_mesmo_nome_assenta_sozinho() {
    // O passo sai do Mail e espera o "Mail" de outro fabricante. Os dois provam o efeito.
    let outro: App = ("Mail", "com.exemplo.mail");
    let efeito = r#"{"janela": "Mail 2"}"#;
    for [uma, segunda] in [[MAIL, outro], [outro, MAIL]] {
        for acao in ACOES {
            let mut cena = depois_de(MAIL, acao, efeito, &[("Mail 2", outro.1)]).await;
            for app in [uma, segunda] {
                let volta = cena.ler(&em(app, "Mail 2", ""), 100, Nenhuma).await;
                assert_eq!(volta, "esperar", "{acao}");
            }
            let volta = cena.ler(&em(segunda, "Mail 2", ""), 100, Nenhuma).await;
            assert_eq!(volta, "agir Seguir em 2", "{acao}");
        }
    }
}

#[tokio::test]
async fn uma_leitura_sem_identidade_nao_apaga_a_que_ja_se_sabia() {
    let sem = ("Mail", "");
    let outro: App = ("Mail", "com.exemplo.mail");
    for vazia in ["", " "] {
        // O efeito assenta em leituras sem identidade, e o passo seguinte cai em outro app.
        let com = |mut tela: Tela| {
            tela.identidade = tela
                .identidade
                .or(Some(vazia.into()).filter(|id: &String| !id.is_empty()));
            tela
        };
        let passos = [clicar("Abrir", "Pronto"), clicar("Seguir", "Fim")];
        let planos = vec![plano(&passos), plano(&passos[1..])];
        let regras = regras(|_| Ok(Risco::Confirmar("vai enviar".into())));
        let mut cena = cena(modelo(planos, sem_escolha), regras, true);
        cena.seguir(&em(MAIL, "Entrada", "")).await;
        assert_eq!(
            cena.ler(&em(MAIL, "Entrada", ""), 100, Sim).await,
            "agir Abrir em 1"
        );
        let pronta = com(em(sem, "Entrada", "Pronto"));
        let volta = cena.proximo(&pronta, Nenhuma).await;
        assert_eq!(volta, "confirmar Seguir em 2: vai enviar");
        let volta = cena.ler(&em(outro, "Entrada", "Pronto"), 100, Sim).await;
        assert_eq!(volta, "olhar", "{vazia:?}");

        // O plano novo, no mesmo app, também não a apaga.
        let planos = vec![
            plano(&[clicar("Falta", "Fim")]),
            plano(&passos[1..]),
            plano(&passos[1..]),
        ];
        let mut cena = comum::cena(modelo(planos, sem_escolha), comum::regras(livre), true);
        assert_eq!(
            cena.ler(&em(MAIL, "Entrada", ""), 100, Nenhuma).await,
            "olhar"
        );
        assert_eq!(
            cena.ler(&com(em(sem, "Entrada", "")), 100, Nenhuma).await,
            "olhar"
        );
        let volta = cena.ler(&em(outro, "Entrada", ""), 100, Nenhuma).await;
        assert!(volta.starts_with("parar"), "{vazia:?} {volta}");
    }
}

#[tokio::test]
async fn um_aviso_no_meio_da_espera_nao_apaga_a_identidade() {
    let passos = [clicar("Abrir", "Pronto"), clicar("Seguir", "Fim")];
    let planos = vec![plano(&passos), plano(&passos[1..])];
    let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
    assert_eq!(
        cena.seguir(&em(MAIL, "Entrada", "")).await,
        "agir Abrir em 1"
    );
    // O aviso separa a leitura sem identidade da última que a trazia.
    let pronta = em(("Mail", ""), "Entrada", "Pronto");
    for (tela, volta) in [
        (&em(("WhatsApp", "net.whatsapp"), "Aviso", ""), "esperar"),
        (&pronta, "esperar"),
        (&pronta, "agir Seguir em 2"),
        // O passo saiu do Mail, e o efeito aparece no "Mail" de outro fabricante.
        (
            &em(("Mail", "com.exemplo.mail"), "Entrada", "Fim"),
            "esperar",
        ),
        (&em(("Mail", "com.exemplo.mail"), "Entrada", "Fim"), "olhar"),
    ] {
        assert_eq!(cena.ler(tela, 100, Nenhuma).await, volta);
    }
}

#[tokio::test]
async fn a_leitura_sem_identidade_herda_a_mais_recente() {
    // Na espera, o "Mail" de outro fabricante passou para a frente, e o efeito aparece nele.
    let outro: App = ("Mail", "com.exemplo.mail");
    for acao in ACOES {
        let mut cena = depois_de(MAIL, acao, APARECE, &[]).await;
        let volta = cena.ler(&em(outro, "Entrada", ""), 100, Nenhuma).await;
        assert_eq!(volta, "esperar", "{acao}");
        let pronta = em(("Mail", ""), "Nova", "Pronto");
        assert_eq!(cena.ler(&pronta, 100, Nenhuma).await, "esperar", "{acao}");
        assert_eq!(cena.ler(&pronta, 100, Nenhuma).await, "olhar", "{acao}");
    }
}

#[tokio::test]
async fn o_que_ja_esta_em_outro_app_nao_impede_de_abrir_o_certo() {
    // O passo que abre só está pronto antes da hora no app que ele abre.
    let google: App = ("Safari", "com.apple.Safari");
    let citados = [("Calendar", "com.apple.iCal")];
    for (frente, titulo, ja_estava) in [
        (FALSO, "Calendar", false),
        (google, "Google Calendar", false),
        (google, "Dezembro", false),
        (CALENDARIO, "Calendar", true),
        (CALENDARIO, "Dezembro", true),
    ] {
        for efeito in [r#"{"janela": "Calendar"}"#, r#"{"aparece": "Dezembro"}"#] {
            let abrir = passo("abrir", r#"{"abrir": "Calendar"}"#, efeito);
            let planos = vec![plano(std::slice::from_ref(&abrir)); 2];
            let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
            let (citado, identidade) = citados[0];
            cena.tarefa.identificar(citado, Some(identidade.into()));
            let volta = cena.seguir(&em(frente, titulo, "Dezembro")).await;
            let esperada = if ja_estava {
                "parar"
            } else {
                "agir abrir em 0"
            };
            assert!(
                volta.starts_with(esperada),
                "{frente:?} {titulo} {efeito}: {volta}"
            );
        }
    }
}

#[tokio::test]
async fn o_que_ja_estava_na_tela_nao_prova_mesmo_se_a_identidade_chega_depois() {
    let safari: App = ("Safari", "com.apple.Safari");
    let abrir = |citado: &str| format!(r#"{{"abrir": "{citado}"}}"#);
    let janela = |nome: &str| format!(r#"{{"janela": "{nome}"}}"#);
    let mut casos = vec![
        (CALENDARIO, abrir("Calendar"), APARECE.into(), "Calendar"),
        (safari, abrir("exemplo.com"), APARECE.into(), "exemplo.com"),
        (
            safari,
            abrir("exemplo.com"),
            janela("Entrada"),
            "exemplo.com",
        ),
        (
            CALENDARIO,
            abrir("Calendar"),
            janela("Calendar"),
            "Calendar",
        ),
        (
            CALENDARIO,
            abrir("Outra coisa"),
            janela("Calendar"),
            "Calendar",
        ),
    ];
    for acao in ACOES {
        casos.push((CALENDARIO, acao.into(), janela("Calendar"), "Calendar"));
    }
    // Nada muda na tela, e só depois do passo se sabe de quem é o app: por quem chama, pela
    // leitura ou pelos dois.
    let atrasos = [(true, false), (false, true), (true, true)];
    let com_atraso = |caso| atrasos.map(|atraso| (caso, atraso));
    for ((frente, acao, efeito, citado), (citar, ler)) in casos.iter().flat_map(com_atraso) {
        let caso = format!("{frente:?} {acao} {efeito} {citar} {ler}");
        let passos = [passo("primeiro", acao, efeito), clicar("Seguir", "Fim")];
        let outro = passo("outro", r#"{"rolar": 3}"#, r#"{"aparece": "Fim"}"#);
        let planos = vec![plano(&passos), plano(&[outro])];
        let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
        let parada = em(*frente, "Entrada", "Pronto");
        let antes = if ler {
            em((frente.0, ""), "Entrada", "Pronto")
        } else {
            parada.clone()
        };
        if !citar {
            cena.tarefa.identificar(citado, Some(frente.1.into()));
        }
        let agir = cena.seguir(&antes).await;
        assert!(agir.starts_with("agir primeiro"), "{caso}: {agir}");
        cena.tarefa.identificar(citado, Some(frente.1.into()));
        assert_eq!(cena.seguir(&parada).await, "agir outro em 0", "{caso}");
        assert_eq!(cena.planos(), 2, "{caso}");
    }
}

#[tokio::test]
async fn o_que_mudou_entre_o_plano_e_o_passo_nao_conta_como_ja_visto() {
    let no_texto = |texto: &str| em(MAIL, "Entrada", texto);
    let num_elemento = |nome: &str| {
        let mut tela = tela("Entrada", &["Abrir", "Seguir", nome], "");
        (tela.app, tela.identidade) = (MAIL.0.into(), Some(MAIL.1.into()));
        tela
    };
    let onde: [&dyn Fn(&str) -> Tela; 2] = [&no_texto, &num_elemento];
    let aparece = (APARECE, "Pronto", "Nada");
    let mut casos = vec![(r#"{"abrir": "Mail"}"#, aparece)];
    for acao in ACOES {
        casos.extend([(acao, aparece), (acao, (SOME, "Nada", "Rascunho"))]);
    }
    for (acao, (efeito, com, sem)) in casos {
        for (n, com_o_nome) in onde.iter().enumerate() {
            let caso = format!("{acao} {efeito} {n}");
            let planos = vec![plano(&[
                passo("primeiro", acao, efeito),
                clicar("Seguir", "Fim"),
            ])];
            let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
            // O efeito estava na tela do plano, sumiu antes do passo e voltou por causa dele.
            let volta = cena.ler(&com_o_nome(com), 100, Nenhuma).await;
            assert_eq!(volta, "olhar", "{caso}");
            let agir = cena.ler(&com_o_nome(sem), 100, Nenhuma).await;
            assert!(agir.starts_with("agir primeiro"), "{caso}: {agir}");
            conferir(cena, &com_o_nome(com), Segue, &caso).await;
        }
    }
}

#[tokio::test]
async fn o_que_muda_na_tela_prova_com_a_identidade_que_chega_depois() {
    for (de, acao, efeito) in [
        (CALENDARIO, r#"{"abrir": "Calendar"}"#, APARECE),
        (MAIL, r#"{"abrir": "Calendar"}"#, APARECE),
        (
            MAIL,
            r#"{"abrir": "Calendar"}"#,
            r#"{"janela": "Calendar"}"#,
        ),
        (MAIL, r#"{"clicar": "Abrir"}"#, r#"{"janela": "Calendar"}"#),
    ] {
        let mut cena = depois_de(de, acao, efeito, &[]).await;
        cena.tarefa
            .identificar("Calendar", Some(CALENDARIO.1.into()));
        conferir(cena, &em(CALENDARIO, "Entrada", "Pronto"), Segue, efeito).await;
    }
}

#[tokio::test]
async fn numa_lista_vazia_o_texto_que_falta_nao_serve_de_efeito() {
    let some = passo("teclar", r#"{"apertar": ["enter"]}"#, SOME);
    let planos = vec![plano(std::slice::from_ref(&some)); 2];
    let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
    let mut vazia = em(MAIL, "Entrada", "");
    vazia.elementos.clear();
    let volta = cena.seguir(&vazia).await;
    assert!(volta.starts_with("parar"), "{volta}");
}

#[tokio::test]
async fn o_citado_e_o_mesmo_em_qualquer_caixa() {
    for (citado, no_passo) in [("Calendar", " calendar "), (" CALENDAR ", "Calendar")] {
        let acao = format!(r#"{{"abrir": "{no_passo}"}}"#);
        for (frente, fim) in [(CALENDARIO, Segue), (FALSO, Prazo)] {
            let cena = depois_de(MAIL, &acao, APARECE, &[(citado, "com.apple.iCal")]).await;
            conferir(cena, &em(frente, "Dezembro", "Pronto"), fim, no_passo).await;
        }
    }
}

#[tokio::test]
async fn a_conta_de_leituras_nao_passa_de_um_app_a_outro_por_uma_sem_identidade() {
    // O passo sai de um app sem identidade, então os dois "Mail" servem pelo nome.
    let sem = ("Mail", "");
    let outro: App = ("Mail", "com.exemplo.mail");
    for acao in ACOES {
        let mut cena = depois_de(sem, acao, APARECE, &[]).await;
        for (n, app) in [MAIL, sem, outro].into_iter().enumerate() {
            let mut tela = em(app, "Entrada", "Pronto");
            tela.elementos[0].nome = format!("Quadro {n}");
            assert_eq!(cena.ler(&tela, 100, Nenhuma).await, "esperar", "{acao} {n}");
        }
    }
}

#[tokio::test]
async fn o_titulo_citado_vale_na_janela_do_proprio_app() {
    // "Calendar" também é o nome de um app, mas a janela é uma página do Safari.
    let safari: App = ("Safari", "com.apple.Safari");
    let efeito = r#"{"janela": "Calendar"}"#;
    for acao in ACOES {
        for (titulo, fim) in [
            ("Calendar: dezembro", Segue),
            ("meu calendar", Segue),
            ("Calendars", Prazo),
        ] {
            let citados = [("Calendar", "com.apple.iCal")];
            let cena = depois_de(safari, acao, efeito, &citados).await;
            conferir(cena, &em(safari, titulo, ""), fim, acao).await;
        }
    }
}

#[tokio::test]
async fn o_sim_nao_passa_para_outro_app_de_mesmo_nome() {
    let sem = |(nome, _): App| (nome, "");
    let outro: App = ("Mail", "com.exemplo.mail");
    // Onde o plano foi feito, a tela da pergunta, a do sim e se ele vale.
    for (plano_em, pergunta, sim, vale) in [
        (MAIL, MAIL, MAIL, true),
        (MAIL, MAIL, ("Correio", "com.apple.mail"), true),
        (MAIL, MAIL, sem(MAIL), true),
        (MAIL, MAIL, outro, false),
        (MAIL, sem(MAIL), outro, false),
        (sem(MAIL), MAIL, outro, false),
        (("Mail", " "), MAIL, outro, false),
        (sem(MAIL), sem(MAIL), sem(MAIL), true),
    ] {
        let planos = vec![plano(&[clicar("Seguir", "Fim")]); 2];
        let regras = regras(|_| Ok(Risco::Confirmar("vai enviar".into())));
        let mut cena = cena(modelo(planos, sem_escolha), regras, true);
        let em = |app| em(app, "Entrada", "");
        assert_eq!(cena.ler(&em(plano_em), 100, Nenhuma).await, "olhar");
        let volta = cena.ler(&em(pergunta), 100, Nenhuma).await;
        assert_eq!(volta, "confirmar Seguir em 2: vai enviar");
        let volta = cena.ler(&em(sim), 100, Sim).await;
        let esperada = if vale { "agir Seguir em 2" } else { "olhar" };
        assert_eq!(volta, esperada, "{plano_em:?} {pergunta:?} {sim:?}");
    }
}

#[tokio::test]
async fn a_escolha_da_pessoa_nao_passa_para_outro_app_de_mesmo_nome() {
    let planos = vec![plano(&[clicar("Excluir", "Fim")]); 2];
    let mut cena = cena(modelo(planos, |_| opcao(None, 1.0)), regras(livre), true);
    let em = |identidade: &str| {
        let mut tela = tela("Entrada", &["Excluir | Ana", "Excluir | Bia"], "");
        tela.identidade = Some(identidade.into()).filter(|id: &String| !id.is_empty());
        tela
    };
    assert_eq!(cena.seguir(&em("")).await, "perguntar 1 2");
    assert_eq!(cena.ler(&em("um"), 100, Nenhuma).await, "perguntar 1 2");
    assert_eq!(cena.ler(&em("outro"), 100, Opcao(1)).await, "olhar");
    assert!(cena.regras.vistos.lock().unwrap().is_empty());
}

#[tokio::test]
async fn app_sem_nome_e_sem_identidade_nao_e_o_mesmo_que_nenhum() {
    let planos = || vec![plano(&[clicar("Seguir", "Fim")]); 2];
    let mut sem_nada = cena(modelo(planos(), sem_escolha), regras(livre), true);
    let volta = sem_nada.seguir(&em((" ", ""), "Entrada", "")).await;
    assert!(volta.starts_with("parar"), "{volta}");
    assert!(sem_nada.regras.vistos.lock().unwrap().is_empty());
    // Só com a identidade, dá para saber.
    let mut sem_nome = cena(modelo(planos(), sem_escolha), regras(livre), true);
    let volta = sem_nome
        .seguir(&em(("", "com.apple.mail"), "Entrada", ""))
        .await;
    assert_eq!(volta, "agir Seguir em 2");
}

#[tokio::test]
async fn um_app_falso_na_frente_nao_impede_de_abrir_o_certo() {
    // O efeito já estaria na tela se bastasse o nome.
    let abrir = passo(
        "abrir",
        r#"{"abrir": "Calendar"}"#,
        r#"{"janela": "Calendar"}"#,
    );
    let do_calendario = ("Calendar", "com.apple.iCal");
    for (frente, sabe, volta) in [
        (FALSO, true, "agir abrir em 0"),
        (CALENDARIO, true, "parar"),
        (FALSO, false, "parar"),
        (CALENDARIO, false, "agir abrir em 0"),
    ] {
        let planos = vec![plano(std::slice::from_ref(&abrir)); 2];
        let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
        let (citado, identidade) = do_calendario;
        cena.tarefa.identificar(citado, Some("com.errado".into()));
        cena.tarefa
            .identificar(citado, sabe.then(|| identidade.into()));
        let feita = cena.seguir(&em(frente, "Dezembro", "")).await;
        assert!(feita.starts_with(volta), "{frente:?} {sabe}: {feita}");
    }
}

#[tokio::test]
async fn a_identidade_nao_vai_para_o_modelo_nem_para_o_texto() {
    let passos = [clicar("Abrir", "Pronto"), clicar("Excluir", "Fim")];
    let modelo = modelo(
        vec![plano(&passos), plano(&passos), plano(&[]), plano(&[])],
        |_| opcao(None, 1.0),
    );
    let mut cena = cena(modelo, regras(livre), true);
    cena.tarefa
        .identificar("Mail", Some("com.apple.mail".into()));
    let mut depois = tela("Nova", &["Excluir | Ana", "Excluir | Bia"], "Pronto");
    depois.identidade = Some("com.apple.mail".into());
    let mut voltas = cena.seguir(&em(MAIL, "Entrada", "")).await;
    // O primeiro clique não dá certo, e o plano seguinte conta isso ao modelo.
    voltas += &cena.seguir(&em(MAIL, "Entrada", "")).await;
    assert!(
        cena.modelo.pedidos.lock().unwrap()[1]
            .1
            .contains("sem prova")
    );
    voltas += &cena.seguir(&depois).await;
    depois.janela = "Outra".into();
    voltas += &cena.seguir(&depois).await;
    assert!(
        voltas.contains("perguntar") && voltas.contains("parar"),
        "{voltas}"
    );
    let pedidos = cena.modelo.pedidos.lock().unwrap();
    let perguntas = cena.modelo.perguntas.lock().unwrap();
    assert!(!pedidos.is_empty() && !perguntas.is_empty());
    let mut textos = vec![voltas];
    textos.extend(
        pedidos
            .iter()
            .flat_map(|(um, dois, _)| [um.clone(), dois.clone()]),
    );
    textos.extend(
        perguntas
            .iter()
            .flat_map(|(um, dois, _)| [um.clone(), dois.clone()]),
    );
    textos.extend(perguntas.iter().flat_map(|(_, _, opcoes)| opcoes.clone()));
    for texto in textos {
        assert!(!texto.contains("com.apple"), "{texto}");
    }
}
