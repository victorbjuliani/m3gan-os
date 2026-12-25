//! O que chega ao modelo numa janela com segredo. Tudo aqui é inventado.

mod comum;

use std::sync::Arc;
use std::time::{Duration, Instant};

use comum::*;
use m3gan_ponte::{
    Agora, Andamento, Escolha, Mensagem, Previa, RespostaDaPessoa, TarefaEmAndamento, Tela,
};
use plano::Elemento;
use tokio::task::JoinSet;
use tokio::time::sleep;

const ABRIR: &str = r#"{"intencao": "abrir a mensagem", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#;
/// Uma palavra comum. Nenhuma regra de texto sabe que ela é uma senha.
const FLOR: &str = "margarida";
const JANELA: &str = "Esta janela fala de senha ou código, então não li o texto dela.";
const MENSAGEM: &str = "Uma mensagem fala de senha ou código, então não li o texto dela.";

/// O papel, o detalhe e o nome de cada item, numerados a partir de 1.
fn com(janela: &str, itens: &[(&str, &str, &str)], texto: &str) -> Tela {
    let elemento = |(numero, (papel, detalhe, nome)): (u32, &(&str, &str, &str))| Elemento {
        numero,
        papel: papel.to_string(),
        nome: nome.to_string(),
        detalhe: Some(detalhe.to_string()).filter(|detalhe| !detalhe.is_empty()),
    };
    Tela {
        app: "Notas".into(),
        identidade: Some("com.exemplo.notas".into()),
        janela: janela.into(),
        elementos: (1..).zip(itens).map(elemento).collect(),
        texto: texto.into(),
        mensagens: vec![],
        incompleta: false,
    }
}

fn mensagem(elementos: &[u32], texto: &str) -> Mensagem {
    Mensagem {
        elementos: elementos.to_vec(),
        texto: texto.into(),
    }
}

fn nova() -> Arc<TarefaEmAndamento> {
    tarefa("lê", vec![]).0
}

async fn previa(tela: Tela) -> Previa {
    nova().previa(tela).await.unwrap()
}

/// Tudo o que iria ao modelo, num texto só.
fn junto(previa: &Previa) -> String {
    let itens = previa.elementos.iter().map(|um| {
        let detalhe = um.detalhe.as_deref().unwrap_or_default();
        format!("{}|{detalhe}|{}", um.papel, um.nome)
    });
    let itens = itens.collect::<Vec<_>>().join("\n");
    format!("{}\n{itens}\n{}", previa.janela, previa.texto)
}

fn nomes(previa: &Previa) -> Vec<&str> {
    previa.elementos.iter().map(|um| um.nome.as_str()).collect()
}

/// Lê a mesma tela até a ponte pedir algo além de olhar ou esperar.
async fn seguir(
    tarefa: &Arc<TarefaEmAndamento>,
    tela: &Tela,
    resposta: Option<RespostaDaPessoa>,
) -> Andamento {
    let mut resposta = resposta;
    for _ in 0..500 {
        let proximo = tarefa.clone().proximo_ate(tela.clone(), resposta.take());
        let andamento = proximo.await.unwrap();
        match andamento.agora {
            Agora::OlharDeNovo => {}
            Agora::Esperar => sleep(Duration::from_millis(20)).await,
            _ => return andamento,
        }
    }
    panic!("a tarefa não saiu do lugar");
}

#[tokio::test]
async fn a_janela_que_fala_de_segredo_so_manda_nomes() {
    // As palavras que ligam a regra têm teste na caixa `interacoes`.
    for fala in [
        "Senha",
        "Código de verificação",
        "Sua API_KEY",
        "One-time code",
        "O código chegou",
    ] {
        let com_titulo = com(fala, &[("campo", "", FLOR)], FLOR);
        let com_nome = com("Conta", &[("botão", "", fala), ("campo", "", FLOR)], FLOR);
        let com_rotulo = com("Conta", &[("campo", fala, FLOR)], FLOR);
        let com_conteudo = com("Conta", &[("campo", "", fala)], FLOR);
        let com_texto = com("Conta", &[("campo", "", FLOR)], &format!("{FLOR}\n{fala}"));
        let com_papel = com("Conta", &[(fala, "", "x")], FLOR);
        for tela in [
            com_titulo,
            com_nome,
            com_rotulo,
            com_conteudo,
            com_texto,
            com_papel,
        ] {
            let previa = previa(tela).await;
            assert!(!junto(&previa).contains(FLOR), "{fala}: {}", junto(&previa));
            assert_eq!(previa.aviso.as_deref(), Some(JANELA), "{fala}");
        }
    }
}

#[tokio::test]
async fn codigo_chave_e_cartao_sozinhos_nao_ligam_a_regra() {
    for comum in [
        "Código do produto",
        "Cartão de visita",
        "Palavra-chave",
        "Codificar",
        "Code",
        "Compartilhar",
    ] {
        let itens = [("botão", "", comum), ("campo", "Nome", FLOR)];
        let previa = previa(com(comum, &itens, &format!("{FLOR} aqui"))).await;
        assert_eq!(nomes(&previa), [comum, FLOR]);
        assert_eq!(previa.texto, format!("{FLOR} aqui"));
        assert_eq!(previa.aviso, None);
    }
}

#[tokio::test]
async fn campo_com_rotulo_de_codigo_ou_cartao_nunca_mostra_o_conteudo() {
    for rotulo in [
        "Código",
        "Cód.",
        "Chave",
        "Número do cartão",
        "Cartões",
        "Code",
        "Codes",
        "Key",
        "Card number",
        "CARD_NUMBER",
        "Cards",
        "Keys",
        "Chaves",
        "Palavra-chave",
        "SMSCode",
        "Dados\nCartão",
    ] {
        for papel in ["campo", "lista", "linha"] {
            let itens = [
                (papel, rotulo, "margarida (nova)"),
                ("botão", "", "Copiar margarida"),
                ("botão", rotulo, "Reenviar"),
                ("campo", "Cidade", "Lisboa"),
            ];
            let previa = previa(com("Conta", &itens, "Oi, margarida\nTudo bem?")).await;
            let esperado = ["[oculto1]", "Copiar [oculto2]", "Reenviar", "Lisboa"];
            assert_eq!(nomes(&previa), esperado, "{rotulo}");
            assert_eq!(previa.texto, "Oi, [oculto2]\nTudo bem?");
            assert_eq!(previa.elementos[0].papel, papel);
            assert_eq!(previa.elementos[0].detalhe.as_deref(), Some(rotulo));
            assert_eq!(previa.elementos[2].detalhe.as_deref(), Some(rotulo));
            assert_eq!(previa.aviso, None);
        }
    }
    let itens = [("código", "", FLOR), ("botão", "", "Copiar margarida")];
    let previa_do_papel = previa(com("Conta", &itens, "")).await;
    assert_eq!(nomes(&previa_do_papel), ["[oculto1]", "Copiar [oculto1]"]);
    // As outras palavras têm teste na caixa `interacoes`.
    for rotulo in ["Cardápio", "Cc"] {
        let itens = [("campo", rotulo, FLOR), ("botão", "", "Copiar margarida")];
        let previa = previa(com("Conta", &itens, "")).await;
        assert_eq!(nomes(&previa), [FLOR, "Copiar margarida"], "{rotulo}");
    }
}

#[tokio::test]
async fn so_o_papel_diz_se_o_nome_vai() {
    let com_nome = [
        "botão",
        "item de menu",
        "link",
        "aba",
        "caixa de seleção",
        "opção",
        "controle deslizante",
    ];
    for papel in com_nome {
        let itens = [
            ("botão", "", "Mudar senha"),
            (papel, "linha da Ana", "Abrir conta"),
        ];
        let previa = previa(com("Conta", &itens, "")).await;
        assert_eq!(nomes(&previa), ["Mudar senha", "Abrir conta"], "{papel}");
        assert_eq!(previa.elementos[1].papel, papel);
        // O detalhe de um botão pode ser a linha em que ele está.
        assert_eq!(previa.elementos[1].detalhe.as_deref(), Some("[oculto1]"));
    }
    for papel in ["campo", "lista"] {
        let itens = [(papel, "Senha", ""), (papel, "Apelido", FLOR)];
        let previa = previa(com("Conta", &itens, "")).await;
        assert_eq!(nomes(&previa), ["", "[oculto1]"], "{papel}");
        assert_eq!(previa.elementos[1].papel, papel);
        assert_eq!(previa.elementos[1].detalhe.as_deref(), Some("Apelido"));
    }
    for papel in ["texto", "linha", "célula", "Botão da Ana", FLOR] {
        let itens = [("botão", "", "Mudar senha"), (papel, FLOR, "rosa")];
        let previa = previa(com("Conta", &itens, "")).await;
        let visto = junto(&previa);
        assert!(!visto.contains(FLOR) && !visto.contains("rosa"), "{visto}");
        assert!(papel == "texto" || !visto.contains(papel), "{visto}");
    }
}

