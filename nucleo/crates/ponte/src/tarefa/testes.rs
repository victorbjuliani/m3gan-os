use modelo::{Claude, ModeloEscolhido};
use plano::{Planejador, Prazos, Tetos};
use risco::Regras;

use super::*;

fn dentro(pergunta: Option<(u64, Pergunta)>) -> Dentro {
    let modelo = || ModeloEscolhido {
        provedor: "claude".into(),
        modelo: "claude-haiku-5-5".into(),
    };
    let configuracao = plano::Configuracao {
        modelos: modelo::Configuracao {
            plano: modelo(),
            escolha: modelo(),
        },
        caminho_rapido: false,
        limites: [].into(),
        prazos: Prazos::default(),
        tetos: Tetos::default(),
    };
    let claude = Claude::novo(&modelo::Chave::nova("inventada").unwrap()).unwrap();
    let regras = Arc::new(Regras::default());
    let provedores: [Arc<dyn modelo::Provedor>; 1] = [Arc::new(claude)];
    let planejador =
        Planejador::ligar(configuracao, &provedores, Arc::new(|_| {}), regras).unwrap();
    let conferencia = risco::Configuracao {
        modelo: "claude-haiku-5-5".into(),
        limite: None,
    };
    Dentro {
        nova: None,
        mascara: Mascara::default(),
        parou: None,
        pedido: String::new(),
        tarefa: Tarefa::nova(Arc::new(planejador), String::new()),
        conferencia: Conferencia::ligar(conferencia, &provedores, Arc::new(|_| {})).unwrap(),
        pergunta,
        fim: None,
        no_meio: false,
    }
}

fn nome(resposta: Resposta) -> String {
    match resposta {
        Resposta::Nenhuma => "nenhuma".into(),
        Resposta::Sim => "sim".into(),
        Resposta::Opcao(n) => format!("opção {n}"),
        Resposta::Continuar => "continuar".into(),
    }
}

/// Cada tipo de pergunta só aceita a resposta dela, com o número dela, uma vez.
#[test]
fn cada_pergunta_so_aceita_a_resposta_dela_e_uma_vez() {
    use Escolha::{Opcao, Sim};
    use Pergunta::{Confirmar, Continuar, Escolher};
    let opcao = Opcao { posicao: 3 };
    for (tipo, escolha, certa) in [
        (Confirmar, Sim, "sim"),
        (Confirmar, opcao, "nenhuma"),
        (Escolher, Sim, "nenhuma"),
        (Escolher, opcao, "opção 3"),
        (Continuar, Sim, "continuar"),
        (Continuar, opcao, "nenhuma"),
    ] {
        for (pergunta, esperada) in [(6, "nenhuma"), (7, certa), (8, "nenhuma")] {
            let mut dentro = dentro(Some((7, tipo)));
            let resposta = Some(RespostaDaPessoa { pergunta, escolha });
            assert_eq!(nome(dentro.traduzir(resposta)), esperada);
            // Depois de uma leitura, nem a resposta certa vale.
            let certo = RespostaDaPessoa {
                pergunta: 7,
                escolha,
            };
            assert_eq!(nome(dentro.traduzir(Some(certo))), "nenhuma");
        }
        // Uma leitura sem resposta também tira a pergunta.
        let mut calado = dentro(Some((7, tipo)));
        assert_eq!(nome(calado.traduzir(None)), "nenhuma");
        assert!(calado.pergunta.is_none());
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
            let (tela, _) = Mascara::default()
                .tela(lida, &[])
                .unwrap_or_else(|_| panic!());
            assert_eq!(tela.incompleta, incompleta);
        }
    };
    let thread = std::thread::Builder::new().name(crate::cerebro::THREADS.into());
    thread.spawn(conferir).unwrap().join().unwrap();
}
