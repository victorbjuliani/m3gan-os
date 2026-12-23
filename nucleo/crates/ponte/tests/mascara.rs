//! O que sai do Mac: nenhum segredo da tela ou do pedido chega ao modelo.

mod comum;

use std::sync::Arc;
use std::time::Duration;

use comum::*;
use m3gan_ponte::{Agora, Andamento, Escolha, RespostaDaPessoa, TarefaEmAndamento};
use plano::Tela;
use tokio::time::sleep;

const ABRIR: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#;

/// Lê a tela uma vez e devolve o que o modelo do plano recebeu.
async fn enviado(pedido: &str, tela: Tela) -> String {
    let (tarefa, modelo) = tarefa(pedido, vec![plano(&[ABRIR])]);
    tarefa.proximo_ate(tela, None).await.unwrap();
    let pedidos = modelo.pedidos.lock().unwrap();
    pedidos.first().cloned().unwrap_or_default()
}

/// Como [`enviado`], para uma tela que pode parar a tarefa antes de chamar o modelo.
async fn enviado_ou_nada(tela: Tela) -> String {
    let (tarefa, modelo) = tarefa("lê", vec![plano(&[ABRIR])]);
    let _ = tarefa.proximo_ate(tela, None).await.unwrap();
    let pedidos = modelo.pedidos.lock().unwrap();
    pedidos.first().cloned().unwrap_or_default()
}

/// Lê a mesma tela até a ponte pedir algo além de olhar ou esperar.
async fn seguir(
    tarefa: &Arc<TarefaEmAndamento>,
    tela: &Tela,
    resposta: Option<RespostaDaPessoa>,
) -> Andamento {
    let mut resposta = resposta;
    for _ in 0..500 {
        let andamento = tarefa
            .clone()
            .proximo_ate(tela.clone(), resposta.take())
            .await
            .unwrap();
        match andamento.agora {
            Agora::OlharDeNovo => {}
            Agora::Esperar => sleep(Duration::from_millis(20)).await,
            _ => return andamento,
        }
    }
    panic!("a tarefa não saiu do lugar");
}

/// Como [`seguir`], dizendo sim a cada confirmação.
async fn com_o_sim(tarefa: &Arc<TarefaEmAndamento>, tela: &Tela) -> Andamento {
    let andamento = seguir(tarefa, tela, None).await;
    match andamento.agora {
        Agora::Confirmar { pergunta, .. } => seguir(tarefa, tela, sim(pergunta)).await,
        _ => andamento,
    }
}

fn sim(pergunta: u64) -> Option<RespostaDaPessoa> {
    let escolha = Escolha::Sim;
    Some(RespostaDaPessoa { pergunta, escolha })
}

#[tokio::test]
async fn nenhum_segredo_chega_ao_plano_a_escolha_ou_a_conferencia() {
    let segredos = [
        "4111 1111",
        "sk-inventada",
        "margarida",
        "482913",
        "77665544",
        "99887766",
    ];
    let com = |texto: &str| {
        let texto = format!(
            "Pedido da Ana\nUm\nDois\nTrês\nCartão 4111 1111 1111 1111\nUse sk-inventada-1234567890abc\nSenha:\nmargarida\nAté logo\nCinco\nSeis\n{texto}"
        );
        let mut tela = tela(
            "Conta 77665544",
            &[
                "Abrir",
                "Abrir",
                "Um",
                "Dois",
                "Código 482913",
                "Sair",
                "Sete",
                "Oito",
            ],
            &texto,
        );
        tela.elementos[0].detalhe = Some("da Ana".into());
        tela.elementos[1].detalhe = Some("pedido 99887766".into());
        tela
    };
    let fins = [Resposta::Diz(0, 0.9)];
    let planos = vec![plano(&[ABRIR])];
    let (tarefa, modelo) = tarefa_com("lê o pedido 99887766", planos, Some((1, 0.95)), &fins);
    let andamento = com_o_sim(&tarefa, &com("")).await;
    let Agora::Agir { liberado, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    // Quem executa acha o elemento pelo número, e o nome dele continua o mesmo.
    let alvo = liberado.tirar_se(false).unwrap().alvo.unwrap();
    assert_eq!((alvo.numero, alvo.nome.as_str()), (2, "Abrir"));
    assert_eq!(
        nome(&seguir(&tarefa, &com("Lida"), None).await.agora),
        "concluído"
    );

    let enviados = [&modelo.pedidos, &modelo.escolhas, &modelo.conferencias];
    let enviados = enviados.map(|lista| lista.lock().unwrap().clone());
    for lista in &enviados {
        let [enviado] = &lista[..] else {
            panic!("chamou {} vezes", lista.len());
        };
        for segredo in segredos {
            assert!(!enviado.contains(segredo), "{segredo}: {enviado}");
        }
        assert!(enviado.contains("da Ana"), "{enviado}");
    }
    for util in ["Pedido da Ana", "Sair", "lê o pedido"] {
        assert!(enviados[0][0].contains(util), "{util}: {}", enviados[0][0]);
    }
}

#[tokio::test]
async fn no_texto_longo_so_sai_o_trecho_do_segredo_e_os_vizinhos() {
    for (texto, sai, fica) in [
        // O segredo no trecho vizinho, antes ou depois, com linha em branco no meio.
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\nSenha:\nmargarida\nAté logo\nQuatro\nCinco\nTchau",
            "margarida",
            "Oi, Ana",
        ),
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\nSenha:\n\n  \nmargarida\nAté logo\nQuatro\nCinco\nTchau",
            "margarida",
            "Tchau",
        ),
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\nmargarida\né a sua senha\nAté logo\nQuatro\nCinco\nTchau",
            "margarida",
            "Tchau",
        ),
        (
            "Oi, Ana. Bom dia! Um! Dois! Três! A senha é esta. margarida. Até logo. Quatro! Cinco! Tchau",
            "margarida",
            "Tchau",
        ),
        (
            "Oi, Ana. Bom dia! Um! Dois! Três! A senha é esta? margarida? Até logo. Quatro! Cinco! Tchau",
            "margarida",
            "Tchau",
        ),
        (
            "Um! Dois! Três! A senha é margarida! Quatro! Cinco! Seis!",
            "margarida",
            "Um! ",
        ),
        // Um número no trecho não encurta o que sai.
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\nSenha:\n482913 margarida\nAté logo\nQuatro\nCinco\nTchau",
            "margarida",
            "Tchau",
        ),
        // O código partido em duas linhas.
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\nCódigo de barras\n48 29\nQuatro\nCinco\nSeis\nAté logo",
            "48 29",
            "Oi, Ana",
        ),
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\nfinal do cartão\n1234\nQuatro\nCinco\nSeis\nAté logo",
            "1234",
            "Até logo",
        ),
        (
            "Oi, Ana\nBom dia\nUm\nDois\nTrês\n4111 1111\n1111 1111\nQuatro\nCinco\nSeis\nAté logo",
            "1111",
            "Bom dia",
        ),
        // Sem palavra que anuncie, um número curto fica: é uma planilha.
        ("Total\n1500\n2300\n", "nada disto", "1500\\n2300"),
        (
            "Reunião em 22/12/2026 às 14:30\n",
            "nada disto",
            "22/12/2026 às 14:30",
        ),
    ] {
        let enviado = enviado("lê", tela("Entrada", &["Abrir"], texto)).await;
        assert!(!enviado.contains(sai), "{texto:?}: {enviado}");
        assert!(enviado.contains(fica), "{texto:?}: {enviado}");
    }
}