#[tokio::test]
async fn sem_nada_para_esconder_nao_ha_aviso() {
    let itens = [
        ("item de menu", "", "Alterar senha"),
        ("campo", "Busca", " "),
    ];
    let previa = previa(com("Conta", &itens, " \n")).await;
    assert_eq!(nomes(&previa), ["Alterar senha", " "]);
    assert_eq!(previa.aviso, None);
}

#[tokio::test]
async fn basta_um_campo_ou_uma_linha_escondida_para_avisar() {
    for (campo, texto) in [("Lisboa", ""), ("", "Lisboa")] {
        let itens = [("campo", "Senha", ""), ("campo", "Cidade", campo)];
        let previa = previa(com("Conta", &itens, texto)).await;
        assert_eq!(previa.aviso.as_deref(), Some(JANELA), "{campo} {texto}");
    }
}

#[tokio::test]
async fn palavra_com_jeito_de_senha_sai_dos_nomes() {
    for (nome, esperado) in [
        ("Copiar 7margarida", "Copiar [oculto1]"),
        ("Copiar rosa8azul", "Copiar [oculto1]"),
        ("Copiar $margarida", "Copiar [oculto1]"),
        ("Copiar rosa_azul", "Copiar [oculto1]"),
        ("Copiar 4821", "Copiar [oculto1]"),
        ("Copiar 482x", "Copiar [oculto1]"),
        ("Usar 4821 e 9f3k", "Usar [oculto1] e [oculto2]"),
        ("Entrar (nova conta), já!", "Entrar (nova conta), já!"),
        (
            "Bem-vinda à caixa-d’água e/ou loja…",
            "Bem-vinda à caixa-d’água e/ou loja…",
        ),
        (
            "“Ajuda” [novo] › Você & «eu»",
            "“Ajuda” [novo] › Você & [oculto1]",
        ),
    ] {
        let tela = com(nome, &[("botão", "", nome), ("campo", "Senha", "")], "");
        let ligada = previa(tela).await;
        assert_eq!(
            (ligada.janela.as_str(), nomes(&ligada)[0]),
            (esperado, esperado)
        );
        let desligada = previa(com(nome, &[("botão", "", nome)], "")).await;
        assert_eq!(nomes(&desligada), [nome]);
    }
    // Dois motivos para esconder, no mesmo lugar ou fora de ordem.
    for (nome, esperado) in [
        ("Copiar 482913ab", "Copiar [oculto1]"),
        ("Usar rosa$ 482913", "Usar [oculto1] [oculto2]"),
    ] {
        let tela = com("Conta", &[("botão", "", nome), ("campo", "Senha", "")], "");
        assert_eq!(nomes(&previa(tela).await)[0], esperado);
    }
}

#[tokio::test]
async fn o_nome_que_diz_a_senha_sai_inteiro() {
    for diz in [
        "Sua senha é margarida",
        "Sua senha e\u{301} margarida",
        "Senha: margarida",
        "senha=margarida",
        "Senha = margarida",
        "Your password is margarida",
    ] {
        let itens = [
            ("botão", "", "Entrar"),
            ("link", "", diz),
            ("campo", diz, ""),
        ];
        let previa = previa(com(diz, &itens, "")).await;
        assert!(!junto(&previa).contains(FLOR), "{}", junto(&previa));
        assert_eq!(nomes(&previa), ["Entrar", "[oculto1]", ""]);
    }
    let itens = [
        ("campo", "Senha: *", ""),
        ("link", "", "Aviso: leia"),
        ("botão", "", "Isto é novo"),
    ];
    let previa = previa(com("Conta", &itens, "")).await;
    assert_eq!(
        junto(&previa),
        "Conta\ncampo|Senha: *|\nlink||Aviso: leia\nbotão||Isto é novo\n"
    );
}

#[tokio::test]
async fn o_que_saiu_de_um_campo_sai_dos_nomes_e_do_titulo() {
    let copiar = "Copiar margarida";
    for (rotulo, conteudo, sai) in [
        ("Senha", "margarida", true),
        ("Senha", " margarida ", true),
        ("Senha", "margarida (temporária)", true),
        ("Senha", "ana/margarida", true),
        ("Senha", "margaridas", false),
        ("Senha", "garid", false),
        ("Apelido", "margarida", true),
        ("Apelido", " margarida ", true),
        ("Senha", "MARGARIDA", true),
        ("Senha", "$margarida!", true),
        // Fora do campo da senha, só o conteúdo inteiro conta.
        ("Apelido", "margarida azul", false),
    ] {
        let itens = [
            ("campo", rotulo, conteudo),
            ("botão", "", copiar),
            ("link", "", "Senha"),
        ];
        let previa = previa(com(copiar, &itens, "")).await;
        let escondeu = !junto(&previa).contains(FLOR);
        assert_eq!(escondeu, sai, "{rotulo} {conteudo}: {}", junto(&previa));
    }
    // O começo ou o fim de outra palavra não conta.
    let itens = [
        ("campo", "Senha", "mar"),
        ("botão", "", "Somar"),
        ("botão", "", "Marina, mar e maré, marina"),
    ];
    let nomes_vistos = previa(com("Conta", &itens, "")).await;
    let esperado = ["[oculto1]", "Somar", "Marina, [oculto1] e maré, marina"];
    assert_eq!(nomes(&nomes_vistos), esperado);
    // De dois campos que começam igual, sai o que o nome repete mais.
    let itens = [
        ("campo", "Senha", "x"),
        ("campo", "Rua", "rosa azul"),
        ("campo", "Vila", "rosa"),
        ("botão", "", "Ver Rosa Azul no mapa"),
    ];
    assert_eq!(
        nomes(&previa(com("Conta", &itens, "")).await)[3],
        "Ver [oculto4] no mapa"
    );
    // Num conteúdo comprido, cada palavra sai se o rótulo fala de segredo. Se não fala, sai o que o
    // nome repete em ordem, também do meio e do fim, a partir de 32 palavras.
    let palavra =
        |n: usize| ["rosa", "lago", "mesa", "azul", "casa"][n % 5].to_owned() + &"i".repeat(n / 5);
    let longo = |de: usize, ate: usize| (de..ate).map(palavra).collect::<Vec<_>>().join(" ");
    let documento = longo(0, 80);
    let copia = |de: usize, ate: usize| format!("Copiar {}", longo(de, ate));
    for (rotulo, nome, sai) in [
        ("Senhas", copia(79, 80), true),
        ("Notas", copia(0, 80), true),
        ("Notas", copia(20, 52), true),
        ("Notas", copia(48, 80), true),
        ("Notas", copia(48, 79), false),
        ("Notas", copia(79, 80), false),
    ] {
        let itens = [
            ("campo", rotulo, documento.as_str()),
            ("botão", "", nome.as_str()),
            ("campo", "Senha", ""),
        ];
        let vista = previa(com("Conta", &itens, "")).await;
        let visto = nomes(&vista)[1];
        let marca = visto.starts_with("Copiar [oculto") && visto.len() < 20;
        assert!(if sai { marca } else { visto == nome }, "{rotulo}: {visto}");
    }
    // Uma linha não é um campo: o que ela diz some só dela.
    let itens = [
        ("campo", "Senha", ""),
        ("linha", "", "Ana"),
        ("botão", "", "Escrever para Ana"),
    ];
    let vista = previa(com("Conta", &itens, "")).await;
    assert_eq!(nomes(&vista)[1..], ["[oculto1]", "Escrever para Ana"]);
    // Os campos de senha são procurados mesmo depois de outros encherem o espaço.
    let cheio = "x".repeat(64 * 1024);
    let itens = [
        ("campo", "Notas", cheio.as_str()),
        ("campo", "Senha", FLOR),
        ("botão", "", "Copiar margarida"),
    ];
    let vista = previa(com("Conta", &itens, "")).await;
    assert_eq!(nomes(&vista)[2], "Copiar [oculto2]");
    // Dos rotulados, os que falam de segredo vêm antes, e os de código ou cartão, antes do resto.
    for (cheio_de, rotulo) in [("Código", "Senha"), ("Cartão", "PIN"), ("Notas", "Código")] {
        let itens = [
            ("campo", cheio_de, cheio.as_str()),
            ("campo", rotulo, FLOR),
            ("botão", "", "Copiar margarida"),
        ];
        let vista = previa(com("Conta", &itens, "")).await;
        assert_eq!(nomes(&vista)[2], "Copiar [oculto2]", "{cheio_de}, {rotulo}");
    }
    // A soma vai até 64 KB. O campo que não cabe não gasta o espaço dos seguintes.
    let cabe = 64 * 1024 - FLOR.len();
    for (rotulo, tamanhos, sai) in [
        ("Notas", [cabe, 0], true),
        ("Notas", [cabe, 1], false),
        ("Notas", [70_000, cabe], true),
        ("Token", [70_000, 70_000], true),
    ] {
        let cheios = tamanhos.map(|bytes| "x".repeat(bytes));
        let itens = [
            ("campo", rotulo, cheios[0].as_str()),
            ("campo", rotulo, cheios[1].as_str()),
            (
                "campo",
                if rotulo == "Token" { "Senha" } else { "Nome" },
                FLOR,
            ),
            ("botão", "", "Copiar margarida"),
            ("botão", "", "Senha"),
        ];
        let vista = previa(com("Conta", &itens, "")).await;
        assert_eq!(
            nomes(&vista)[3] != "Copiar margarida",
            sai,
            "{rotulo} {tamanhos:?}"
        );
    }
    // Um conteúdo de até duas letras apagaria nomes à toa.
    let itens = [("campo", "Senha", "de"), ("botão", "", "Termos de uso")];
    assert_eq!(
        nomes(&previa(com("Conta", &itens, "")).await)[1],
        "Termos de uso"
    );
}

