use std::sync::{Arc, Mutex, Weak, mpsc};
use std::thread;
use std::time::{Duration, SystemTime};

use estados::{Cor, Estado, Evento, Passo};
use m3gan_ponte::{Assistente, ErroPonte, Mudanca, Ouvinte};

/// Guarda o que recebeu e, se pedido, reage a cada mudança.
struct Anotador<F: Fn(&Mudanca) + Send + Sync = fn(&Mudanca)> {
    recebidas: Mutex<Vec<Mudanca>>,
    reagir: F,
}

impl<F: Fn(&Mudanca) + Send + Sync> Ouvinte for Anotador<F> {
    fn mudou(&self, mudanca: Mudanca) {
        self.recebidas.lock().unwrap().push(mudanca.clone());
        (self.reagir)(&mudanca);
    }
}

impl<F: Fn(&Mudanca) + Send + Sync> Anotador<F> {
    fn que(reagir: F) -> Arc<Self> {
        Arc::new(Self {
            recebidas: Mutex::default(),
            reagir,
        })
    }

    fn estados(&self) -> Vec<Estado> {
        let recebidas = self.recebidas.lock().unwrap();
        recebidas.iter().map(|mudanca| mudanca.estado).collect()
    }
}

fn quieto() -> Arc<Anotador> {
    Anotador::que(|_| {})
}

fn passo(atual: u32) -> Passo {
    Passo::novo(atual, 3).unwrap()
}

/// Roda em outra thread e falha se travar, em vez de prender a suíte.
fn sem_travar(tarefa: impl FnOnce() + Send + 'static) {
    let (fim, espera) = mpsc::channel();
    let thread = thread::spawn(move || {
        tarefa();
        fim.send(()).unwrap();
    });
    match espera.recv_timeout(Duration::from_secs(5)) {
        Err(mpsc::RecvTimeoutError::Timeout) => panic!("travou"),
        _ => thread.join().unwrap(),
    }
}

#[test]
fn cada_mudanca_leva_estado_rotulo_cor_e_instante() {
    let assistente = Assistente::new().unwrap();
    let antes = SystemTime::now();
    assistente.enviar(Evento::Ouvir).unwrap();
    assistente.enviar(Evento::Pensar).unwrap();
    let atual = assistente.atual().unwrap();
    assert_eq!(atual.estado, Estado::Pensando);
    assert_eq!(atual.rotulo, "Pensando");
    assert_eq!(atual.cor, Cor::Amarelo);
    assert!(antes <= atual.instante && atual.instante <= SystemTime::now());
}

/// O botão e o lembrete de parar que a parte comum manda a etiqueta mostrar no estado.
fn parar_na_parte_comum(estado: Estado) -> (Option<&'static str>, Option<&'static str>) {
    let linha = estado.linha_de_parar();
    (linha.botao(), linha.lembrete())
}

#[test]
fn cada_mudanca_leva_o_que_a_etiqueta_mostra_sobre_parar_no_seu_estado() {
    let assistente = Assistente::new().unwrap();
    let ouvinte = quieto();
    assistente.escutar(ouvinte.clone()).unwrap();
    // O caminho passa pelos nove estados, e a linha muda a cada passagem.
    let caminho = [
        Evento::Ouvir,
        Evento::Pensar,
        Evento::Trabalhar(passo(1)),
        Evento::PedirConfirmacao,
        Evento::Confirmar(passo(2)),
        Evento::Conferir,
        Evento::TerminarConferencia { com_prova: false },
        Evento::Conferir,
        Evento::TerminarConferencia { com_prova: true },
        Evento::Parar,
        Evento::Ouvir,
        Evento::Travar,
    ];
    let mut atuais = vec![assistente.atual().unwrap()];
    for evento in caminho {
        assistente.enviar(evento).unwrap();
        atuais.push(assistente.atual().unwrap());
    }
    let entregues = ouvinte.recebidas.lock().unwrap();
    assert_eq!(entregues.len(), atuais.len());

    // Vale para o que `atual` devolve e para o que o ouvinte recebe.
    let mut tipos = Vec::new();
    for mudanca in atuais.iter().chain(entregues.iter()) {
        let levou = (
            mudanca.botao_de_parar.as_deref(),
            mudanca.lembrete_de_parar.as_deref(),
        );
        assert_eq!(
            levou,
            parar_na_parte_comum(mudanca.estado),
            "{:?}",
            mudanca.estado
        );
        tipos.push((levou.0.is_some(), levou.1.is_some()));
    }
    // Os três tipos passaram pela ponte: botão e lembrete, só lembrete e nada.
    for tipo in [(true, true), (false, true), (false, false)] {
        assert!(tipos.contains(&tipo), "{tipo:?}");
    }
}

#[test]
fn evento_que_nao_vale_e_erro_e_nao_muda_nada() {
    let assistente = Assistente::new().unwrap();
    let ouvinte = quieto();
    assistente.escutar(ouvinte.clone()).unwrap();
    let antes = assistente.atual().unwrap();
    assert_eq!(
        assistente.enviar(Evento::Conferir),
        Err(ErroPonte::TransicaoInvalida {
            estado: Estado::Esperando,
            evento: Evento::Conferir
        })
    );
    assert_eq!(assistente.atual().unwrap(), antes);
    assert_eq!(ouvinte.estados(), [Estado::Esperando]);
}

