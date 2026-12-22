//! O provedor vem da configuração, e as regras são as mesmas para qualquer um. Aqui entra
//! um provedor de teste no lugar do Claude.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use modelo::{
    Chave, Configuracao, Desfecho, Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Medidor, Modelos,
    Papel, Pedido, Pergunta, Preco, Provedor, Raciocinio, Tarifa, Tokens, Uso,
};

/// Quanto o provedor de teste demora em cada pedaço do plano.
const PAUSA: Duration = Duration::from_millis(5);

const TARIFA: Tarifa = Tarifa {
    entrada: 7,
    cache_gravado: 5,
    cache_lido: 3,
    saida: 11,
};
const CARA: Tarifa = Tarifa {
    entrada: 70,
    cache_gravado: 50,
    cache_lido: 30,
    saida: 110,
};

const TOKENS: Tokens = Tokens {
    entrada: Some(4),
    cache_gravado: Some(3),
    cache_lido: Some(2),
    saida: Some(1),
};
/// Os tokens acima pela [`TARIFA`]: 4 × 7 + 3 × 5 + 2 × 3 + 1 × 11.
const CUSTO: u64 = 60;

/// Um provedor sem rede, que responde o que o teste mandar.
struct Inventado {
    nome: &'static str,
    plano: Result<Vec<Result<&'static str, Falha>>, Falha>,
    escolha: Result<Escolha, Falha>,
    /// O provedor garante que a escolha não foi cobrada.
    sem_cobranca: bool,
    tokens: Tokens,
    /// O papel, o modelo e o raciocínio de cada chamada que chegou.
    recebidos: Mutex<Vec<(Papel, String, Raciocinio)>>,
    /// Para sempre sem responder.
    mudo: bool,
    preparo: Result<(), Falha>,
    preparos: Mutex<usize>,
    /// Quem está atendendo guarda uma cópia. Sem cópias, o pedido foi solto.
    aberto: Arc<()>,
}

struct Pedacos {
    pedacos: std::vec::IntoIter<Result<&'static str, Falha>>,
    tokens: Tokens,
    _aberto: Arc<()>,
}

impl Fluxo for Pedacos {
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async {
            tokio::time::sleep(PAUSA).await;
            medicao.tokens = self.tokens;
            Ok(self.pedacos.next().transpose()?.map(Into::into))
        })
    }
}

impl Inventado {
    async fn atender(&self, papel: Papel, modelo: &str, pedido: &Pedido) -> Arc<()> {
        let recebido = (papel, modelo.to_owned(), pedido.raciocinio);
        self.recebidos.lock().unwrap().push(recebido);
        let aberto = self.aberto.clone();
        if self.mudo {
            std::future::pending::<()>().await;
        }
        aberto
    }
}

impl Provedor for Inventado {
    fn nome(&self) -> &'static str {
        self.nome
    }

    fn ficha(&self, modelo: &str) -> Option<Ficha> {
        (modelo != "desconhecido").then_some(Ficha {
            desliga_raciocinio: modelo != "lento",
            preco: Preco {
                normal: if modelo == "caro" { CARA } else { TARIFA },
                longo: Some((100, CARA)),
            },
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        *self.preparos.lock().unwrap() += 1;
        Box::pin(async { self.preparo })
    }

    fn planejar<'a>(&'a self, modelo: &'a str, pedido: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async move {
            let _aberto = self.atender(Papel::Plano, modelo, pedido).await;
            Ok(Box::new(Pedacos {
                pedacos: self.plano.clone()?.into_iter(),
                tokens: self.tokens,
                _aberto,
            }) as Box<dyn Fluxo>)
        })
    }

    fn escolher<'a>(
        &'a self,
        modelo: &'a str,
        pergunta: &'a Pergunta,
        medicao: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        Box::pin(async move {
            medicao.tokens = self.tokens;
            if self.sem_cobranca {
                medicao.nao_cobrada();
            }
            self.atender(Papel::Escolha, modelo, &pergunta.pedido).await;
            self.escolha
        })
    }
}

