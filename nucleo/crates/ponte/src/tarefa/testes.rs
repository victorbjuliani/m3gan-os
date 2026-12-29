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

/// Os resumos do que foi escondido vivem na máscara. O de um código curto pode ser quebrado por
/// tentativa, e por isso nem ela nem a tarefa que a guarda têm como ser impressas.
#[test]
fn a_mascara_nao_tem_como_ser_impressa() {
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
        Tipo::<Mascara>::IMPRIME,
        Tipo::<Dentro>::IMPRIME,
        Tipo::<TarefaEmAndamento>::IMPRIME,
    ];
    assert_eq!(guardam, [false; 3]);
    assert_eq!([Tipo::<String>::IMPRIME], [true]);
}

/// O que foi lido e o que se sabe que é segredo saem da memória quando a tarefa acaba ou é cancelada,
/// mesmo que alguém ainda a segure. A que falhou pode ser repetida, e continua com tudo.
#[tokio::test]
async fn a_tarefa_que_acabou_nao_guarda_o_que_leu() {
    /// Sempre decide abrir a Agenda.
    struct Abre;
    struct Linha(Option<String>);
    impl modelo::Fluxo for Linha {
        fn proximo<'a>(
            &'a mut self,
            _: &'a mut modelo::Medicao,
        ) -> modelo::Futuro<'a, Option<String>> {
            Box::pin(async { Ok(self.0.take()) })
        }
    }
    impl modelo::Provedor for Abre {
        fn nome(&self) -> &'static str {
            "claude"
        }
        fn ficha(&self, _: &str) -> Option<modelo::Ficha> {
            let normal = modelo::Tarifa {
                entrada: 1,
                cache_gravado: 0,
                cache_lido: 0,
                saida: 1,
            };
            let preco = modelo::Preco {
                normal,
                longo: None,
            };
            Some(modelo::Ficha {
                desliga_raciocinio: true,
                preco,
            })
        }
        fn preparar(&self) -> modelo::Futuro<'_, ()> {
            unreachable!()
        }
        fn planejar<'a>(
            &'a self,
            _: &'a str,
            _: &'a modelo::Pedido,
        ) -> modelo::Futuro<'a, Box<dyn modelo::Fluxo>> {
            let linha = r#"{"intencao": "abrir", "acao": {"abrir": "Agenda"}}"#;
            let linha = Linha(Some(format!("{linha}\n")));
            Box::pin(async { Ok(Box::new(linha) as Box<dyn modelo::Fluxo>) })
        }
        fn escolher<'a>(
            &'a self,
            _: &'a str,
            _: &'a modelo::Pergunta,
            _: &'a mut modelo::Medicao,
        ) -> modelo::Futuro<'a, modelo::Escolha> {
            unreachable!()
        }
    }
    let configuracao = crate::cerebro::ConfiguracaoDoCerebro {
        modelo_da_decisao: "m".into(),
        modelo_da_conferencia: "fim".into(),
        limite_da_conferencia: None,
    };
    let cerebro = Cerebro::com(vec![Arc::new(Abre)], configuracao).unwrap();
    let tela = Tela {
        app: "Notas".into(),
        identidade: None,
        janela: "Conta".into(),
        elementos: vec![],
        texto: "Um texto comum".into(),
        mensagens: vec![],
        incompleta: false,
    };
    let nova = async || {
        let tarefa = cerebro.nova_tarefa("abre".into(), None).unwrap();
        let olhar = tarefa.clone().proximo_ate(tela.clone(), None).await;
        assert!(matches!(olhar.unwrap().agora, Agora::OlharDeNovo));
        // Como se houvesse uma pergunta.
        tarefa.dentro.lock().await.vista = Some((como_veio(&tela), Duration::ZERO));
        tarefa
    };
    let esqueceu = async |tarefa: &TarefaEmAndamento| {
        let dentro = tarefa.dentro.lock().await;
        let guarda = [
            dentro.mascara.esta.leitura > 0,
            dentro.tarefa.citado().is_some(),
            dentro.vista.is_some(),
        ];
        assert!(guarda == [true; 3] || guarda == [false; 3], "{guarda:?}");
        !guarda[0]
    };

    // No meio, ou depois de uma falha, a tarefa ainda precisa de tudo.
    let tarefa = nova().await;
    drop(tarefa.controle.entrar(tarefa.dentro.lock().await));
    assert!(!esqueceu(&tarefa).await);
    // Ao acabar, e também se alguém ainda pedir uma prévia dela.
    let mut chamada = tarefa.controle.entrar(tarefa.dentro.lock().await);
    chamada.dentro.acabou = Some(Resultado::Concluido);
    drop(chamada);
    assert!(esqueceu(&tarefa).await);
    tarefa.clone().previa(tela.clone()).await.unwrap();
    assert!(esqueceu(&tarefa).await);

    // Ao entrar em pânico: ela não segue mais.
    let tarefa = nova().await;
    let chamada = tarefa.controle.entrar(tarefa.dentro.lock().await);
    let quebrar = std::panic::AssertUnwindSafe(move || {
        let _chamada = chamada;
        panic!("falha proposital");
    });
    std::panic::catch_unwind(quebrar).unwrap_err();
    assert!(esqueceu(&tarefa).await);

    // Cancelada parada, e no meio de uma leitura.
    let tarefa = nova().await;
    tarefa.cancelar().unwrap();
    let inicio = Instant::now();
    while !esqueceu(&tarefa).await {
        assert!(inicio.elapsed() < Duration::from_secs(5));
        tokio::time::sleep(Duration::from_millis(1)).await;
    }
    let tarefa = nova().await;
    let chamada = tarefa.controle.entrar(tarefa.dentro.lock().await);
    tarefa.cancelar().unwrap();
    drop(chamada);
    assert!(esqueceu(&tarefa).await);
}

