//! O efeito numa janela que não é a do passo, com janelas e horários inventados.

mod comum;

use comum::*;
use plano::{Resposta, Risco, Tela};

use Resposta::{Nenhuma, Sim};

fn em(app: &str, janela: &str, nomes: &[&str], texto: &str) -> Tela {
    let mut tela = tela(janela, nomes, texto);
    tela.app = app.into();
    tela
}

/// Onde o passo começa.
fn entrada() -> Tela {
    em("Mail", "Entrada", &["Abrir", "Seguir"], "Rascunho")
}

const APARECE: &str = r#"{"aparece": "Pronto"}"#;
const SOME: &str = r#"{"some": "Rascunho"}"#;
const JANELA: &str = r#"{"janela": "Nova"}"#;

const ACOES: [&str; 4] = [
    r#"{"clicar": "Abrir"}"#,
    r#"{"escrever": {"alvo": "Abrir", "texto": "oi"}}"#,
    r#"{"apertar": ["enter"]}"#,
    r#"{"rolar": 3}"#,
];

async fn depois_de(acao: &str, efeito: &str) -> Cena {
    let seguir = clicar("Seguir", "Fim");
    let outro = passo("outro", r#"{"rolar": 3}"#, r#"{"aparece": "Fim"}"#);
    let planos = vec![
        plano(&[passo("primeiro", acao, efeito), seguir]),
        plano(&[outro]),
    ];
    let mut cena = cena(modelo(planos, sem_escolha), regras(livre), true);
    let agir = cena.seguir(&entrada()).await;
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

/// Lê a mesma tela até a tarefa decidir.
async fn conferir(acao: &str, efeito: &str, tela: &Tela, fim: Fim) {
    let caso = format!(
        "{acao} {efeito} {} {} {}",
        tela.app, tela.janela, tela.texto
    );
    let mut cena = depois_de(acao, efeito).await;
    assert_eq!(cena.ler(tela, 100, Nenhuma).await, "esperar", "{caso}");
    let volta = cena.ler(tela, 100, Nenhuma).await;
    let esperada = match fim {
        Fim::Segue => "agir Seguir em 2",
        Fim::Larga => "olhar",
        Fim::Prazo => "esperar",
    };
    assert_eq!(volta, esperada, "{caso}");
    if fim == Fim::Prazo {
        assert_eq!(cena.ler(tela, 4899, Nenhuma).await, "esperar", "{caso}");
        assert_eq!(cena.ler(tela, 1, Nenhuma).await, "olhar", "{caso}");
    }
    assert_eq!(
        cena.planos(),
        if fim == Fim::Segue { 1 } else { 2 },
        "{caso}"
    );
}

#[tokio::test]
async fn depois_de_agir_no_app_so_ele_prova_o_efeito() {
    use Fim::{Larga, Prazo, Segue};
    let botoes = ["Abrir", "Seguir"];
    for acao in ACOES {
        // Uma janela nova com tudo o que cada efeito pede: o texto novo, sem o antigo, e o título.
        for (app, aparece, some, janela) in [
            ("Mail", Segue, Prazo, Segue),
            ("WhatsApp", Larga, Larga, Larga),
            ("Mail Drop", Larga, Larga, Larga),
        ] {
            let nova = em(app, "Nova", &botoes, "Pronto");
            conferir(acao, APARECE, &nova, aparece).await;
            conferir(acao, SOME, &nova, some).await;
            conferir(acao, JANELA, &nova, janela).await;
        }
        // Do mesmo app, mas ainda sem o efeito: pode estar carregando.
        let carregando = em("Mail", "Carregando", &botoes, "Rascunho");
        for efeito in [APARECE, SOME, JANELA] {
            conferir(acao, efeito, &carregando, Prazo).await;
        }
        // O mesmo título em outro app é outra janela.
        let homonima = em("WhatsApp", "Entrada", &botoes, "Pronto");
        for efeito in [APARECE, SOME] {
            conferir(acao, efeito, &homonima, Larga).await;
        }
        // O plano deu o nome do outro app.
        let pedido = em("Nova Agenda", "Hoje", &botoes, "Rascunho");
        conferir(acao, JANELA, &pedido, Segue).await;
    }
}

#[tokio::test]
async fn depois_de_abrir_so_o_app_pedido_prova_o_efeito() {
    use Fim::{Prazo, Segue};
    let botoes = ["Abrir", "Seguir"];
    for (pedido, app, aparece) in [
        ("Excel", "Microsoft Excel", Segue),
        ("microsoft excel", "Microsoft Excel", Segue),
        ("Excel", "WhatsApp", Prazo),
        ("Excel", "Mail", Prazo),
        // Pode ser o mesmo app em outra língua, mas não dá para saber.
        ("Calculadora", "Calculator", Prazo),
        ("https://exemplo.com/a", "Safari", Segue),
        ("exemplo.com", "Google Chrome", Segue),
        ("exemplo.com", "Firefox", Segue),
        ("exemplo.com", "WhatsApp", Prazo),
        ("exemplo.com", "Mail", Prazo),
        ("Safari", "Google Chrome", Prazo),
        // Nem todo nome com ponto ou espaço é um endereço.
        ("Dr. Agenda", "Dr. Agenda", Segue),
        ("Dr. Agenda", "Safari", Prazo),
        // Um app com ponto no nome também pode ser um site.
        ("zoom.us", "zoom.us", Segue),
        ("zoom.us", "Safari", Segue),
        ("zoom.us", "WhatsApp", Prazo),
    ] {
        let acao = format!(r#"{{"abrir": "{pedido}"}}"#);
        let nova = em(app, "Nova", &botoes, "Pronto");
        conferir(&acao, APARECE, &nova, aparece).await;
        conferir(&acao, SOME, &nova, Prazo).await;
        // O título combina, mas o app também precisa ser o certo.
        conferir(&acao, JANELA, &nova, aparece).await;
        // O plano deu o nome do app na janela que espera.
        let pelo_nome = em("Nova Agenda", "Hoje", &botoes, "Pronto");
        conferir(&acao, JANELA, &pelo_nome, Segue).await;
        // Na janela de antes, só vale se ela já era do app pedido.
        let antiga = em("Mail", "Entrada", &botoes, "Pronto");
        conferir(&acao, APARECE, &antiga, Prazo).await;
        conferir(&acao, SOME, &antiga, Segue).await;
    }
    let antiga = em("Mail", "Entrada", &botoes, "Pronto");
    conferir(r#"{"abrir": "Mail"}"#, APARECE, &antiga, Segue).await;
}

#[tokio::test]
async fn todo_navegador_conhecido_prova_que_o_endereco_abriu() {
    for app in [
        "Arc",
        "Brave Browser",
        "ChatGPT Atlas",
        "Chromium",
        "Comet",
        "Firefox",
        "Google Chrome",
        "Microsoft Edge",
        "Opera",
        "Safari",
        "Vivaldi",
    ] {
        let nova = em(app, "Nova", &["Abrir", "Seguir"], "Pronto");
        conferir(r#"{"abrir": "exemplo.com"}"#, APARECE, &nova, Fim::Segue).await;
    }
}

/// A página de um navegador, com um título para cada uma.
fn pagina(n: usize) -> Tela {
    let link = format!("Página {}", n + 1);
    let titulo = format!("Título {n}");
    em("Safari", &titulo, &["Voltar", &link], &format!("Texto{n}"))
}

#[tokio::test]
async fn um_link_por_pagina_chega_ao_fim_com_um_plano() {
    let passos: Vec<_> = (1..=6)
        .map(|n| clicar(&format!("Página {n}"), &format!("Texto{n}")))
        .collect();
    let mut cena = cena(
        modelo(vec![plano(&passos)], sem_escolha),
        regras(livre),
        true,
    );
    cena.ler(&pagina(0), 100, Nenhuma).await;
    for n in 0..6 {
        let agir = format!("agir Página {} em 2", n + 1);
        assert_eq!(cena.ler(&pagina(n), 100, Nenhuma).await, agir);
        // A página antiga, a nova carregando e a nova pronta.
        let mut carregando = pagina(n + 1);
        carregando.texto = "Carregando".into();
        for tela in [pagina(n), carregando.clone(), carregando, pagina(n + 1)] {
            assert_eq!(cena.ler(&tela, 400, Nenhuma).await, "esperar");
        }
    }
    assert_eq!(cena.ler(&pagina(6), 100, Nenhuma).await, "conferir");
    assert_eq!(cena.planos(), 1);
}

#[tokio::test]
async fn o_exemplo_das_instrucoes_vale_com_a_mensagem_em_janela_separada() {
    let escrever = passo(
        "escrever o nome",
        r#"{"escrever": {"alvo": "Para", "texto": "Marina"}}"#,
        r#"{"aparece": "Marina"}"#,
    );
    let passos = [clicar("Nova mensagem", "Para"), escrever];
    let mut cena = cena(
        modelo(vec![plano(&passos)], sem_escolha),
        regras(livre),
        true,
    );
    let caixa = em("Mail", "Entrada", &["Nova mensagem"], "");
    assert_eq!(cena.seguir(&caixa).await, "agir Nova mensagem em 1");
    let mensagem = em("Mail", "Sem assunto", &["Enviar", "Para"], "");
    assert_eq!(
        cena.proximo(&mensagem, Nenhuma).await,
        "agir escrever o nome em 2"
    );
}

#[tokio::test]
async fn o_app_que_abre_com_tela_de_carregamento_nao_perde_o_plano() {
    let mut cena = depois_de(r#"{"abrir": "Excel"}"#, APARECE).await;
    let abrindo = em("Microsoft Excel", "Abrindo", &["Cancelar"], "");
    let vazia = em("Microsoft Excel", "", &[], "");
    for tela in [&vazia, &vazia, &abrindo, &abrindo, &abrindo] {
        assert_eq!(cena.ler(tela, 600, Nenhuma).await, "esperar");
    }
    let pronta = em("Microsoft Excel", "Pasta1", &["Abrir", "Seguir"], "Pronto");
    assert_eq!(cena.ler(&pronta, 600, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&pronta, 600, Nenhuma).await, "agir Seguir em 2");
}

#[tokio::test]
async fn a_janela_nova_nao_estica_a_espera_sem_fim() {
    // Aparece no fim do prazo curto: os 5 segundos contam da primeira leitura.
    let nova = em("Mail", "Nova", &["Seguir"], "");
    let mut cena = depois_de(ACOES[0], APARECE).await;
    for (tela, depois, volta) in [
        (&entrada(), 100, "esperar"),
        (&nova, 1400, "esperar"),
        (&nova, 3599, "esperar"),
        (&nova, 1, "olhar"),
    ] {
        assert_eq!(cena.ler(tela, depois, Nenhuma).await, volta);
    }
    // Mudando sem parar: o prazo é renovado uma vez só.
    let mut cena = depois_de(ACOES[0], APARECE).await;
    let mut leituras = 0;
    loop {
        leituras += 1;
        let quadro = em("Mail", "Nova", &["Seguir"], &leituras.to_string());
        let volta = cena.ler(&quadro, 1000, Nenhuma).await;
        if volta == "olhar" {
            break;
        }
        assert_eq!(volta, "esperar");
        assert!(leituras < 50, "a espera não termina");
    }
    assert_eq!(leituras, 11);
}

#[tokio::test]
async fn janela_de_outro_app_nao_estica_o_prazo() {
    for acao in ACOES {
        for efeito in [APARECE, SOME, JANELA] {
            // Um aviso que passa e some, ou uma janela de outro app que nunca se monta.
            let aviso = em("WhatsApp", "Aviso", &["Ok"], "");
            let vazia = em("WhatsApp", "Aviso", &[], "");
            for telas in [[&aviso, &entrada(), &entrada()], [&vazia; 3]] {
                let mut cena = depois_de(acao, efeito).await;
                for (tela, depois, volta) in [
                    (telas[0], 100, "esperar"),
                    (telas[1], 1499, "esperar"),
                    (telas[2], 1, "olhar"),
                ] {
                    let feita = cena.ler(tela, depois, Nenhuma).await;
                    assert_eq!(feita, volta, "{acao} {efeito}");
                }
            }
        }
    }
}

const ABRIR: &str = r#"{"abrir": "Mail"}"#;

/// O app e o título de uma janela.
type Janela = (&'static str, &'static str);

/// Toda ação, com um efeito e duas janelas que o provam. Cada troca vale nos dois sentidos.
fn trocas() -> Vec<(&'static str, &'static str, [Janela; 2])> {
    let mut trocas = Vec::new();
    for acao in ACOES.into_iter().chain([ABRIR]) {
        for (efeito, janelas) in [
            // Muda só o título, dentro do mesmo app. Um pode conter o outro.
            (APARECE, [("Mail", "Uma"), ("Mail", "Outra")]),
            (APARECE, [("Mail", "Nova"), ("Mail", "Nova antiga")]),
            (JANELA, [("Mail", "Nova 1"), ("Mail", "Nova 2")]),
            (JANELA, [("Mail", "Nova"), ("Mail", "Nova antiga")]),
            // Muda só o app. O plano deu um nome que serve aos dois.
            (JANELA, [("Nova Agenda", "Hoje"), ("Nova Loja", "Hoje")]),
            (JANELA, [("Nova", "Hoje"), ("Nova Loja", "Hoje")]),
            // Mudam os dois.
            (JANELA, [("Mail", "Nova"), ("Nova Loja", "Hoje")]),
        ] {
            trocas.push((acao, efeito, janelas));
        }
    }
    // Abrir também troca de app com o efeito `aparece`.
    let abrir = r#"{"abrir": "zoom.us"}"#;
    for janelas in [
        [("Safari", "Hoje"), ("zoom.us", "Hoje")],
        [("zoom.us", "Hoje"), ("zoom.us beta", "Hoje")],
        [("Safari", "Zoom"), ("zoom.us", "Hoje")],
    ] {
        trocas.push((abrir, APARECE, janelas));
    }
    let voltas = trocas.clone().into_iter();
    trocas.extend(voltas.map(|(acao, efeito, [uma, outra])| (acao, efeito, [outra, uma])));
    trocas
}

#[tokio::test]
async fn cada_janela_assenta_sozinha() {
    // As duas janelas mostram o efeito, e a conta de leituras não passa de uma para a outra.
    for (acao, efeito, [antiga, nova]) in trocas() {
        let quadro = |(app, janela), n: usize| {
            em(
                app,
                janela,
                &["Abrir", "Seguir", &format!("Quadro {n}")],
                "Pronto",
            )
        };
        for leituras in [
            // Duas na antiga, com a lista mudando, e a terceira na nova.
            vec![
                quadro(antiga, 1),
                quadro(antiga, 2),
                quadro(nova, 3),
                quadro(nova, 4),
            ],
            // A mesma lista nas duas.
            vec![quadro(antiga, 1), quadro(nova, 1)],
        ] {
            let mut cena = depois_de(acao, efeito).await;
            let caso = format!("{acao} {efeito} {antiga:?} {nova:?}");
            for tela in &leituras {
                assert_eq!(cena.ler(tela, 100, Nenhuma).await, "esperar", "{caso}");
            }
            let ultima = leituras.last().unwrap();
            let volta = cena.ler(ultima, 100, Nenhuma).await;
            assert_eq!(volta, "agir Seguir em 2", "{caso}");
        }
    }
}

#[tokio::test]
async fn janela_nova_pela_metade_nao_esconde_o_nome_repetido() {
    for acao in [ACOES[0], ABRIR] {
        let passos = [passo("primeiro", acao, APARECE), clicar("Excluir", "Fim")];
        let modelo = modelo(vec![plano(&passos)], |_| opcao(None, 0.1));
        let mut cena = cena(modelo, regras(livre), true);
        cena.seguir(&entrada()).await;
        let antiga = |n: usize| {
            em(
                "Mail",
                "Entrada",
                &["Abrir", &format!("Quadro {n}")],
                "Pronto",
            )
        };
        let metade = em("Mail", "Nova", &["Excluir | Ana"], "Pronto");
        let inteira = em(
            "Mail",
            "Nova",
            &["Excluir | Ana", "Excluir | Bia"],
            "Pronto",
        );
        for tela in [&antiga(1), &antiga(2), &metade, &inteira] {
            assert_eq!(cena.ler(tela, 100, Nenhuma).await, "esperar", "{acao}");
        }
        assert_eq!(
            cena.ler(&inteira, 100, Nenhuma).await,
            "perguntar 1 2",
            "{acao}"
        );
        assert_eq!(cena.planos(), 1);
    }
}

#[tokio::test]
async fn pagina_em_branco_e_aviso_do_proprio_app_dao_o_prazo_de_abrir() {
    let botoes = ["Abrir", "Seguir"];
    for acao in ACOES {
        for efeito in [APARECE, SOME, JANELA] {
            // A janela nova ainda sem elementos, ou um aviso rápido que já fechou.
            let branca = em("Mail", "Carregando", &[], "");
            let aviso = em("Mail", "Aviso", &["Ok"], "Rascunho");
            for telas in [[&branca; 2], [&aviso, &entrada()]] {
                let mut cena = depois_de(acao, efeito).await;
                assert_eq!(cena.ler(telas[0], 100, Nenhuma).await, "esperar");
                let volta = cena.ler(telas[1], 4899, Nenhuma).await;
                assert_eq!(volta, "esperar", "{acao} {efeito}");
            }
        }
        // A página mostra o efeito depois do prazo curto.
        let mut cena = depois_de(acao, APARECE).await;
        let branca = em("Mail", "Carregando", &[], "");
        let pronta = em("Mail", "Nova", &botoes, "Pronto");
        for (tela, volta) in [
            (&branca, "esperar"),
            (&branca, "esperar"),
            (&pronta, "esperar"),
            (&pronta, "agir Seguir em 2"),
        ] {
            assert_eq!(cena.ler(tela, 1600, Nenhuma).await, volta, "{acao}");
        }
    }
}

#[tokio::test]
async fn o_prazo_de_abrir_nunca_encurta_a_espera() {
    let mut configuracao = configuracao(true, r#"{"m": 0.9}"#);
    configuracao.prazos.acao = 3000;
    configuracao.prazos.abrir = 1000;
    let planos = vec![plano(&[clicar("Abrir", "Pronto")]); 2];
    let mut cena = cena_com(modelo(planos, sem_escolha), regras(livre), configuracao);
    cena.seguir(&entrada()).await;
    let nova = em("Mail", "Nova", &["Seguir"], "");
    assert_eq!(cena.ler(&nova, 100, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&nova, 2999, Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&nova, 1, Nenhuma).await, "olhar");
}

#[tokio::test]
async fn cada_janela_pede_o_proprio_sim() {
    let passos = [clicar("Página 1", "Texto1"), clicar("Página 2", "Texto2")];
    let planos = vec![plano(&passos), plano(&passos[1..])];
    let regras = regras(|_| Ok(Risco::Confirmar("vai sair".into())));
    let mut cena = cena(modelo(planos, sem_escolha), regras, true);
    assert_eq!(
        cena.seguir(&pagina(0)).await,
        "confirmar Página 1 em 2: vai sair"
    );
    assert_eq!(cena.ler(&pagina(0), 100, Sim).await, "agir Página 1 em 2");
    // Um sim adiantado, enquanto a página nova assenta, não vale para o passo seguinte.
    assert_eq!(cena.ler(&pagina(1), 100, Sim).await, "esperar");
    let pergunta = "confirmar Página 2 em 2: vai sair";
    assert_eq!(cena.ler(&pagina(1), 100, Sim).await, pergunta);
    // A janela mudou entre a pergunta e o sim, dentro do mesmo app.
    let mut outra = pagina(1);
    outra.janela = "Título X".into();
    assert_eq!(cena.ler(&outra, 100, Sim).await, "olhar");
    assert_eq!(cena.ler(&outra, 100, Nenhuma).await, pergunta);
    assert_eq!(cena.ler(&outra, 100, Sim).await, "agir Página 2 em 2");
    assert_eq!(cena.planos(), 2);
}

#[tokio::test]
async fn nome_repetido_na_janela_nova_segue_as_mesmas_regras() {
    for (confianca, volta) in [(1.0, "agir Excluir em 3"), (0.1, "perguntar 2 3")] {
        let passos = [clicar("Abrir", "Pronto"), clicar("Excluir", "Fim")];
        let modelo = modelo(vec![plano(&passos)], move |_| opcao(Some(1), confianca));
        let mut cena = cena(modelo, regras(livre), true);
        cena.seguir(&entrada()).await;
        let nomes = ["Abrir", "Excluir | Ana", "Excluir | Bia"];
        assert_eq!(
            cena.seguir(&em("Mail", "Nova", &nomes, "Pronto")).await,
            volta
        );
        assert_eq!((cena.planos(), cena.escolhas()), (1, 1));
    }
}