fn inventado(nome: &'static str) -> Inventado {
    Inventado {
        nome,
        plano: Ok(vec![Ok(""), Ok("um\nd"), Ok("ois")]),
        escolha: Ok(Escolha {
            opcao: Some(0),
            confianca: 0.5,
        }),
        sem_cobranca: false,
        tokens: Tokens::default(),
        recebidos: Mutex::default(),
        mudo: false,
        preparo: Ok(()),
        preparos: Mutex::default(),
        aberto: Arc::default(),
    }
}

fn configuracao(texto: &str) -> Configuracao {
    serde_json::from_str(texto).unwrap()
}

fn papeis(plano: &str, escolha: &str) -> Configuracao {
    configuracao(&format!(
        r#"{{"plano": {{"provedor": "teste", "modelo": "{plano}"}},
            "escolha": {{"provedor": "teste", "modelo": "{escolha}"}}}}"#
    ))
}

fn pedido() -> Pedido {
    Pedido {
        instrucoes: "segredo da pessoa".into(),
        conteudo: "segredo da tela".into(),
        raciocinio: Raciocinio::Desligado,
    }
}

fn pergunta() -> Pergunta {
    Pergunta {
        pedido: pedido(),
        opcoes: vec!["Salvar".into(), "Cancelar".into()],
    }
}

fn medidor() -> (Medidor, Arc<Mutex<Vec<Uso>>>) {
    let usos = Arc::new(Mutex::new(Vec::new()));
    let guarda = usos.clone();
    (Arc::new(move |uso| guarda.lock().unwrap().push(uso)), usos)
}

fn ligar(provedor: Inventado) -> (Modelos, Arc<Mutex<Vec<Uso>>>) {
    let (medidor, usos) = medidor();
    let modelos = Modelos::ligar(papeis("rapido", "rapido"), &[Arc::new(provedor)], medidor);
    (modelos.unwrap(), usos)
}

#[tokio::test]
async fn trocar_de_provedor_nao_muda_quem_usa() {
    let (modelos, usos) = ligar(inventado("teste"));
    let mut plano = modelos.planejar(&pedido()).await.unwrap();
    assert_eq!(plano.proxima_linha().await, Some(Ok("um".into())));
    assert_eq!(plano.proxima_linha().await, Some(Ok("dois".into())));
    assert_eq!(plano.proxima_linha().await, None);
    assert_eq!(modelos.escolher(&pergunta()).await.unwrap().opcao, Some(0));

    let usos = usos.lock().unwrap();
    assert_eq!(usos.len(), 2);
    for (uso, papel) in usos.iter().zip([Papel::Plano, Papel::Escolha]) {
        assert_eq!((uso.papel, uso.desfecho), (papel, Desfecho::Concluida));
        assert_eq!(uso.modelo, "rapido");
        // Este provedor não informa nada: fica vazio, e não zero.
        assert_eq!(uso.tokens, Tokens::default());
        assert_eq!(uso.custo, None);
        assert!(!format!("{uso:?}").contains("segredo"));
    }
}

#[tokio::test]
async fn a_escolha_e_conferida_para_qualquer_provedor() {
    for (opcao, confianca, vale) in [
        (Some(1), 1.0, true),
        (None, 0.0, true),
        (Some(2), 0.5, false),
        (Some(0), 1.01, false),
        (Some(0), -0.01, false),
        (None, f64::NAN, false),
    ] {
        let escolha = Escolha { opcao, confianca };
        let (modelos, usos) = ligar(Inventado {
            escolha: Ok(escolha),
            ..inventado("teste")
        });
        let (esperado, desfecho) = if vale {
            (Ok(escolha), Desfecho::Concluida)
        } else {
            let falha = Falha::RespostaInvalida;
            (Err(falha), Desfecho::Falhou(falha))
        };
        assert_eq!(modelos.escolher(&pergunta()).await, esperado);
        assert_eq!(usos.lock().unwrap()[0].desfecho, desfecho);
    }
}