/// O que uma tela mostrou, com a leitura de onde veio.
struct Mostrado(String, plano::Origem);

fn botao_e(itens: &[(&str, &str, &str)]) -> Vec<Elemento> {
    let itens = [&[("botão", "", "Abrir")], itens].concat();
    let item = |(numero, (papel, detalhe, nome)): (u32, (&str, &str, &str))| Elemento {
        numero,
        papel: papel.into(),
        nome: nome.into(),
        detalhe: Some(detalhe.to_owned()).filter(|detalhe| !detalhe.is_empty()),
    };
    (1..).zip(itens).map(item).collect()
}

/// Se o texto ainda vai à conferência do fim.
fn ainda_vai(mascara: &mut Mascara, mostrado: &Mostrado) -> bool {
    let antigo = Antigo {
        texto: &mostrado.0,
        origem: &mostrado.1,
        corte: Some(300),
    };
    mascara.rever(antigo).contains("margarida")
}

/// Toda sequência de três leituras.
fn em_tres<T>(todas: &[T]) -> impl Iterator<Item = [&T; 3]> {
    let pares = todas
        .iter()
        .flat_map(move |um| todas.iter().map(move |dois| (um, dois)));
    pares.flat_map(move |(um, dois)| todas.iter().map(move |tres| [um, dois, tres]))
}

/// A máscara só roda nas threads da ponte.
fn na_ponte(rodar: impl FnOnce() + Send + 'static) {
    let nova = std::thread::Builder::new().name(crate::cerebro::THREADS.into());
    nova.spawn(rodar).unwrap().join().unwrap();
}

/// Toda ordem, em três leituras, em que a janela mostra o texto, fala de senha, deixa de falar e volta
/// a falar, com o app dito de dois jeitos e a leitura inteira, cortada ou recusada.
#[test]
fn em_toda_ordem_o_texto_sai_se_a_janela_fala_depois() {
    na_ponte(|| {
        const SENHA: &str = "Esta é a sua senha";
        const FRASE: &str = "Esta é a sua frase de recuperação";
        let campo = [("campo", "Senha", "")];
        // O texto, os itens, se veio cortada e se fala.
        let leituras: [(&str, &[_], bool, bool); 6] = [
            ("margarida", &[], false, false),
            ("um texto comum", &[], false, false),
            (SENHA, &[], false, true),
            (SENHA, &[], true, true),
            (FRASE, &[], false, true),
            ("um texto comum", &campo, false, true),
        ];
        let apps = [("Notas", None), ("NOTAS", Some("com.exemplo.notas"))];
        let todas = leituras.iter().flat_map(|uma| apps.map(|app| (uma, app)));
        let todas: Vec<_> = todas.collect();
        for tres in em_tres(&todas) {
            let mut mascara = Mascara::default();
            let mut mostrados: Vec<Mostrado> = vec![];
            for ((texto, itens, incompleta, fala), (app, identidade)) in tres {
                let tela = mascara.tela(Tela {
                    app: (*app).into(),
                    identidade: identidade.map(Into::into),
                    janela: "Conta".into(),
                    elementos: botao_e(itens),
                    texto: (*texto).into(),
                    mensagens: vec![],
                    incompleta: *incompleta,
                });
                for mostrado in &mostrados {
                    assert_eq!(ainda_vai(&mut mascara, mostrado), !fala);
                }
                if *fala {
                    mostrados.clear();
                }
                let texto = tela.map_or(String::new(), |(tela, _)| tela.texto);
                if texto.contains("margarida") {
                    mostrados.push(Mostrado(texto, mascara.esta.clone()));
                }
            }
        }
    });
}