#[tokio::test]
async fn a_regra_continua_ligada_naquela_janela() {
    let tarefa = nova();
    let ler = async |tela: Tela| tarefa.clone().previa(tela).await.unwrap().texto;
    let com_senha = com("Entrar", &[("campo", "Senha", "")], "");
    assert_eq!(ler(com("Entrar", &[], FLOR)).await, FLOR);
    ler(com_senha).await;
    assert_eq!(ler(com("Entrar", &[], FLOR)).await, "[oculto1]");
    assert_eq!(ler(com("Início", &[], FLOR)).await, FLOR);
    let de = |app: &str, identidade: Option<&str>, janela: &str| Tela {
        app: app.into(),
        identidade: identidade.map(Into::into),
        ..com(janela, &[], FLOR)
    };
    // Com as duas identidades, elas decidem. Se falta uma, decide o nome do app.
    for (app, identidade, vai) in [
        ("Notas", Some("com.exemplo.outro"), true),
        ("Outro nome", Some("com.exemplo.notas"), false),
        ("Notas", None, false),
        ("NOTAS", Some(" "), false),
        ("Agenda", None, true),
    ] {
        let texto = ler(de(app, identidade, "Entrar")).await;
        assert_eq!(texto == FLOR, vai, "{app} {identidade:?}: {texto}");
    }
    // A identidade que só chega depois.
    for (janela, identidade) in [("Início", None), ("Ajuda", Some("  ".to_owned()))] {
        let mut sem = com(janela, &[("botão", "", "Mudar senha")], "");
        sem.identidade = identidade;
        ler(sem).await;
        let texto = ler(de("Notas", Some("com.exemplo.notas"), janela)).await;
        assert_ne!(texto, FLOR, "{janela}");
    }
    assert_eq!(ler(de("Agenda", None, "Início")).await, FLOR);
    // Em outra tarefa, começa de novo.
    assert_eq!(previa(com("Entrar", &[], FLOR)).await.texto, FLOR);
}

#[tokio::test]
async fn o_relogio_no_texto_escondido_nao_muda_a_marca() {
    let tarefa = nova();
    let ler = async |texto: &str| {
        let tela = com("Conta", &[("campo", "Código de acesso", "")], texto);
        tarefa.clone().previa(tela).await.unwrap().texto
    };
    let antes = ler("Expira em 00:59.\nPeça outro").await;
    assert_eq!(ler("Expira em 00:58.\nPeça outro").await, antes);
    for outro in [
        "Expira em 58.\nPeça outro",
        "Expira em a:58.\nPeça outro",
        "Peça outro",
    ] {
        assert_ne!(ler(outro).await, antes, "{outro}");
    }
}

fn caixa_de_entrada(identidade: &str, titulo: &str) -> Tela {
    let itens = [
        ("botão", "", "Responder"),
        ("link", "", "Banco: redefinição de senha"),
        ("texto", "", "margarida azul"),
        ("botão", "Banco", "Sinalizar"),
        ("link", "", "Ana: pauta de sexta"),
        ("texto", "", "Levo o bolo"),
        ("link", "", "Use rosa azul"),
    ];
    Tela {
        identidade: Some(identidade.into()),
        mensagens: vec![
            mensagem(&[2, 3, 4, 7], "Use margarida azul"),
            mensagem(&[5, 6], "Oi, a pauta vai amanhã"),
            mensagem(&[], "Seu token é margarida"),
        ],
        ..com(titulo, &itens, "3 mensagens")
    }
}

#[tokio::test]
async fn no_correio_some_so_a_mensagem_que_fala_de_segredo() {
    for identidade in ["com.microsoft.Outlook", "com.apple.mail"] {
        let previa = previa(caixa_de_entrada(identidade, "Entrada")).await;
        let visto = junto(&previa);
        for some in [FLOR, "Banco", "rosa azul"] {
            assert!(!visto.contains(some), "{some}: {visto}");
        }
        for fica in [
            "Responder",
            "Sinalizar",
            "Ana: pauta de sexta",
            "Levo o bolo",
            "3 mensagens",
        ] {
            assert!(visto.contains(fica), "{fica}: {visto}");
        }
        assert_eq!(
            previa.texto,
            "3 mensagens\n[oculto6]\nOi, a pauta vai amanhã\n[oculto7]"
        );
        let vazias = Tela {
            mensagens: vec![mensagem(&[], ""), mensagem(&[], "Oi")],
            ..com("Entrada", &[], "")
        };
        let identidade = Some(identidade.to_string());
        let vazias = Tela {
            identidade,
            ..vazias
        };
        assert_eq!(nova().previa(vazias).await.unwrap().texto, "Oi");
        assert_eq!(previa.aviso.as_deref(), Some(MENSAGEM));
    }
    // Em outro app, ou com o assunto no título da janela, some o texto inteiro.
    for (identidade, titulo) in [
        ("com.exemplo.correio", "Entrada"),
        ("com.apple.mail", "Sua senha"),
    ] {
        let previa = previa(caixa_de_entrada(identidade, titulo)).await;
        let visto = junto(&previa);
        for some in [FLOR, "Levo o bolo", "3 mensagens", "Oi, a pauta"] {
            assert!(!visto.contains(some), "{some}: {visto}");
        }
        assert!(visto.contains("Responder") && visto.contains("Ana: pauta de sexta"));
        assert_eq!(previa.aviso.as_deref(), Some(JANELA));
    }
}