#[tokio::test]
async fn o_custo_usa_a_tarifa_do_tamanho_do_pedido_e_nao_adivinha() {
    let tokens = |entrada, cache_gravado, cache_lido, saida| Tokens {
        entrada,
        cache_gravado,
        cache_lido,
        saida,
    };
    for (tokens, custo) in [
        (tokens(Some(50), Some(30), Some(20), Some(2)), Some(582)),
        (tokens(Some(50), Some(30), Some(21), Some(2)), Some(5850)),
        (tokens(Some(50), Some(31), Some(20), Some(2)), Some(5870)),
        (tokens(Some(51), Some(30), Some(20), Some(2)), Some(5890)),
        (tokens(Some(10), None, None, Some(2)), Some(92)),
        (tokens(None, Some(1), Some(1), Some(2)), None),
        (tokens(Some(10), Some(1), Some(1), None), None),
        (tokens(Some(u64::MAX), None, None, Some(0)), Some(u64::MAX)),
        (
            tokens(Some(u64::MAX), Some(1), Some(1), Some(u64::MAX)),
            Some(u64::MAX),
        ),
    ] {
        let (modelos, usos) = ligar(Inventado {
            tokens,
            ..inventado("teste")
        });
        modelos.escolher(&pergunta()).await.unwrap();
        let uso = usos.lock().unwrap()[0].clone();
        assert_eq!((uso.tokens, uso.custo), (tokens, custo));
    }
}

#[tokio::test]
async fn modelo_sem_preco_conhecido_fica_sem_custo() {
    let tokens = Tokens {
        entrada: Some(1),
        saida: Some(1),
        ..Tokens::default()
    };
    let provedor = Inventado {
        tokens,
        ..inventado("teste")
    };
    let (medidor, usos) = medidor();
    let configuracao = papeis("desconhecido", "rapido");
    let modelos = Modelos::ligar(configuracao, &[Arc::new(provedor)], medidor).unwrap();
    let mut plano = modelos.planejar(&pedido()).await.unwrap();
    while plano.proxima_linha().await.is_some() {}
    let uso = usos.lock().unwrap()[0].clone();
    assert_eq!((uso.tokens, uso.custo), (tokens, None));
}

#[tokio::test]
async fn cada_papel_pode_ter_o_seu_provedor() {
    let (teste, outro) = (Arc::new(inventado("teste")), Arc::new(inventado("outro")));
    let provedores: [Arc<dyn Provedor>; 2] = [outro.clone(), teste.clone()];
    let preparos = || {
        (
            *teste.preparos.lock().unwrap(),
            *outro.preparos.lock().unwrap(),
        )
    };

    let mesmo = Modelos::ligar(papeis("rapido", "rapido"), &provedores, medidor().0).unwrap();
    mesmo.preparar().await.unwrap();
    assert_eq!(preparos(), (1, 0), "uma conexão basta");

    let separados = configuracao(
        r#"{"plano": {"provedor": "teste", "modelo": "rapido"},
            "escolha": {"provedor": "outro", "modelo": "rapido"}}"#,
    );
    let separados = Modelos::ligar(separados, &provedores, medidor().0).unwrap();
    separados.preparar().await.unwrap();
    assert_eq!(preparos(), (2, 1));
}

#[tokio::test]
async fn cada_papel_usa_o_provedor_o_modelo_e_o_nivel_pedidos() {
    let provedor = |nome| {
        Arc::new(Inventado {
            tokens: TOKENS,
            ..inventado(nome)
        })
    };
    let (teste, outro) = (provedor("teste"), provedor("outro"));
    let configuracao = configuracao(
        r#"{"plano": {"provedor": "teste", "modelo": "rapido"},
            "escolha": {"provedor": "outro", "modelo": "caro"}}"#,
    );
    let (medidor, usos) = medidor();
    let provedores: [Arc<dyn Provedor>; 2] = [outro.clone(), teste.clone()];
    let modelos = Modelos::ligar(configuracao, &provedores, medidor).unwrap();

    let pedido = Pedido {
        raciocinio: Raciocinio::Baixo,
        ..pedido()
    };
    let mut plano = modelos.planejar(&pedido).await.unwrap();
    while plano.proxima_linha().await.is_some() {}
    let mut pergunta = pergunta();
    pergunta.pedido.raciocinio = Raciocinio::Medio;
    modelos.escolher(&pergunta).await.unwrap();

    let esperados = [
        (&teste, Papel::Plano, "rapido", Raciocinio::Baixo, CUSTO),
        (
            &outro,
            Papel::Escolha,
            "caro",
            Raciocinio::Medio,
            10 * CUSTO,
        ),
    ];
    let usos = usos.lock().unwrap();
    assert_eq!(usos.len(), 2);
    for (uso, (provedor, papel, modelo, raciocinio, custo)) in usos.iter().zip(esperados) {
        let recebidos = provedor.recebidos.lock().unwrap();
        assert_eq!(*recebidos, [(papel, modelo.to_owned(), raciocinio)]);
        assert_eq!((uso.papel, uso.modelo.as_str()), (papel, modelo));
        assert_eq!((uso.raciocinio, uso.custo), (raciocinio, Some(custo)));
    }
}

