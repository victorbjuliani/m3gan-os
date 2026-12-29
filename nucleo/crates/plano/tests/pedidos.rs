//! O pedido que vai ao modelo, byte a byte. A lista nova do que já foi feito está no código, e só a
//! medição a liga (issue 263).

mod comum;

use comum::*;
use plano::Resposta;

/// Tarefas que passam por cada linha que a lista pode ter.
async fn pedidos() -> String {
    let escrever = || {
        acao(
            "preencher",
            r#"{"escrever": {"item": 3, "texto": "rosa9"}}"#,
        )
    };
    let abrir = || acao("abrir as notas", r#"{"abrir": "Notas"}"#);
    let apertar = || acao("salvar", r#"{"apertar": ["cmd", "s"]}"#);
    let entrada = |texto: &str| tela("Entrada", &["Abrir", "Ler", "Busca | vazia"], texto);
    let mensagem = |texto: &str| tela("Mensagem", &["Voltar", "Ler | selecionado", "Busca"], texto);
    let escrita = tela("Entrada", &["Abrir", "Ler", "Busca | rosa9"], "Lida");
    let mut cortada = mensagem("");
    cortada.incompleta = true;
    let mut cortada_antes = entrada("");
    cortada_antes.incompleta = true;
    let mut vazia = entrada("");
    vazia.elementos.clear();
    let mut cenas = vec![];
    for (respostas, telas) in [
        (
            vec![
                clicar(1),
                rolar(),
                "não sei".into(),
                clicar(2),
                escrever(),
                apertar(),
                fim(),
            ],
            vec![
                entrada(""),
                mensagem(""),
                mensagem("2 mensagens\nOi, \"Ana\""),
                entrada("Lida"),
                escrita.clone(),
                mensagem("Salva"),
            ],
        ),
        // A tela mudou sem o resultado, e depois não mudou.
        (
            vec![abrir(), clicar(1), rolar(), fim()],
            vec![entrada(""), mensagem(""), entrada("")],
        ),
        (
            vec![clicar(1), rolar(), fim()],
            vec![entrada(""), entrada(""), mensagem("")],
        ),
        (
            vec![clicar(1), rolar(), fim()],
            vec![entrada(""), vazia, mensagem("")],
        ),
        (
            vec![clicar(1), rolar(), fim()],
            vec![mensagem(""), cortada, entrada("")],
        ),
        // Deu certo, sem nada de novo para citar: o campo já tinha o texto, e saiu um de dois itens iguais.
        (
            vec![escrever(), rolar(), fim()],
            vec![escrita.clone(), escrita.clone(), mensagem("")],
        ),
        (
            vec![clicar(1), rolar(), fim()],
            vec![
                tela("Entrada", &["Apagar", "Ata", "Ata"], ""),
                tela("Entrada", &["Apagar", "Ata"], ""),
                mensagem(""),
            ],
        ),
        // E com a leitura de antes cortada.
        (
            vec![escrever(), rolar(), fim()],
            vec![cortada_antes, escrita.clone(), mensagem("")],
        ),
        // A conferência não aceitou o fim.
        (
            vec![fim(), clicar(1), fim()],
            vec![entrada(""), entrada(""), mensagem("")],
        ),
    ] {
        let mut cena = cena(&respostas);
        for tela in &telas {
            if cena.seguir(tela).await.starts_with("confirmar") {
                cena.sim(tela).await;
            }
        }
        cenas.push(cena);
    }
    // Depois do teto, a mesma ação sem efeito não sai de novo.
    let respostas = [clicar(1), clicar(1), fim()].map(|linha| plano(&[linha]));
    let mut cena = cena_de(respostas.into(), 1);
    cena.seguir(&entrada("")).await;
    cena.seguir(&entrada("")).await;
    cena.ler(&entrada(""), 100, Resposta::Continuar).await;
    cena.seguir(&entrada("")).await;
    cenas.push(cena);
    let mut todos = String::new();
    for cena in &cenas {
        for (instrucoes, conteudo, raciocinio) in &*cena.modelo.pedidos.lock().unwrap() {
            todos += &format!("{instrucoes}\n{conteudo}\n{raciocinio:?}\n\n");
        }
    }
    todos
}

/// O arquivo foi gravado com o código de antes da lista nova.
#[tokio::test]
async fn com_a_lista_nova_desligada_o_pedido_e_o_de_antes_byte_a_byte() {
    let pedidos = pedidos().await;
    if let Ok(arquivo) = std::env::var("GRAVAR_PEDIDOS") {
        std::fs::write(arquivo, &pedidos).unwrap();
    }
    assert!(pedidos == include_str!("pedidos_de_hoje.txt"), "{pedidos}");
}