/// Toda ordem, em três leituras, em que uma mensagem mostra o texto, fala, sai e volta. A leitura vem
/// com as mensagens separadas, juntas ou sem a identidade do app. Uma vizinha faz o mesmo, antes ou
/// depois dela, e a janela também pode falar ou citar uma frase de recuperação.
#[test]
fn em_toda_ordem_o_texto_sai_se_alguem_fala_depois_no_correio() {
    const SENHA: &str = "Esta é a sua senha";
    const FRASE: &str = "Sua frase de recuperação";
    const FLOR: &str = "margarida";
    #[derive(Clone, Copy)]
    enum Vem {
        Separada,
        Junta,
        SemIdentidade,
    }
    use Vem::{Junta, SemIdentidade, Separada};
    na_ponte(|| {
        let listas: [&[&str]; 9] = [
            &[],
            &[FLOR],
            &[SENHA],
            &["Oi", FLOR],
            &[FLOR, "Oi"],
            &[SENHA, FLOR],
            &[FLOR, SENHA],
            &[SENHA, "Oi"],
            &[SENHA, SENHA],
        ];
        let calada = listas.map(|lista| (Separada, "", lista)).to_vec();
        let mut jeitos = vec![];
        for lista in [&[FLOR][..], &["Oi"], &[SENHA]] {
            jeitos.extend([Separada, Junta, SemIdentidade].map(|vem| (vem, "", lista)));
            jeitos.extend([SENHA, FRASE].map(|janela| (Separada, janela, lista)));
        }
        for tres in [calada, jeitos].iter().flat_map(|todas| em_tres(todas)) {
            let mut mascara = Mascara::default();
            let mut mostrados: Vec<Mostrado> = vec![];
            for (vem, janela, lista) in tres {
                let separada = !matches!(vem, Junta);
                let mensagem = |texto: &&str| crate::tarefa::Mensagem {
                    elementos: vec![],
                    texto: (*texto).into(),
                };
                let juntas = [&[*janela], *lista].concat().join("\n");
                let tela = mascara.tela(Tela {
                    app: "Mail".into(),
                    identidade: (!matches!(vem, SemIdentidade)).then(|| "com.apple.mail".into()),
                    janela: "Entrada".into(),
                    elementos: botao_e(&[]),
                    texto: if separada { (*janela).into() } else { juntas },
                    mensagens: lista.iter().filter(|_| separada).map(mensagem).collect(),
                    incompleta: false,
                });
                let fala = !janela.is_empty() || lista.contains(&SENHA);
                for mostrado in &mostrados {
                    let vai = ainda_vai(&mut mascara, mostrado);
                    assert_eq!(vai, !fala, "{janela} {lista:?}");
                }
                if fala {
                    mostrados.clear();
                }
                let texto = tela.map_or(String::new(), |(tela, _)| tela.texto);
                if texto.contains(FLOR) {
                    mostrados.push(Mostrado(texto, mascara.esta.clone()));
                }
            }
        }
    });
}

/// Quando um texto comprido sai do começo, o que vai para exatamente na letra 300 do original.
#[test]
fn o_corte_e_contado_no_texto_original() {
    na_ponte(|| {
        let comprido = "x".repeat(239);
        let enche = "ab ".repeat(20);
        for depois in ["zumbi", "margarida"] {
            let texto = format!("{comprido} {enche}{depois}");
            let mut mascara = Mascara::default();
            let origem = mascara.esta.clone();
            let campos = [
                ("campo", "Senha", &*comprido),
                ("campo", "Senha", "margarida"),
            ];
            let tela = Tela {
                app: "Notas".into(),
                identidade: None,
                janela: "Outra".into(),
                elementos: botao_e(&campos),
                texto: String::new(),
                mensagens: vec![],
                incompleta: false,
            };
            mascara.tela(tela).unwrap();
            let antigo = Antigo {
                texto: &texto,
                origem: &origem,
                corte: Some(300),
            };
            let visto = mascara.rever(antigo);
            assert_eq!(visto, format!("[oculto1] {enche}"));
        }
    });
}

/// Só o começo do efeito vai à conferência, e só ele e o que pode fechar um segredo são examinados. Cem
/// vezes mais texto custa quase o mesmo.
#[test]
fn o_efeito_enorme_nao_e_examinado_inteiro() {
    na_ponte(|| {
        let mut mascara = Mascara::default();
        let origem = mascara.esta.clone();
        let campo: String = (0..400).map(|numero| format!("palavra{numero} ")).collect();
        let tela = Tela {
            app: "Notas".into(),
            identidade: None,
            janela: "Outra".into(),
            elementos: botao_e(&[("campo", "Senha", &campo)]),
            texto: String::new(),
            mensagens: vec![],
            incompleta: false,
        };
        mascara.tela(tela).unwrap();
        let textos = [600, 60_000].map(|letras| "uma linha comum\n".repeat(letras / 16));
        let mut menores = [Duration::MAX; 2];
        // Vale o menor tempo de cada um. A máquina lenta atrasa os dois e não muda a conta.
        for _ in 0..200 {
            for (texto, menor) in textos.iter().zip(&mut menores) {
                let antigo = Antigo {
                    texto,
                    origem: &origem,
                    corte: Some(300),
                };
                let inicio = Instant::now();
                mascara.rever(antigo);
                *menor = inicio.elapsed().min(*menor);
            }
        }
        let [curto, enorme] = menores;
        println!("600 letras: {curto:?}, 60 mil: {enorme:?}");
        assert!(enorme < curto * 4, "{curto:?} {enorme:?}");
    });
}