#[tokio::test]
async fn configuracao_que_nao_serve_e_recusada_antes_de_qualquer_chamada() {
    let provedores: [Arc<dyn Provedor>; 1] = [Arc::new(inventado("teste"))];
    let ligar = |configuracao| Modelos::ligar(configuracao, &provedores, medidor().0);
    let sem_provedor = ligar(Configuracao::default()).err();
    assert_eq!(sem_provedor, Some(Falha::Configuracao));
    for escolha in ["lento", "desconhecido"] {
        let falha = ligar(papeis("rapido", escolha)).err();
        assert_eq!(falha, Some(Falha::Configuracao), "{escolha}");
    }

    let (medidor, usos) = medidor();
    let modelos = Modelos::ligar(papeis("lento", "rapido"), &provedores, medidor).unwrap();
    let falha = modelos.planejar(&pedido()).await.err();
    assert_eq!(
        falha,
        Some(Falha::Configuracao),
        "este modelo sempre raciocina"
    );
    assert!(usos.lock().unwrap().is_empty());
    let com_raciocinio = Pedido {
        raciocinio: Raciocinio::Baixo,
        ..pedido()
    };
    assert!(modelos.planejar(&com_raciocinio).await.is_ok());
}

#[test]
fn a_configuracao_vazia_usa_o_haiku_e_campo_desconhecido_e_erro() {
    let padrao = configuracao("{}");
    assert_eq!(padrao, Configuracao::default());
    for escolhido in [padrao.plano, padrao.escolha] {
        assert_eq!(escolhido.provedor, "claude");
        assert_eq!(escolhido.modelo, "claude-haiku-5-5");
    }
    for errada in [
        r#"{"plan": {}}"#,
        r#"{"plano": {"provedor": "a", "modelo": "b", "chave": "c"}}"#,
    ] {
        assert!(
            serde_json::from_str::<Configuracao>(errada).is_err(),
            "{errada}"
        );
    }
}

#[tokio::test]
async fn o_raciocinio_comeca_desligado_e_vai_em_cada_chamada() {
    assert_eq!(Raciocinio::default(), Raciocinio::Desligado);
    let (modelos, usos) = ligar(inventado("teste"));
    for raciocinio in [Raciocinio::Desligado, Raciocinio::Alto] {
        let pedido = Pedido {
            raciocinio,
            ..pedido()
        };
        drop(modelos.planejar(&pedido).await.unwrap());
        let pergunta = Pergunta {
            pedido,
            ..pergunta()
        };
        modelos.escolher(&pergunta).await.unwrap();
    }
    let niveis: Vec<_> = usos
        .lock()
        .unwrap()
        .iter()
        .map(|uso| uso.raciocinio)
        .collect();
    use Raciocinio::{Alto, Desligado};
    assert_eq!(niveis, [Desligado, Desligado, Alto, Alto]);
}

#[tokio::test]
async fn a_medicao_separa_o_primeiro_token_do_tempo_total() {
    let (modelos, usos) = ligar(inventado("teste"));
    let mut plano = modelos.planejar(&pedido()).await.unwrap();
    while plano.proxima_linha().await.is_some() {}
    let uso = usos.lock().unwrap()[0].clone();
    let primeiro = uso.ate_primeiro_token.unwrap();
    // Um pedaço vazio, dois com texto e o fim: quatro pausas, e o texto vem na segunda.
    assert!(primeiro >= 2 * PAUSA, "{uso:?}");
    assert!(uso.total >= primeiro + 2 * PAUSA, "{uso:?}");
}

