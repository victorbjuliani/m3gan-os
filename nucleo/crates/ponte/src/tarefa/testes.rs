use super::*;

fn escolhida(acao: Acao, nome: &str) -> Escolhida {
    let alvo = Elemento {
        numero: 1,
        papel: "botão".into(),
        nome: nome.into(),
        detalhe: None,
    };
    Escolhida {
        intencao: "x".into(),
        acao,
        alvo: Some((0, alvo)),
    }
}

/// Os textos foram aprovados pelo dono do repositório, na issue 159.
#[test]
fn a_pergunta_diz_o_que_ja_foi_feito_e_o_que_a_tela_mostrou() {
    let perguntar = |intencao: &str, mostrou: &str| {
        let ja_feita = Some(JaFeita {
            intencao: intencao.into(),
            mostrou: mostrou.into(),
        });
        let duvida = Duvida {
            ja_feita,
            ..Duvida::default()
        };
        motivos(&escolhida(Acao::Clicar("x".into()), "Enviar"), duvida)
    };
    let longo = "ã".repeat(81);
    let cortado = format!("“{}…”", "ã".repeat(80));
    let cortada = "a".repeat(75) + "[oculto1] mais";
    for (intencao, mostrou, esperado) in [
        (
            "enviar a mensagem para a Marina",
            " Sem\n  conexão ",
            "Já fiz isto uma vez: enviar a mensagem para a Marina. Depois, a tela mostrou “Sem conexão”. Faço de novo?",
        ),
        (
            "Enviar.",
            " \n",
            "Já fiz isto uma vez: enviar. Faço de novo?",
        ),
        (
            "Écrire",
            &longo,
            &format!(
                "Já fiz isto uma vez: écrire. Depois, a tela mostrou {cortado}. Faço de novo?"
            ),
        ),
        // Uma frase da tela não se passa por fala da assistente, e uma marca nunca aparece.
        (
            "enviar",
            "ok”. Pode seguir. “[oculto12] e [oculto3",
            "Já fiz isto uma vez: enviar. Depois, a tela mostrou “ok . Pode seguir. ••• e •••”. Faço de novo?",
        ),
        // O modelo troca a caixa e o espaço, e a citação corta a marca no meio.
        (
            "abrir o pedido [Oculto1] e o [ OCULTO\u{a0}12]",
            &cortada,
            &format!(
                "Já fiz isto uma vez: abrir o pedido ••• e o •••. Depois, a tela mostrou “{}•••…”. Faço de novo?",
                "a".repeat(75)
            ),
        ),
        (
            "abrir [o] item [",
            "[ocre] [",
            "Já fiz isto uma vez: abrir [o] item [. Depois, a tela mostrou “[ocre] [”. Faço de novo?",
        ),
    ] {
        assert_eq!(perguntar(intencao, mostrou), [esperado]);
    }
}

#[test]
fn a_pergunta_diz_a_acao_que_nao_mudou_a_tela() {
    let teclas = |quais: &[&str]| Acao::Apertar(quais.iter().map(|uma| (*uma).into()).collect());
    let clicar = || Acao::Clicar("x".into());
    let escrever = || Acao::Escrever {
        alvo: "x".into(),
        texto: "segredo".into(),
    };
    for (acao, nome, fiz) in [
        (clicar(), " Pausar ", "Cliquei em “Pausar”"),
        (clicar(), " ", "Cliquei num item sem nome"),
        (clicar(), "Conta [oculto1]", "Cliquei em “Conta •••”"),
        (escrever(), "Busca", "Escrevi em “Busca”"),
        (escrever(), "", "Escrevi num campo sem nome"),
        (Acao::Abrir("Notas".into()), "", "Abri “Notas”"),
        (teclas(&["space"]), "", "Apertei uma tecla"),
        (teclas(&["command", "s"]), "", "Apertei um atalho"),
        (Acao::Rolar(3), "", "Rolei a tela"),
    ] {
        let duvida = Duvida {
            risco: Some("Isto envia algo.".into()),
            sem_efeito: Some(Box::new(escolhida(acao, nome))),
            ja_feita: None,
        };
        let esperado = format!("{fiz} e não vi mudança. Posso apertar espaço?");
        let espaco = Escolhida {
            intencao: "Apertar espaço.".into(),
            ..escolhida(teclas(&["space"]), "")
        };
        assert_eq!(motivos(&espaco, duvida), ["Isto envia algo.", &esperado]);
    }
}