/// O que sai de um texto antigo de "Conta" depois que uma janela que fala de senha mostra os campos. Um
/// ponto fica no lugar de cada marca. A leitura dos campos pode ser recusada, ou vir cortada e sem fala.
/// Calada, nenhuma janela fala, e só o rótulo do campo diz que ele guarda um segredo.
fn depois_dos_campos(antigo: &str, campos: &[(&str, &str, &str)], como: &str) -> String {
    let (recusada, cortada) = (como == "recusada", como == "cortada");
    let ler = |mascara: &mut Mascara, janela: &str, itens: &[_], texto: &str| {
        let tela = Tela {
            app: "Notas".into(),
            identidade: Some("com.exemplo.notas".into()),
            janela: janela.into(),
            elementos: botao_e(itens),
            texto: texto.into(),
            mensagens: vec![],
            incompleta: cortada && !itens.is_empty(),
        };
        mascara.tela(tela).map(|(tela, _)| tela.texto)
    };
    let mut mascara = Mascara::default();
    let texto = ler(&mut mascara, "Conta", &[], antigo).unwrap();
    let origem = mascara.esta.clone();
    let fala = match como {
        "recusada" => "Esta é a sua frase de recuperação",
        "cortada" | "calada" => "Esta é a sua lista",
        _ => "Esta é a sua senha",
    };
    assert_eq!(ler(&mut mascara, "Outra", campos, fala).is_err(), recusada);
    let rever = |mascara: &mut Mascara| {
        mascara.rever(Antigo {
            texto: &texto,
            origem: &origem,
            corte: Some(300),
        })
    };
    let visto = rever(&mut mascara);
    // Vale até o fim da tarefa.
    ler(&mut mascara, "Outra coisa", &[], "Um texto comum").unwrap();
    assert_eq!(rever(&mut mascara), visto);
    let mut partes = visto.split("[oculto");
    let primeira = partes.next().unwrap().to_owned();
    partes.fold(primeira, |junto, parte| {
        junto + "•" + parte.split_once(']').unwrap().1
    })
}

/// O texto antigo já veio com uma marca no lugar de cada formato conhecido. O campo que o repete é
/// reconhecido pelo que há dos dois lados dela, seja qual for o formato.
#[test]
fn o_campo_com_um_numero_no_meio_e_reconhecido_no_texto_antigo() {
    na_ponte(|| {
        for (repetido, fica) in [
            ("rosa margarida 529.982.247-25 lilás azul", "• • •"),
            ("529.982.247-25 margarida", "• •"),
            ("Ana 529.982.247-25", "• •"),
            // O que parece uma senha e não tem formato conhecido. A marca leva o "4", e sobra "b2c".
            ("rosa b2c4 529.982.247-25 nº 4512", "•• •"),
            ("rosa b2cd 529.982.247-25 nº 4512", "• • •"),
            // Pontuação grudada no número.
            ("margarida,529.982.247-25;lilás", "•,•;•"),
            ("rosa 529.982.247-254b2c lilás", "• ••"),
            // Uma palavra só, com o número colado nela.
            ("margarida12345678", "••"),
            ("margarida77 529.982.247-25", "••"),
            ("529.982.247-25lilás", "••"),
            // Ou entre dois, com letras e algarismos no meio.
            ("123456rosa654321", "•••"),
            ("529.982.247-25b2c111.444.777-35", "•••"),
            ("azul 123456rosa654321 lilás", "• ••• •"),
            // Um algarismo pode ter mais de um byte.
            ("margarida٤٥١٢٤٥١٢", "••"),
            ("123456b٢c654321", "•••"),
            // O resto pode ter mais de um algarismo, ou um sinal de número que o formato não leva.
            ("123456b22c654321", "•••"),
            ("lilás²QWERTYUIOPASDFGHJKLZX", "••"),
            ("QWERTYUIOPASDFGHJKLZX½lilás", "••"),
            // Uma chave só de letras e um número por extenso.
            ("rosa azul QWERTYUIOPASDFGHJKLZX lilás", "• • •"),
            ("rosa cinco dois nove nove oito dois lilás", "• • •"),
            // Dois números, e em outra linha.
            (
                "rosa 529.982.247-25 lilás azul QWERTYUIOPASDFGHJKLZX verde",
                "• • • • •",
            ),
            ("rosa azul\n529.982.247-25\nlilás", "•\n•\n•"),
        ] {
            for (rotulo, jeitos) in [
                ("Endereço", &["inteira", "recusada"][..]),
                ("Senha", &["inteira", "recusada"]),
                ("Código", &["calada"]),
            ] {
                let antigo = format!("Um aviso {repetido} e fim");
                let campos = [("campo", rotulo, repetido)];
                for como in jeitos {
                    // O que não é do campo continua.
                    let esperado = format!("Um aviso {fica} e fim");
                    let visto = depois_dos_campos(&antigo, &campos, como);
                    assert_eq!(visto, esperado, "{rotulo} {como}");
                }
            }
        }
        // Perto de "cartão", a tela esconde um número mais curto, e o campo não tem a palavra.
        let campos = [("campo", "Nota", "rosa,4512,azul")];
        let visto = depois_dos_campos("O cartão rosa,4512,azul e fim", &campos, "inteira");
        assert_eq!(visto, "O cartão •,•,• e fim");
        // Um campo grande não toma o lugar de outro, nem deixa de ser reconhecido.
        let grande = "um texto comum 4512 ".repeat(5_000) + "azul 529.982.247-25";
        let campos = [
            ("campo", "Senha", "rosa 529.982.247-25"),
            ("campo", "Senha", &*grande),
            ("campo", "Senha", "verde 529.982.247-25"),
        ];
        for cor in ["rosa", "azul", "verde"] {
            let antigo = format!("Uma {cor} 529.982.247-25 e fim");
            let visto = depois_dos_campos(&antigo, &campos, "inteira");
            assert_eq!(visto, "Uma • • e fim", "{cor}");
        }
    });
}