#[tokio::test]
async fn falha_do_provedor_chega_a_quem_pediu_e_e_medida_uma_vez() {
    let falha = Falha::LimiteDeUso;
    let (modelos, usos) = ligar(Inventado {
        plano: Err(falha),
        escolha: Err(falha),
        tokens: TOKENS,
        ..inventado("teste")
    });
    assert_eq!(modelos.planejar(&pedido()).await.err(), Some(falha));
    assert_eq!(modelos.escolher(&pergunta()).await, Err(falha));
    let usos = usos.lock().unwrap();
    let desfechos: Vec<_> = usos.iter().map(|uso| uso.desfecho).collect();
    assert_eq!(desfechos, [Desfecho::Falhou(falha); 2]);
    assert!(usos.iter().all(|uso| !uso.total.is_zero()));
    // O plano falhou antes de informar qualquer uso.
    assert_eq!((usos[0].tokens, usos[0].custo), (Tokens::default(), None));
    assert_eq!((usos[1].tokens, usos[1].custo), (TOKENS, Some(CUSTO)));
}

#[tokio::test]
async fn so_custa_zero_a_falha_sem_uso_que_com_certeza_nao_foi_cobrada() {
    let (certo, falha) = (inventado("").escolha, Err(Falha::LimiteDeUso));
    let nada = Tokens::default();
    let so_entrada = Tokens {
        entrada: Some(4),
        ..nada
    };
    for (escolha, sem_cobranca, tokens, custo) in [
        (falha, true, nada, Some(0)),
        (falha, false, nada, None),
        // O uso informado vale mais que a garantia.
        (falha, true, TOKENS, Some(CUSTO)),
        (falha, true, so_entrada, None),
        (Err(Falha::SemConexao), false, nada, Some(0)),
        (Err(Falha::SemConexao), false, TOKENS, Some(CUSTO)),
        (Err(Falha::SemRede), false, nada, None),
        // Resposta entregue foi cobrada, diga o provedor o que disser.
        (certo, true, nada, None),
    ] {
        let (modelos, usos) = ligar(Inventado {
            escolha,
            sem_cobranca,
            tokens,
            ..inventado("teste")
        });
        assert_eq!(modelos.escolher(&pergunta()).await, escolha);
        let achado = usos.lock().unwrap()[0].custo;
        assert_eq!(achado, custo, "{escolha:?} {sem_cobranca} {tokens:?}");
    }
}

#[tokio::test]
async fn plano_que_termina_com_quebra_de_linha_nao_ganha_linha_vazia() {
    let (modelos, _) = ligar(Inventado {
        plano: Ok(vec![Ok("um\n"), Ok("\ndois\n")]),
        ..inventado("teste")
    });
    let mut plano = modelos.planejar(&pedido()).await.unwrap();
    let mut linhas = Vec::new();
    while let Some(linha) = plano.proxima_linha().await {
        linhas.push(linha.unwrap());
    }
    assert_eq!(linhas, ["um", "", "dois"]);
}

#[tokio::test]
async fn erro_no_meio_do_plano_descarta_a_linha_pela_metade_e_encerra() {
    let falha = Falha::SemRede;
    let provedor = Inventado {
        plano: Ok(vec![Ok("um\ndo"), Err(falha), Ok("is\n")]),
        tokens: TOKENS,
        ..inventado("teste")
    };
    let aberto = provedor.aberto.clone();
    let (modelos, usos) = ligar(provedor);
    let mut plano = modelos.planejar(&pedido()).await.unwrap();
    assert_eq!(plano.proxima_linha().await, Some(Ok("um".into())));
    assert_eq!(plano.proxima_linha().await, Some(Err(falha)));
    assert_eq!(plano.proxima_linha().await, None);
    assert_eq!(Arc::strong_count(&aberto), 2, "o pedido fecha na hora");
    let usos = usos.lock().unwrap();
    assert_eq!(usos.len(), 1);
    conferir_interrompida(&usos[0], Desfecho::Falhou(falha));
}

#[tokio::test]
async fn soltar_no_meio_cancela_o_pedido_e_mede_uma_vez() {
    let provedor = Inventado {
        tokens: TOKENS,
        ..inventado("teste")
    };
    let aberto = provedor.aberto.clone();
    let (modelos, usos) = ligar(provedor);
    let mut plano = modelos.planejar(&pedido()).await.unwrap();
    plano.proxima_linha().await.unwrap().unwrap();
    assert_eq!(Arc::strong_count(&aberto), 3);
    assert!(usos.lock().unwrap().is_empty());
    drop(plano);
    assert_eq!(Arc::strong_count(&aberto), 2);
    assert_eq!(usos.lock().unwrap().len(), 1);
    conferir_interrompida(&usos.lock().unwrap()[0], Desfecho::Cancelada);
}