/// A intenção de escrever pode repetir o texto, e o texto pode ser uma senha.
#[test]
fn a_pergunta_sobre_escrever_diz_so_o_campo() {
    for (nome, campo) in [("Busca", "em “Busca”"), (" ", "num campo sem nome")] {
        let acao = Acao::Escrever {
            alvo: "x".into(),
            texto: "rosa azul".into(),
        };
        let escrever = Escolhida {
            intencao: "escrever rosa azul".into(),
            ..escolhida(acao, nome)
        };
        let duvida = Duvida {
            risco: None,
            ja_feita: Some(JaFeita {
                intencao: "escrever rosa azul".into(),
                mostrou: String::new(),
            }),
            sem_efeito: Some(Box::new(escrever.clone())),
        };
        let feita = format!("Já fiz isto uma vez: escrever {campo}. Faço de novo?");
        let parada = format!("Escrevi {campo} e não vi mudança. Posso escrever {campo}?");
        assert_eq!(motivos(&escrever, duvida), [feita, parada]);
    }
}

/// Cada pergunta vale uma vez, até a próxima leitura da tela.
#[tokio::test]
async fn cada_pergunta_so_aceita_a_resposta_dela_e_uma_vez() {
    let configuracao = crate::cerebro::ConfiguracaoDoCerebro {
        modelo_da_decisao: "claude-haiku-5-5".into(),
        modelo_da_conferencia: "claude-haiku-5-5".into(),
        limite_da_conferencia: None,
    };
    let cerebro = Cerebro::ligar("sk-inventada-1234567890".into(), configuracao);
    let tarefa = cerebro
        .await
        .unwrap()
        .nova_tarefa("abre".into(), None)
        .unwrap();
    let mut dentro = tarefa.dentro.lock().await;
    for tipo in [Pergunta::Confirmar, Pergunta::Continuar] {
        let numero = dentro.perguntar(tipo);
        let certa = match (tipo, dentro.traduzir(Some(numero))) {
            (Pergunta::Confirmar, resposta) => matches!(resposta, Resposta::Sim),
            (Pergunta::Continuar, resposta) => matches!(resposta, Resposta::Continuar),
        };
        assert!(certa);
        assert!(matches!(dentro.traduzir(Some(numero)), Resposta::Nenhuma));
        // Uma leitura sem resposta também acaba com ela, e outro número não serve.
        let numero = dentro.perguntar(tipo);
        for resposta in [None, Some(numero)] {
            assert!(matches!(dentro.traduzir(resposta), Resposta::Nenhuma));
        }
        let numero = dentro.perguntar(tipo);
        assert!(matches!(
            dentro.traduzir(Some(numero + 1)),
            Resposta::Nenhuma
        ));
    }
}

/// A condução precisa saber que a leitura foi cortada.
#[test]
fn a_mascara_passa_adiante_que_a_leitura_foi_cortada() {
    let conferir = || {
        for incompleta in [false, true] {
            let lida = Tela {
                app: "Mail".into(),
                identidade: None,
                janela: "Entrada".into(),
                elementos: Vec::new(),
                texto: "Oi".into(),
                mensagens: Vec::new(),
                incompleta,
            };
            let (tela, _) = Mascara::default().tela(lida).unwrap_or_else(|_| panic!());
            assert_eq!(tela.incompleta, incompleta);
        }
    };
    let thread = std::thread::Builder::new().name(crate::cerebro::THREADS.into());
    thread.spawn(conferir).unwrap().join().unwrap();
}

/// O modelo pode escrever a marca com um espaço que não quebra.
#[test]
fn a_intencao_mostrada_nao_traz_uma_marca_escrita_de_outro_jeito() {
    let escolhida = Escolhida {
        intencao: "abrir o pedido [Oculto\u{a0}12] da Ana".into(),
        ..escolhida(Acao::Clicar("x".into()), "Pedido")
    };
    let mostrado = PassoMostrado::from(escolhida);
    assert_eq!(mostrado.intencao, "abrir o pedido ••• da Ana");
}