#[tokio::test]
async fn no_correio_a_janela_e_as_mensagens_nao_se_ligam() {
    // A busca fala de senha, e as mensagens continuam.
    let mut tela = caixa_de_entrada("com.apple.mail", "Entrada");
    tela.elementos.remove(1);
    tela.mensagens = vec![mensagem(&[3, 4], FLOR), mensagem(&[5, 6], "Oi")];
    tela.elementos.push(Elemento {
        numero: 9,
        papel: "campo".into(),
        nome: "senha".into(),
        detalhe: None,
    });
    let vista = previa(tela.clone()).await;
    assert!(vista.texto.contains(FLOR) && !vista.texto.contains("3 mensagens"));
    assert_eq!(vista.aviso.as_deref(), Some(JANELA));
    // Um item de duas mensagens some se uma delas fala de segredo.
    tela.elementos.pop();
    tela.mensagens = vec![mensagem(&[6], "Oi"), mensagem(&[6], "Senha nova")];
    assert!(!junto(&previa(tela).await).contains("Levo o bolo"));
}

#[tokio::test]
async fn formatos_conhecidos_saem_de_qualquer_janela() {
    let chave = "sk-inventada-1234567890abc";
    let itens = [
        ("botão", "pedido 99887766", "Conta 482913"),
        ("campo", "Produto", "4111 1111 1111 1111"),
        ("linha 551234567", "", "Caderno 1500"),
    ];
    let texto = format!("Cartão final 1234\nUse {chave} hoje\nSala B12, 14:30");
    let previa = previa(com("Pedido 77665544", &itens, &texto)).await;
    let visto = junto(&previa);
    for sai in [
        "99887766",
        "482913",
        "4111",
        "551234567",
        "1234",
        chave,
        "77665544",
    ] {
        assert!(!visto.contains(sai), "{sai}: {visto}");
    }
    for fica in [
        "pedido",
        "Conta",
        "Produto",
        "Caderno 1500",
        "Use",
        "Sala B12, 14:30",
        "Pedido",
    ] {
        assert!(visto.contains(fica), "{fica}: {visto}");
    }
    assert_eq!(previa.aviso, None);
}

#[tokio::test]
async fn a_marca_escrita_na_tela_nao_protege_o_que_vem_junto() {
    let itens = [("botão", "", "[oculto1] 4821"), ("campo", "Senha", "")];
    let ligada = previa(com("[oculto7] 482913", &itens, "[oculto1] margarida")).await;
    let visto = junto(&ligada);
    for sai in ["4821", FLOR] {
        assert!(!visto.contains(sai), "{visto}");
    }
}

#[tokio::test]
async fn frase_de_recuperacao_e_cofre_de_senhas_param_a_tarefa() {
    let frase = "Parei porque esta janela fala de uma frase de recuperação";
    let doze = "rosa lago mesa azul vento sol";
    for fala in [
        "Frase de recuperação",
        "Frase-semente",
        "Mnemônica",
        "Palavras secretas",
        "Recovery phrase",
        "Seed words",
    ] {
        for tela in [
            com(fala, &[], doze),
            com("Carteira", &[("botão", "", fala)], doze),
            com("Carteira", &[("campo", fala, doze)], ""),
            com("Carteira", &[], &format!("{fala}\n{doze}")),
        ] {
            let previa = previa(tela).await;
            assert!(
                previa.aviso.as_deref().unwrap().starts_with(frase),
                "{fala}"
            );
            assert_eq!(junto(&previa), "\n\n");
        }
    }
    // Uma mensagem que fala disso some, e a caixa de entrada continua.
    let mut correio = caixa_de_entrada("com.apple.mail", "Entrada");
    correio.mensagens[1].texto = format!("Recovery phrase\n{doze}");
    let previa_do_correio = previa(correio).await;
    assert!(!junto(&previa_do_correio).contains(doze));
    assert!(junto(&previa_do_correio).contains("3 mensagens"));

    for (app, identidade) in [
        ("Senhas", None),
        ("1Password 8", None),
        ("Chaves", Some("com.apple.Passwords")),
        ("Chaves", Some("com.apple.keychainaccess")),
        ("Acesso às Chaves", None),
        ("Bitwarden", None),
        ("KeePassXC", None),
        ("LastPass", None),
        ("Dashlane", None),
        ("Enpass", None),
        ("NordPass", None),
        ("Proton Pass", None),
        ("MacPass", None),
        ("RoboForm", None),
        ("Keeper Password Manager", None),
        ("Cofre", Some("com.agilebits.onepassword7")),
        ("Strongbox", None),
        // Com o acento num caractere à parte.
        ("Acesso a\u{300}s Chaves", None),
    ] {
        let mut tela = com("Todos os itens", &[("botão", "", "Copiar")], FLOR);
        (tela.app, tela.identidade) = (app.into(), identidade.map(Into::into));
        let previa = previa(tela).await;
        let cofre = "Parei porque este app guarda senhas";
        assert!(previa.aviso.as_deref().unwrap().starts_with(cofre), "{app}");
        assert_eq!(junto(&previa), "\n\n");
    }
}

#[tokio::test]
async fn texto_acima_do_teto_nao_vai_nem_e_procurado() {
    const TETO: usize = 64 * 1024;
    let texto = |bytes: usize| "oi ".repeat(bytes / 3 + 1)[..bytes].to_string();
    let botoes = [("botão", "", "Salvar")];
    let cabe = previa(com("Livro", &botoes, &texto(TETO))).await;
    assert_eq!((cabe.texto.len(), cabe.aviso), (TETO, None));

    // Se fosse procurado, a frase pararia a tarefa.
    let grande = format!("Frase de recuperação\n{}", texto(3_000_000));
    let mut no_campo = com("Livro", &botoes, "");
    no_campo
        .elementos
        .extend(com("", &[("campo", "Página", &grande)], "").elementos);
    let nas_mensagens = Tela {
        mensagens: vec![mensagem(&[], &grande)],
        ..com("Livro", &botoes, "")
    };
    let no_limite = com("Livro", &botoes, &texto(TETO + 1));
    for tela in [
        com("Livro", &botoes, &grande),
        no_campo,
        nas_mensagens,
        no_limite,
    ] {
        let previa = previa(tela).await;
        assert_eq!(nomes(&previa)[0], "Salvar");
        assert!(junto(&previa).len() < 200);
        let aviso = "Esta janela tem texto demais";
        assert!(previa.aviso.unwrap().starts_with(aviso));
    }
    // Só os nomes já passam do teto.
    let nome = texto(TETO + 1);
    for tela in [
        com("Livro", &[("botão", "", &nome)], ""),
        com("Livro", &[("campo", &nome, "")], ""),
        com("Livro", &[(&nome, "", "")], ""),
        com(&nome, &[], ""),
    ] {
        let previa = previa(tela).await;
        let aviso = "Parei porque esta janela tem botões e campos demais";
        assert!(previa.aviso.unwrap().starts_with(aviso));
    }
}

/// Quanto insistir numa proporção. O vizinho barulhento passa, e o código lento não.
const PACIENCIA: Duration = Duration::from_secs(20);

async fn tempo(tela: &Tela) -> Duration {
    let (tarefa, tela) = (nova(), tela.clone());
    let inicio = Instant::now();
    tarefa.previa(tela).await.unwrap();
    inicio.elapsed()
}

/// Quantas vezes `maior` custa mais do que `menor`. Vale o menor tempo de cada um, e eles se
/// revezam: a máquina lenta atrasa os dois e não muda a conta. A primeira rodada não aprova, porque
/// um `menor` atrasado pela máquina esconderia o código lento.
async fn custa_ate(teto: f64, nome: &str, maior: Tela, menor: Tela) {
    let (mut do_maior, mut do_menor) = (Duration::MAX, Duration::MAX);
    let inicio = Instant::now();
    for rodada in 1.. {
        do_maior = do_maior.min(tempo(&maior).await);
        for _ in 0..3 {
            do_menor = do_menor.min(tempo(&menor).await);
        }
        let vezes = do_maior.as_secs_f64() / do_menor.as_secs_f64();
        println!("{nome}: {vezes:.1} vezes, {do_maior:?} e {do_menor:?}");
        if rodada > 1 && vezes < teto {
            break;
        }
        assert!(inicio.elapsed() < PACIENCIA, "{nome}: passou de {teto}");
    }
}