/// Os campos de segredo de uma leitura podem somar mais do que os 64 KB que vão ao modelo, e o que passa
/// disso também é reconhecido. Se passam de 1 MB, não dá para conferir tudo, e nenhum texto antigo vai.
#[test]
fn o_campo_que_passa_do_limite_e_reconhecido_num_texto_antigo() {
    na_ponte(|| {
        let grande = "um texto comum ".repeat(4_700);
        // Falta um byte para os 64 KB, num campo só ou em muitos: o outro campo já não cabe neles.
        let cheio = "um texto comum ".repeat(4_369);
        let muitos = vec![("campo", "Nota", "outra palavra a"); 4_369];
        let enorme = "outro texto comum ".repeat(60_000);
        let longo: String = (0..40).map(|n| format!("flor{n} ")).collect();
        let longo = longo.trim_end();
        let no_grande = format!("{grande}{longo} {grande}");
        let nome = ("campo", "Nome", "rosa azul");
        let fala = |valor| ("campo", "Nota", valor);
        let senha = |valor| ("campo", "Senha", valor);
        for (campos, antigo, fica) in [
            (
                vec![fala(&*cheio), nome],
                "Ver rosa azul e fim",
                "Ver • e fim",
            ),
            (
                vec![senha(&*cheio), senha("lilás")],
                "Ver lilás e fim",
                "Ver • e fim",
            ),
            (
                [muitos, vec![nome]].concat(),
                "Ver rosa azul e fim",
                "Ver • e fim",
            ),
            (vec![fala(&*no_grande)], longo, "•"),
            // O que nenhum campo repete continua.
            (
                vec![fala(&*grande), nome],
                "Ver rosa verde e fim",
                "Ver rosa verde e fim",
            ),
            // Acima do teto, nem o que não se repete vai.
            (vec![fala(&*enorme), nome], "Ver rosa verde e fim", "•"),
        ] {
            let visto = depois_dos_campos(antigo, &campos, "inteira");
            assert_eq!(visto, fica, "{antigo}");
        }
        // Nem a intenção, que vai sem corte, também se a leitura foi recusada.
        for botao in ["Abrir", "Frase de recuperação"] {
            let mut mascara = Mascara::default();
            let origem = mascara.esta.clone();
            let mut guardados = 0;
            for (valor, vai) in [(&grande, true), (&enorme, false)] {
                let mut tela = com_texto_em(false, 0, "Esta é a sua senha", "");
                tela.elementos = botao_e(&[("botão", "", botao), ("campo", "Nota", valor)]);
                assert_eq!(mascara.tela(tela).is_ok(), botao == "Abrir");
                let visto = mascara.rever(Antigo {
                    texto: "abrir a pasta",
                    origem: &origem,
                    corte: None,
                });
                assert_eq!(visto == "abrir a pasta", vai, "{visto}");
                // E o campo que passa do teto não é resumido: o que se guarda também tem teto.
                assert_eq!(mascara.guardados() > guardados, vai);
                guardados = mascara.guardados();
            }
        }
    });
}

