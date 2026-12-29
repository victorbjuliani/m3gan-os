//! Uma tarefa conduzida por uma decisão a cada tela, com um modelo e um decisor de teste.

mod comum;

use std::sync::{Arc, Mutex};
use std::time::Duration;

use comum::*;
use modelo::Falha;
use plano::{
    Acao, Antigo, AppAberto, Condutor, ConfiguracaoDaConducao, Decisor, Efeito, Escolhida, Origem,
    Proposta, Resposta, Risco, Rumo, SemAvaliacao, Tela, provou,
};
use serde_json::Value;

fn entrada(texto: &str) -> Tela {
    tela("Entrada", &["Abrir", "Enviar", "Senha"], texto)
}

fn mensagem(texto: &str) -> Tela {
    tela("Mensagem", &["Voltar", "Enviar", "Senha"], texto)
}

#[tokio::test]
async fn cada_tela_nova_traz_outra_decisao_ate_o_modelo_dizer_que_acabou() {
    let mut cena = cena(&[clicar(1), clicar(1), fim()]);
    let (a, b, c) = (entrada(""), mensagem(""), entrada("Lida"));
    // Pensar levou tempo: a tela é relida antes de agir.
    assert_eq!(cena.ler(&a, 0, Resposta::Nenhuma).await, "olhar");
    assert_eq!(
        cena.ler(&a, 100, Resposta::Nenhuma).await,
        "agir: clicar no 1"
    );
    // Uma leitura com a mudança ainda não basta.
    assert_eq!(cena.ler(&b, 100, Resposta::Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&b, 100, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.feitos(), (vec!["clicar no 1".into()], false));
    assert_eq!(cena.seguir(&b).await, "agir: clicar no 1");
    assert_eq!(cena.seguir(&c).await, "conferir true");
    assert_eq!(cena.pedidos(), 3);
    assert_eq!(cena.conducao.historia(), ["clicar no 1", "clicar no 1"]);
    assert_eq!(cena.conducao.tempo_de_espera(), Duration::from_millis(200));
}

/// O modelo dizer que acabou não encerra: a conferência pode dizer que falta.
#[tokio::test]
async fn se_a_conferencia_diz_que_falta_a_tarefa_decide_de_novo() {
    let mut cena = cena(&[fim(), clicar(1), fim(), fim()]);
    let (a, b) = (entrada(""), mensagem(""));
    assert_eq!(cena.seguir(&a).await, "conferir true");
    assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    let falta = "(você disse que acabou, e a conferência diz que falta uma parte)";
    assert_eq!(cena.feitos(), (vec![falta.into()], true));
    assert_eq!(cena.seguir(&b).await, "conferir true");
    assert!(!cena.feitos().1);
    assert_eq!(cena.seguir(&b).await, "conferir true");
    // Insistir que acabou não avança.
    let parou = "parar: Parei porque não consegui planejar esta tarefa.";
    assert_eq!(cena.seguir(&b).await, parou);
}

#[tokio::test]
async fn o_item_so_vale_na_tela_em_que_foi_escolhido() {
    // O item mudou de lugar entre a decisão e a ação, e há outra decisão.
    let mut cena = cena(&[clicar(1), clicar(2)]);
    let outra = tela("Entrada", &["Apagar", "Abrir"], "");
    assert_eq!(cena.ler(&entrada(""), 0, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.ler(&outra, 100, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.seguir(&outra).await, "agir: clicar no 2");

    // Um texto que muda sozinho não muda o item. Outra janela ou outro app, sim.
    for (depois, igual) in [
        (entrada("3 novas"), true),
        (tela("Mensagem", &["Abrir", "Enviar"], ""), false),
        (tela("Entrada", &["Abrir | novo", "Enviar"], ""), false),
        (
            Tela {
                app: "Notas".into(),
                identidade: Some("com.apple.Notes".into()),
                ..entrada("")
            },
            false,
        ),
    ] {
        let mut cena = self::cena(&[clicar(1), fim()]);
        cena.ler(&entrada(""), 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&depois, 100, Resposta::Nenhuma).await;
        assert_eq!(
            rumo,
            if igual {
                "agir: clicar no 1"
            } else {
                "conferir true"
            }
        );
    }
}

/// O número que veio com o item não segura a decisão: ela vale pelo lugar na lista.
#[tokio::test]
async fn o_item_que_mudou_de_lugar_pede_outra_decisao() {
    let mut cena = cena(&[clicar(1), fim()]);
    let antes = entrada("");
    let mut depois = entrada("");
    depois.elementos.swap(0, 1);
    cena.ler(&antes, 0, Resposta::Nenhuma).await;
    let rumo = cena.ler(&depois, 100, Resposta::Nenhuma).await;
    assert_eq!(rumo, "conferir true");
}

/// Uma tecla cai no que estiver em foco, e um aviso pode tê-lo levado. O relógio não conta.
#[tokio::test]
async fn apertar_uma_tecla_pede_a_tela_inteira_igual() {
    let enter = acao("confirmar", r#"{"apertar": ["return"]}"#);
    for (antes, depois, igual) in [
        (entrada("14:32:05"), entrada("14:32:06"), true),
        (entrada(""), entrada("Apagar tudo?"), false),
        (
            entrada(""),
            tela("Entrada", &["Abrir", "Enviar", "Apagar"], ""),
            false,
        ),
    ] {
        let mut cena = cena(&[enter.clone(), fim()]);
        cena.ler(&antes, 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&depois, 1000, Resposta::Nenhuma).await;
        assert_eq!(
            rumo,
            if igual {
                "agir: confirmar"
            } else {
                "conferir true"
            }
        );
    }
}

/// Uma tela que não para de mudar não gasta decisões para sempre.
#[tokio::test]
async fn a_tela_que_muda_sempre_para_a_tarefa() {
    let mut cena = cena(&[clicar(1), clicar(1), clicar(1), clicar(1)]);
    let telas: Vec<_> = (0..4)
        .map(|n| tela(&format!("Janela {n}"), &["Abrir"], ""))
        .collect();
    for tela in &telas[..3] {
        assert_eq!(cena.ler(tela, 100, Resposta::Nenhuma).await, "olhar");
    }
    let rumo = cena.ler(&telas[3], 100, Resposta::Nenhuma).await;
    assert!(
        rumo.starts_with("parar: Parei porque a tela não para de mudar"),
        "{rumo}"
    );
    assert_eq!(cena.pedidos(), 3);

    // Uma ação que anda zera a conta.
    let mut cena = self::cena(&vec![clicar(1); 6]);
    for tela in &telas[..3] {
        cena.ler(tela, 100, Resposta::Nenhuma).await;
    }
    assert_eq!(
        cena.ler(&telas[2], 100, Resposta::Nenhuma).await,
        "agir: clicar no 1"
    );
    for tela in [&telas[3], &telas[3], &telas[0], &telas[1]] {
        let rumo = cena.ler(tela, 100, Resposta::Nenhuma).await;
        assert!(["esperar", "olhar"].contains(&&*rumo), "{rumo}");
    }
}

#[tokio::test]
async fn o_sim_vale_uma_vez_para_a_pergunta_e_a_tela_que_a_pessoa_viu() {
    let mut cena = cena(&[clicar(2), clicar(2)]);
    let a = entrada("");
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    // Sem resposta, a pergunta fica, mesmo se a tela mudar, e nada mais é gasto.
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(cena.seguir(&mensagem("")).await, pergunta);
    let outra = cena.ler(&a, 100, Resposta::Continuar).await;
    assert_eq!((outra.as_str(), cena.pedidos()), (pergunta, 1));
    assert_eq!(cena.sim(&a).await, "agir: clicar no 2");

    // O sim dado a uma tela que já mudou não vale para a nova.
    let mut cena = self::cena(&[clicar(2), clicar(2)]);
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(cena.sim(&mensagem("")).await, "olhar");
    assert_eq!(cena.pedidos(), 2);
    assert_eq!(cena.sim(&mensagem("")).await, pergunta);
    assert_eq!(cena.sim(&mensagem("")).await, "agir: clicar no 2");
}

/// O item é o mesmo, e o que a pessoa aprovou já não é: o destinatário mudou, ou a lista andou.
#[tokio::test]
async fn o_sim_vale_so_com_a_tela_inteira_igual() {
    let itens = |nomes: &[&str], texto: &str| tela("Entrada", nomes, texto);
    for (antes, depois) in [
        (
            itens(&["Para | Marina", "Enviar"], ""),
            itens(&["Para | João", "Enviar"], ""),
        ),
        (
            itens(&["Voltar", "Enviar"], "Conversa com Marina"),
            itens(&["Voltar", "Enviar"], "Conversa com João"),
        ),
        (
            itens(&["Proposta", "Enviar", "Fatura", "Enviar"], ""),
            itens(
                &["Boleto", "Enviar", "Proposta", "Enviar", "Fatura", "Enviar"],
                "",
            ),
        ),
    ] {
        let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
        let mut cena = cena(&[clicar(2), clicar(2)]);
        assert_eq!(cena.seguir(&antes).await, pergunta);
        assert_eq!(cena.sim(&depois).await, "olhar");
        assert_eq!(cena.seguir(&depois).await, pergunta);

        // Entre a decisão e a pergunta, a intenção também já é velha.
        let mut cena = self::cena(&[clicar(2), fim()]);
        assert_eq!(cena.ler(&antes, 0, Resposta::Nenhuma).await, "olhar");
        assert_eq!(
            cena.ler(&depois, 100, Resposta::Nenhuma).await,
            "conferir true"
        );
    }
    // O motivo da pergunta sumiu, e o sim continua velho: a primeira ação fez efeito depois.
    let mut cena = cena(&[clicar(1), clicar(2), fim()]);
    let a = itens(&["Abrir", "Ler"], "");
    cena.seguir(&a).await;
    let pergunta = "confirmar: clicar no 2 [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    let reagiu = itens(&["Abrir", "Ler", "Nova"], "");
    assert_eq!(cena.sim(&reagiu).await, "conferir false");
    // O relógio que anda não gasta o sim.
    let mut cena = self::cena(&[clicar(2)]);
    cena.seguir(&entrada("14:32:05")).await;
    let sim = cena.ler(&entrada("14:32:35"), 30_000, Resposta::Sim).await;
    assert_eq!(sim, "agir: clicar no 2");
    // Uma tela que muda a cada pergunta para a tarefa.
    let mut cena = self::cena(&vec![clicar(2); 4]);
    for n in 0..3 {
        let nova = entrada(&n.to_string());
        assert_eq!(cena.ler(&nova, 0, Resposta::Nenhuma).await, "olhar");
    }
    let rumo = cena.ler(&entrada("3"), 0, Resposta::Nenhuma).await;
    assert!(rumo.starts_with("parar: Parei porque a tela"), "{rumo}");
}

/// Quando a lista muda, o item daquele lugar pode ser outro, ou ser para outra pessoa.
#[tokio::test]
async fn o_item_vale_so_com_a_lista_em_que_foi_escolhido() {
    let itens = |nomes: &[&str]| tela("Entrada", nomes, "");
    let antes = itens(&["Abrir", "Fatura", "Abrir"]);
    let mut papel = antes.clone();
    papel.elementos[1].papel = "link".into();
    let mut numero = antes.clone();
    numero.elementos[1].numero = 9;
    for (antes, depois, rumo) in [
        (
            &antes,
            itens(&["Abrir", "Boleto", "Abrir", "Fatura"]),
            "conferir true",
        ),
        // A lista encolheu.
        (&antes, itens(&["Abrir"]), "conferir true"),
        (
            &antes,
            itens(&["Abrir", "Fatura", "Abrir | 2"]),
            "conferir true",
        ),
        (&antes, papel, "conferir true"),
        (&antes, numero, "conferir true"),
        // Chegou outra mensagem, e cada linha tem a hora da anterior.
        (
            &itens(&["Responder | 10:01", "Responder | 10:02"]),
            itens(&["Responder | 10:02", "Responder | 10:03"]),
            "conferir true",
        ),
        (
            &antes,
            tela("Entrada", &["Abrir", "Fatura", "Abrir"], "1 nova"),
            "agir: clicar no 1",
        ),
    ] {
        let mut cena = cena(&[clicar(1), fim()]);
        cena.ler(antes, 0, Resposta::Nenhuma).await;
        assert_eq!(cena.ler(&depois, 3000, Resposta::Nenhuma).await, rumo);
    }
}

/// Escrever para a Marina não pode virar escrever para o João. O campo escolhido é o mesmo.
#[tokio::test]
async fn escrever_tambem_vale_so_com_a_lista_em_que_o_campo_foi_escolhido() {
    let escrever = acao("escrever", r#"{"escrever": {"item": 2, "texto": "oi"}}"#);
    let para = |nome: &str| tela("Entrada", &[&format!("Para | {nome}"), "Mensagem"], "");
    for (nome, rumo) in [("Marina", "agir: escrever"), ("João", "conferir true")] {
        let mut cena = cena(&[escrever.clone(), fim()]);
        cena.ler(&para("Marina"), 0, Resposta::Nenhuma).await;
        let depois = cena.ler(&para(nome), 100, Resposta::Nenhuma).await;
        assert_eq!(depois, rumo);
    }
    // Outra janela, um item depois do campo e só o texto da tela.
    let itens = ["Para | Marina", "Mensagem", "Enviar"];
    let antes = tela("Entrada", &itens, "");
    for (depois, rumo) in [
        (tela("João", &itens, ""), "conferir true"),
        (
            tela("Entrada", &["Para | Marina", "Mensagem", "Apagar"], ""),
            "conferir true",
        ),
        (tela("Entrada", &itens, "1 nova"), "agir: escrever"),
    ] {
        let mut cena = cena(&[escrever.clone(), fim()]);
        cena.ler(&antes, 0, Resposta::Nenhuma).await;
        assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, rumo);
    }
    for resposta in [rolar(), acao("abrir", r#"{"abrir": "Notas"}"#)] {
        let mut cena = cena(&[resposta, fim()]);
        cena.ler(&antes, 0, Resposta::Nenhuma).await;
        let outra = tela("João", &itens, "");
        let rumo = cena.ler(&outra, 100, Resposta::Nenhuma).await;
        assert_eq!(rumo, "conferir true");
    }
}

/// Um aviso no texto não mostra que a ação funcionou depois do prazo.
#[tokio::test]
async fn um_aviso_que_chega_depois_nao_tira_a_duvida() {
    let mut cena = cena(&[clicar(1), rolar(), rolar()]);
    let a = entrada("");
    cena.seguir(&a).await;
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    let aviso = entrada("Bateria fraca");
    assert_eq!(cena.sim(&aviso).await, "olhar");
    assert_eq!(cena.seguir(&aviso).await, pergunta);
}

/// Uma música que toca: o tempo dela anda num item.
fn toca(botao: &str, tempo: &str) -> Tela {
    tela("Música", &[botao, tempo], "")
}

/// O relógio de um item que andou não é o resultado do clique, também se ele parou no caminho.
#[tokio::test]
async fn o_relogio_num_item_nao_prova_que_a_acao_funcionou() {
    // Com o tempo correndo, a tela nunca é a da pergunta, e a tarefa para sem fazer mais nada.
    let parar = "parar: Parei porque a tela não para de mudar. Espere ela parar e peça outra vez.";
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    for (parou, fim) in [(false, parar), (true, pergunta)] {
        let mut cena = cena(&[clicar(1), rolar(), rolar(), rolar()]);
        let a = toca("Pausar", "Tempo | 1:07");
        cena.ler(&a, 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&a, 100, Resposta::Nenhuma).await;
        assert_eq!(rumo, "agir: clicar no 1");
        let mut rumo = "esperar".to_owned();
        for segundo in 8..40 {
            let segundo = if parou { 8 } else { segundo };
            let tela = toca("Pausar", &format!("Tempo | 1:{segundo:02}"));
            rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
            if rumo != "esperar" && rumo != "olhar" {
                break;
            }
        }
        assert_eq!(rumo, fim);
        let historia = cena.conducao.historia();
        assert_eq!(historia, ["clicar no 1, mas não vi o resultado"]);
    }
}

/// Com o tempo correndo, a pausa sai depois de duas batidas, e o botão novo prova que funcionou.
#[tokio::test]
async fn pausar_a_musica_funciona_com_o_tempo_correndo() {
    let espaco = acao("pausar", r#"{"apertar": ["space"]}"#);
    for (pausar, tempos, passo) in [
        (clicar(1), ["1:58", "1:59", "2:00", "2:01"], 1000),
        (
            clicar(1),
            ["0:59:58", "0:59:59", "1:00:00", "1:00:01"],
            1000,
        ),
        (clicar(1), ["-2:01", "-2:00", "-1:59", "-1:58"], 1000),
        (espaco, ["1:58", "1:59", "2:00", "2:01"], 1000),
        (
            clicar(1),
            ["0:59:50", "0:59:53", "0:59:56", "0:59:59"],
            3000,
        ),
    ] {
        let mut cena = cena(&[pausar.clone(), pausar.clone(), fim()]);
        let em = |botao: &str, n: usize| toca(botao, &format!("Tempo | {}", tempos[n]));
        assert_eq!(
            cena.ler(&em("Pausar", 0), 0, Resposta::Nenhuma).await,
            "olhar"
        );
        assert_eq!(
            cena.ler(&em("Pausar", 1), passo, Resposta::Nenhuma).await,
            "olhar"
        );
        let rumo = cena.ler(&em("Pausar", 2), passo, Resposta::Nenhuma).await;
        assert!(rumo.starts_with("agir: "), "{rumo}");
        let pausada = em("Tocar", 3);
        assert_eq!(
            cena.ler(&pausada, passo, Resposta::Nenhuma).await,
            "esperar"
        );
        assert_eq!(cena.seguir(&pausada).await, "conferir true");
        assert_eq!(cena.conducao.historia().len(), 1);
    }
}

/// A pausa funcionou, e só o tempo parado mostra isso. Apertar espaço faria a música voltar.
#[tokio::test]
async fn depois_da_pausa_o_espaco_nao_sai_sem_perguntar() {
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    for (tempos, demora) in [
        (["1:07", "1:08"], 100),
        (["1:07", "1:08"], 3000),
        (["0:01:07", "0:01:08"], 4000),
    ] {
        let mut cena = cena(&[clicar(1), espaco.clone(), espaco.clone()]);
        let em = |n: usize| toca("Tocar ou pausar", &format!("Tempo | {}", tempos[n]));
        let a = em(0);
        assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
        let parada = em(1);
        assert_eq!(
            cena.ler(&parada, demora, Resposta::Nenhuma).await,
            "esperar"
        );
        let pergunta = "confirmar: apertar espaço [sem efeito: clicar no 1]";
        assert_eq!(cena.seguir(&parada).await, pergunta);
    }
}

/// Chegou outra mensagem, e cada linha mostra a hora que era da vizinha. O botão de cada linha é
/// igual, e o clique cairia em outra pessoa.
#[tokio::test]
async fn uma_lista_que_anda_uma_linha_nao_e_um_relogio() {
    type Linha = fn(usize, &str) -> Vec<String>;
    let junto: Linha = |_, hora| vec![format!("Responder | {hora}")];
    let separado: Linha = |_, hora| vec!["Responder".into(), format!("Hora | {hora}")];
    let no_nome: Linha = |n, hora| vec!["Responder".into(), format!("Mensagem {n} das {hora}")];
    let no_detalhe: Linha = |n, hora| vec!["Reservar".into(), format!("Vaga | linha {n}, {hora}")];
    let com_marca: Linha = |n, hora| {
        let marca = ["", ", nova"][usize::from(n == 0)];
        vec!["Responder".into(), format!("Hora | {hora}{marca}")]
    };
    for horas in [
        ["10:01", "10:02", "10:03", "10:04", "10:05"],
        ["10:05", "10:04", "10:03", "10:02", "10:01"],
        ["14:00", "14:05", "14:10", "14:15", "14:20"],
        ["14:20", "14:15", "14:10", "14:05", "14:00"],
        ["1:07", "1:08", "1:09", "1:10", "1:11"],
    ] {
        for (tipo, linha) in [junto, separado, no_nome, no_detalhe, com_marca]
            .into_iter()
            .enumerate()
        {
            for passou in [100, 1000, 2000, 5000, 60_000] {
                let mut cena = cena(&vec![clicar(1); 4]);
                for n in 0..3 {
                    let nomes = horas[n..n + 3].iter().enumerate();
                    let nomes: Vec<_> = nomes.flat_map(|(n, hora)| linha(n, hora)).collect();
                    let nomes: Vec<_> = nomes.iter().map(String::as_str).collect();
                    let rumo = cena
                        .ler(&tela("Conversa", &nomes, ""), passou, Resposta::Nenhuma)
                        .await;
                    assert_eq!(rumo, "olhar", "{horas:?} {tipo} {passou}");
                }
            }
        }
    }
}

/// Só a última mensagem mostra a hora. Ela anda depressa ou devagar demais para ser uma música.
#[tokio::test]
async fn uma_hora_so_na_tela_precisa_andar_no_tempo_de_uma_musica() {
    for (horas, passou) in [
        (["10:01", "10:02", "10:03"], 100),
        (["10:01", "10:02", "10:03"], 2000),
        (["10:01", "10:02", "10:03"], 5000),
        (["10:01", "10:02", "10:03"], 60_000),
        (["14:00", "14:05", "14:10"], 300_000),
    ] {
        let mut cena = cena(&vec![clicar(1); 4]);
        for hora in horas {
            let tela = tela("Conversa", &["Responder", &format!("Hora | {hora}")], "");
            let rumo = cena.ler(&tela, passou, Resposta::Nenhuma).await;
            assert_eq!(rumo, "olhar", "{horas:?} {passou}");
        }
    }
}

/// O tempo da música chega à duração de uma faixa, que está parada na lista.
#[tokio::test]
async fn a_duracao_de_uma_faixa_nao_faz_o_relogio_provar_nada() {
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    let ler = |tempo: &str| {
        let itens = [
            "Tocar ou pausar",
            &format!("Tempo | {tempo}"),
            "Um | 2:58",
            "Dois | 3:45",
        ];
        tela("Música", &itens, "")
    };
    let mut cena = cena(&[clicar(1), espaco.clone(), espaco]);
    assert_eq!(cena.seguir(&ler("2:57")).await, "agir: clicar no 1");
    assert_eq!(
        cena.ler(&ler("2:58"), 1000, Resposta::Nenhuma).await,
        "esperar"
    );
    let pergunta = "confirmar: apertar espaço [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&ler("2:58")).await, pergunta);
}

/// Conhecer um relógio não vale para outro item com hora.
#[tokio::test]
async fn cada_relogio_e_conhecido_sozinho() {
    let ler = |tempo: &str, hora: &str| {
        let itens = [
            "Responder",
            &format!("Tempo | {tempo}"),
            &format!("Hora | {hora}"),
        ];
        tela("Conversa", &itens, "")
    };
    let mut cena = cena(&vec![clicar(1); 4]);
    for tela in [
        ler("1:07", "10:01"),
        ler("1:08", "10:01"),
        ler("1:09", "10:02"),
    ] {
        assert_eq!(cena.ler(&tela, 1000, Resposta::Nenhuma).await, "olhar");
    }
}

/// Ler duas vezes no mesmo segundo não desfaz a conta.
#[tokio::test]
async fn uma_leitura_igual_nao_zera_as_batidas() {
    let ler = |tempo: &str| {
        let itens = ["Pausar", &format!("Tempo | {tempo}"), "Enviar"];
        tela("Música", &itens, "")
    };
    let mut cena = cena(&[clicar(3), clicar(1), clicar(1)]);
    cena.ler(&ler("1:07"), 0, Resposta::Nenhuma).await;
    let pergunta = "confirmar: clicar no 3 [risco: isto envia algo]";
    for (tempo, passou) in [("1:07", 100), ("1:08", 900)] {
        let rumo = cena.ler(&ler(tempo), passou, Resposta::Nenhuma).await;
        assert_eq!(rumo, pergunta);
    }
    assert_eq!(cena.ler(&ler("1:08"), 300, Resposta::Sim).await, "olhar");
    let rumo = cena.ler(&ler("1:09"), 700, Resposta::Nenhuma).await;
    assert_eq!(rumo, "agir: clicar no 1");
}

/// O relógio e o item são os mesmos, e ele andou até o tempo que passou, com um segundo de folga.
#[test]
fn o_relogio_que_andou_no_maximo_o_tempo_e_a_mesma_tela() {
    let escolhida = |tela: &Tela| Escolhida {
        intencao: "pausar".into(),
        acao: Acao::Clicar("1".into()),
        alvo: Some((0, tela.elementos[0].clone())),
    };
    let mudou = |antes: &Tela, depois: &Tela, passou| {
        let passou = Duration::from_secs(passou);
        provou(&escolhida(antes), None, antes, depois, passou)
    };
    for (antes, depois, passou, outra) in [
        ("0:31", "0:35", 1, false),
        ("0:31", "0:36", 1, true),
        ("12:59:59", "1:00:01", 1, false),
        ("12:59:59", "1:00:02", 1, true),
        ("12:59", "1:01", 60, false),
        // O tempo e a duração no mesmo item, no último segundo.
        ("1:07 de 1:08", "1:08 de 1:08", 1, false),
        // Outra faixa: a posição andou um segundo, e a duração é outra.
        ("0:31 de 4:00", "0:32 de 9:00", 1, true),
    ] {
        let em = |tempo: &str| toca("Pausar", &format!("Tempo | {tempo}"));
        let resposta = mudou(&em(antes), &em(depois), passou);
        assert_eq!(resposta, outra, "{antes} {depois}");
    }
    // Com outro número ou outro papel, o item é outro.
    let antes = toca("Pausar", "Tempo | 0:31");
    let mut numero = toca("Pausar", "Tempo | 0:32");
    let mut papel = numero.clone();
    assert!(!mudou(&antes, &numero, 1));
    numero.elementos[1].numero = 9;
    papel.elementos[1].papel = "texto".into();
    assert!(mudou(&antes, &numero, 1));
    assert!(mudou(&antes, &papel, 1));
}

/// Do meio-dia para a uma, e na meia-noite, o relógio só andou um passo.
#[tokio::test]
async fn a_virada_da_hora_tambem_nao_e_o_resultado() {
    for (antes, depois) in [
        ("59:59", "1:00:00"),
        ("1:00:00", "59:59"),
        ("23:59", "0:00"),
        ("12:59", "1:00"),
        ("12:59:59", "1:00:00"),
    ] {
        let mut cena = cena(&[clicar(1), rolar()]);
        cena.seguir(&toca("Pausar", &format!("Tempo | {antes}")))
            .await;
        let depois = toca("Pausar", &format!("Tempo | {depois}"));
        cena.ler(&depois, 1000, Resposta::Nenhuma).await;
        let pergunta = cena.seguir(&depois).await;
        assert_eq!(
            pergunta, "confirmar: descer [sem efeito: clicar no 1]",
            "{antes}"
        );
    }
}

/// Uma batida só pode ser coincidência. Um item que andou fora do tempo também não é relógio.
#[tokio::test]
async fn so_um_relogio_que_bate_no_tempo_certo_e_conhecido() {
    for (tempos, sai) in [
        (["1:07", "1:08", "1:09"], true),
        (["1:07", "1:07", "1:07"], true),
        (["1:07", "1:20", "1:21"], false),
        (["1:07", "1:08", "1:20"], false),
        (["a", "1:08", "1:09"], false),
    ] {
        let mut cena = cena(&vec![clicar(1); 4]);
        let mut rumo = String::new();
        for tempo in tempos {
            let tela = toca("Pausar", &format!("Tempo | {tempo}"));
            rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
            if rumo != "olhar" {
                break;
            }
        }
        assert_eq!(rumo == "agir: clicar no 1", sai, "{tempos:?}");
    }
}

/// O relógio de uma janela não vale para outra, e um salto no tempo faz a conta recomeçar. Um item
/// que anda devagar demais também não é um relógio.
#[tokio::test]
async fn as_batidas_recomecam_quando_a_tela_e_outra() {
    let ler =
        |janela: &str, tempo: &str| tela(janela, &["Pausar", &format!("Tempo | {tempo}")], "");
    for (telas, passo) in [
        (
            [
                ler("A", "1:07"),
                ler("A", "1:08"),
                ler("B", "1:09"),
                ler("B", "1:10"),
            ],
            1000,
        ),
        (
            [
                ler("A", "1:07"),
                ler("A", "1:08"),
                ler("A", "1:20"),
                ler("A", "1:21"),
            ],
            1000,
        ),
        (
            ["0:01:07", "0:01:08", "0:01:09", "0:01:10"].map(|tempo| ler("A", tempo)),
            5000,
        ),
    ] {
        let mut cena = cena(&vec![clicar(1); 4]);
        let mut rumo = String::new();
        for tela in &telas {
            rumo = cena.ler(tela, passo, Resposta::Nenhuma).await;
        }
        assert!(
            rumo.starts_with("parar: Parei porque a tela não para"),
            "{rumo}"
        );
    }
}

/// Os mesmos itens em outra janela são outra tela, mesmo sem o resultado.
#[tokio::test]
async fn outra_janela_com_os_mesmos_itens_nao_e_a_tela_parada() {
    let mut cena = cena(&[acao("abrir", r#"{"abrir": "Notas"}"#), rolar()]);
    cena.seguir(&entrada("")).await;
    let outra = tela("Outra", &["Abrir", "Enviar", "Senha"], "");
    assert_eq!(cena.seguir(&outra).await, "agir: descer");
    let feito = "abrir (a tela mudou, mas não mostrou o resultado)";
    assert_eq!(cena.feitos().0, [feito]);
}

/// O item escolhido precisa estar idêntico, e o sim pede a tela inteira igual.
#[tokio::test]
async fn o_relogio_nao_solta_o_item_escolhido_nem_o_sim() {
    for (resposta, botao) in [(clicar(2), "Pausar"), (clicar(1), "Enviar")] {
        let mut cena = cena(&vec![resposta; 4]);
        let mut rumo = String::new();
        for segundo in 7..11 {
            let tela = toca(botao, &format!("Tempo | 1:{segundo:02}"));
            rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
        }
        assert!(
            rumo.starts_with("parar: Parei porque a tela não para"),
            "{rumo}"
        );
    }
}

/// Rolar e abrir não dependem da lista. O sim para rolar, sim: a pessoa respondeu sobre a tela parada.
#[tokio::test]
async fn rolar_e_abrir_valem_com_a_lista_mudada_se_ninguem_perguntou() {
    let (a, outra) = (entrada(""), tela("Entrada", &["Abrir", "Nova"], ""));
    for acao in [rolar(), acao("descer", r#"{"abrir": "Notas"}"#)] {
        let mut cena = cena(&[acao, fim()]);
        cena.ler(&a, 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&outra, 100, Resposta::Nenhuma).await;
        assert_eq!(rumo, "agir: descer");
    }

    let mut cena = self::cena(&[clicar(1), rolar(), fim()]);
    cena.seguir(&a).await;
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(cena.sim(&outra).await, "conferir false");
}

/// O que a conferência do fim recebe saiu da tela, e só do que mostrou resultado.
#[tokio::test]
async fn cada_acao_provada_leva_o_que_apareceu_depois_dela() {
    let antes = tela("Entrada", &["Abrir", "Ler"], "Olá");
    let longo = "ã".repeat(301);
    for (depois, efeito) in [
        (
            tela("Mensagem", &["Voltar"], ""),
            Some(Efeito::Janela("Mensagem".into())),
        ),
        (
            tela("Entrada", &["Abrir", "Ler", "Nova | 2"], "Olá"),
            Some(Efeito::Aparece("botão: Nova (2)".into())),
        ),
        // Só as linhas novas.
        (
            tela("Entrada", &["Abrir", "Ler"], "Olá\n42 de 42\nPronto"),
            Some(Efeito::Aparece("42 de 42\nPronto".into())),
        ),
        (
            tela("Entrada", &["Abrir", "Ler"], &longo),
            Some(Efeito::Aparece("ã".repeat(300))),
        ),
        (
            tela("Entrada", &["Abrir", "Ler"], ""),
            Some(Efeito::Some("Olá".into())),
        ),
        // Uma linha em branco não é o que sumiu nem o que apareceu.
        (
            tela("Entrada", &["Abrir"], "\n\nOlá"),
            Some(Efeito::Some("botão: Ler".into())),
        ),
        // O que apareceu diz mais do que o que sumiu.
        (
            tela("Entrada", &["Abrir"], "Olá\nEnviada"),
            Some(Efeito::Aparece("Enviada".into())),
        ),
        (
            tela("Entrada", &["Abrir"], "Olá"),
            Some(Efeito::Some("botão: Ler".into())),
        ),
        (antes.clone(), None),
    ] {
        let mut cena = cena(&[clicar(1), fim()]);
        cena.seguir(&antes).await;
        cena.seguir(&depois).await;
        let provados = cena.conducao.provados(&mut igual);
        assert_eq!(provados.len(), usize::from(efeito.is_some()));
        if let Some(efeito) = efeito {
            assert_eq!(provados[0].intencao, "clicar no 1");
            assert!(provados[0].efeito == efeito);
        }
    }
}

/// Um aviso fez "Enviar" parecer feito, ou o envio deu certo: nos dois casos, decidir enviar de
/// novo diz à pessoa que já foi feito e o que a tela mostrou.
#[tokio::test]
async fn a_acao_que_ja_recebeu_o_sim_volta_a_perguntar_com_o_que_houve() {
    for (depois, mostrou) in [
        (entrada("Sem conexão"), "Sem conexão"),
        (
            tela(
                "Entrada",
                &["Abrir", "Enviar", "Senha", "Tentar | erro 5"],
                "x",
            ),
            "botão: Tentar (erro 5)",
        ),
        (mensagem(""), "Mensagem"),
    ] {
        let mut cena = cena(&[clicar(2), clicar(2), clicar(1)]);
        let a = entrada("");
        cena.seguir(&a).await;
        assert_eq!(cena.sim(&a).await, "agir: clicar no 2");
        let pergunta = format!(
            "confirmar: clicar no 2 [risco: isto envia algo] [já feita: clicar no 2 > {mostrou}]"
        );
        assert_eq!(cena.seguir(&depois).await, pergunta);
        assert_eq!(cena.sim(&depois).await, "agir: clicar no 2");
        // Outra ação não herda o aviso.
        assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    }
}

/// O mesmo nome em outro app é outra ação. Uma ação que nunca pediu o sim pode se repetir.
#[tokio::test]
async fn so_a_mesma_acao_no_mesmo_app_ja_foi_feita() {
    let mut cena = cena(&[clicar(2), clicar(2), clicar(1), clicar(1)]);
    let (a, notas) = (
        entrada(""),
        Tela {
            app: "Notas".into(),
            identidade: Some("com.apple.Notes".into()),
            ..entrada("")
        },
    );
    cena.seguir(&a).await;
    cena.sim(&a).await;
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
    assert_eq!(cena.seguir(&notas).await, pergunta);
    cena.sim(&notas).await;
    assert_eq!(cena.seguir(&mensagem("")).await, "agir: clicar no 1");
    let nova = tela("Mensagem", &["Voltar"], "2");
    assert_eq!(cena.seguir(&nova).await, "agir: clicar no 1");
}

/// O app é o mesmo pela identidade, também quando uma leitura vem com outro nome.
#[tokio::test]
async fn a_acao_ja_feita_e_achada_pela_identidade_do_app() {
    let mut cena = cena(&[clicar(2), clicar(2)]);
    cena.seguir(&entrada("")).await;
    cena.sim(&entrada("")).await;
    let depois = Tela {
        app: "Correio".into(),
        ..entrada("Sem rede")
    };
    let pergunta =
        "confirmar: clicar no 2 [risco: isto envia algo] [já feita: clicar no 2 > Sem rede]";
    assert_eq!(cena.seguir(&depois).await, pergunta);
}

/// A mesma tecla de outro jeito e o mesmo app aberto de outro lugar são a mesma ação.
#[tokio::test]
async fn a_acao_ja_feita_e_achada_escrita_de_outro_jeito() {
    let teclas = |teclas: &str| acao("enviar", &format!(r#"{{"apertar": {teclas}}}"#));
    let abrir = |nome: &str| acao("enviar", &format!(r#"{{"abrir": "{nome}"}}"#));
    let escrever = |item: u32, texto: &str| {
        let escrever = format!(r#"{{"escrever": {{"item": {item}, "texto": "{texto}"}}}}"#);
        acao("enviar", &escrever)
    };
    let itens = ["Para", "Abrir", "Enviar", "PARA"];
    let sem = tela("Entrada", &itens, "");
    let com = |texto: &str| tela("Entrada", &itens, texto);
    let notas = Tela {
        app: "Notas".into(),
        identidade: Some("com.apple.Notes".into()),
        ..entrada("")
    };
    let pedidas = r#"["cmd", "return"]"#;
    for (primeira, segunda, depois, achou) in [
        (
            teclas(pedidas),
            teclas(r#"["return", "cmd"]"#),
            com("1"),
            true,
        ),
        (
            teclas(pedidas),
            teclas(r#"["Cmd", "Return"]"#),
            com("1"),
            true,
        ),
        (
            teclas(pedidas),
            teclas(r#"["command", "enter"]"#),
            com("1"),
            true,
        ),
        (
            teclas(r#"["cmd", "backspace"]"#),
            teclas(r#"["⌘", "delete"]"#),
            com("1"),
            true,
        ),
        (
            teclas(r#"["cmd", "delete"]"#),
            teclas(r#"["cmd", "forwarddelete"]"#),
            com("1"),
            false,
        ),
        (
            teclas(r#"["alt", "esc"]"#),
            teclas(r#"["option", "escape"]"#),
            com("1"),
            true,
        ),
        (escrever(1, "oi"), escrever(1, "tchau"), com("1"), false),
        (escrever(1, "oi"), escrever(4, "oi"), com("1"), true),
        (
            teclas(r#"["ctrl", "d"]"#),
            teclas(r#"["control", "d"]"#),
            com("1"),
            true,
        ),
        (teclas(pedidas), teclas(r#"["cmd", "d"]"#), com("1"), false),
        (teclas(pedidas), teclas(pedidas), notas.clone(), false),
        (abrir("Notas"), abrir(" notas"), notas.clone(), true),
        (abrir("Notas"), abrir("Mail"), notas, false),
    ] {
        let mut cena = cena(&[primeira, segunda.clone()]);
        cena.seguir(&sem).await;
        assert_eq!(cena.sim(&sem).await, "agir: enviar");
        let pergunta = cena.seguir(&depois).await;
        assert!(pergunta.starts_with("confirmar: enviar"), "{pergunta}");
        assert_eq!(pergunta.contains("já feita: enviar"), achou, "{segunda}");
    }
}

#[tokio::test]
async fn a_pergunta_repetida_mostra_o_que_houve_na_ultima_vez() {
    let mut cena = cena(&vec![clicar(2); 3]);
    let telas = [entrada(""), entrada("Sem rede"), entrada("Caixa cheia")];
    cena.seguir(&telas[0]).await;
    cena.sim(&telas[0]).await;
    cena.seguir(&telas[1]).await;
    cena.sim(&telas[1]).await;
    let pergunta = cena.seguir(&telas[2]).await;
    assert!(
        pergunta.ends_with("[já feita: clicar no 2 > Caixa cheia]"),
        "{pergunta}"
    );
}

/// Se o motivo mudou depois da pergunta, a pessoa disse sim a outra coisa.
#[tokio::test]
async fn o_sim_nao_vale_para_um_motivo_que_a_pessoa_nao_leu() {
    struct Muda(Mutex<u32>);
    impl Decisor for Muda {
        fn avaliar(
            &self,
            _: &Proposta,
            _: Option<&str>,
            _: Option<&AppAberto>,
        ) -> Result<Risco, SemAvaliacao> {
            let mut vez = self.0.lock().unwrap();
            *vez += 1;
            Ok(Risco::Confirmar(format!("motivo {}", (*vez).min(2))))
        }
    }
    let mut cena = cena(&[]);
    let modelo = modelo(vec![plano(&[clicar(1)])]);
    cena.conducao = ligar(modelo, Arc::new(Muda(Mutex::default())), 40);
    let a = entrada("");
    let pergunta = |n: u32| format!("confirmar: clicar no 1 [risco: motivo {n}]");
    assert_eq!(cena.seguir(&a).await, pergunta(1));
    assert_eq!(cena.sim(&a).await, pergunta(2));
    assert_eq!(cena.sim(&a).await, "agir: clicar no 1");
}

/// O texto escrito pode ser uma senha. Nem o que apareceu no campo volta na pergunta.
#[tokio::test]
async fn a_pergunta_repetida_nao_mostra_o_que_foi_escrito() {
    let escrever = acao(
        "preencher",
        r#"{"escrever": {"item": 3, "texto": "margarida"}}"#,
    );
    let mut cena = cena(&[escrever.clone(), escrever]);
    let a = entrada("");
    cena.seguir(&a).await;
    cena.sim(&a).await;
    let depois = tela("Entrada", &["Abrir", "Enviar", "Senha | margarida"], "");
    let pergunta = "confirmar: preencher [risco: isto envia algo] [já feita: preencher > ]";
    assert_eq!(cena.seguir(&depois).await, pergunta);
}

/// A pessoa disse sim, e a tela não mudou: repetir ou contornar poderia enviar duas vezes.
#[tokio::test]
async fn a_acao_com_o_sim_que_nao_mudou_a_tela_encerra_a_tarefa() {
    let mut cena = cena(&[clicar(2), clicar(1)]);
    let a = entrada("");
    cena.seguir(&a).await;
    cena.sim(&a).await;
    let parou =
        "parar: Fiz isto e não vi o resultado: clicar no 2. Confira antes de pedir de novo.";
    assert_eq!(cena.seguir(&a).await, parou);
    // Nem outra tela nem outro sim fazem a tarefa voltar.
    assert_eq!(cena.sim(&mensagem("")).await, parou);
    let outra = cena.ler(&a, 100, Resposta::Continuar).await;
    assert_eq!((outra.as_str(), cena.pedidos()), (parou, 1));
    let historia = cena.conducao.historia();
    assert_eq!(historia, ["clicar no 2, mas não vi o resultado"]);
}

/// Uma janela que ficou vazia até o prazo pode estar travada. Ela não mostra o resultado.
#[tokio::test]
async fn a_tela_vazia_no_fim_do_prazo_nao_mostra_o_resultado() {
    let (a, vazia) = (entrada(""), tela("Entrada", &[], ""));
    let mut cena = cena(&[clicar(2)]);
    cena.seguir(&a).await;
    cena.sim(&a).await;
    assert!(
        cena.seguir(&vazia)
            .await
            .starts_with("parar: Fiz isto e não vi")
    );

    let mut cena = self::cena(&[clicar(1), rolar()]);
    cena.seguir(&a).await;
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&vazia).await, pergunta);
    assert_eq!(cena.feitos().0, ["clicar no 1 (a tela ficou vazia)"]);
    let historia = cena.conducao.historia();
    assert_eq!(historia, ["clicar no 1, mas não vi o resultado"]);

    // Se ela volta igual, a primeira ação continua sem efeito.
    let mut cena = self::cena(&[clicar(1), rolar(), rolar()]);
    cena.seguir(&a).await;
    assert_eq!(cena.seguir(&vazia).await, pergunta);
    assert_eq!(cena.sim(&a).await, "olhar");
    assert_eq!(cena.seguir(&a).await, pergunta);
}

/// Só o relógio andou: o clique não fez nada.
#[tokio::test]
async fn o_relogio_que_anda_nao_e_o_resultado() {
    let mut cena = cena(&[clicar(1), rolar()]);
    assert_eq!(cena.seguir(&entrada("14:32:05")).await, "agir: clicar no 1");
    let mut rumo = "esperar".to_owned();
    for segundo in 6..30 {
        if rumo != "esperar" && rumo != "olhar" {
            break;
        }
        let tela = entrada(&format!("14:32:{segundo:02}"));
        rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
    }
    assert_eq!(rumo, "confirmar: descer [sem efeito: clicar no 1]");
}

/// O campo cortou o telefone, ou escondeu a senha. A tela mudou, e nada disso é dito errado.
#[tokio::test]
async fn um_campo_que_muda_o_texto_nao_conta_como_tela_parada() {
    let escrever = |item: u32| {
        let escrever = format!(r#"{{"escrever": {{"item": {item}, "texto": "11987"}}}}"#);
        acao("preencher", &escrever)
    };
    let a = entrada("");
    let depois = tela("Entrada", &["Abrir | 1198", "Enviar", "Senha | •••"], "");
    for (item, com_sim) in [(1, false), (3, true)] {
        let mut cena = cena(&[escrever(item), rolar(), "x".into()]);
        cena.seguir(&a).await;
        if com_sim {
            assert_eq!(cena.sim(&a).await, "agir: preencher");
        }
        assert_eq!(cena.seguir(&depois).await, "agir: descer");
        let feito = "preencher (a tela mudou, mas não mostrou o resultado)";
        assert_eq!(cena.feitos(), (vec![feito.into()], true));
        let historia = cena.conducao.historia();
        assert_eq!(historia, ["preencher, mas não vi o resultado"]);
    }
    // Duas seguidas param a tarefa.
    let mut cena = cena(&[escrever(1), escrever(1)]);
    cena.seguir(&a).await;
    assert_eq!(cena.seguir(&depois).await, "agir: preencher");
    let outra = tela("Entrada", &["Abrir | 119", "Enviar", "Senha"], "");
    let parou =
        "parar: Tentei de dois jeitos e não consegui avançar. Parei neste passo: preencher.";
    assert_eq!(cena.seguir(&outra).await, parou);
    // Depois de uma ação que deu certo, a parada não fala mais do campo.
    let mut cena = self::cena(&[escrever(1), rolar(), "x".into(), "x".into()]);
    cena.seguir(&a).await;
    assert_eq!(cena.seguir(&depois).await, "agir: descer");
    let parou = "parar: Parei porque não consegui planejar esta tarefa.";
    assert_eq!(cena.seguir(&outra).await, parou);
}

/// Telefone e CPF seguidos, cada um com a máscara do campo, são dois campos preenchidos.
#[tokio::test]
async fn dois_campos_com_mascara_seguidos_nao_param_a_tarefa() {
    let escrever = |item: u32, texto: &str| {
        let escrever = format!(r#"{{"escrever": {{"item": {item}, "texto": "{texto}"}}}}"#);
        acao("preencher", &escrever)
    };
    let respostas = [
        escrever(1, "11987654321"),
        escrever(2, "12345678901"),
        fim(),
    ];
    let mut cena = cena(&respostas);
    let itens = [
        ["Telefone", "CPF"],
        ["Telefone | (11) 98765-4321", "CPF"],
        ["Telefone | (11) 98765-4321", "CPF | 123.456.789-01"],
    ];
    let telas = itens.map(|itens| tela("Cadastro", &itens, ""));
    assert_eq!(cena.seguir(&telas[0]).await, "agir: preencher");
    assert_eq!(cena.seguir(&telas[1]).await, "agir: preencher");
    assert_eq!(cena.seguir(&telas[2]).await, "conferir true");
    assert_eq!(cena.conducao.historia(), ["preencher", "preencher"]);
}

/// Pausar a música com o botão e, sem ver mudança, com o espaço, faria ela voltar a tocar.
#[tokio::test]
async fn depois_de_uma_acao_sem_efeito_a_proxima_na_mesma_tela_pergunta() {
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    let mut cena = cena(&[clicar(1), espaco, clicar(1)]);
    let a = entrada("");
    assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    let pergunta = "confirmar: apertar espaço [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(
        cena.feitos(),
        (vec!["clicar no 1 (a tela não mudou)".into()], true)
    );
    assert_eq!(cena.sim(&a).await, "agir: apertar espaço");
    // Com efeito, a dúvida acaba.
    assert_eq!(cena.seguir(&entrada("Parada")).await, "agir: clicar no 1");
}

/// O app pode reagir depois do prazo. A dúvida é só da tela parada.
#[tokio::test]
async fn a_reacao_que_chega_depois_do_prazo_tira_a_duvida() {
    let mut cena = cena(&[clicar(1), clicar(2), clicar(1)]);
    let a = tela("Entrada", &["Abrir", "Ler"], "");
    cena.seguir(&a).await;
    let mut rumo = "esperar".to_owned();
    while rumo == "esperar" {
        rumo = cena.ler(&a, 100, Resposta::Nenhuma).await;
    }
    assert_eq!((rumo.as_str(), cena.pedidos()), ("olhar", 2));
    let depois = tela("Entrada", &["Abrir", "Ler", "Nova"], "");
    // A decisão tomada antes da reação também já não vale.
    assert_eq!(cena.seguir(&depois).await, "agir: clicar no 1");

    // Os mesmos itens em outra janela também são outra tela.
    let mut cena = self::cena(&[clicar(1), clicar(2), clicar(2)]);
    cena.seguir(&a).await;
    let mut rumo = "esperar".to_owned();
    while rumo == "esperar" {
        rumo = cena.ler(&a, 100, Resposta::Nenhuma).await;
    }
    let outra = tela("Outra", &["Abrir", "Ler"], "");
    assert_eq!(cena.seguir(&outra).await, "agir: clicar no 2");
}

#[tokio::test]
async fn a_mesma_acao_sem_efeito_nao_e_feita_de_novo() {
    let itens = tela("Entrada", &["Abrir", "Ler", "Abrir"], "");
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    // Outra tecla e outro item de mesmo nome são outras ações.
    for (uma, outra) in [(rolar(), espaco), (clicar(1), clicar(3))] {
        let mut cena = self::cena(&[uma, outra]);
        cena.seguir(&itens).await;
        let pergunta = cena.seguir(&itens).await;
        assert!(pergunta.contains("[sem efeito: "), "{pergunta}");
    }
    // A intenção escrita de outro jeito não faz dela outra ação.
    let mut cena = cena(&[rolar(), acao("descer mais", r#"{"rolar": 3}"#)]);
    let a = entrada("");
    assert_eq!(cena.seguir(&a).await, "agir: descer");
    let parou = "parar: Tentei de dois jeitos e não consegui avançar. Parei neste passo: descer.";
    assert_eq!(cena.seguir(&a).await, parou);
    assert_eq!(cena.conducao.historia().len(), 1);
}

#[tokio::test]
async fn duas_respostas_que_nao_servem_param_a_tarefa() {
    let parou = "parar: Parei porque não consegui planejar esta tarefa.";
    let cortada = || {
        Ok(vec![
            Ok("{\"intencao\": ".into()),
            Err(Falha::RespostaCortada),
        ])
    };
    let casos: [(Planos, &str); 3] = [
        (
            vec![plano(&["não sei".into()]); 2],
            "a resposta não era um objeto JSON",
        ),
        (vec![plano(&[clicar(9)]); 2], "não há item 9 na tela"),
        (vec![cortada(), cortada()], "a resposta veio cortada"),
    ];
    for (respostas, porque) in casos {
        let mut cena = cena_de(respostas, 40);
        assert_eq!(cena.seguir(&entrada("")).await, parou);
        let feito = format!("(nada foi feito: {porque})");
        assert_eq!(cena.feitos(), (vec![feito], true));
    }
    // Uma que serve, no meio, com efeito, zera a conta.
    let mut cena = cena(&["x".into(), clicar(1), "x".into(), clicar(1)]);
    assert_eq!(cena.seguir(&entrada("")).await, "agir: clicar no 1");
    assert_eq!(cena.seguir(&mensagem("")).await, "agir: clicar no 1");
}

/// A resposta pode vir em várias linhas, com uma explicação antes.
#[tokio::test]
async fn a_resposta_em_varias_linhas_e_lida_inteira() {
    let linhas = [
        "Vou abrir.".into(),
        "```json".into(),
        clicar(1),
        "```".into(),
    ];
    let mut cena = cena_de(vec![plano(&linhas)], 40);
    assert_eq!(cena.seguir(&entrada("")).await, "agir: clicar no 1");
}

/// A falha do modelo volta como erro, sem perder o que já houve.
#[tokio::test]
async fn a_falha_do_modelo_volta_e_chamar_de_novo_tenta_outra_vez() {
    let no_meio = Ok(vec![Err(Falha::SemRede)]);
    let respostas = vec![Err(Falha::LimiteDeUso), no_meio, plano(&[clicar(1)])];
    let mut cena = cena_de(respostas, 40);
    let a = entrada("");
    assert_eq!(cena.seguir(&a).await, "falha LimiteDeUso");
    assert_eq!(cena.seguir(&a).await, "falha SemRede");
    assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    assert_eq!(cena.feitos(), (vec![], false));
}

/// Quem interrompe a espera pelo modelo não perde o que já foi feito nem ganha uma ação.
#[tokio::test]
async fn soltar_a_decisao_no_meio_nao_perde_nem_libera_nada() {
    let mut cena = cena(&[clicar(1), clicar(2)]);
    cena.seguir(&entrada("")).await;
    let depois = mensagem("");
    cena.ler(&depois, 100, Resposta::Nenhuma).await;
    cena.agora += Duration::from_millis(100);
    let mut esconder = igual;
    tokio::select! {
        biased;
        _ = cena.conducao.proximo(&depois, cena.agora, Resposta::Nenhuma, &mut esconder) => panic!("não esperou"),
        () = std::future::ready(()) => {}
    }
    assert_eq!(cena.pedidos(), 2);
    assert_eq!(cena.regras.0.lock().unwrap().len(), 1);
    assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.feitos().0, ["clicar no 1"]);
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
    assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, pergunta);
}

#[tokio::test]
async fn o_teto_de_acoes_so_segue_com_o_sim_da_pessoa() {
    let mut cena = cena_de(vec![plano(&[clicar(1)]); 5], 2);
    let telas = [entrada(""), mensagem("")];
    assert_eq!(cena.seguir(&telas[0]).await, "agir: clicar no 1");
    assert_eq!(cena.seguir(&telas[1]).await, "agir: clicar no 1");
    let teto = "parar: Já fiz 2 passos, e a tarefa não terminou. Por último, fiz: clicar no 1; \
                clicar no 1. Quer que eu continue?";
    assert_eq!(cena.seguir(&telas[0]).await, teto);
    assert_eq!(cena.sim(&telas[0]).await, teto);
    assert_eq!(cena.pedidos(), 2);
    assert_eq!(cena.ler(&telas[0], 100, Resposta::Continuar).await, "olhar");
    assert_eq!(cena.seguir(&telas[0]).await, "agir: clicar no 1");

    // Depois de continuar, a mesma ação sem efeito não sai, e o modelo lê por quê.
    let ler = tela("Entrada", &["Abrir", "Ler", "Fechar"], "");
    let respostas = [clicar(1), clicar(1), fim()].map(|linha| plano(&[linha]));
    let mut cena = cena_de(respostas.into(), 1);
    cena.seguir(&ler).await;
    assert!(cena.seguir(&ler).await.starts_with("parar: Já fiz 1 passo"));
    cena.ler(&ler, 100, Resposta::Continuar).await;
    assert_eq!(cena.seguir(&ler).await, "conferir false");
    let porque = "(não repetido, porque não mudou a tela: clicar no 1)";
    assert_eq!(cena.feitos().0[1], porque);

    // Continuar também esquece a falta de avanço de antes.
    let respostas = [clicar(1), "x".into(), clicar(3)].map(|linha| plano(&[linha]));
    let mut cena = cena_de(respostas.into(), 1);
    cena.seguir(&ler).await;
    assert!(cena.seguir(&ler).await.starts_with("parar: Já fiz 1 passo"));
    cena.ler(&ler, 100, Resposta::Continuar).await;
    let pergunta = "confirmar: clicar no 3 [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&ler).await, pergunta);
}

/// O texto é para a pessoa: as três últimas ações, com as palavras dela, e o singular.
#[tokio::test]
async fn o_teto_diz_o_que_foi_feito_em_palavras_comuns() {
    let na = |n: usize| tela("Entrada", &["Abrir", &format!("Item {n}")], "");
    let respostas = (1..=4).map(|n| plano(&[acao(&format!("a{n}"), r#"{"clicar": 1}"#)]));
    let mut cena = cena_de(respostas.collect(), 4);
    for n in 1..=4 {
        assert_eq!(cena.seguir(&na(n)).await, format!("agir: a{n}"));
    }
    // A última não muda a tela.
    let teto = "parar: Já fiz 4 passos, e a tarefa não terminou. Por último, fiz: a2; a3; a4, mas \
                não vi o resultado. Quer que eu continue?";
    assert_eq!(cena.seguir(&na(4)).await, teto);

    let mut cena = cena_de(vec![plano(&[clicar(1)])], 1);
    cena.seguir(&na(1)).await;
    let teto = "parar: Já fiz 1 passo, e a tarefa não terminou. Por último, fiz: clicar no 1. Quer \
                que eu continue?";
    assert_eq!(cena.seguir(&na(2)).await, teto);
}

/// "Continuar" só responde à pergunta do teto. Fora dela, não aumenta o que a tarefa pode fazer.
#[tokio::test]
async fn continuar_fora_de_hora_nao_libera_nada() {
    let telas = [entrada(""), mensagem("")];
    let mut cena = cena_de(vec![plano(&[clicar(1)]); 3], 2);
    let mut agiu = 0;
    let parou = loop {
        let rumo = cena.ler(&telas[agiu % 2], 100, Resposta::Continuar).await;
        agiu += usize::from(rumo.starts_with("agir"));
        assert!(agiu <= 2, "passou do teto");
        if rumo.starts_with("parar") {
            break rumo;
        }
    };
    assert!(parou.starts_with("parar: Já fiz 2 passos"), "{parou}");

    // Nem destrava uma parada por falta de avanço.
    let mut cena = self::cena(&["x".into(), "x".into(), clicar(1)]);
    let parou = cena.seguir(&telas[0]).await;
    assert!(parou.starts_with("parar: Parei porque"), "{parou}");
    let rumo = cena.ler(&telas[0], 100, Resposta::Continuar).await;
    assert_eq!((rumo, cena.pedidos()), (parou, 2));
}

/// O decisor avalia de novo depois do sim, e pode mudar de ideia.
#[tokio::test]
async fn depois_do_sim_o_decisor_ainda_pode_barrar() {
    struct Muda(fn() -> Result<Risco, SemAvaliacao>, Mutex<bool>);
    impl Decisor for Muda {
        fn avaliar(
            &self,
            _: &Proposta,
            _: Option<&str>,
            _: Option<&AppAberto>,
        ) -> Result<Risco, SemAvaliacao> {
            match std::mem::replace(&mut *self.1.lock().unwrap(), true) {
                false => Ok(Risco::Confirmar("isto envia algo".into())),
                true => (self.0)(),
            }
        }
    }
    let recusa = || Ok(Risco::Recusar("mexer no Terminal".into()));
    for (depois, parou) in [
        (
            recusa as fn() -> _,
            "parar: Parei porque não posso fazer isto: mexer no Terminal.",
        ),
        (
            || Err(SemAvaliacao),
            "parar: Parei porque não consegui checar o risco do passo.",
        ),
    ] {
        let mut cena = cena(&[]);
        let regras = Arc::new(Muda(depois, Mutex::default()));
        cena.conducao = ligar(modelo(vec![plano(&[clicar(1)])]), regras, 40);
        let pergunta = "confirmar: clicar no 1 [risco: isto envia algo]";
        assert_eq!(cena.seguir(&entrada("")).await, pergunta);
        assert_eq!(cena.sim(&entrada("")).await, parou);
    }
}

/// O que a tela mostrou vai à pergunta e à conferência numa linha só.
#[tokio::test]
async fn o_que_apareceu_sai_numa_linha_so() {
    let mut cena = cena(&[clicar(1), fim()]);
    cena.seguir(&tela("Entrada", &["Abrir"], "")).await;
    let depois = tela("Entrada", &["Abrir", "Novo\nitem |  Ana  Lima "], "");
    cena.seguir(&depois).await;
    let apareceu = Efeito::Aparece("botão: Novo item (Ana Lima)".into());
    assert!(cena.conducao.provados(&mut igual)[0].efeito == apareceu);
}

#[tokio::test]
async fn o_que_o_decisor_recusa_ou_nao_avalia_nao_segue() {
    let abrir = acao("abrir Terminal", r#"{"abrir": "Terminal"}"#);
    for (resposta, parou) in [
        (
            abrir,
            "parar: Parei porque não posso fazer isto: mexer no Terminal.",
        ),
        (
            acao("sem resposta", r#"{"rolar": 1}"#),
            "parar: Parei porque não consegui checar o risco do passo.",
        ),
    ] {
        assert_eq!(cena(&[resposta]).seguir(&entrada("")).await, parou);
    }
}

fn no(app: &str, identidade: Option<&str>) -> Tela {
    Tela {
        app: app.into(),
        identidade: identidade.map(Into::into),
        ..tela("Janela", &["Ok"], "")
    }
}

#[tokio::test]
async fn abrir_leva_as_identidades_ao_decisor_e_a_prova() {
    let abrir = acao("abrir a agenda", r#"{"abrir": "Calendar"}"#);
    let mut cena = cena(&[abrir.clone(), abrir, fim()]);
    let (mail, agenda) = (
        no("Mail", Some("com.apple.mail")),
        no("Calendário", Some("com.apple.iCal")),
    );
    assert_eq!(cena.conducao.citado(), None);
    cena.ler(&mail, 0, Resposta::Nenhuma).await;
    assert_eq!(cena.conducao.citado(), Some("Calendar"));
    let app = AppAberto {
        identidade: "com.apple.iCal".into(),
        nomes: vec!["Calendário".into()],
    };
    cena.conducao.identificar(" calendar", Some(app));
    assert_eq!(cena.seguir(&mail).await, "agir: abrir a agenda");
    assert_eq!(cena.conducao.citado(), None);
    // O app pode demorar mais que um clique para abrir, e um aviso não prova que ele abriu.
    for _ in 0..40 {
        let aviso = Tela {
            texto: "Bateria fraca".into(),
            ..mail.clone()
        };
        assert_eq!(cena.ler(&aviso, 100, Resposta::Nenhuma).await, "esperar");
    }
    // O começo continua a ser o Mail, também quando a leitura vem sem identidade.
    assert_eq!(cena.seguir(&agenda).await, "agir: abrir a agenda");
    let comeco = Some("com.apple.mail".to_owned());
    let aberto = Some(r#"com.apple.iCal ["Calendário"]"#.to_owned());
    let vistos = cena.regras.0.lock().unwrap().clone();
    assert_eq!(vistos, [(comeco.clone(), aberto.clone()), (comeco, aberto)]);
    cena.conducao.identificar("Calendar", None);
    assert_eq!(cena.seguir(&no("Calendário", None)).await, "conferir false");
}

/// Uma leitura que perdeu a identidade do app continua a ser do mesmo app.
#[tokio::test]
async fn a_leitura_sem_identidade_lembra_a_anterior() {
    let abrir = acao("abrir a agenda", r#"{"abrir": "Calendar"}"#);
    let mut cena = cena(&[abrir, fim()]);
    let app = AppAberto {
        identidade: "com.apple.iCal".into(),
        nomes: vec![],
    };
    cena.conducao.identificar("Calendar", Some(app));
    cena.seguir(&no("Mail", None)).await;
    let com = no("Calendário", Some("com.apple.iCal"));
    assert_eq!(cena.ler(&com, 100, Resposta::Nenhuma).await, "esperar");
    assert_eq!(cena.seguir(&no("Calendário", None)).await, "conferir true");
}

#[tokio::test]
async fn sem_identidade_no_comeco_o_decisor_sabe_que_falta() {
    let mut cena = cena(&[clicar(1), clicar(1)]);
    cena.seguir(&no("Mail", None)).await;
    cena.seguir(&no("Notas", Some("com.apple.Notes"))).await;
    assert_eq!(*cena.regras.0.lock().unwrap(), [(None, None), (None, None)]);
}

/// Uma janela vazia ainda pode estar se montando, e uma nova pode demorar como uma página.
#[tokio::test]
async fn a_espera_acaba_com_a_tela_parada_ou_no_prazo() {
    let vazia = tela("Mensagem", &[], "");
    for (depois, leituras, fim) in [
        (mensagem(""), 2, "conferir true"),
        (entrada("Lida"), 2, "conferir true"),
        (entrada(""), 16, "conferir false"),
        // O prazo de abrir, de 5 segundos.
        (vazia, 51, "conferir false"),
    ] {
        let mut cena = cena(&[clicar(1), self::fim()]);
        cena.seguir(&entrada("")).await;
        for _ in 1..leituras {
            assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, "esperar");
        }
        assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, fim);
    }
}

#[test]
fn a_configuracao_sem_prazo_sem_passos_ou_sem_modelo_e_recusada() {
    let com = |mudar: &str| {
        let mut bruta: Value = serde_json::from_str(
            r#"{"modelo": {"provedor": "teste", "modelo": "m"}, "passos": 1}"#,
        )
        .unwrap();
        let mudanca: Value = serde_json::from_str(mudar).unwrap();
        bruta
            .as_object_mut()
            .unwrap()
            .extend(mudanca.as_object().unwrap().clone());
        let configuracao: ConfiguracaoDaConducao = serde_json::from_value(bruta).unwrap();
        let provedores: [Arc<dyn modelo::Provedor>; 1] = [modelo(vec![])];
        let regras = Arc::new(Regras::default());
        Condutor::ligar(configuracao, &provedores, Arc::new(|_| {}), regras).err()
    };
    assert_eq!(com("{}"), None);
    for ruim in [
        r#"{"passos": 0}"#,
        r#"{"prazos": {"acao": 0}}"#,
        r#"{"prazos": {"abrir": 0}}"#,
        r#"{"modelo": {"provedor": "outro", "modelo": "m"}}"#,
    ] {
        assert_eq!(com(ruim), Some(Falha::Configuracao), "{ruim}");
    }
}

#[tokio::test]
async fn preparar_repassa_a_falha_da_chave() {
    let configuracao = r#"{"modelo": {"provedor": "teste", "modelo": "m"}, "passos": 1}"#;
    let configuracao = serde_json::from_str(configuracao).unwrap();
    let modelo = modelo(vec![]);
    let regras = Arc::new(Regras::default());
    let condutor = Condutor::ligar(configuracao, &[modelo], Arc::new(|_| {}), regras);
    let preparou = condutor.ok().unwrap().preparar().await;
    assert_eq!(preparou, Err(Falha::ChaveInvalida));
}

/// O tempo que passou e o que falta trocam de valor no meio da música. Isso não é uma lista que anda.
#[tokio::test]
async fn o_tempo_que_falta_nao_faz_o_relogio_provar_nada() {
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    let ler = |passou: &str, falta: &str| {
        let itens = [
            "Tocar ou pausar",
            &format!("Passou | {passou}"),
            &format!("Falta | -{falta}"),
        ];
        tela("Música", &itens, "")
    };
    let mut cena = cena(&[clicar(1), espaco.clone(), espaco]);
    let antes = ler("1:30", "1:31");
    assert_eq!(cena.seguir(&antes).await, "agir: clicar no 1");
    let parada = ler("1:31", "1:30");
    let rumo = cena.ler(&parada, 1000, Resposta::Nenhuma).await;
    assert_eq!(rumo, "esperar");
    let pergunta = "confirmar: apertar espaço [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&parada).await, pergunta);
}

/// Duas mensagens no mesmo minuto: só uma linha muda, e a hora nova é a da vizinha, que ficou igual.
#[tokio::test]
async fn uma_lista_com_horas_repetidas_tambem_anda() {
    for passou in [500, 900, 1000] {
        let mut cena = cena(&vec![clicar(1); 4]);
        let mut rumo = String::new();
        for (uma, outra) in [
            ("10:01", "10:01"),
            ("10:01", "10:02"),
            ("10:02", "10:02"),
            ("10:02", "10:03"),
        ] {
            let horas = [format!("Hora | {uma}"), format!("Hora | {outra}")];
            let itens = ["Responder", &horas[0], "Responder", &horas[1]];
            let tela = tela("Conversa", &itens, "");
            rumo = cena.ler(&tela, passou, Resposta::Nenhuma).await;
        }
        assert!(rumo.starts_with("parar: "), "{passou}: {rumo}");
    }
}

/// Uma hora certa desde o começo da conta, mas não desde a leitura anterior, não é uma música.
#[tokio::test]
async fn cada_batida_e_conferida_com_a_leitura_anterior() {
    let mut cena = cena(&vec![clicar(1); 4]);
    for (hora, passou) in [("10:01", 0), ("10:02", 500), ("10:03", 3000)] {
        let tela = tela("Conversa", &["Responder", &format!("Hora | {hora}")], "");
        let rumo = cena.ler(&tela, passou, Resposta::Nenhuma).await;
        assert_eq!(rumo, "olhar", "{hora}");
    }
}

/// Duas faixas com a mesma duração ficam paradas, e o relógio continua conhecido.
#[tokio::test]
async fn duracoes_repetidas_nao_escondem_o_relogio() {
    let mut cena = cena(&vec![clicar(1); 4]);
    let mut rumo = String::new();
    for tempo in ["1:07", "1:08", "1:09"] {
        let itens = [
            "Pausar",
            &format!("Tempo | {tempo}"),
            "Um | 3:45",
            "Dois | 3:45",
        ];
        let tela = tela("Música", &itens, "");
        rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
    }
    assert_eq!(rumo, "agir: clicar no 1");
}

/// Uma linha só, com começo e fim: a hora nova do começo já era a do fim. A lista andou.
#[tokio::test]
async fn uma_linha_com_comeco_e_fim_tambem_anda() {
    let mut cena = cena(&vec![clicar(1); 4]);
    for horas in ["10:01 às 10:02", "10:02 às 10:03", "10:03 às 10:04"] {
        let tela = tela("Agenda", &["Reservar", &format!("Vaga | {horas}")], "");
        let rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
        assert_eq!(rumo, "olhar", "{horas}");
    }
}

/// Um podcast em 2x anda dois segundos por segundo, e o clique não fez nada.
#[tokio::test]
async fn o_relogio_acelerado_tambem_nao_prova_nada() {
    let mut cena = cena(&[clicar(1), fim()]);
    let em = |t: u64| toca("Pausar", &format!("Tempo | 1:{:02}", 7 + t / 500));
    cena.ler(&em(0), 0, Resposta::Nenhuma).await;
    let mut rumo = cena.ler(&em(100), 100, Resposta::Nenhuma).await;
    assert_eq!(rumo, "agir: clicar no 1");
    for n in 1..30 {
        rumo = cena.ler(&em(100 + n * 300), 300, Resposta::Nenhuma).await;
        if rumo != "esperar" {
            break;
        }
    }
    assert_eq!(rumo, "conferir false");
    let historia = cena.conducao.historia();
    assert_eq!(historia, ["clicar no 1, mas não vi o resultado"]);
}

fn cortada(tela: &Tela) -> Tela {
    Tela {
        incompleta: true,
        ..tela.clone()
    }
}

/// De uma leitura cortada para uma inteira, o que faltava parece ter aparecido. No outro sentido,
/// parece ter sumido. Nada disso é resultado, e a ação seguinte pergunta.
#[tokio::test]
async fn uma_leitura_cortada_nao_prova_a_acao() {
    let inteira = tela("Entrada", &["Abrir", "Enviar", "Senha"], "3 novas");
    let parte = cortada(&tela("Entrada", &["Abrir"], ""));
    let outra_parte = cortada(&tela("Entrada", &["Abrir", "Enviar"], "x"));
    for (antes, depois) in [
        (&parte, &inteira),
        (&inteira, &parte),
        (&parte, &outra_parte),
    ] {
        let mut cena = cena(&[clicar(1), rolar(), rolar()]);
        assert_eq!(cena.seguir(antes).await, "agir: clicar no 1");
        let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
        assert_eq!(cena.seguir(depois).await, pergunta);
        let como = "clicar no 1 (não deu para ler a tela até o fim)";
        assert_eq!(cena.feitos().0, [como]);
        // Ler a mesma tela até o fim, ou cortada de outro jeito, também não tira a dúvida.
        let outra = if depois.incompleta { &inteira } else { &parte };
        assert_eq!(cena.sim(outra).await, "olhar");
        assert_eq!(cena.seguir(outra).await, pergunta);
        let historia = cena.conducao.historia();
        assert_eq!(historia, ["clicar no 1, mas não vi o resultado"]);
        assert!(cena.conducao.provados(&mut igual).is_empty());
    }
    // As duas inteiras, com a mesma mudança, provam.
    let mut cena = cena(&[clicar(1), rolar()]);
    cena.seguir(&tela("Entrada", &["Abrir"], "")).await;
    assert_eq!(cena.seguir(&inteira).await, "agir: descer");
}

/// O título vem também na leitura cortada, e o valor de um campo só vale se foi lido.
#[tokio::test]
async fn a_janela_nova_e_o_valor_do_campo_provam_tambem_numa_leitura_cortada() {
    let mut cena = cena(&[clicar(1), fim()]);
    cena.seguir(&entrada("")).await;
    // O fim não se confere numa tela que não foi lida inteira.
    let nova = cortada(&mensagem("Oi"));
    assert_eq!(cena.seguir(&nova).await, "conferir false");
    assert_eq!(cena.conducao.historia(), ["clicar no 1"]);
    let Efeito::Janela(titulo) = &cena.conducao.provados(&mut igual)[0].efeito else {
        panic!("outro efeito")
    };
    assert_eq!(titulo, "Mensagem");

    let escrever = acao("escrever", r#"{"escrever": {"item": 1, "texto": "Ana"}}"#);
    let com = |valor: &str| tela("Entrada", &[&format!("Para | {valor}"), "Cópia"], "Oi");
    let mut cena = self::cena(&[escrever, rolar(), fim()]);
    cena.seguir(&com("")).await;
    let depois = cortada(&tela("Entrada", &["Para | Ana"], ""));
    assert_eq!(cena.seguir(&depois).await, "agir: descer");
    assert_eq!(cena.conducao.historia(), ["escrever"]);
    // O que apareceu ou sumiu fora do campo pode ser só o corte.
    let efeito = &cena.conducao.provados(&mut igual)[0].efeito;
    assert!(matches!(efeito, Efeito::Aparece(texto) if texto.is_empty()));
}

/// Um item que faltou numa leitura não é um relógio que bateu.
#[tokio::test]
async fn uma_leitura_cortada_nao_conta_como_batida() {
    let mut cena = cena(&vec![clicar(1); 4]);
    for (tempo, corte) in [("1:07", false), ("1:08", true), ("1:09", false)] {
        let mut tela = toca("Pausar", &format!("Tempo | {tempo}"));
        tela.incompleta = corte;
        let rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
        assert_eq!(rumo, "olhar", "{tempo}");
    }
}

/// Um título ou um item comprido também é cortado.
#[tokio::test]
async fn o_efeito_tem_tamanho_fixo_em_qualquer_forma() {
    let longo = "ã".repeat(5000);
    for (antes, depois) in [
        (entrada(""), tela(&longo, &["Abrir"], "")),
        (
            tela("Entrada", &["Abrir", &longo], ""),
            tela("Entrada", &["Abrir"], ""),
        ),
        (
            tela("Entrada", &["Abrir"], ""),
            tela("Entrada", &["Abrir", &longo], ""),
        ),
    ] {
        let mut cena = cena(&[clicar(1), fim()]);
        cena.seguir(&antes).await;
        cena.seguir(&depois).await;
        let (Efeito::Janela(texto) | Efeito::Aparece(texto) | Efeito::Some(texto)) =
            &cena.conducao.provados(&mut igual)[0].efeito;
        assert_eq!(texto.chars().count(), 300);
    }
}

/// Uma leitura com este título e este número.
fn de(qual: u64) -> Origem {
    Origem {
        titulo: qual,
        leitura: qual,
        ..Origem::default()
    }
}

/// Tudo o que veio de uma tela anterior passa por quem esconde, com a janela de onde veio, na hora de
/// ir ao modelo. O que é guardado e as frases do código ficam como estavam.
#[tokio::test]
async fn o_que_veio_de_outra_tela_passa_por_quem_esconde() {
    let da = |janela: &str, nomes: &[&str]| tela(janela, nomes, "");
    let (conta, rosa) = (da("Conta", &["Abrir"]), da("Conta", &["Abrir", "Ver rosa"]));
    let outra = da("Rosa rosa", &["Abrir"]);
    let ver = || acao("ver a rosa (a tela não mudou)", r#"{"clicar": 1}"#);
    // O que a tela mostra depois da ação, a forma do efeito e a janela de onde ele veio.
    for (antes, depois, esperado, de_onde) in [
        (&conta, &rosa, Efeito::Aparece("botão: Ver •".into()), 2),
        (&rosa, &conta, Efeito::Some("botão: Ver •".into()), 1),
        (&conta, &outra, Efeito::Janela("Rosa •".into()), 2),
    ] {
        let mut cena = cena(&[ver(), fim()]);
        for (titulo, tela) in [(1, antes), (2, depois)] {
            cena.conducao
                .identificar_a_leitura(de(titulo), &tela.janela);
            cena.seguir(tela).await;
        }
        let mut vistos = Vec::new();
        let provados = cena.conducao.provados(&mut |antigo| {
            vistos.push((antigo.corte, antigo.origem.titulo));
            antigo.texto.replace("rosa", "•")
        });
        assert!(provados[0].efeito == esperado);
        assert_eq!(provados[0].intencao, "ver a • (a tela não mudou)");
        // Cada intenção da lista passa antes de tudo, para ensinar o que tirar das outras.
        assert_eq!(vistos, [(None, 1), (Some(300), de_onde), (None, 1)]);
        // Guardado inteiro, e escondido só na cópia.
        assert_eq!(
            cena.conducao.provados(&mut igual)[0].intencao,
            "ver a rosa (a tela não mudou)"
        );
    }
    // Com o teto de uma ação, continuar repete a que não teve efeito, e ela não sai de novo.
    let respostas = [ver(), ver(), fim()].map(|linha| plano(&[linha]));
    let mut cena = cena_de(respostas.into(), 1);
    let mut agora = Duration::ZERO;
    // A leitura de cada intenção que foi ao modelo, e as em que ele decidiu.
    let (mut lidas, mut decisoes) = (vec![], vec![]);
    for leitura in 1..=60 {
        agora += Duration::from_millis(100);
        cena.conducao.identificar_a_leitura(de(leitura), "Conta");
        let mut esconder = |antigo: Antigo| {
            lidas.push(antigo.origem.leitura);
            antigo.texto.replace("rosa", "•").replace("tela", "•")
        };
        let conducao = &mut cena.conducao;
        let rumo = conducao.proximo(&conta, agora, Resposta::Continuar, &mut esconder);
        if contar(rumo.await) == "olhar" {
            decisoes.push(leitura);
        }
    }
    assert_eq!(lidas[lidas.len() - 2..], decisoes);
    let esperados = [
        "ver a • (a • não mudou) (a tela não mudou)",
        "(não repetido, porque não mudou a tela: ver a • (a • não mudou))",
    ];
    assert_eq!(cena.feitos().0, esperados);
}

/// A intenção leva a leitura em que o modelo a escreveu, e não a que liberou a ação nem a que contou o
/// que houve. A janela pode passar a falar de senha entre elas.
#[tokio::test]
async fn cada_intencao_leva_a_leitura_em_que_foi_escrita() {
    let abrir = || acao("abrir", r#"{"abrir": "Notas"}"#);
    let (a, provou) = (entrada(""), mensagem(""));
    let outra = tela("Outra", &["Abrir", "Enviar", "Senha"], "");
    for (decisoes, depois, esperados) in [
        (vec![clicar(1), fim()], &provou, vec!["clicar no 1 de 1"]),
        (
            vec![abrir(), fim()],
            &outra,
            vec!["abrir de 1 (a tela mudou, mas não mostrou o resultado)"],
        ),
        (
            vec![abrir(), fim()],
            &a,
            vec!["abrir de 1 (a tela não mudou)"],
        ),
    ] {
        let mut cena = cena(&decisoes);
        let mut numero = 0;
        for (lida, chega) in [(&a, "agir"), (depois, "conferir")] {
            loop {
                numero += 1;
                cena.agora += Duration::from_millis(1500);
                cena.conducao
                    .identificar_a_leitura(de(numero), &lida.janela);
                let mut esconder =
                    |antigo: Antigo| format!("{} de {}", antigo.texto, antigo.origem.leitura);
                let agora = cena.agora;
                let conducao = &mut cena.conducao;
                let rumo = conducao.proximo(lida, agora, Resposta::Nenhuma, &mut esconder);
                let rumo = contar(rumo.await);
                if rumo.starts_with(chega) {
                    break;
                }
                assert!(numero < 40, "{rumo}");
            }
        }
        assert_eq!(cena.feitos().0, esperados);
        let mut esconder = |antigo: Antigo| antigo.origem.leitura.to_string();
        let provados = cena.conducao.provados(&mut esconder);
        assert!(provados.iter().all(|passo| passo.intencao == "1"));
    }
}

/// Quando a tarefa acaba, só fica o que a pessoa lê.
#[tokio::test]
async fn a_tarefa_que_acabou_esquece_o_que_leu() {
    let mut cena = cena(&[clicar(1), clicar(1), fim()]);
    let (a, b) = (entrada(""), mensagem(""));
    cena.seguir(&a).await;
    cena.seguir(&b).await;
    assert_eq!(cena.feitos().0, ["clicar no 1"]);
    assert_eq!(cena.conducao.provados(&mut igual).len(), 1);
    cena.conducao.esquecer();
    assert!(cena.conducao.provados(&mut igual).is_empty());
    assert_eq!(cena.conducao.historia(), ["clicar no 1"]);
    cena.seguir(&a).await;
    assert!(cena.feitos().0.is_empty());
}

/// O número do título é a janela. O app é o mesmo como no sim, também sem nome nem identidade.
#[test]
fn a_janela_de_uma_leitura_e_comparada_pelo_app_e_pelo_titulo() {
    let da = |app: &str, identidade: Option<&str>, titulo| Origem {
        app: app.into(),
        identidade: identidade.map(Into::into),
        titulo,
        leitura: titulo,
        escondida: false,
    };
    let notas = da("Notas", Some("com.exemplo.notas"), 1);
    for (outra, mesma) in [
        (da("Notes", Some("COM.exemplo.notas "), 1), true),
        (da("notas", None, 1), true),
        (da("Notas", Some("com.outro.app"), 1), false),
        (da("Notes", None, 1), false),
        (da("Notas", Some("com.exemplo.notas"), 2), false),
    ] {
        assert_eq!(notas.mesma_janela(&outra), mesma);
        assert_eq!(outra.mesma_janela(&notas), mesma);
    }
    assert!(da("", None, 1).mesma_janela(&da("", None, 1)));
}

/// O texto guardado fica inteiro na memória. Sem `Debug`, ele não sai num log nem numa falha de
/// teste, e o compilador não deixa imprimir o tipo que o tem.
#[test]
fn o_texto_guardado_nao_tem_como_ser_impresso() {
    struct Tipo<T>(std::marker::PhantomData<T>);
    trait Imprime {
        const IMPRIME: bool = false;
    }
    impl<T> Imprime for Tipo<T> {}
    // Esta só existe para quem tem `Debug`, e ganha da outra.
    impl<T: std::fmt::Debug> Tipo<T> {
        const IMPRIME: bool = true;
    }
    let guardam = [
        Tipo::<plano::Conducao>::IMPRIME,
        Tipo::<plano::Passo>::IMPRIME,
        Tipo::<Efeito>::IMPRIME,
        Tipo::<Tela>::IMPRIME,
        Tipo::<Antigo<'static>>::IMPRIME,
    ];
    assert_eq!(guardam, [false; 5]);
    assert_eq!([Tipo::<String>::IMPRIME], [true]);
}

/// O app na frente prova numa leitura cortada, e a pergunta repetida não cita o que só faltava.
#[tokio::test]
async fn o_app_na_frente_prova_na_cortada_e_a_repetida_nao_cita_o_que_faltava() {
    let abrir = || acao("enviar", r#"{"abrir": "Mail"}"#);
    let mut cena = cena(&[abrir(), abrir()]);
    let antes = cortada(&entrada(""));
    let inteira = entrada("Recado antigo");
    cena.seguir(&antes).await;
    assert_eq!(cena.sim(&antes).await, "agir: enviar");
    let pergunta = "confirmar: enviar [risco: isto envia algo] [já feita: enviar > ]";
    assert_eq!(cena.seguir(&inteira).await, pergunta);
    assert_eq!(cena.conducao.historia(), ["enviar"]);
    assert!(cena.conducao.provados(&mut igual)[0].acao == Acao::Abrir("Mail".into()));
}

#[tokio::test]
async fn a_duvida_traz_a_acao_sem_efeito_com_o_item() {
    let mut cena = cena(&[clicar(1), rolar()]);
    let a = entrada("");
    cena.seguir(&a).await;
    for _ in 0..100 {
        cena.agora += Duration::from_millis(100);
        let rumo = cena
            .conducao
            .proximo(&a, cena.agora, Resposta::Nenhuma, &mut igual)
            .await;
        if let Ok(Rumo::Confirmar(_, duvida)) = rumo {
            let ultima = duvida.sem_efeito.unwrap();
            assert!(ultima.acao == Acao::Clicar("Abrir".into()));
            assert!(ultima.alvo == Some((0, a.elementos[0].clone())));
            return;
        }
    }
    panic!("sem pergunta");
}

#[tokio::test]
async fn as_acoes_provadas_vem_na_ordem_em_que_foram_feitas() {
    let mut cena = cena(&[clicar(1), clicar(2), fim()]);
    for tela in [
        entrada(""),
        tela("Mensagem", &["Voltar", "Abrir"], ""),
        entrada("Lida"),
    ] {
        cena.seguir(&tela).await;
    }
    let provados = cena.conducao.provados(&mut igual);
    let intencoes = provados.iter().map(|passo| passo.intencao.as_str());
    assert_eq!(
        intencoes.collect::<Vec<_>>(),
        ["clicar no 1", "clicar no 2"]
    );
}

/// Quem esconde uma parte da tela a entrega como veio, e a que chega à condução é a mesma.
#[tokio::test]
async fn a_pergunta_se_perde_se_a_tela_como_veio_e_outra() {
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
    let escondida = entrada("[oculto1]");
    let visto = entrada("às 14:32");
    let outra = |janela: &str, nome: &str, texto: &str| tela(janela, &[nome], texto);
    let passou = Duration::from_secs(60);
    let parou = "parar: Parei porque a tela não para de mudar. Espere ela parar e peça outra vez.";
    let mut cena = cena(&vec![clicar(2); 4]);
    // Sem uma pergunta aberta, nada muda.
    cena.ler(&escondida, 100, Resposta::Nenhuma).await;
    let muda = outra("Outra", "Abrir", "");
    cena.conducao.conferir_a_pergunta(&visto, &muda, passou);
    let mudancas = [
        outra("Outra", "Abrir", "às 14:32"),
        entrada("às 15:32"),
        tela("Entrada", &["Abrir", "Enviar já", "Senha"], "às 14:32"),
    ];
    for (vez, depois) in (1..).zip(&mudancas) {
        assert_eq!(cena.seguir(&escondida).await, pergunta);
        assert_eq!(cena.pedidos(), vez);
        cena.conducao.conferir_a_pergunta(&visto, depois, passou);
        let rumo = cena.sim(&escondida).await;
        assert_eq!(rumo, if vez < 3 { "olhar" } else { parou });
    }

    // Um relógio que anda no tempo certo não a desfaz.
    let mut cena = self::cena(&[clicar(2)]);
    assert_eq!(cena.seguir(&escondida).await, pergunta);
    let depois = entrada("às 14:33");
    cena.conducao.conferir_a_pergunta(&visto, &depois, passou);
    assert_eq!(cena.sim(&escondida).await, "agir: clicar no 2");
}

/// A mesma janela chega com outro título se quem a esconde passa a esconder mais.
#[tokio::test]
async fn o_titulo_trocado_nao_e_uma_janela_nova() {
    let com = |janela: &str| tela(janela, &["Abrir", "Enviar"], "");
    let (antes, depois) = (com("Conta rosa"), com("Conta [oculto1]"));
    for outro in [false, true] {
        let mut cena = cena(&[clicar(1), rolar(), rolar()]);
        cena.conducao.identificar_a_leitura(de(1), "Conta rosa");
        assert_eq!(cena.seguir(&antes).await, "agir: clicar no 1");
        let titulo = if outro { 2 } else { 1 };
        cena.conducao
            .identificar_a_leitura(de(titulo), "Conta [oculto1]");
        // Também depois da espera, com a ação que não mudou a tela.
        let duvida = "confirmar: descer [sem efeito: clicar no 1]";
        let esperado = if outro { "agir: descer" } else { duvida };
        assert_eq!(cena.seguir(&depois).await, esperado);
        assert_eq!(cena.conducao.provados(&mut igual).len(), usize::from(outro));
    }

    // Entre a decisão e a ação, entre a pergunta e o sim, e depois de uma ação sem efeito.
    let mut cena = cena(&[clicar(1), clicar(2)]);
    cena.conducao.identificar_a_leitura(de(1), "Conta rosa");
    cena.ler(&antes, 100, Resposta::Nenhuma).await;
    cena.conducao
        .identificar_a_leitura(de(1), "Conta [oculto1]");
    let rumo = cena.ler(&depois, 100, Resposta::Nenhuma).await;
    assert_eq!(rumo, "agir: clicar no 1");
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo] [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&depois).await, pergunta);
    cena.conducao
        .identificar_a_leitura(de(1), "Conta [oculto2]");
    let rumo = cena.sim(&com("Conta [oculto2]")).await;
    assert_eq!(rumo, "agir: clicar no 2");
}

/// A dúvida da ação sem efeito fica com a janela certa, vazia no fim do prazo ou de mesmo nome à vista.
#[tokio::test]
async fn a_acao_sem_efeito_guarda_a_janela_em_que_ficou() {
    let com = |janela: &str| tela(janela, &["Abrir", "Enviar"], "");
    let duvida = "confirmar: descer [sem efeito: clicar no 1]";
    let vazia = tela("Outra", &[], "");
    for (fim, qual) in [(vazia, 1), (com("Conta [oculto1]"), 2)] {
        let mut cena = cena(&[clicar(1), rolar(), rolar()]);
        let conta = com("Conta [oculto1]");
        cena.conducao.identificar_a_leitura(de(1), &conta.janela);
        assert_eq!(cena.seguir(&conta).await, "agir: clicar no 1");
        cena.conducao.identificar_a_leitura(de(2), &fim.janela);
        while cena.ler(&fim, 100, Resposta::Nenhuma).await == "esperar" {}
        cena.conducao.identificar_a_leitura(de(qual), "Conta rosa");
        assert_eq!(cena.seguir(&com("Conta rosa")).await, duvida, "{qual}");
    }
}

/// O que não foi lido na cortada pode ser o que a pessoa não aprovou.
#[tokio::test]
async fn o_sim_dado_a_uma_tela_inteira_nao_vale_para_a_cortada() {
    let mut cena = cena(&[clicar(2), clicar(2)]);
    cena.seguir(&entrada("")).await;
    assert_eq!(cena.sim(&cortada(&entrada(""))).await, "olhar");
}

/// Na leitura cortada, a máscara esconde o que o campo já tinha. Na seguinte, inteira, ele reaparece.
#[tokio::test]
async fn o_que_o_campo_ja_tinha_escondido_na_cortada_nao_prova_a_escrita() {
    let escrever = acao("escrever", r#"{"escrever": {"item": 1, "texto": "Ana"}}"#);
    let com = |valor: &str| tela("Entrada", &[&format!("Para | {valor}"), "Cópia"], "Oi");
    for (valor, rumo) in [
        ("Ana Souza", "confirmar: descer [sem efeito: escrever]"),
        ("Ana", "agir: descer"),
    ] {
        let mut cena = cena(&[escrever.clone(), rolar()]);
        cena.seguir(&cortada(&com("[oculto1]"))).await;
        assert_eq!(cena.seguir(&com(valor)).await, rumo, "{valor}");
        assert_eq!(
            cena.conducao.provados(&mut igual).len(),
            usize::from(valor == "Ana")
        );
    }
    // Na ordem contrária nada reaparece, e o que o app completou continua provando.
    let mut cena = cena(&[escrever, rolar()]);
    cena.seguir(&com("")).await;
    assert_eq!(cena.seguir(&cortada(&com("Ana, "))).await, "agir: descer");
}

#[tokio::test]
async fn uma_linha_em_branco_nao_toma_o_lugar_do_que_sumiu() {
    let mut cena = cena(&[clicar(1), fim()]);
    let com = |texto: &str| tela("Entrada", &["Abrir"], texto);
    cena.seguir(&com("Olá\n  \nRascunho")).await;
    cena.seguir(&com("Olá")).await;
    assert!(cena.conducao.provados(&mut igual)[0].efeito == Efeito::Some("Rascunho".into()));
}