/// Palavras de quatro letras, que não se repetem.
fn palavra(mut n: usize) -> String {
    let letra = |_| {
        let letra = (b'a' + (n % 26) as u8) as char;
        n /= 26;
        letra
    };
    (0..4).map(letra).collect()
}

/// Um campo de senha com tantas palavras, as abas e os campos curtos que começam com a mesma.
fn um_campo_enorme(palavras: usize, abas: usize) -> Tela {
    let valor: String = (0..palavras).map(|n| palavra(n) + " ").collect();
    let nomes: Vec<_> = (0..abas).map(|n| palavra(n * 7 + 3)).collect();
    let curtos: Vec<_> = nomes[..abas / 5]
        .iter()
        .map(|um| format!("aaaa {um}"))
        .collect();
    let mut itens = vec![("campo", "Token", valor.as_str())];
    itens.extend(nomes.iter().map(|nome| ("aba", "", nome.as_str())));
    itens.extend(curtos.iter().map(|um| ("campo", "Nome", um.as_str())));
    com("Conta", &itens, "")
}

fn um_rotulo_comprido(rotulo: &str, repete: usize, palavras: usize) -> Tela {
    let rotulo = rotulo.to_owned() + &"nome do campo ".repeat(repete);
    com("Conta", &[("campo", &rotulo, &"aa ".repeat(palavras))], "")
}

/// Campos com o mesmo começo, de até tantas palavras, e um nome que o repete. Com
/// quatro vezes mais em cada medida, o conteúdo cresce 16 vezes e passa do teto do que se guarda.
fn muitos_campos(campos: usize, compridos: usize, no_nome: usize) -> Tela {
    let valores: Vec<_> = (0..campos)
        .map(|n| "aa ".repeat(1 + n % compridos) + &palavra(n))
        .collect();
    let campo = |um| ("campo", "Nome", um);
    let mut itens: Vec<_> = valores.iter().map(String::as_str).map(campo).collect();
    let nome = "aa ".repeat(no_nome);
    itens.extend([("campo", "Senha", ""), ("botão", "", nome.as_str())]);
    com("Conta", &itens, "")
}

/// Hoje são perto de 4 vezes, em qualquer máquina. Comparar cada campo com cada nome custaria 16.
#[tokio::test]
async fn quatro_vezes_mais_tela_custa_no_maximo_seis_vezes_mais() {
    let campo = |vezes: usize| um_campo_enorme(1_000 * vezes, 500 * vezes);
    custa_ate(6.0, "um campo enorme", campo(4), campo(1)).await;
    let campos = |vezes: usize| muitos_campos(100 * vezes, 68 * vezes, 1_000 * vezes);
    custa_ate(6.0, "muitos campos", campos(4), campos(1)).await;
    for rotulo in ["Código do produto ", "Chave ", "Token "] {
        let tela = |vezes: usize| um_rotulo_comprido(rotulo, 125 * vezes, 1_250 * vezes);
        custa_ate(6.0, rotulo, tela(4), tela(1)).await;
    }
    let texto = |vezes: usize| com("Livro", &[], &"oi ".repeat(25_000 * vezes));
    custa_ate(6.0, "um texto acima do teto", texto(4), texto(1)).await;
}

/// O que não cabe não é procurado. Hoje custa menos da metade.
#[tokio::test]
async fn um_campo_acima_do_teto_nao_custa_mais_do_que_um_que_cabe() {
    let (maior, menor) = (um_campo_enorme(200_000, 200), um_campo_enorme(12_000, 200));
    custa_ate(1.5, "um campo acima do teto", maior, menor).await;
}

fn passo_com(alvo: &str, efeito: &str, texto: &str) -> String {
    format!(
        r#"{{"intencao": "seguir", "acao": {{"clicar": "{alvo}"}}, "efeito": {{"{efeito}": "{texto}"}}}}"#
    )
}

/// Faz o primeiro passo numa tela e lê a segunda até a ponte dizer o que vem depois.
async fn feito_o_primeiro(passos: [String; 2], antes: Tela, depois: Tela) -> Andamento {
    let mut planos = vec![plano(&[&passos[0], &passos[1]])];
    planos.extend((0..8).map(|_| plano(&[])));
    let (tarefa, _) = tarefa_com("arquiva e fecha", planos, None, &[]);
    let mut andamento = seguir(&tarefa, &antes, None).await;
    if let Agora::Confirmar { pergunta, .. } = andamento.agora {
        let escolha = Escolha::Sim;
        let sim = Some(RespostaDaPessoa { pergunta, escolha });
        andamento = seguir(&tarefa, &antes, sim).await;
    }
    let Agora::Agir { liberado, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    liberado.tirar_se(false).unwrap();
    seguir(&tarefa, &depois, None).await
}

/// O primeiro passo espera que `some` suma. A janela muda, e a segunda leitura diz se ele valeu.
async fn provou(some: &str, antes: Tela, depois: Tela) -> bool {
    let passos = [
        passo_com("Arquivar", "some", some),
        passo_com("Fechar", "aparece", "Pronto"),
    ];
    feito_o_primeiro(passos, antes, depois).await.provados == 1
}

fn cortada(tela: Tela) -> Tela {
    Tela {
        incompleta: true,
        ..tela
    }
}

#[tokio::test]
async fn uma_leitura_cortada_so_manda_os_nomes_e_a_seguinte_volta_ao_normal() {
    let itens = [
        ("botão", "", "Salvar"),
        ("campo", "Apelido", "lírio"),
        ("linha", "", "tulipa"),
    ];
    let conta = || com("Conta", &itens, FLOR);
    let tarefa = nova();
    for _ in 0..2 {
        let previa = tarefa.clone().previa(cortada(conta())).await.unwrap();
        assert_eq!(nomes(&previa), ["Salvar", "[oculto1]", "[oculto2]"]);
        assert_eq!(previa.elementos[1].detalhe.as_deref(), Some("Apelido"));
        // O papel da linha também não é um que se conhece.
        assert_eq!(previa.texto, "[oculto4]");
        let aviso = "Não consegui ler esta janela até o fim, então não enviei o texto dela.";
        assert_eq!(previa.aviso.as_deref(), Some(aviso));
        let inteira = tarefa.clone().previa(conta()).await.unwrap();
        assert_eq!(nomes(&inteira), ["Salvar", "lírio", "tulipa"]);
        assert_eq!((inteira.texto.as_str(), inteira.aviso), (FLOR, None));
    }
    // Com o jeito de uma senha, nem no título.
    let titulo = previa(cortada(com("Conta rosa#48", &[], ""))).await;
    assert_eq!(titulo.janela, "Conta [oculto1]");
}

#[tokio::test]
async fn o_que_a_leitura_cortada_leu_ainda_liga_a_regra_e_para_a_tarefa() {
    let senha = [("campo", "Campo de senha", "")];
    let linha = [("linha", "", "Digite sua senha")];
    for lida in [
        com("Conta", &linha, ""),
        com("Conta", &senha, ""),
        com("Conta", &[], "Digite sua senha"),
    ] {
        let tarefa = nova();
        tarefa.clone().previa(cortada(lida)).await.unwrap();
        let seguinte = tarefa.previa(com("Conta", &[], FLOR)).await.unwrap();
        assert!(seguinte.texto.starts_with("[oculto"));
        assert_eq!(seguinte.aviso.as_deref(), Some(JANELA));
    }
    let frase = previa(cortada(com("Conta", &[], "Frase de recuperação"))).await;
    assert!(
        frase
            .aviso
            .unwrap()
            .starts_with("Parei porque esta janela fala de uma frase")
    );
}

#[tokio::test]
async fn o_que_faltou_numa_leitura_cortada_nao_prova_um_passo() {
    let botoes = [("botão", "", "Arquivar"), ("botão", "", "Fechar")];
    let notas = |texto: &str| com("Notas", &botoes, texto);
    // O texto que devia sumir pode só não ter sido lido.
    assert!(provou(FLOR, notas(FLOR), notas("")).await);
    assert!(!provou(FLOR, notas(FLOR), cortada(notas(""))).await);
    // O modelo só viu a marca, e o texto volta inteiro.
    assert!(!provou("[oculto1]", cortada(notas(FLOR)), notas(FLOR)).await);
    // O seguinte espera que "Senha" suma, e isso não prova que ela apareceu.
    let passos = [
        passo_com("Arquivar", "aparece", "Senha"),
        passo_com("Fechar", "some", "Senha"),
    ];
    let andamento = feito_o_primeiro(passos, notas(""), cortada(notas(""))).await;
    assert_eq!(andamento.provados, 0);
    // Um botão que apareceu continua valendo.
    let passos = [
        passo_com("Arquivar", "aparece", "Desarquivar"),
        passo_com("Fechar", "some", "Fechar"),
    ];
    let depois = [botoes[1], ("botão", "", "Desarquivar")];
    let depois = cortada(com("Notas", &depois, ""));
    assert_eq!(
        feito_o_primeiro(passos, notas(""), depois).await.provados,
        1
    );
}

#[tokio::test]
async fn a_duvida_de_um_passo_nao_prova_outro() {
    let com_botoes = |mais: &'static str, texto: &str| {
        let mut itens = vec![("botão", "", "Excluir"), ("botão", "", "Confirmar")];
        itens.extend((!mais.is_empty()).then_some(("botão", "", mais)));
        com("Notas", &itens, texto)
    };
    let passos = |efeito: &str, texto: &str, seguinte: &str| {
        [
            passo_com("Excluir", efeito, texto),
            passo_com("Confirmar", "some", seguinte),
        ]
    };
    // O diálogo não abriu. O passo seguinte cita, com uma marca, o texto que o primeiro esperava.
    for (antes, depois) in [
        ("482913", "482913\nDigite sua senha"),
        ("482913\nDigite sua senha", "482913\nDigite sua senha"),
    ] {
        for (aparece, some) in [
            ("Excluir pedido", "Excluir pedido [oculto1]"),
            ("Excluir pedido [oculto1]?", "Excluir pedido [oculto1]?"),
        ] {
            let passos = passos("aparece", aparece, some);
            let andamento = feito_o_primeiro(passos, com_botoes("", antes), com_botoes("", depois));
            let andamento = andamento.await;
            assert_eq!(andamento.provados, 0, "{aparece}: {antes}");
            // "Confirmar" não é liberado nem perguntado.
            let parou = matches!(andamento.agora, Agora::Parar { .. });
            assert!(parou, "{aparece}: veio {}", nome(&andamento.agora));
        }
    }
    // A marca que surge na tela não é a palavra "Oculto" que o passo espera ver.
    let foto = "Foto da praia";
    for depois in ["Digite sua senha", "482913"] {
        let andamento = feito_o_primeiro(
            passos("aparece", "Oculto", foto),
            com_botoes("", foto),
            com_botoes("", &format!("{foto}\n{depois}")),
        );
        assert_eq!(andamento.await.provados, 0, "{depois}");
    }
    let andamento = feito_o_primeiro(
        passos("aparece", "Oculto", foto),
        com_botoes("", "Digite sua senha"),
        com_botoes("Oculto", "Digite sua senha"),
    );
    assert_eq!(andamento.await.provados, 1);
    // Com a regra ligada desde o começo, o plano bom é seguido.
    let andamento = feito_o_primeiro(
        passos("aparece", "Excluir pedido", "Excluir pedido [oculto1]"),
        com_botoes("", "Digite sua senha"),
        com_botoes("Excluir pedido", "Digite sua senha"),
    );
    assert_eq!(andamento.await.provados, 1);
    let andamento = feito_o_primeiro(
        passos("some", "Ana", "Ana [oculto1]"),
        com_botoes("Ana", "Digite sua senha"),
        com_botoes("", "Digite sua senha"),
    );
    assert_eq!(andamento.await.provados, 1);
    // O que a regra escondeu e um passo seguinte cita, sem marca, continua na janela.
    let andamento = feito_o_primeiro(
        passos("aparece", "Pronto", "Nota da Ana"),
        com_botoes("", "Nota da Ana\nDigite sua senha"),
        com_botoes("Pronto", "Nota da Ana\nDigite sua senha"),
    );
    let andamento = andamento.await;
    assert!(matches!(
        andamento.agora,
        Agora::Agir { .. } | Agora::Confirmar { .. }
    ));
}