/// Longe de uma marca, uma palavra do campo é só uma palavra. Ao lado dela, sai o que segue a mesma
/// ordem do campo, e mais nada.
#[test]
fn o_campo_com_um_numero_nao_apaga_o_que_nao_repete() {
    na_ponte(|| {
        for (antigo, campo, fica) in [
            (
                "A Ana foi à feira",
                "Dia 3 a Ana foi 529.982.247-25",
                "A Ana foi à feira",
            ),
            (
                "Compras de segunda",
                "Compras\n529.982.247-25\nsegunda",
                "Compras de segunda",
            ),
            ("Ver 529.982.247-25 hoje", "Uma nota comum", "Ver • hoje"),
            // A palavra escrita na tela, sem ser uma marca.
            (
                "rosa “oculto” azul",
                "rosa 529.982.247-25 azul",
                "rosa “oculto” azul",
            ),
            (
                "rosa [outro] azul",
                "rosa 529.982.247-25 azul",
                "rosa [outro] azul",
            ),
            (
                "Pagar hoje 529.982.247-25 para a Ana",
                "hoje não pagar 529.982.247-25 para o Davi",
                "Pagar • • • a Ana",
            ),
            // As mesmas palavras, em outra ordem.
            (
                "azul rosa 529.982.247-25 fim",
                "rosa azul 529.982.247-25",
                "azul • • fim",
            ),
            (
                "fim 529.982.247-25 azul rosa",
                "529.982.247-25 rosa azul",
                "fim • • rosa",
            ),
            // A busca para na primeira palavra que o campo não tem, dos dois lados.
            (
                "Ver rosa na feira 529.982.247-25 na rosa e fim",
                "rosa 529.982.247-25 rosa",
                "Ver rosa na feira • na rosa e fim",
            ),
            // Uma marca não é uma palavra do campo, mesmo que ele traga o nome dela.
            (
                "Ver 529.982.247-25 rosa 111.444.777-35 fim",
                "rosa oculto2 azul",
                "Ver • • • fim",
            ),
            (
                "fim margarida12345678",
                "margarida 529.982.247-25",
                "fim margarida•",
            ),
        ] {
            let campos = [("campo", "Nota", campo)];
            assert_eq!(depois_dos_campos(antigo, &campos, "inteira"), fica);
        }
        // O resto colado numa marca só sai se for de uma palavra do campo com um número, com todos os
        // pedaços dele. Se uma janela falou, sai também o que tem jeito de senha.
        for (antigo, campo, calada, falou) in [
            ("529.982.247-254b2c", "529.982.247-25rosa", "•b2c", "••"),
            ("529.982.247-25b2c", "529.982.247-25b7", "•b2c", "••"),
            ("529.982.247-25b2c", "529.982.247-25z7c", "•b2c", "••"),
            ("529.982.247-25b2c", "529.982.247-25b7c", "••", "••"),
            (
                "529.982.247-25verde",
                "529.982.247-25b7",
                "•verde",
                "•verde",
            ),
            // Um sinal de número solto só sai se o campo tiver algum número.
            ("529.982.247-25²", "rosa", "•²", "••"),
        ] {
            let campos = [("campo", "Código", campo)];
            let visto = |como| depois_dos_campos(&format!("fim {antigo}"), &campos, como);
            assert_eq!(visto("calada"), format!("fim {calada}"));
            assert_eq!(visto("inteira"), format!("fim {falou}"));
        }
        // O campo escondido só porque a leitura veio cortada não é segredo nas seguintes.
        let campos = [("campo", "Nota", "rosa 529.982.247-25 azul")];
        let antigo = "Um rosa 529.982.247-25 azul e fim";
        let visto = depois_dos_campos(antigo, &campos, "cortada");
        assert_eq!(visto, "Um rosa • azul e fim");
    });
}

/// Uma leitura do Mail ou de um app comum, com o texto na janela, numa mensagem ou num campo de uma
/// das duas, e mais um campo sem rótulo de segredo ao lado dele.
fn com_texto_em(correio: bool, onde: usize, texto: &str, campo: &str) -> Tela {
    let em = |qual| if onde == qual { texto } else { "" };
    let mensagem = crate::tarefa::Mensagem {
        // Os campos, quando o texto é da mensagem ou está num campo dela.
        elementos: if onde % 2 == 1 { vec![2, 3] } else { vec![] },
        texto: em(1).into(),
    };
    let (app, identidade) = match correio {
        true => ("Mail", "com.apple.mail"),
        false => ("Notas", "com.exemplo.notas"),
    };
    Tela {
        app: app.into(),
        identidade: Some(identidade.into()),
        janela: "Entrada".into(),
        elementos: botao_e(&[
            ("campo", "Nota", &[em(2), em(3)].concat()),
            ("campo", "Nome", campo),
        ]),
        texto: em(0).into(),
        mensagens: vec![mensagem],
        incompleta: false,
    }
}

/// O texto acima do teto não vai. Se é nele que a janela, ou uma mensagem, fala de senha, o que ela
/// mostrou antes também sai, e o que os campos dela têm vira segredo até o fim da tarefa. A tela
/// seguinte continua como era.
#[test]
fn a_senha_num_texto_grande_tambem_esconde_o_que_a_janela_mostrou() {
    na_ponte(|| {
        let grande = "oi ".repeat(23_000);
        let com_senha = format!("{grande}\nEsta é a sua senha");
        let com_frase = format!("{grande}\nAs 12 palavras da carteira");
        let casos = [(&com_senha, true), (&com_frase, true), (&grande, false)];
        let lugares = [false, true]
            .into_iter()
            .flat_map(|correio| (0..4).map(move |onde| (correio, onde)));
        for ((enorme, esconde), (correio, onde)) in casos
            .into_iter()
            .flat_map(|caso| lugares.clone().map(move |lugar| (caso, lugar)))
        {
            let caso = format!("{correio} {onde} {esconde}");
            let mut mascara = Mascara::default();
            let ler = |mascara: &mut Mascara, texto: &str, campo: &str| {
                let tela = mascara.tela(com_texto_em(correio, onde, texto, campo));
                let tela = tela.unwrap().0;
                [tela.texto.as_str(), &tela.elementos[1].nome].concat()
            };
            let texto = ler(&mut mascara, "margarida", "");
            let mostrado = Mostrado(texto, mascara.esta.clone());
            assert!(ainda_vai(&mut mascara, &mostrado), "{caso}");
            let agora = ler(&mut mascara, enorme, "girassol");
            assert!(!agora.contains("oi"), "{caso}");
            assert_eq!(ainda_vai(&mut mascara, &mostrado), !esconde, "{caso}");
            // A leitura seguinte vai como ia, e o campo daquela já não vai na intenção que o cita.
            let agora = ler(&mut mascara, "margarida", "");
            assert_eq!(agora.trim(), "margarida", "{caso}");
            let outra = plano::Origem::default();
            let intencao = mascara.rever(Antigo {
                texto: "ver girassol",
                origem: &outra,
                corte: None,
            });
            assert_eq!(intencao.contains("girassol"), !esconde, "{caso}");
        }
    });
}