#[test]
fn erro_no_meio_da_tarefa_mantem_o_estado_de_quem_chamou() {
    let assistente = Assistente::new().unwrap();
    for evento in [Evento::Ouvir, Evento::Pensar, Evento::Trabalhar(passo(1))] {
        assistente.enviar(evento).unwrap();
    }
    let antes = assistente.atual().unwrap();
    let evento = Evento::TerminarConferencia { com_prova: true };
    assert_eq!(
        assistente.enviar(evento),
        Err(ErroPonte::TransicaoInvalida {
            estado: Estado::Trabalhando(passo(1)),
            evento
        })
    );
    assert_eq!(assistente.atual().unwrap(), antes);
}

#[test]
fn a_mudanca_entregue_e_a_mesma_do_estado_atual() {
    let assistente = Assistente::new().unwrap();
    let presente = quieto();
    assistente.escutar(presente.clone()).unwrap();
    let mut esperadas = vec![assistente.atual().unwrap()];
    for evento in [Evento::Ouvir, Evento::Pensar, Evento::Travar] {
        // Sem a espera, dois instantes seguidos poderiam sair iguais.
        thread::sleep(Duration::from_millis(2));
        assistente.enviar(evento).unwrap();
        esperadas.push(assistente.atual().unwrap());
    }
    esperadas[3].aviso_falado = true;
    assert_eq!(*presente.recebidas.lock().unwrap(), esperadas);

    thread::sleep(Duration::from_millis(2));
    let atrasado = quieto();
    assistente.escutar(atrasado.clone()).unwrap();
    assert_eq!(
        *atrasado.recebidas.lock().unwrap(),
        [assistente.atual().unwrap()]
    );
}

#[test]
fn escutar_entrega_o_estado_atual_e_depois_cada_mudanca() {
    let assistente = Assistente::new().unwrap();
    assistente.enviar(Evento::Ouvir).unwrap();
    let ouvinte = quieto();
    assistente.escutar(ouvinte.clone()).unwrap();
    assistente.enviar(Evento::Pensar).unwrap();
    assistente.enviar(Evento::Travar).unwrap();
    assert_eq!(
        ouvinte.estados(),
        [Estado::Ouvindo, Estado::Pensando, Estado::Travou]
    );
}

#[test]
fn o_aviso_falado_vai_so_na_entrega_da_mudanca() {
    let assistente = Assistente::new().unwrap();
    let primeiro = quieto();
    assistente.escutar(primeiro.clone()).unwrap();
    for evento in [Evento::Ouvir, Evento::Pensar, Evento::Travar] {
        assistente.enviar(evento).unwrap();
    }
    let atrasado = quieto();
    assistente.escutar(atrasado.clone()).unwrap();

    let avisos = |ouvinte: &Anotador| -> Vec<bool> {
        let recebidas = ouvinte.recebidas.lock().unwrap();
        recebidas.iter().map(|m| m.aviso_falado).collect()
    };
    assert_eq!(avisos(&primeiro), [false, false, false, true]);
    assert_eq!(avisos(&atrasado), [false]);
    assert!(!assistente.atual().unwrap().aviso_falado);
}

#[test]
fn repetir_o_mesmo_passo_nao_e_mudanca() {
    let assistente = Assistente::new().unwrap();
    let ouvinte = quieto();
    for evento in [Evento::Ouvir, Evento::Pensar, Evento::Trabalhar(passo(1))] {
        assistente.enviar(evento).unwrap();
    }
    assistente.escutar(ouvinte.clone()).unwrap();
    let antes = assistente.atual().unwrap();
    assistente.enviar(Evento::Trabalhar(passo(1))).unwrap();
    assert_eq!(assistente.atual().unwrap(), antes);
    assistente.enviar(Evento::Trabalhar(passo(2))).unwrap();
    assert_eq!(
        ouvinte.estados(),
        [Estado::Trabalhando(passo(1)), Estado::Trabalhando(passo(2))]
    );
}

#[test]
fn quem_para_de_escutar_e_solto_e_nao_recebe_mais() {
    let assistente = Assistente::new().unwrap();
    let (sai, fica) = (quieto(), quieto());
    let id = assistente.escutar(sai.clone()).unwrap();
    assistente.escutar(fica.clone()).unwrap();
    assistente.parar_de_escutar(id).unwrap();
    assistente.enviar(Evento::Ouvir).unwrap();
    assert_eq!(sai.estados(), [Estado::Esperando]);
    assert_eq!(fica.estados(), [Estado::Esperando, Estado::Ouvindo]);
    assert_eq!(Arc::strong_count(&sai), 1);
}