#[tokio::test]
async fn o_que_a_regra_escondeu_nao_vale_como_sumido() {
    let nota = "Nota da Ana";
    let pedido = "Pedido [oculto1]";
    let fatura = "Fatura [oculto1] de 2024";
    let botoes = [("botão", "", "Arquivar"), ("botão", "", "Fechar")];
    let com_item = |item: (&'static str, &'static str, &'static str), senha: bool| {
        let mut itens = [botoes[0], botoes[1], item].to_vec();
        itens.extend(senha.then_some(("campo", "Senha", "")));
        com("Notas", &itens, "")
    };
    let correio = |texto: &str| Tela {
        identidade: Some("com.apple.mail".into()),
        mensagens: vec![mensagem(&[], texto)],
        ..com("Entrada", &botoes, "")
    };
    let grande = format!("{nota}\n{}", "oi ".repeat(30_000));
    // Cada caso espera mais de um segundo, e por isso andam juntos.
    let mut casos = JoinSet::new();
    for (some, antes, depois) in [
        (
            nota,
            com("Notas", &botoes, nota),
            com("Notas", &botoes, "nota da ana\nDigite sua senha"),
        ),
        (
            nota,
            com("Notas", &botoes, nota),
            com("Notas", &botoes, &grande),
        ),
        (nota, correio(nota), correio("Nota da Ana\nsenha")),
        (
            "Casa 5G",
            com_item(("link", "", "Casa 5G"), false),
            com_item(("link", "", "Casa 5G"), true),
        ),
        (
            "Lisboa",
            com_item(("campo", "Cidade", "Lisboa"), false),
            com_item(("campo", "Cidade", "Lisboa"), true),
        ),
        (
            "Ana",
            com_item(("link", "de Ana", "Nota"), false),
            com_item(("link", "de Ana", "Nota"), true),
        ),
        // A caixa `plano` lê o papel, o nome e o detalhe juntos.
        (
            nota,
            com_item(("link", "da Ana", "Nota"), false),
            com_item(("linha", "da Ana", "Nota"), true),
        ),
        (
            "linha Proposta",
            com_item(("linha", "", "Proposta"), false),
            com_item(("linha", "", "Proposta"), true),
        ),
        // O modelo viu o número como uma marca.
        (
            pedido,
            com("Notas", &botoes, "Pedido 482913"),
            com("Notas", &botoes, "Pedido 482913\nSenha: rosa"),
        ),
        (
            pedido,
            com("Notas", &botoes, "Pedido 482913"),
            com("Notas", &botoes, &format!("Pedido 482913\n{grande}")),
        ),
        (
            pedido,
            correio("Pedido 482913"),
            correio("Pedido 482913\nsenha"),
        ),
        (
            pedido,
            com_item(("linha", "", "Pedido 482913"), false),
            com_item(("linha", "", "Pedido 482913"), true),
        ),
        (
            pedido,
            com_item(("link", "", "Pedido #482913"), false),
            com_item(("link", "", "Pedido #482913"), true),
        ),
        (
            "de [oculto1]",
            com_item(("link", "de 482913", "Nota"), false),
            com_item(("link", "de 482913", "Nota"), true),
        ),
        // O detalhe ou a mesma linha muda o que se esconde.
        (
            fatura,
            com_item(("linha", "Cartão da Ana", "Fatura 482913 de 2024"), false),
            com_item(("linha", "Cartão da Ana", "Fatura 482913 de 2024"), true),
        ),
        (
            fatura,
            com_item(("link", "Cartão da Ana", "Fatura 482913 de 2024"), false),
            com_item(("link", "Cartão da Ana", "Fatura 482913 de 2024"), true),
        ),
        (
            pedido,
            com_item(("linha", "Código", "Pedido 482913: aberto"), false),
            com_item(("linha", "Código", "Pedido 482913: aberto"), true),
        ),
        (
            "[oculto1] às 10:30",
            com_item(("célula", "Código", "482913 às 10:30"), false),
            com_item(("célula", "Código", "482913 às 10:30"), true),
        ),
        (
            pedido,
            com("Notas", &botoes, "Pedido 482913"),
            com("Notas", &botoes, "Pedido 482913 senha: rosa"),
        ),
        // A palavra comum antes da marca não tira a dúvida.
        (
            "Item oculto [oculto1]",
            com("Notas", &botoes, "Item oculto 482913"),
            com("Notas", &botoes, "Item oculto 482913\nDigite sua senha"),
        ),
        (
            "Saldo oculto: [oculto1]",
            com("Notas", &botoes, "Saldo oculto: 482913"),
            com("Notas", &botoes, "Saldo oculto: 482913\nDigite sua senha"),
        ),
        // Sem os colchetes, em qualquer das palavras.
        (
            "Item oculto oculto1",
            com("Notas", &botoes, "Item oculto 482913"),
            com("Notas", &botoes, "Item oculto 482913\nDigite sua senha"),
        ),
        (
            "oculto1 oculto",
            com("Notas", &botoes, "482913 oculto"),
            com("Notas", &botoes, "482913 oculto\nDigite sua senha"),
        ),
        (
            "Pedido [oculto]",
            com("Notas", &botoes, "Pedido 482913\nDigite sua senha"),
            com("Notas", &botoes, "Pedido 482913\nDigite sua senha"),
        ),
        // O campo com rótulo de código esvaziou, e o botão que repetia o conteúdo dele continua lá.
        (
            "Copiar [oculto2]",
            com(
                "Notas",
                &[
                    botoes[0],
                    botoes[1],
                    ("campo", "Código", "(rosa)"),
                    ("botão", "", "Copiar rosa"),
                ],
                "",
            ),
            com(
                "Notas",
                &[
                    botoes[0],
                    botoes[1],
                    ("campo", "Código", ""),
                    ("botão", "", "Copiar rosa"),
                ],
                "",
            ),
        ),
        // Sem os colchetes, e com a regra que só valia antes, porque o texto era grande demais.
        (
            "Pedido oculto1",
            com("Notas", &botoes, "Pedido 482913"),
            com("Notas", &botoes, "Pedido 482913\nDigite sua senha"),
        ),
        (
            "[oculto1]",
            com("Notas", &botoes, &grande),
            com("Notas", &botoes, nota),
        ),
    ] {
        casos.spawn(async move { (some, false, provou(some, antes, depois).await) });
    }
    // Sumiu mesmo. Com a marca, só vale se a regra nunca foi ligada: na dúvida, ele continua lá.
    for (depois, vale) in [
        ("Pronto", true),
        ("Pedido 777777", true),
        ("Digite sua senha", false),
    ] {
        let antes = com("Notas", &botoes, "Pedido 482913");
        let depois_dele = com("Notas", &botoes, depois);
        casos.spawn(async move { (depois, vale, provou(pedido, antes, depois_dele).await) });
    }
    while let Some(caso) = casos.join_next().await {
        let (qual, esperado, veio) = caso.unwrap();
        assert_eq!(veio, esperado, "{qual}");
    }
    // Um campo rotulado e vazio não escondeu nada, e não há dúvida.
    let vazio = |texto: &str| {
        com(
            "Notas",
            &[botoes[0], botoes[1], ("campo", "Cartão", " ")],
            texto,
        )
    };
    assert!(provou(pedido, vazio("Pedido 482913"), vazio("Pronto")).await);
    // "Oculto" sem um número colado é uma palavra comum.
    for comum in ["Item oculto", "Oculto 2 de 5"] {
        let [antes, depois] = [comum, "Digite sua senha"].map(|texto| com("Notas", &botoes, texto));
        assert!(provou(comum, antes, depois).await, "{comum}");
    }
    // Outra palavra que começa igual não é o texto do plano.
    let anabela = com("Notas", &botoes, "Anabela\nDigite sua senha");
    assert!(provou("Ana", com("Notas", &botoes, "Ana"), anabela).await);
    // O que continua à vista não se repete no que vai ao modelo.
    let um = r#"{"intencao": "arquivar", "acao": {"clicar": "Arquivar"}, "efeito": {"some": "Nota da Ana"}}"#;
    let (tarefa, _) = tarefa("arquiva", vec![plano(&[um])]);
    seguir(&tarefa, &com("Notas", &botoes, nota), None).await;
    let vista = tarefa
        .clone()
        .previa(com("Notas", &botoes, nota))
        .await
        .unwrap();
    assert_eq!(vista.texto, nota);
    let vista = tarefa.previa(com("Senha", &botoes, nota)).await.unwrap();
    assert_eq!(vista.texto, "[oculto1]\nNota da Ana");
    // O que sumiu mesmo vale, com a regra ligada ou não.
    for depois in ["Digite sua senha", "Pronto para outra"] {
        let depois = com("Notas", &botoes, depois);
        assert!(provou(nota, com("Notas", &botoes, nota), depois).await);
    }
}