/// Recusada por ter nomes demais, a leitura grande que fala conta do mesmo jeito. E o que uma leitura
/// grande que fala mostrou, como o nome de um botão, não sai por causa da seguinte.
#[test]
fn a_leitura_grande_que_fala_conta_tambem_recusada_e_nao_apaga_a_anterior() {
    na_ponte(|| {
        let enorme = "oi ".repeat(23_000) + "\nEsta é a sua senha";
        let ler = |mascara: &mut Mascara, texto: &str, botao: &str| {
            let mut tela = com_texto_em(false, 0, texto, "");
            tela.elementos
                .extend(botao_e(&[("botão", "", botao)]).pop());
            mascara.tela(tela).is_ok()
        };
        let mut mascara = Mascara::default();
        assert!(ler(&mut mascara, "margarida", ""));
        let mostrado = Mostrado("margarida".into(), mascara.esta.clone());
        assert!(!ler(&mut mascara, &enorme, &"x".repeat(70 * 1024)));
        assert!(!ainda_vai(&mut mascara, &mostrado));

        let mut mascara = Mascara::default();
        assert!(ler(&mut mascara, &enorme, "Ver margarida"));
        let mostrado = Mostrado("botão: Ver margarida".into(), mascara.esta.clone());
        assert!(ler(&mut mascara, &enorme, "Fechar"));
        assert!(ainda_vai(&mut mascara, &mostrado));
    });
}

/// O que se guardou de um texto grande só vale para ele, e diz o mesmo que um exame novo.
#[test]
fn o_exame_guardado_de_um_texto_grande_nao_vale_para_outro() {
    na_ponte(|| {
        let comum = "oi ".repeat(23_000) + "\nEsta é a sua janela";
        let fala = "oi ".repeat(23_000) + "\nEsta é a sua senha.";
        assert_eq!(comum.len(), fala.len());
        for correio in [false, true] {
            let mut mascara = Mascara::default();
            let antes = com_texto_em(correio, 0, "margarida", "");
            mascara.tela(antes).unwrap();
            let mostrado = Mostrado("margarida".into(), mascara.esta.clone());
            for (texto, vai) in [(&comum, true), (&comum, true), (&fala, false)] {
                let tela = com_texto_em(correio, 0, texto, "");
                mascara.tela(tela).unwrap();
                assert_eq!(ainda_vai(&mut mascara, &mostrado), vai, "{correio}");
            }

            // O mesmo texto que fala, com um campo que mudou.
            let mut mascara = Mascara::default();
            for (texto, campo) in [(&*fala, ""), (&fala, "girassol"), ("Um aviso", "")] {
                let tela = com_texto_em(correio, 0, texto, campo);
                mascara.tela(tela).unwrap();
            }
            let visto = mascara.rever(Antigo {
                texto: "ver girassol",
                origem: &plano::Origem::default(),
                corte: None,
            });
            assert!(!visto.contains("girassol"), "{correio}");
        }
    });
}

/// Enquanto a tela não muda, o texto grande não é examinado de novo.
#[test]
fn o_mesmo_texto_grande_so_e_examinado_uma_vez() {
    na_ponte(|| {
        let enorme = "uma linha comum de um texto\n".repeat(2_600);
        let [mut primeira, mut segunda] = [Duration::MAX; 2];
        for _ in 0..3 {
            let mut mascara = Mascara::default();
            for menor in [&mut primeira, &mut segunda] {
                let tela = com_texto_em(false, 0, &enorme, "");
                let inicio = Instant::now();
                mascara.tela(tela).unwrap();
                *menor = inicio.elapsed().min(*menor);
            }
        }
        println!("primeira leitura: {primeira:?}, segunda: {segunda:?}");
        assert!(segunda * 3 < primeira, "{primeira:?} {segunda:?}");
    });
}

/// Um modelo que clica no primeiro item em todo pedido, e guarda o que leu.
struct Clica(std::sync::Mutex<Vec<String>>);

struct Linha(Option<String>);

impl modelo::Fluxo for Linha {
    fn proximo<'a>(&'a mut self, _: &'a mut modelo::Medicao) -> modelo::Futuro<'a, Option<String>> {
        Box::pin(async { Ok(self.0.take()) })
    }
}

impl modelo::Provedor for Clica {
    fn nome(&self) -> &'static str {
        "claude"
    }

    fn ficha(&self, _: &str) -> Option<modelo::Ficha> {
        let normal = modelo::Tarifa {
            entrada: 1,
            cache_gravado: 0,
            cache_lido: 0,
            saida: 1,
        };
        Some(modelo::Ficha {
            desliga_raciocinio: true,
            preco: modelo::Preco {
                normal,
                longo: None,
            },
        })
    }

    fn preparar(&self) -> modelo::Futuro<'_, ()> {
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(
        &'a self,
        _: &'a str,
        pedido: &'a modelo::Pedido,
    ) -> modelo::Futuro<'a, Box<dyn modelo::Fluxo>> {
        self.0.lock().unwrap().push(pedido.conteudo.clone());
        let linha = r#"{"intencao": "ver", "acao": {"clicar": 1}}"#.to_owned() + "\n";
        Box::pin(async { Ok(Box::new(Linha(Some(linha))) as Box<dyn modelo::Fluxo>) })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a modelo::Pergunta,
        _: &'a mut modelo::Medicao,
    ) -> modelo::Futuro<'a, modelo::Escolha> {
        Box::pin(async {
            Ok(modelo::Escolha {
                opcao: Some(2),
                confianca: 0.99,
            })
        })
    }
}