#[tokio::test]
async fn o_rotulo_que_so_nomeia_o_segredo_continua_na_tela() {
    let rotulos = [
        "Alterar senha",
        "Esqueci a minha senha",
        "Código de verificação",
        "Número do cartão",
        "ENTRAR",
        "Senha:",
    ];
    let enviado = enviado("entra na conta", tela("Redefinir senha", &rotulos, "")).await;
    for rotulo in rotulos.iter().chain(&["Redefinir senha"]) {
        assert!(
            enviado.contains(&format!(r#""{rotulo}""#)),
            "{rotulo}: {enviado}"
        );
    }
}

#[tokio::test]
async fn elemento_com_segredo_ou_ao_lado_do_rotulo_dele_nao_vai() {
    for (elementos, sai) in [
        (vec!["Senha margarida", "Sair"], "margarida"),
        (vec!["senha123", "Sair"], "senha123"),
        // Ao lado do rótulo, até uma palavra comum pode ser a senha.
        (vec!["Senha", "margarida", "Sair"], "margarida"),
        (vec!["Sua senha é margarida", "Sair"], "margarida"),
        (vec!["Código de verificação", "X7K9", "Sair"], "X7K9"),
        (vec!["Número do cartão", "1234", "Sair"], "1234"),
        (vec!["4111 1111 1111 1111", "Sair"], "4111"),
    ] {
        let enviado = enviado("lê", tela("Entrada", &elementos, "")).await;
        assert!(!enviado.contains(sai), "{elementos:?}: {enviado}");
        assert!(enviado.contains(r#""Sair""#), "{elementos:?}: {enviado}");
    }
    // O segredo do anterior não mexe no nome do seguinte.
    let elementos = ["Caderno", "Caneta", "Total", "cartão final 1234", "Fatura"];
    let planilha = enviado("lê", tela("Entrada", &elementos, "")).await;
    for fica in ["Caderno", "Caneta", "Fatura"] {
        assert!(
            planilha.contains(&format!(r#""{fica}""#)),
            "{fica}: {planilha}"
        );
    }
    assert!(!planilha.contains("1234"), "{planilha}");
    // O anúncio vale para os dois seguintes, mesmo se o próprio nome foi escondido.
    let elementos = ["Sua senha é margarida", "X7K9", "Um", "Sala azul"];
    let depois = enviado("lê", tela("Entrada", &elementos, "")).await;
    assert!(
        !depois.contains("X7K9") && depois.contains("Sala azul"),
        "{depois}"
    );
    // O papel vem do app lido, e também passa pelas regras.
    let mut pelo_papel = tela("Entrada", &["Sair"], "");
    pelo_papel.elementos[0].papel = "senha margarida".into();
    let depois = enviado("lê", pelo_papel).await;
    assert!(!depois.contains("margarida"), "{depois}");
    // O detalhe também anuncia.
    let mut pelo_detalhe = tela("Entrada", &["Campo", "X7K9"], "");
    pelo_detalhe.elementos[0].detalhe = Some("Código de verificação".into());
    let depois = enviado("lê", pelo_detalhe).await;
    assert!(!depois.contains("X7K9"), "{depois}");
    // E é escondido.
    let mut com_detalhe = tela("Entrada", &["Senha", "Sair"], "");
    com_detalhe.elementos[0].detalhe = Some("X7K9".into());
    let enviado = enviado("lê", com_detalhe).await;
    assert!(
        !enviado.contains("X7K9") && enviado.contains(r#""Senha""#),
        "{enviado}"
    );
}

#[tokio::test]
async fn o_sim_nao_passa_para_uma_tela_que_so_muda_no_segredo() {
    let enviar =
        r#"{"intencao": "enviar", "acao": {"clicar": "Enviar"}, "efeito": {"aparece": "Enviada"}}"#;
    let para = |conta: &str| {
        tela(
            "Transferir",
            &["Enviar", &format!("Conta {conta}")],
            &format!("Para {conta}"),
        )
    };
    let numero = |andamento: Andamento| match andamento.agora {
        Agora::Confirmar { pergunta, .. } => pergunta,
        outro => panic!("veio {}", nome(&outro)),
    };
    let (tarefa, _) = tarefa("transfere", vec![plano(&[enviar])]);
    let pergunta = numero(seguir(&tarefa, &para("48291377"), None).await);
    // Mudou só a conta: pede de novo.
    let pergunta = numero(seguir(&tarefa, &para("55667788"), sim(pergunta)).await);
    let andamento = seguir(&tarefa, &para("55667788"), sim(pergunta)).await;
    assert_eq!(nome(&andamento.agora), "agir");
}

#[tokio::test]
async fn o_nome_mascarado_serve_de_alvo_e_o_original_nao_chega_ao_swift() {
    // O pedido não tem segredo, então a primeira marca é a da primeira linha.
    let linha = |n: u32| {
        format!(
            r#"{{"intencao": "abrir [oculto {n}]", "acao": {{"clicar": "Conta [oculto {n}]"}}, "efeito": {{"aparece": "Lida"}}}}"#
        )
    };
    let contas = tela(
        "Contas",
        &["Conta 48291377", "Conta 55667788", "Conta 48291377"],
        "",
    );
    // Dois elementos iguais continuam iguais, e a pessoa escolhe. O outro é único.
    let (tarefa_um, _) = tarefa("abre a conta", vec![plano(&[&linha(2)])]);
    let andamento = com_o_sim(&tarefa_um, &contas).await;
    let Agora::Agir { liberado, passo } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    assert_eq!(passo.intencao, "abrir [oculto 2]");
    assert_eq!(liberado.tirar_se(false).unwrap().alvo.unwrap().numero, 2);

    let (tarefa_dois, _) = tarefa("abre a conta", vec![plano(&[&linha(1)])]);
    let andamento = seguir(&tarefa_dois, &contas, None).await;
    let Agora::Escolher { opcoes, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    assert_eq!(
        opcoes.iter().map(|um| um.numero).collect::<Vec<_>>(),
        [1, 3]
    );
    assert!(opcoes.iter().all(|um| um.nome == "Conta [oculto 1]"));
}

#[tokio::test]
async fn passo_que_escreveria_ou_abriria_o_que_foi_escondido_para_a_tarefa() {
    for acao in [
        r#"{"escrever": {"alvo": "Abrir", "texto": "meu telefone é [oculto 1]"}}"#,
        r#"{"abrir": "exemplo.com/[oculto 1]"}"#,
        // O modelo pode copiar a marca errado.
        r#"{"escrever": {"alvo": "Abrir", "texto": "[Oculto 1]"}}"#,
        r#"{"escrever": {"alvo": "Abrir", "texto": "oi [ oculto ]"}}"#,
        r#"{"abrir": "exemplo.com/[oculto"}"#,
    ] {
        let passo =
            format!(r#"{{"intencao": "seguir", "acao": {acao}, "efeito": {{"aparece": "Lida"}}}}"#);
        let (tarefa, modelo) = tarefa("escreve 11999998888", vec![plano(&[&passo])]);
        let entrada = tela("Entrada", &["Abrir"], "");
        for _ in 0..3 {
            let andamento = seguir(&tarefa, &entrada, None).await;
            let Agora::Parar { texto } = andamento.agora else {
                panic!("veio {}", nome(&andamento.agora));
            };
            assert_eq!(
                texto,
                "Parei porque este passo usa um dado que eu escondi do modelo de IA. Faça esta parte você."
            );
        }
        assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
    }
}

#[tokio::test]
async fn pedido_que_e_todo_segredo_nem_chama_o_modelo() {
    let (tarefa, modelo) = tarefa("a senha é margarida, e entra", vec![]);
    for _ in 0..2 {
        let andamento = seguir(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await;
        let Agora::Parar { texto } = andamento.agora else {
            panic!("veio {}", nome(&andamento.agora));
        };
        assert_eq!(
            texto,
            "Parei porque o seu pedido parece ter uma senha ou um código, e isso não vai para o modelo de IA. Peça de novo sem ele."
        );
    }
    assert!(modelo.pedidos.lock().unwrap().is_empty());
    // Falar de senha sem dizer nenhuma pode.
    let enviado = enviado(
        "abre a tela de alterar a senha",
        tela("Entrada", &["Abrir"], ""),
    )
    .await;
    assert!(
        enviado.contains("abre a tela de alterar a senha"),
        "{enviado}"
    );
}

#[tokio::test]
async fn mexer_no_que_foi_escondido_pede_confirmacao() {
    let clicar = |nome: &str| format!(r#"{{"clicar": "{nome}"}}"#);
    let escrever = r#"{"escrever": {"alvo": "[oculto 1]", "texto": "oi"}}"#.to_string();
    for (tela, acao, esperado) in [
        // A palavra que as regras de risco procuram foi escondida junto.
        (
            tela("Entrada", &["Apagar senha123"], ""),
            clicar("[oculto 1]"),
            "confirmar",
        ),
        (
            tela("Entrada", &["Conta 48291377"], ""),
            clicar("Conta [oculto 1]"),
            "confirmar",
        ),
        (
            com_detalhe("Abrir", "Apagar senha123"),
            clicar("Abrir"),
            "confirmar",
        ),
        (
            tela("Entrada", &["Apagar senha123"], ""),
            escrever,
            "confirmar",
        ),
        // O que foi escondido em outro elemento não muda este.
        (
            tela("Entrada", &["Abrir", "Apagar senha123"], ""),
            clicar("Abrir"),
            "agir",
        ),
    ] {
        let passo =
            format!(r#"{{"intencao": "seguir", "acao": {acao}, "efeito": {{"aparece": "Lida"}}}}"#);
        let (tarefa, _) = tarefa("segue", vec![plano(&[&passo])]);
        let agora = seguir(&tarefa, &tela, None).await.agora;
        assert_eq!(nome(&agora), esperado, "{acao}");
        if let Agora::Confirmar { pergunta, .. } = agora {
            let andamento = seguir(&tarefa, &tela, sim(pergunta)).await;
            assert_eq!(nome(&andamento.agora), "agir", "{acao}");
        }
    }
}

/// O elemento com o detalhe, que é onde fica o rótulo de um campo.
fn com_detalhe(nome: &str, detalhe: &str) -> Tela {
    let mut tela = tela("Entrada", &[nome, "Fatura"], "");
    tela.elementos[0].detalhe = Some(detalhe.into());
    tela
}

#[tokio::test]
async fn segredo_separado_do_rotulo_nao_vai() {
    let caixas = |rotulo: &str, partes: &[&str]| {
        let nomes: Vec<_> = [rotulo]
            .iter()
            .chain(partes)
            .copied()
            .chain(["Fatura"])
            .collect();
        tela("Entrada", &nomes, "")
    };
    let texto = |texto: &str| tela("Entrada", &["Fatura"], texto);
    let janela =
        |janela: &str, elemento: &str, texto: &str| tela(janela, &[elemento, "Entrar"], texto);
    let cartao = ["4111", "1111", "1111", "1111"];
    let codigo = "Código de verificação";
    for (tela, segredos) in [
        // O rótulo no detalhe do campo.
        (com_detalhe("margarida", "Senha"), vec!["margarida"]),
        (com_detalhe("X7K9", codigo), vec!["X7K9"]),
        (com_detalhe("123", "CVV"), vec!["123"]),
        (com_detalhe("4111", "Número do cartão"), vec!["4111"]),
        (com_detalhe("Senha", "margarida"), vec!["margarida"]),
        // O valor antes de quem fala dele.
        (caixas("margarida", &["é a sua senha"]), vec!["margarida"]),
        // Em caixas ou em campos.
        (
            caixas(codigo, &["4", "8", "2", "9", "1", "3"]),
            vec!["\"4\"", "\"8\"", "\"1\"", "\"3\""],
        ),
        (caixas(codigo, &["482", "913"]), vec!["482", "913"]),
        (
            caixas(codigo, &["X", "7", "K", "9"]),
            vec!["\"X\"", "\"7\"", "\"K\"", "\"9\""],
        ),
        (caixas("Número do cartão", &cartao), vec!["4111", "1111"]),
        (caixas("Pagamento", &cartao), vec!["4111", "1111"]),
        (
            caixas("Pagamento", &["3782", "822463", "10005"]),
            vec!["3782", "822463", "10005"],
        ),
        (
            caixas("Pagamento", &["5555", "5555", "5555", "4444"]),
            vec!["5555", "4444"],
        ),
        (
            caixas("Pagamento", &["2223", "0031", "2200", "3222"]),
            vec!["2223", "0031", "2200", "3222"],
        ),
        (
            caixas("Pagamento", &["6011", "1111", "1111", "1117"]),
            vec!["6011", "1111", "1117"],
        ),
        (
            caixas(
                "Pagamento",
                &["4"].into_iter().chain(["1"; 15]).collect::<Vec<_>>(),
            ),
            vec!["\"4\"", "\"1\""],
        ),
        (caixas("Senha", &["!@#$%&*"]), vec!["!@#$%&*"]),
        (caixas("Senha", &["-/-/-"]), vec!["-/-/-"]),
        (
            caixas("Senha", &["👁\u{fe0f}", "margarida"]),
            vec!["margarida"],
        ),
        (
            caixas(codigo, &["482913", "X7K9AB12C3", "f6g7h-8i9j0"]),
            vec!["482913", "X7K9AB12C3", "f6g7h"],
        ),
        (
            caixas(codigo, &["x", "k", "7", "qb"]),
            vec!["\"x\"", "\"k\"", "\"7\"", "\"qb\""],
        ),
        (
            campos(
                "Entrada",
                &[("Senha", "A senha de hoje é esta"), ("", "margarida")],
                "",
            ),
            vec!["margarida"],
        ),
        // Um elemento sem nome, um enfeite ou uma linha vazia no meio, e um campo sem nome.
        (
            caixas("Senha", &["", " ", "›", "margarida"]),
            vec!["margarida"],
        ),
        (
            tela("Entrada", &["Fatura", "Senha"], "\n \nmargarida"),
            vec!["margarida"],
        ),
        (
            {
                let mut tela = tela("Entrada", &["", "margarida"], "");
                tela.elementos[0].detalhe = Some("Senha".into());
                tela
            },
            vec!["margarida"],
        ),
        // O valor inteiro, mesmo se um pedaço dele já seria escondido sozinho.
        (
            caixas("Senha", &["rosa 48291377 azul"]),
            vec!["rosa", "48291377", "azul"],
        ),
        (caixas("Senha", &["@ # $ %"]), vec!["@ # $ %"]),
        // Uma ação com mais alguma coisa anuncia.
        (
            caixas("Criar a senha deste cofre", &["margarida"]),
            vec!["margarida"],
        ),
        // Só símbolos, e no mesmo texto do rótulo.
        (texto("Bom dia. Senha !@#$%&*. Tchau."), vec!["!@#$%&*"]),
        // O código antes do rótulo dele.
        (
            tela("Entrada", &["482", "913", codigo], ""),
            vec!["482", "913"],
        ),
        // Caixas numa janela que anuncia.
        (
            tela("Número do cartão", &["4", "8", "2", "9"], ""),
            vec!["\"4\"", "\"8\"", "\"2\"", "\"9\""],
        ),
        // Em linhas do texto.
        (
            texto("Código de verificação\n482\n913\nAté logo"),
            vec!["482", "913"],
        ),
        (
            texto("Número do cartão\n4111\n1111\n1111\n1111"),
            vec!["4111", "1111"],
        ),
        (
            texto("Pagamento\n4111\n1111\n1111\n1111"),
            vec!["4111", "1111"],
        ),
        (
            texto("A senha do Dr. J. Silva é margarida"),
            vec!["margarida"],
        ),
        // Quem anuncia é o título da janela ou o último elemento.
        (janela("Senha do Wi-Fi", "margarida", ""), vec!["margarida"]),
        (janela("Código de acesso", "Copiar", "X7K9"), vec!["X7K9"]),
        (
            tela("Entrada", &["Fatura", "Senha"], "margarida"),
            vec!["margarida"],
        ),
    ] {
        let enviado = enviado("lê", tela).await;
        for segredo in segredos {
            assert!(!enviado.contains(segredo), "{segredo}: {enviado}");
        }
    }
}

/// Uma tela com o detalhe e o nome de cada elemento. Sem detalhe, "".
fn campos(janela: &str, campos: &[(&str, &str)], texto: &str) -> Tela {
    let nomes: Vec<_> = campos.iter().map(|(_, nome)| *nome).collect();
    let mut tela = tela(janela, &nomes, texto);
    for (elemento, (detalhe, _)) in tela.elementos.iter_mut().zip(campos) {
        elemento.detalhe = (!detalhe.is_empty()).then(|| detalhe.to_string());
    }
    tela
}

#[tokio::test]
async fn o_detalhe_do_campo_do_valor_nao_atrapalha() {
    let codigo = "Código de verificação";
    let algarismos: Vec<_> = ["4", "8", "2", "9", "1", "3"].into();
    let aspas = |um: &&str| format!("\"nome\":\"{um}\"");
    let partes = ["Parte 1", "Parte 2", "Parte 3", "Parte 4"];
    let cartao = partes.into_iter().zip(["4111", "1111", "1111", "1111"]);
    let com = |rotulo, partes: Vec<(&'static str, &'static str)>| {
        let todos: Vec<_> = [("", rotulo)].into_iter().chain(partes).collect();
        campos("Entrada", &todos, "")
    };
    let caixas = |rotulo| {
        com(
            rotulo,
            algarismos.iter().map(|um| ("Dígito 1", *um)).collect(),
        )
    };
    for (tela, segredos) in [
        (caixas(codigo), algarismos.iter().map(aspas).collect()),
        (
            caixas("Número do cartão"),
            algarismos.iter().map(aspas).collect(),
        ),
        (
            com("Número do cartão", cartao.clone().collect()),
            vec!["4111".into(), "1111".into()],
        ),
        (
            com("Pagamento", cartao.collect()),
            vec!["4111".into(), "1111".into()],
        ),
        (
            com("Senha", vec![("obrigatório", "margarida")]),
            vec!["margarida".into()],
        ),
        (
            com(codigo, vec![("Campo de texto", "X7K9AB12C3DE4")]),
            vec!["X7K9AB12C3DE4".into()],
        ),
        // O campo só tem o rótulo, e o valor vem depois.
        (
            campos("Entrada", &[("Senha", "Campo"), ("", "margarida")], ""),
            vec!["margarida".into()],
        ),
        (
            campos(
                "Entrada",
                &[("obrigatório", "Senha"), ("", "margarida")],
                "",
            ),
            vec!["margarida".into()],
        ),
        (
            campos(
                "Entrada",
                &[("", "margarida"), ("Dica", "é a sua senha")],
                "",
            ),
            vec!["margarida".into()],
        ),
        // O campo já tem o valor, e o código continua nos seguintes.
        (
            campos("Entrada", &[(codigo, "482"), ("", "913")], ""),
            vec!["482".into(), "913".into()],
        ),
        // Letras que também são palavras, e grupos só de letras.
        (
            com(
                codigo,
                ["K", "A", "9", "E", "7", "O"].map(|um| ("", um)).into(),
            ),
            ["K", "A", "9", "E", "7", "O"].iter().map(aspas).collect(),
        ),
        (
            com(codigo, vec![("", "ABCD"), ("", "EFGH")]),
            vec!["ABCD".into(), "EFGH".into()],
        ),
        (
            campos("Entrada", &[], "Código de verificação\nABC\nDEF\nAté logo"),
            vec!["ABC".into(), "DEF".into()],
        ),
        (
            com(
                "Pagamento",
                vec![("", "3056"), ("", "930902"), ("", "5904")],
            ),
            vec!["3056".into(), "5904".into()],
        ),
        (
            campos("Entrada", &[], "Senha:\n-----\nmargarida"),
            vec!["margarida".into()],
        ),
        (
            campos("Entrada", &[], "A senha da Profa. Dra. Ana é margarida"),
            vec!["margarida".into()],
        ),
    ] {
        let enviado = enviado("lê", tela).await;
        for segredo in segredos {
            assert!(!enviado.contains(&segredo), "{segredo}: {enviado}");
        }
    }
    // O campo que já tem o valor não esconde o botão seguinte.
    let tela = campos("Entrada", &[("Senha", "margarida"), ("", "Fatura")], "");
    let enviado = enviado("lê", tela).await;
    assert!(enviado.contains("Fatura"), "{enviado}");
}

#[tokio::test]
async fn acao_como_rotulo_de_campo_anuncia() {
    for (tela, segredo) in [
        (com_detalhe("margarida", "Criar senha"), "margarida"),
        (com_detalhe("4829", "Alterar PIN"), "4829"),
        (com_detalhe("Criar senha", "margarida"), "margarida"),
        (tela("Criar senha", &["margarida"], ""), "margarida"),
        (com_detalhe("margarida", "Código-de-acesso"), "margarida"),
        (com_detalhe("margarida", "Cód. de segurança"), "margarida"),
        (com_detalhe("123", "Cód. de segurança"), "123"),
        (com_detalhe("margarida", "cód. de segurança"), "margarida"),
        (com_detalhe("margarida", "CÓD. DE SEGURANÇA"), "margarida"),
        (com_detalhe("margarida", "Cód. de Segurança"), "margarida"),
        (
            campos(
                "Entrada",
                &[("Senha", "Criar senha"), ("", "margarida")],
                "",
            ),
            "margarida",
        ),
        (tela("Senha margarida", &["Abrir"], ""), "margarida"),
        (
            tela(
                "Entrada",
                &[],
                "A senha da Profa. Dra. Sra. Ana é margarida",
            ),
            "margarida",
        ),
        (com_detalhe("X7K9", "Cód. verificador"), "X7K9"),
        (tela("Definir código de acesso", &["X7K9"], ""), "X7K9"),
        (
            tela("Entrada", &["Criar senha:", "margarida"], ""),
            "margarida",
        ),
        (tela("Entrada", &[], "Criar senha:\nmargarida"), "margarida"),
        (
            tela("Entrada", &[], "Lembrar senha\nmargarida"),
            "margarida",
        ),
        (tela("Entrada", &["Redefinir PIN", "4829"], ""), "4829"),
        (
            tela("Entrada", &["Alterar código de acesso", "482", "913"], ""),
            "482",
        ),
        (
            tela("Entrada", &["Alterar código de acesso", "482", "913"], ""),
            "913",
        ),
    ] {
        let enviado = enviado("lê", tela).await;
        assert!(!enviado.contains(segredo), "{segredo}: {enviado}");
    }
    // Também em inglês.
    for rotulo in ["Create password", "Reset password", "Change PIN"] {
        let enviado = enviado("lê", com_detalhe("margarida", rotulo)).await;
        assert!(!enviado.contains("margarida"), "{rotulo}: {enviado}");
    }
}

#[tokio::test]
async fn ao_lado_de_um_botao_de_acao_o_que_parece_senha_sai() {
    for acao in ["Gerar senha", "Criar código"] {
        for senha in [
            "rosa8azul9verde",
            "Rosa-2024-Azul",
            "aB3$kL9#mN2pQ",
            "Marg@rida!",
            "KQZABWVX",
            "rosaAzul",
            "482",
            "x7",
        ] {
            // Em qualquer ordem, e longe também.
            for nomes in [
                vec![acao, senha, "Fatura"],
                vec![senha, acao, "Fatura"],
                vec![acao, "Copiar", senha, "Fatura"],
                vec![acao, "Um", "Dois", "Três", "Quatro", senha, "Fatura"],
            ] {
                let enviado = enviado("lê", tela("Entrada", &nomes, "")).await;
                assert!(!enviado.contains(senha), "{nomes:?}: {enviado}");
                assert!(
                    enviado.contains(acao) && enviado.contains("Fatura"),
                    "{enviado}"
                );
            }
            let janela = format!("{senha} em Notas");
            let mut tela = tela(
                &janela,
                &[acao, "Fatura"],
                &format!("Oi, Ana\nuse ({senha}) hoje"),
            );
            tela.elementos[1].papel = format!("campo {senha}");
            let enviado = enviado("lê", tela).await;
            assert!(!enviado.contains(senha), "{acao}, {senha}: {enviado}");
        }
        // Uma palavra comum, ou mais de uma, é o próximo item do menu.
        for item in [
            "Notificações",
            "Aparência...",
            "Bem-vinda",
            "Tela de Bloqueio",
            "Wi-Fi",
            "E-mail",
        ] {
            let enviado = enviado("lê", tela("Ajustes", &[acao, item], "")).await;
            assert!(enviado.contains(item), "{acao}, {item}: {enviado}");
        }
    }
}

#[tokio::test]
async fn pedido_que_diz_a_senha_nova_nao_vai() {
    for pedido in [
        "muda a senha para password",
        "muda a senha !@#$",
        "muda a senha password",
        "muda a senha do wifi para acesso",
        "altera a senha: a#o!e",
        "altera a senha: acesso",
        "muda a senha para nova",
        "a senha é acesso",
        "a senha é nova",
        "a senha é atual",
        "a senha é minha conta",
        "a senha e acesso",
        "a senha ou acesso",
        "a senha a rede",
        "muda para acesso a senha",
        "muda por acesso a senha",
        "a senha é o email",
        "A Senha É Nova",
        "o PIN é novo",
        "minha frase secreta é banana girafa janela mesa",
        "a seed phrase é banana girafa",
        "restaura com as palavras de recuperação banana girafa",
        "Frase-Semente: banana girafa",
    ] {
        let (tarefa, modelo) = tarefa(pedido, vec![]);
        let andamento = seguir(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await;
        assert_eq!(nome(&andamento.agora), "parar", "{pedido}");
        assert!(modelo.pedidos.lock().unwrap().is_empty(), "{pedido}");
        let linha = enviado_ou_nada(tela("Entrada", &["Abrir"], pedido)).await;
        assert!(!linha.contains(pedido), "{linha}");
    }
    for pedido in ["muda a senha do wifi", "redefine a minha senha atual"] {
        let enviado = enviado(pedido, tela("Entrada", &["Abrir"], "")).await;
        assert!(enviado.contains(pedido), "{enviado}");
    }
}

#[tokio::test]
async fn so_um_botao_ou_menu_pode_ter_uma_acao_sem_esconder_o_vizinho() {
    for (papel, vai) in [
        ("botão", true),
        ("Botão", true),
        ("item de menu", true),
        ("campo", false),
        ("texto", false),
        ("", false),
    ] {
        let mut tela = tela("Ajustes", &["Criar senha", "margarida"], "");
        tela.elementos[0].papel = papel.into();
        let enviado = enviado("lê", tela).await;
        assert_eq!(enviado.contains("margarida"), vai, "{papel}: {enviado}");
    }
}

#[tokio::test]
async fn dica_ou_botao_entre_o_rotulo_e_o_valor_nao_atrapalha() {
    // Perto de um rótulo saem três itens de cada lado. Outros rótulos e dicas longas não contam.
    for meio in [
        vec![],
        vec!["Obrigatório"],
        vec!["8 caracteres"],
        vec!["Mostrar"],
        vec!["Mostrar", "Obrigatório"],
        vec!["Mínimo de 8 letras", "Obrigatório"],
        vec!["Obrigatório", "8 caracteres"],
        vec!["Mostrar", "Copiar", "Use letras e números"],
        vec!["Mostrar", "Copiar", "Ocultar", "Obrigatório"],
        vec!["-----", "Obrigatório"],
        vec!["", " ", "›", "👁\u{fe0f}", "-----"],
        vec!["👁\u{fe0f}"; 3],
        vec!["-----"; 3],
        vec![
            "Mínimo de 8 letras",
            "Use letras e números",
            "Não repita a anterior",
        ],
        vec!["Mostrar"; 9],
    ] {
        for rotulo in ["Senha", "A senha é"] {
            let mut nomes = vec!["Topo", "Um", "Dois", "Três", rotulo];
            nomes.extend(&meio);
            nomes.extend(["margarida", "Quatro", "Cinco", "Seis", "Fatura"]);
            // O valor também pode vir antes.
            let ao_contrario: Vec<_> = nomes.iter().rev().copied().collect();
            for nomes in [nomes, ao_contrario] {
                let mut em_campo = tela("Entrada", &nomes, "");
                em_campo
                    .elementos
                    .iter_mut()
                    .for_each(|um| um.papel = "campo".into());
                for tela in [
                    em_campo,
                    tela("Entrada", &nomes, ""),
                    tela("Entrada", &[], &nomes.join("\n")),
                ] {
                    let enviado = enviado("lê", tela).await;
                    assert!(!enviado.contains("margarida"), "{nomes:?}: {enviado}");
                    for fica in [rotulo, "Topo", "Fatura"] {
                        assert!(enviado.contains(fica), "{nomes:?}, {fica}: {enviado}");
                    }
                }
            }
        }
    }
    // Só até dez itens, para um rótulo não apagar a tela.
    let mut nomes = vec!["Senha"];
    nomes.extend(["Mostrar"; 10]);
    nomes.extend(["Fatura"]);
    assert!(
        enviado("lê", tela("Entrada", &nomes, ""))
            .await
            .contains("Fatura")
    );
    // Uma frase que fala do segredo costuma trazer o valor, e só dois itens de cada lado saem.
    let frase = [
        "Topo",
        "Um dia de sol",
        "Dois",
        "Sua senha é esta",
        "Mostrar",
        "Três",
        "margarida",
        "Hoje faz sol",
        "Fatura",
    ];
    for tela in [
        tela("Entrada", &frase, ""),
        tela("Entrada", &[], &frase.join("\n")),
    ] {
        let enviado = enviado("lê", tela).await;
        for some in ["margarida", "Um dia de sol", "Dois", "Três"] {
            assert!(!enviado.contains(some), "{some}: {enviado}");
        }
        for fica in ["Topo", "Hoje faz sol", "Fatura"] {
            assert!(enviado.contains(fica), "{fica}: {enviado}");
        }
    }
}

#[tokio::test]
async fn o_papel_que_fala_de_senha_esconde_o_valor() {
    let papeis = ["Senha", "campo de senha", "senha", "password"];
    let detalhes = ["", "Usuário", "obrigatório", "Criar senha"];
    for (papel, detalhe) in papeis
        .iter()
        .flat_map(|um| detalhes.map(|outro| (*um, outro)))
    {
        let mut tela = campos("Entrada", &[(detalhe, "margarida"), ("", "Fatura")], "");
        tela.elementos[0].papel = papel.into();
        let enviado = enviado("lê", tela).await;
        assert!(!enviado.contains("margarida"), "{papel}: {enviado}");
        assert!(enviado.contains("Fatura"), "{papel}: {enviado}");
        assert!(enviado.contains(papel), "{papel}: {enviado}");
    }
}

#[tokio::test]
async fn tela_com_frase_de_recuperacao_nao_vai() {
    let palavras = ["banana", "girafa", "janela", "mesa"];
    let mut no_papel = tela("Entrada", &palavras, "");
    no_papel.elementos[0].papel = "frase secreta".into();
    for tela in [
        tela("Frase de recuperação", &palavras, ""),
        tela(
            "Carteira",
            &["Sua frase de recuperação:", "banana", "girafa"],
            "",
        ),
        com_detalhe("banana", "Palavras secretas"),
        tela("Frase mnemônica", &palavras, ""),
        tela("PALAVRAS MNEMO\u{302}NICAS", &palavras, ""),
        tela("Carteira", &["Frase-semente", "banana"], ""),
        tela("Carteira", &["Frase de segurança", "banana"], ""),
        tela("Wallet", &["Recovery phrase", "banana"], ""),
        tela("Wallet", &["Secret words", "banana"], ""),
        tela("Wallet", &["Your mnemonic phrase", "banana"], ""),
        tela("Wallet", &["Backup-phrase", "banana"], ""),
        tela("Wallet", &["Mnemonic", "banana"], ""),
        tela("Carteira", &["Frase de backup", "banana"], ""),
        tela("Carteira", &["Palavras-chave de recuperação", "banana"], ""),
        tela("Wallet", &["Sair"], "Your seed\nphrase\nbanana\ngirafa"),
        no_papel,
    ] {
        let (tarefa, modelo) = tarefa("lê", vec![]);
        // Continua parada, mesmo se a tela mudar.
        for tela in [&tela, &tela_vazia()] {
            let andamento = seguir(&tarefa, tela, None).await;
            let Agora::Parar { texto } = andamento.agora else {
                panic!("veio {}", nome(&andamento.agora));
            };
            assert_eq!(
                texto,
                "Parei porque esta tela fala de uma frase de recuperação, e ela não vai para o \
                modelo de IA. Faça esta parte você."
            );
        }
        assert!(modelo.pedidos.lock().unwrap().is_empty());
    }
    // O primeiro motivo fica, e uma tarefa que já acabou continua acabada.
    let frase = tela("Frase de recuperação", &palavras, "");
    let (com_senha, _) = tarefa("a senha é margarida", vec![]);
    let Agora::Parar { texto } = seguir(&com_senha, &frase, None).await.agora else {
        panic!("não parou");
    };
    assert!(texto.starts_with("Parei porque o seu pedido"), "{texto}");
    let fins = [Resposta::Diz(0, 0.9)];
    let (acabada, _) = tarefa_com("lê", vec![plano(&[ABRIR])], None, &fins);
    let andamento = seguir(&acabada, &tela_vazia(), None).await;
    let Agora::Agir { liberado, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    liberado.tirar_se(false).unwrap();
    for tela in [tela("Entrada", &["Abrir"], "Lida"), frase] {
        let andamento = seguir(&acabada, &tela, None).await;
        assert_eq!(nome(&andamento.agora), "concluído");
    }
    let comum = tela(
        "Aula",
        &["Frase do dia", "Palavras novas"],
        "Recuperação de matéria",
    );
    assert!(enviado("lê", comum).await.contains("Frase do dia"));
}

fn tela_vazia() -> Tela {
    tela("Entrada", &["Abrir"], "")
}

#[tokio::test]
async fn o_segredo_escondido_num_lugar_sai_dos_outros() {
    let mut tela = campos(
        "margarida e Notas",
        &[
            ("Senha", "margarida"),
            ("", "Usar margarida"),
            ("Dica", "Margaridas"),
            ("CVV", "123"),
            ("", "Fatura"),
            ("", "Nota"),
            ("", "Sala 123"),
        ],
        "Bem-vinda\nEntre com margarida, agora\nmargaridas do campo, supermargarida\nRosa Azul\nSair",
    );
    tela.elementos[3].papel = "campo margarida".into();
    let enviado = enviado("lê", tela).await;
    for some in [
        "margarida\"",
        "margarida ",
        "margarida,",
        "\"123\"",
        "Sala 123",
    ] {
        assert!(!enviado.contains(some), "{some}: {enviado}");
    }
    // Parte de outra palavra não é o segredo.
    for fica in [
        "Bem-vinda",
        "Entre com",
        "Margaridas",
        "margaridas do campo, supermargarida",
        "\"Nota\"",
    ] {
        assert!(enviado.contains(fica), "{fica}: {enviado}");
    }
}

#[tokio::test]
async fn o_valor_escondido_com_o_rotulo_sai_dos_outros_lugares() {
    let igual = ["senha", "margarida"].join("=");
    for (diz, valor) in [
        ("Seu código de verificação é X7K9", "X7K9"),
        ("Seu código de verificação e\u{301} X7K9.", "X7K9"),
        ("X7K9 é o seu código de verificação", "X7K9"),
        ("A sua senha e\u{301} margarida", "margarida"),
        ("Senha: margarida", "margarida"),
        (&igual, "margarida"),
        ("A senha é margarida.", "margarida"),
        ("Use a senha rosaAzul7 hoje", "rosaAzul7"),
        ("Seu código é \"X7K9\"", "X7K9"),
        ("Seu código é “X7K9”", "X7K9"),
        ("Seu código (X7K9) expira em 5 minutos", "X7K9"),
        ("Código de acesso [X7K9]", "X7K9"),
        ("Sua senha é \"margarida\"", "margarida"),
        ("Sua senha é margarida, troque hoje", "margarida"),
        ("Senha: margarida (temporária)", "margarida"),
        ("Usuário: ana\nSenha: margarida\nEntrar", "margarida"),
        ("Use a senha margarida hoje", "margarida"),
        ("Senha margarida", "margarida"),
        ("Senha: sol", "sol"),
        ("Sua senha é\u{a0}margarida", "margarida"),
    ] {
        let longe = format!("Um\nDois\nTrês\nQuatro\nGuarde {valor} para depois\n{valor}\nSair");
        let copiar = format!("Copiar {valor}");
        let nomes = [diz, "Fatura", "Nota", &copiar, valor];
        for tela in [
            tela("Entrada", &nomes, &longe),
            tela(
                "Entrada",
                &[&copiar, valor, "Fatura", "Nota"],
                &format!("{diz}\n{longe}"),
            ),
        ] {
            let enviado = enviado("lê", tela).await;
            assert!(!enviado.contains(valor), "{diz}: {enviado}");
            assert!(
                enviado.contains("para depois") && enviado.contains("Copiar"),
                "{enviado}"
            );
        }
    }
    // O que está ao lado do rótulo também sai dos outros lugares.
    for (ao_lado, valor) in [
        ("rosa azul", "rosa azul"),
        ("valor: margarida", "margarida"),
        ("valor=margarida", "margarida"),
        ("ela é margarida", "margarida"),
        ("ela e\u{301} margarida", "margarida"),
    ] {
        let longe = format!("Senha\n{ao_lado}\nDois\nTrês\nQuatro\nGuarde o valor de {valor} hoje");
        let enviado = enviado("lê", tela("Entrada", &[], &longe)).await;
        assert!(!enviado.contains(valor), "{ao_lado}: {enviado}");
        assert!(enviado.contains("Guarde o valor de"), "{enviado}");
    }
    // Uma palavra de até duas letras não vira busca.
    let curta = "Sua senha é margarida, me avise\nUm\nDois\nTrês\nNo fim me ligue";
    let enviado_curto = enviado("lê", tela("Entrada", &[], curta)).await;
    assert!(enviado_curto.contains("No fim me ligue"), "{enviado_curto}");
    // O rótulo não é o valor, e continua nos outros lugares.
    let tela = tela(
        "Entrada",
        &[
            "Código de verificação é X7K9",
            "Fatura",
            "Código de verificação",
        ],
        "",
    );
    let enviado = enviado("lê", tela).await;
    assert!(enviado.contains(r#""Código de verificação""#), "{enviado}");
}

#[tokio::test]
async fn tela_com_segredos_demais_nao_vai() {
    let linhas = |quantas, linha: &dyn Fn(usize) -> String| {
        (0..quantas).map(linha).collect::<Vec<_>>().join("\n")
    };
    let flor = "é uma flor ".repeat(400);
    for (janela, texto) in [
        ("Entrada", linhas(6000, &|um| format!("senha rosa{um}"))),
        // Quem fala é a janela, ou cada linha traz um número comprido.
        ("Senha", linhas(6000, &|um| format!("linha {um}"))),
        ("Entrada", linhas(9000, &|um| format!("119{um:08}"))),
        // O tamanho também conta: linhas compridas, e o resto da tela.
        (
            "Entrada",
            linhas(500, &|um| format!("senha rosa{um} {flor}")),
        ),
        (
            "Entrada",
            linhas(1200, &|um| {
                if um < 800 {
                    format!("senha rosa{um}")
                } else {
                    flor.clone()
                }
            }),
        ),
    ] {
        let (tarefa, modelo) = tarefa("lê", vec![]);
        let cheia = tela(janela, &["Abrir"], &texto);
        let Agora::Parar { texto } = seguir(&tarefa, &cheia, None).await.agora else {
            panic!("não parou");
        };
        assert_eq!(
            texto,
            "Parei porque esta tela tem segredos demais para eu esconder com segurança, e ela não \
            vai para o modelo de IA. Faça esta parte você."
        );
        assert!(modelo.pedidos.lock().unwrap().is_empty());
    }
    // Uma tela grande com poucos segredos vai.
    let linhas: Vec<_> = (0..4000).map(|um| format!("linha {um} ana")).collect();
    let grande = tela("Entrada", &["Senha: margarida"], &linhas.join("\n"));
    let enviado = enviado("lê", grande).await;
    assert!(enviado.matches("ana").count() >= 3990 && !enviado.contains("margarida"));
}

#[tokio::test]
async fn o_que_nao_e_segredo_continua_na_tela() {
    for (tela, fica) in [
        // Uma ação sobre a senha não anuncia nada: é um menu.
        (
            tela(
                "Ajustes",
                &["Notificações", "Alterar senha", "Aparência"],
                "",
            ),
            vec!["Notificações", "Alterar senha", "Aparência"],
        ),
        (tela("Entrada", &["Senha", "OK"], ""), vec!["\"OK\""]),
        (
            tela("Vendas", &["Cód. do produto", "Descrição", "Fatura"], ""),
            vec!["Cód. do produto", "Descrição", "Fatura"],
        ),
        // Uma coluna de planilha não é um cartão.
        (
            tela("Vendas", &["41097", "15000", "23000", "18000"], ""),
            vec!["41097", "15000", "23000", "18000"],
        ),
        (
            tela("Vendas", &["1500", "2300", "1800", "4200"], ""),
            vec!["1500", "2300", "1800", "4200"],
        ),
        (
            tela("Vendas", &["4111", "1111", "1111", "1112"], ""),
            vec!["4111", "1111", "1112"],
        ),
        (
            tela("Vendas", &["1234", "5678", "1234", "5670"], ""),
            vec!["1234", "5678", "5670"],
        ),
        (
            tela("Vendas", &["Fatura"], "Total\n1500\n2300\n1800\n4200"),
            vec!["1500\\n2300\\n1800\\n4200"],
        ),
        (com_detalhe("2300", "1500"), vec!["2300", "1500"]),
        // O que vem antes do rótulo ou é de outra parte da tela fica.
        (
            tela(
                "Entrada",
                &[
                    "Nota fiscal",
                    "Um",
                    "Dois",
                    "Três",
                    "Nova senha...",
                    "margarida",
                ],
                "",
            ),
            vec!["Nota fiscal", "Nova senha..."],
        ),
        (
            tela("Entrada", &["Fatura", "Um", "Dois"], "A senha é margarida"),
            vec!["Fatura"],
        ),
        (
            campos(
                "Entrada",
                &[("Criar senha", "margarida"), ("", "Notícias")],
                "",
            ),
            vec!["Notícias"],
        ),
        // O rótulo fica, e o que não está ao lado do valor também.
        (com_detalhe("margarida", "Senha"), vec!["Senha", "Fatura"]),
        (
            tela(
                "Entrada",
                &["Código de verificação", "482", "913", "Fatura", "Nota"],
                "",
            ),
            vec!["Código de verificação", "Nota"],
        ),
        (
            tela(
                "Entrada",
                &["Fatura"],
                "Acabou a aula. Oi, Ana. Tudo bem? Que bom! A senha é margarida. Até logo. Beijo! Tchau",
            ),
            vec!["Acabou a aula.", "Tchau"],
        ),
    ] {
        let enviado = enviado("lê", tela).await;
        for texto in fica {
            assert!(enviado.contains(texto), "{texto}: {enviado}");
        }
    }
    // O custo: numa tela que fala de segredo, some o que só parece senha. Nas outras, fica.
    for util in ["YouTube", "14:30", "ana@exemplo.com", "NOTAS"] {
        for (janela, fica) in [
            ("Notas", true),
            ("Conta", true),
            ("Código de acesso", false),
        ] {
            let enviado = enviado("lê", tela(janela, &["Fatura"], &format!("Oi\n{util}"))).await;
            assert_eq!(enviado.contains(util), fica, "{janela}, {util}: {enviado}");
        }
    }
}

#[tokio::test]
async fn alvo_escondido_que_saiu_da_tela_nao_vira_outro() {
    let passo = r#"{"intencao": "seguir", "acao": {"clicar": "[oculto 9]"}, "efeito": {"aparece": "Lida"}}"#;
    for elemento in ["Mostrar item oculto", "Conta 48291377"] {
        let escolha = Some((0, 0.95));
        let (tarefa, _) = tarefa_com("segue", vec![plano(&[passo])], escolha, &[]);
        let andamento = seguir(&tarefa, &tela("Entrada", &[elemento], ""), None).await;
        let Agora::Parar { texto } = andamento.agora else {
            panic!("veio {}", nome(&andamento.agora));
        };
        assert_eq!(
            texto,
            "Parei porque não posso fazer isto: o item que o plano cita está escondido do modelo de IA ou saiu da tela."
        );
    }
}

#[tokio::test]
async fn nome_sem_marca_ainda_acha_o_elemento_com_algo_escondido() {
    let passo =
        r#"{"intencao": "seguir", "acao": {"clicar": "Conta"}, "efeito": {"aparece": "Lida"}}"#;
    let (tarefa, _) = tarefa_com("segue", vec![plano(&[passo])], Some((0, 0.95)), &[]);
    let andamento = seguir(&tarefa, &tela("Entrada", &["Conta 48291377"], ""), None).await;
    let Agora::Confirmar { alvo, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    assert_eq!(alvo.unwrap().nome, "Conta [oculto 1]");
}

#[tokio::test]
async fn item_todo_escondido_nao_e_clicado_por_palpite() {
    let passo = |alvo: &str| {
        format!(
            r#"{{"intencao": "seguir", "acao": {{"clicar": "{alvo}"}}, "efeito": {{"aparece": "Lida"}}}}"#
        )
    };
    // O modelo só vê a marca do primeiro item, e a escolha rápida palpita nele.
    let entrada = tela("Entrada", &["rosa8azul9", "Criar senha"], "");
    for (alvo, pede) in [("item oculto", false), ("[oculto 1]", true)] {
        let (tarefa, _) = tarefa_com("segue", vec![plano(&[&passo(alvo)])], Some((0, 0.95)), &[]);
        let agora = seguir(&tarefa, &entrada, None).await.agora;
        assert_eq!(
            nome(&agora),
            if pede { "confirmar" } else { "parar" },
            "{alvo}"
        );
    }
    // Um nome com algo à vista, ou só com colchetes, não é palpite.
    for (item, pede) in [("rosa8azul9 Conta", "confirmar"), ("[Conta]", "agir")] {
        let (tarefa, _) = tarefa_com(
            "segue",
            vec![plano(&[&passo("Conta")])],
            Some((0, 0.95)),
            &[],
        );
        let entrada = tela("Entrada", &[item, "Criar senha"], "");
        let agora = seguir(&tarefa, &entrada, None).await.agora;
        assert_eq!(nome(&agora), pede, "{item}");
    }
    // Um papel com algo escondido também pede o sim.
    let mut no_papel = tela("Entrada", &["Abrir", "Criar senha"], "");
    no_papel.elementos[0].papel = "botão rosa8azul9".into();
    let (tarefa, _) = tarefa("abre", vec![plano(&[ABRIR])]);
    let agora = seguir(&tarefa, &no_papel, None).await.agora;
    assert_eq!(nome(&agora), "confirmar");
}