#[test]
fn quem_sai_no_meio_da_entrega_nao_recebe_o_que_estava_na_fila() {
    sem_travar(|| {
        let assistente = Assistente::new().unwrap();
        let sai = quieto();
        // O primeiro ouvinte recebe antes e tira o segundo, que já está na fila.
        let ponte = assistente.clone();
        let id_do_segundo = 1;
        let primeiro = Anotador::que(move |mudanca: &Mudanca| {
            if mudanca.estado == Estado::Ouvindo {
                ponte.parar_de_escutar(id_do_segundo).unwrap();
            }
        });
        assistente.escutar(primeiro).unwrap();
        assert_eq!(assistente.escutar(sai.clone()).unwrap(), id_do_segundo);
        assistente.enviar(Evento::Ouvir).unwrap();
        assert_eq!(sai.estados(), [Estado::Esperando]);
    });
}

#[test]
fn ouvinte_pode_chamar_a_ponte_e_a_ordem_se_mantem() {
    sem_travar(|| {
        let assistente = Assistente::new().unwrap();
        let ponte = assistente.clone();
        let reage = Anotador::que(move |mudanca: &Mudanca| {
            if mudanca.estado == Estado::Ouvindo {
                ponte.enviar(Evento::Pensar).unwrap();
            }
        });
        let depois = quieto();
        assistente.escutar(reage.clone()).unwrap();
        assistente.escutar(depois.clone()).unwrap();
        assistente.enviar(Evento::Ouvir).unwrap();
        let ordem = [Estado::Esperando, Estado::Ouvindo, Estado::Pensando];
        assert_eq!(reage.estados(), ordem);
        assert_eq!(depois.estados(), ordem);
    });
}

#[test]
fn uma_entrega_termina_antes_de_a_proxima_comecar() {
    sem_travar(|| {
        let assistente = Assistente::new().unwrap();
        let ponte = assistente.clone();
        let diario = Arc::new(Mutex::new(Vec::new()));
        let anota = diario.clone();
        let ouvinte = Anotador::que(move |mudanca: &Mudanca| {
            anota.lock().unwrap().push(("entrou", mudanca.estado));
            if mudanca.estado == Estado::Ouvindo {
                ponte.enviar(Evento::Pensar).unwrap();
            }
            anota.lock().unwrap().push(("saiu", mudanca.estado));
        });
        assistente.escutar(ouvinte).unwrap();
        assistente.enviar(Evento::Ouvir).unwrap();
        assert_eq!(
            *diario.lock().unwrap(),
            [
                ("entrou", Estado::Esperando),
                ("saiu", Estado::Esperando),
                ("entrou", Estado::Ouvindo),
                ("saiu", Estado::Ouvindo),
                ("entrou", Estado::Pensando),
                ("saiu", Estado::Pensando),
            ]
        );
    });
}

/// Ao ser solto, chama a ponte, como faz o fim de um `AsyncStream` no Swift.
struct ChamaAoSair(Weak<Assistente>);

impl Ouvinte for ChamaAoSair {
    fn mudou(&self, _: Mudanca) {}
}

impl Drop for ChamaAoSair {
    fn drop(&mut self) {
        if let Some(assistente) = self.0.upgrade() {
            assistente.parar_de_escutar(0).unwrap();
        }
    }
}

#[test]
fn soltar_o_ouvinte_pode_chamar_a_ponte() {
    sem_travar(|| {
        let assistente = Assistente::new().unwrap();
        let ouvinte = Arc::new(ChamaAoSair(Arc::downgrade(&assistente)));
        let id = assistente.escutar(ouvinte).unwrap();
        assistente.parar_de_escutar(id).unwrap();
    });
}

#[test]
fn ouvinte_com_defeito_nao_impede_os_outros() {
    let assistente = Assistente::new().unwrap();
    let ouvinte = quieto();
    assistente
        .escutar(Anotador::que(|_: &Mudanca| panic!("defeito proposital")))
        .unwrap();
    assistente.escutar(ouvinte.clone()).unwrap();
    assistente.enviar(Evento::Ouvir).unwrap();
    assert_eq!(ouvinte.estados(), [Estado::Esperando, Estado::Ouvindo]);
}

#[test]
fn varias_threads_nao_perdem_nem_trocam_mudancas() {
    let assistente = Assistente::new().unwrap();
    let ouvinte = quieto();
    assistente.escutar(ouvinte.clone()).unwrap();
    thread::scope(|escopo| {
        for _ in 0..8 {
            escopo.spawn(|| {
                for _ in 0..500 {
                    // A recusa é esperada: outra thread pode ter mudado o estado antes.
                    let _ = assistente.enviar(Evento::Ouvir);
                    let _ = assistente.enviar(Evento::Parar);
                }
            });
        }
    });
    let recebidos = ouvinte.estados();
    assert_eq!(recebidos.last(), Some(&assistente.atual().unwrap().estado));
    for par in recebidos.windows(2) {
        assert_ne!(par[0], par[1], "uma mudança se perdeu ou trocou de lugar");
    }
}

#[test]
fn soltar_a_assistente_solta_os_ouvintes() {
    let assistente = Assistente::new().unwrap();
    let ouvinte = quieto();
    assistente.escutar(ouvinte.clone()).unwrap();
    drop(assistente);
    assert_eq!(Arc::strong_count(&ouvinte), 1);
}