/// Os "feitos" de cada pedido, com a lista nova ligada. As telas de um passo antes da última só passam.
async fn feitos_na_lista_nova(passos: &[Vec<Tela>]) -> Vec<String> {
    let modelo = Arc::new(Clica(std::sync::Mutex::default()));
    let configuracao = crate::cerebro::ConfiguracaoDoCerebro {
        modelo_da_decisao: "m".into(),
        modelo_da_conferencia: "fim".into(),
        limite_da_conferencia: None,
    };
    let cerebro = Cerebro::com(vec![modelo.clone()], configuracao).unwrap();
    let tarefa = cerebro.nova_tarefa("abre".into(), None).unwrap();
    let condutor = cerebro.condutor(crate::uso::Usos::default().medidor(false));
    tarefa.dentro.lock().await.nova = Some(Arc::new(condutor.unwrap().com_a_lista_nova()));
    for telas in passos {
        let (ultima, antes) = telas.split_last().unwrap();
        for tela in antes {
            let lida = tarefa.clone().proximo_ate(tela.clone(), None).await;
            assert!(matches!(
                lida.unwrap().agora,
                Agora::OlharDeNovo | Agora::Esperar
            ));
        }
        loop {
            let andamento = tarefa.clone().proximo_ate(ultima.clone(), None).await;
            match andamento.unwrap().agora {
                Agora::OlharDeNovo => {}
                Agora::Esperar => tokio::time::sleep(Duration::from_millis(20)).await,
                Agora::Agir { liberado, .. } => {
                    liberado.tirar_se(false).unwrap();
                    break;
                }
                _ => panic!("não era para parar"),
            }
        }
    }
    let pedidos = modelo.0.lock().unwrap();
    let feitos = pedidos.iter().map(|pedido| {
        let pedido: serde_json::Value = serde_json::from_str(pedido).unwrap();
        pedido["feitos"].to_string()
    });
    feitos.collect()
}

/// A lista nova diz o item, o que apareceu, o que sumiu e o título. Tudo passa pela mesma máscara dos
/// textos antigos: sai quando a janela passa a falar de senha e quando um campo mostra que era segredo,
/// também se isso só aparece numa leitura de passagem.
#[tokio::test]
async fn cada_parte_da_lista_nova_passa_pela_mascara() {
    let abrir = ("botão", "", "Abrir");
    let link = ("link", "", "margarida");
    let na = |janela: &str, itens: &[_], texto: &str| Tela {
        app: "Notas".into(),
        identidade: Some("com.exemplo.notas".into()),
        janela: janela.into(),
        elementos: botao_e(itens).split_off(1),
        texto: texto.into(),
        mensagens: vec![],
        incompleta: false,
    };
    let fala = |janela| na(janela, &[abrir, ("campo", "Senha", "")], "outro");
    let revela = na("Conta", &[abrir, ("campo", "Senha", "margarida")], "outro");
    let sair = vec![na("Fim", &[abrir], "nada")];
    for (parte, antes, depois, revelou) in [
        (
            "mostrou",
            na("Conta", &[abrir], "a"),
            na("Conta", &[abrir], "a\nmargarida"),
            "Conta",
        ),
        (
            "sumiu",
            na("Conta", &[abrir], "margarida"),
            na("Conta", &[abrir], ""),
            "Conta",
        ),
        (
            "fez",
            na("Conta", &[link], ""),
            na("Conta", &[link, abrir], ""),
            "Conta",
        ),
        (
            "janela",
            na("Outra", &[abrir], "a"),
            na("margarida", &[abrir], "a"),
            "margarida",
        ),
    ] {
        for soube in [fala(revelou), revela.clone()] {
            for passagem in [false, true] {
                let terceiro = match passagem {
                    false => vec![soube.clone()],
                    true => vec![soube.clone(), na("Outra coisa", &[abrir], "b")],
                };
                let passos = [
                    vec![antes.clone()],
                    vec![depois.clone()],
                    terceiro,
                    sair.clone(),
                ];
                let feitos = feitos_na_lista_nova(&passos).await;
                let campo = format!("\"{parte}\":\"");
                assert!(
                    feitos[1].contains("margarida") && feitos[1].contains(&campo),
                    "{feitos:?}"
                );
                for depois in &feitos[2..] {
                    assert!(
                        !depois.contains("margarida"),
                        "{parte} {passagem}: {depois}"
                    );
                    assert!(depois.contains("[oculto"), "{parte} {passagem}: {depois}");
                }
            }
        }
    }
}