/// Uma chamada que parou depois do primeiro pedaço é medida como as outras.
fn conferir_interrompida(uso: &Uso, desfecho: Desfecho) {
    assert_eq!(uso.desfecho, desfecho);
    assert_eq!((uso.tokens, uso.custo), (TOKENS, Some(CUSTO)));
    let primeiro = uso.ate_primeiro_token.unwrap();
    assert!(primeiro >= PAUSA && uso.total >= primeiro, "{uso:?}");
}

#[tokio::test]
async fn cancelar_antes_da_resposta_tambem_solta_o_pedido() {
    for escolhendo in [true, false] {
        let provedor = Inventado {
            mudo: true,
            // Quem cancela no meio não sabe até onde o pedido chegou.
            sem_cobranca: true,
            ..inventado("teste")
        };
        let aberto = provedor.aberto.clone();
        let (modelos, usos) = ligar(provedor);
        // Numa tarefa à parte, como no app: o pedido precisa poder mudar de thread.
        let tarefa = tokio::spawn(async move {
            if escolhendo {
                modelos.escolher(&pergunta()).await.is_ok()
            } else {
                modelos.planejar(&pedido()).await.is_ok()
            }
        });
        tokio::time::sleep(PAUSA).await;
        assert_eq!(Arc::strong_count(&aberto), 3, "o pedido está aberto");
        tarefa.abort();
        assert!(tarefa.await.unwrap_err().is_cancelled());
        assert_eq!(Arc::strong_count(&aberto), 1);
        let usos = usos.lock().unwrap();
        assert_eq!(usos.len(), 1);
        assert_eq!(usos[0].desfecho, Desfecho::Cancelada);
        assert_eq!((usos[0].ate_primeiro_token, usos[0].custo), (None, None));
        assert!(!usos[0].total.is_zero());
    }
}

#[tokio::test]
async fn preparar_avisa_o_problema_de_qualquer_dos_provedores() {
    let configuracao = configuracao(
        r#"{"plano": {"provedor": "teste", "modelo": "rapido"},
            "escolha": {"provedor": "outro", "modelo": "rapido"}}"#,
    );
    for com_problema in ["teste", "outro"] {
        let provedor = |nome| -> Arc<dyn Provedor> {
            let preparo = if nome == com_problema {
                Err(Falha::ChaveInvalida)
            } else {
                Ok(())
            };
            Arc::new(Inventado {
                preparo,
                ..inventado(nome)
            })
        };
        let provedores = [provedor("teste"), provedor("outro")];
        let modelos = Modelos::ligar(configuracao.clone(), &provedores, medidor().0).unwrap();
        assert_eq!(modelos.preparar().await, Err(Falha::ChaveInvalida));
    }
}

#[test]
fn a_chave_nao_aparece_no_debug_e_precisa_caber_num_cabecalho() {
    let texto = "chave-inventada-123";
    let chave = Chave::nova(&format!(" {texto}\n")).unwrap();
    assert_eq!(chave.cabecalho().to_str().unwrap(), texto);
    for debug in [format!("{chave:?}"), format!("{:?}", chave.cabecalho())] {
        assert!(!debug.contains(texto), "{debug}");
    }
    for invalida in [
        "",
        "  \n",
        "com-acentuação",
        "com espaco",
        "quebra\nde-linha",
    ] {
        let falha = Chave::nova(invalida).err();
        assert_eq!(falha, Some(Falha::ChaveInvalida), "{invalida:?}");
    }
}

#[test]
fn cada_falha_tem_a_sua_mensagem() {
    let falhas = [
        Falha::Recusa,
        Falha::LimiteDeUso,
        Falha::ChaveInvalida,
        Falha::SemCredito,
        Falha::SemRede,
        Falha::SemConexao,
        Falha::ServicoFora,
        Falha::Redirecionada,
        Falha::RespostaCortada,
        Falha::RespostaInvalida,
        Falha::PedidoInvalido,
        Falha::Configuracao,
    ];
    let mensagens: std::collections::HashSet<_> = falhas.iter().map(ToString::to_string).collect();
    assert_eq!(mensagens.len(), falhas.len());
}