#[tokio::test]
async fn a_duvida_sobre_uma_marca_nao_pede_planos_sem_fim() {
    let passo = r#"{"intencao": "arquivar", "acao": {"clicar": "Arquivar"}, "efeito": {"some": "Pedido [oculto1]"}}"#;
    let (tarefa, modelo) = tarefa("arquiva", (0..30).map(|_| plano(&[passo])).collect());
    let ler = |texto: &str| {
        com(
            "Notas",
            &[("botão", "", "Arquivar"), ("botão", "", "Senha")],
            texto,
        )
    };
    let mut resposta = None;
    let mut feitos = 0;
    // O texto some a cada passo, e a tarefa nunca tem a prova.
    let fim = loop {
        assert!(feitos < 20, "a tarefa não para");
        let tela = ler(&format!("Leitura {feitos}"));
        match seguir(&tarefa, &tela, resposta.take()).await.agora {
            Agora::Agir { liberado, .. } => {
                liberado.tirar_se(false).unwrap();
                feitos += 1;
            }
            Agora::Confirmar { pergunta, .. } => {
                let escolha = Escolha::Sim;
                resposta = Some(RespostaDaPessoa { pergunta, escolha });
            }
            outro => break outro,
        }
    };
    assert!(matches!(fim, Agora::Parar { .. }), "veio {}", nome(&fim));
    assert_eq!((feitos, modelo.pedidos.lock().unwrap().len()), (2, 2));
}

#[tokio::test]
async fn pedido_que_fala_de_segredo_nao_vai() {
    for pedido in [
        "minha senha é margarida",
        "digita margarida no campo do PIN",
        "o código é 482",
        "a passphrase é rosa azul",
        "digita a frase secreta rosa lago mesa",
    ] {
        let (tarefa, modelo) = tarefa(pedido, vec![plano(&[ABRIR])]);
        let vista = tarefa
            .clone()
            .previa(tela("Entrada", &["Abrir"], ""))
            .await
            .unwrap();
        assert!(
            vista
                .aviso
                .unwrap()
                .starts_with("Parei porque o seu pedido")
        );
        assert_eq!(vista.pedido, "");
        for _ in 0..2 {
            let andamento = seguir(&tarefa, &tela("Entrada", &["Abrir"], ""), None).await;
            let Agora::Parar { texto } = andamento.agora else {
                panic!("veio {}", nome(&andamento.agora));
            };
            assert!(texto.starts_with("Parei porque o seu pedido fala de senha"));
        }
        assert!(modelo.pedidos.lock().unwrap().is_empty(), "{pedido}");
    }
    for (pedido, vai) in [
        (
            "abre o pedido 99887766 da Ana",
            "abre o pedido [oculto1] da Ana",
        ),
        ("revisa o código da PR", "revisa o código da PR"),
    ] {
        let (tarefa, _) = tarefa(pedido, vec![]);
        let vista = tarefa.previa(tela("Entrada", &[], "")).await.unwrap();
        assert_eq!((vista.pedido.as_str(), vista.app.as_str()), (vai, "Mail"));
    }
}

#[tokio::test]
async fn as_tres_chamadas_recebem_a_tela_da_previa() {
    let ler = |texto: &str| {
        let itens = [
            ("botão", "da Ana", "Abrir"),
            ("botão", "da Bia", "Abrir"),
            ("campo", "Senha", FLOR),
        ];
        com("Conta 77665544", &itens, texto)
    };
    let fins = [Resposta::Diz(0, 0.9)];
    let pedido = "lê o pedido 99887766";
    let (tarefa, modelo) = tarefa_com(pedido, vec![plano(&[ABRIR])], Some((1, 0.95)), &fins);
    let vista = tarefa.clone().previa(ler("rosa azul")).await.unwrap();
    assert!(modelo.pedidos.lock().unwrap().is_empty());

    let andamento = seguir(&tarefa, &ler("rosa azul"), None).await;
    assert_eq!(andamento.aviso.as_deref(), Some(JANELA));
    let Agora::Confirmar { pergunta, alvo, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    // O número é o do item de verdade.
    assert_eq!(alvo.unwrap().numero, 2);
    let escolha = Escolha::Sim;
    let sim = Some(RespostaDaPessoa { pergunta, escolha });
    let andamento = seguir(&tarefa, &ler("rosa azul"), sim).await;
    let Agora::Agir { liberado, .. } = andamento.agora else {
        panic!("veio {}", nome(&andamento.agora));
    };
    liberado.tirar_se(false).unwrap();
    let mut depois = ler("rosa azul");
    depois
        .elementos
        .extend(com("", &[("botão", "", "Lida")], "").elementos);
    let fim = seguir(&tarefa, &depois, None).await;
    assert_eq!(nome(&fim.agora), "concluído");

    // Depois do fim, uma tela que pararia a tarefa não muda o que ela disse.
    let carteira = com("Frase de recuperação", &[], "");
    let depois = seguir(&tarefa, &carteira, None).await;
    assert_eq!(nome(&depois.agora), "concluído");

    let enviados = [&modelo.pedidos, &modelo.escolhas, &modelo.conferencias];
    for lista in enviados.map(|lista| lista.lock().unwrap().clone()) {
        let [enviado] = &lista[..] else {
            panic!("chamou {} vezes", lista.len());
        };
        for segredo in [
            FLOR,
            "rosa azul",
            "da Ana",
            "da Bia",
            "77665544",
            "99887766",
        ] {
            assert!(!enviado.contains(segredo), "{segredo}: {enviado}");
        }
    }
    let enviado = modelo.pedidos.lock().unwrap()[0].clone();
    for visto in [
        &vista.pedido,
        &vista.janela,
        &vista.texto,
        &vista.elementos[2].nome,
    ] {
        assert!(
            visto.contains("[oculto") && enviado.contains(visto),
            "{visto}: {enviado}"
        );
    }
}

/// Lê até a primeira pergunta ou ação, e devolve qual foi, com o motivo.
async fn primeiro(passo: &str, escolha: Option<(usize, f64)>, tela: Tela) -> (String, String) {
    let (tarefa, _) = tarefa_com("faz isso", vec![plano(&[passo])], escolha, &[]);
    let andamento = seguir(&tarefa, &tela, None).await;
    let motivo = match &andamento.agora {
        Agora::Confirmar { motivo, .. } => motivo.clone(),
        Agora::Parar { texto } => texto.clone(),
        _ => String::new(),
    };
    (nome(&andamento.agora).into(), motivo)
}

fn clicar(alvo: &str) -> String {
    format!(
        r#"{{"intencao": "abrir", "acao": {{"clicar": "{alvo}"}}, "efeito": {{"aparece": "Lida"}}}}"#
    )
}

#[tokio::test]
async fn com_algo_escondido_nada_e_clicado_por_palpite() {
    let parecido = "não achei um item com o nome que o plano cita";
    let marcado = "foi escondida do modelo de IA, porque pode ser um segredo";
    let itens = [("texto", "", "Notas da Ana"), ("link", "", "Notas do Rui")];
    let senha = ("campo", "Senha", "");
    for (tela, alvo, esperado) in [
        // O item certo sumiu, e o plano só acha outro.
        (
            com("Conta", &[itens[0], itens[1], senha], ""),
            "Notas da Ana",
            parecido,
        ),
        (
            com("Conta", &[itens[1], senha], "Notas"),
            "Notas da Ana",
            parecido,
        ),
        // A marca que o plano cita já saiu da tela.
        (com("Conta", &[itens[1]], ""), "Notas [oculto9]", parecido),
        (
            com("Conta", &[("link", "", "Notas 482913")], ""),
            "Notas [oculto1]",
            marcado,
        ),
        (
            com("Conta", &[("link 482913", "", "Notas")], ""),
            "Notas",
            marcado,
        ),
        (
            com("Conta", &[("link", "de 482913", "Notas")], ""),
            "Notas",
            marcado,
        ),
    ] {
        let (veio, motivo) = primeiro(&clicar(alvo), Some((0, 0.95)), tela).await;
        assert_eq!(veio, "confirmar", "{alvo}");
        assert!(motivo.contains(esperado), "{alvo}: {motivo}");
    }
    for (tela, alvo) in [
        // O nome é o do plano.
        (
            com("Conta", &[itens[0], itens[1], senha], ""),
            "notas do Rui ",
        ),
        // Nada foi escondido.
        (com("Conta", &[itens[1]], ""), "Notas da Ana"),
    ] {
        let (veio, motivo) = primeiro(&clicar(alvo), Some((0, 0.95)), tela).await;
        assert_eq!(veio, "agir", "{alvo}: {motivo}");
    }
    let outro = com(
        "Conta",
        &[("botão", "", "Enviar"), ("link", "", "Conta 482913")],
        "",
    );
    let (veio, motivo) = primeiro(&clicar("Enviar"), None, outro).await;
    assert!(veio == "confirmar" && !motivo.contains(marcado), "{motivo}");
    // O que já pedia o sim continua com o motivo dele, e diz também o que falta no nome.
    let enviar = com("Conta", &[("botão", "", "Enviar 482913")], "");
    let (veio, motivo) = primeiro(&clicar("Enviar [oculto1]"), None, enviar).await;
    assert!(
        veio == "confirmar" && motivo.starts_with("Clicar em"),
        "{motivo}"
    );
    assert!(
        motivo.contains("Uma parte de “Enviar [oculto1]” foi escondida"),
        "{motivo}"
    );
}

#[tokio::test]
async fn passo_que_escreve_ou_abre_algo_escondido_para_a_tarefa() {
    let escrever = |texto: &str| {
        format!(
            r#"{{"intencao": "escrever", "acao": {{"escrever": {{"alvo": "Busca", "texto": "{texto}"}}}}, "efeito": {{"aparece": "x"}}}}"#
        )
    };
    let abrir =
        r#"{"intencao": "abrir", "acao": {"abrir": "Site [oculto1]"}, "efeito": {"janela": "x"}}"#;
    let ler = || com("Conta 482913", &[("campo", "", "Busca")], "");
    for passo in [escrever("o [OCULTO 1]"), abrir.to_string()] {
        let (veio, motivo) = primeiro(&passo, None, ler()).await;
        assert_eq!(veio, "parar", "{passo}");
        assert!(motivo.starts_with("Parei porque este passo usa um dado que eu escondi"));
    }
    let (veio, _) = primeiro(&escrever("bolo"), None, ler()).await;
    assert_ne!(veio, "parar");

    // Depois de parar por causa de um segredo, nenhuma outra tela é lida.
    let comum = || com("Início", &[("botão", "", "Abrir")], "");
    let (parada, modelo) = tarefa("faz isso", vec![plano(&[ABRIR])]);
    let carteira = com("Frase de recuperação", &[], "");
    for tela in [carteira, comum()] {
        assert_eq!(nome(&seguir(&parada, &tela, None).await.agora), "parar");
    }
    assert!(modelo.pedidos.lock().unwrap().is_empty());

    let (tarefa, modelo) = tarefa("faz isso", vec![plano(&[abrir]), plano(&[ABRIR])]);
    for _ in 0..2 {
        assert_eq!(nome(&seguir(&tarefa, &ler(), None).await.agora), "parar");
    }
    assert_eq!(modelo.pedidos.lock().unwrap().len(), 1);
    let depois = tarefa.previa(comum()).await.unwrap();
    assert!(depois.elementos.is_empty() && depois.aviso.unwrap().starts_with("Parei"));
}
