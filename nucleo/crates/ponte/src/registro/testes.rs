use std::time::Duration;

use interacoes::Interacao;

use super::*;
use crate::uso::{DesfechoDaChamada, PapelDaChamada};

#[test]
fn o_custo_soma_as_chamadas_e_fica_vazio_se_uma_nao_disse() {
    for (custos, esperado) in [
        (vec![], Some(0)),
        (vec![Some(0)], Some(0)),
        (vec![Some(1)], Some(1)),
        (vec![Some(1000)], Some(1)),
        (vec![Some(600), Some(600)], Some(2)),
        (vec![Some(1000), None], None),
        (vec![Some(u64::from(u32::MAX) * 1000)], Some(u32::MAX)),
        (vec![Some(u64::from(u32::MAX) * 1000 + 1)], None),
    ] {
        let chamada = |custo: &Option<u64>| UsoDaChamada {
            papel: PapelDaChamada::Decisao,
            modelo: "m".into(),
            desfecho: DesfechoDaChamada::Concluida,
            entrada: None,
            cache_gravado: None,
            cache_lido: None,
            saida: None,
            ate_primeiro_texto: None,
            total: Duration::ZERO,
            custo: *custo,
        };
        let usos: Vec<_> = custos.iter().map(chamada).collect();
        assert_eq!(custo(&usos), esperado, "{custos:?}");
    }
}

#[tokio::test]
async fn pedido_anotado_antes_de_uma_pausa_ou_da_resposta_fica_de_fora() {
    let pasta = std::env::temp_dir().join(format!("ponte-marca-{}", std::process::id()));
    std::fs::create_dir(&pasta).unwrap();
    let registro = Registro::abrir(pasta.to_str().unwrap().into()).await;
    let registro = registro.unwrap();
    let de_fora = registro.de_fora().unwrap();
    let anotar = || {
        let quando = SystemTime::now();
        [
            registro.clone().anotar(Meio::Voz, quando).unwrap(),
            de_fora.anotar(quando).unwrap(),
        ]
    };
    let acabar = |anotacoes: [Arc<Anotacao>; 2], pedido: &str| {
        for uma in anotacoes {
            uma.comando(pedido.into(), None, true).unwrap();
        }
    };
    let antes_da_resposta = anotar();
    registro.0.responder(true).unwrap();
    let antes_da_pausa = anotar();
    registro.0.pausar().unwrap();
    let na_pausa = anotar();
    registro.0.retomar().unwrap();
    let depois = anotar();
    for anotacoes in [antes_da_resposta, antes_da_pausa, na_pausa] {
        acabar(anotacoes, "não");
    }
    acabar(depois, "sim");
    let lidos = registro.0.listar().unwrap();
    let pedidos: Vec<_> = lidos
        .iter()
        .map(|um: &Interacao| um.pedido.as_str())
        .collect();
    assert_eq!(pedidos, ["sim", "sim"]);
    drop(registro);
    let _ = std::fs::remove_dir_all(pasta);
}

async fn com_o_sim(nome: &str) -> (std::path::PathBuf, Arc<Registro>) {
    let pasta = std::env::temp_dir().join(format!("ponte-{nome}-{}", std::process::id()));
    std::fs::create_dir(&pasta).unwrap();
    let registro = Registro::abrir(pasta.to_str().unwrap().into()).await;
    let registro = registro.unwrap();
    registro.0.responder(true).unwrap();
    (pasta, registro)
}

#[tokio::test]
async fn esvaziar_espera_a_ordem_que_demora() {
    let (pasta, registro) = com_o_sim("demora").await;
    let lenta = registro.clone().mandar(|canal| {
        std::thread::sleep(Duration::from_millis(100));
        canal.pausar()
    });
    tokio::select! {
        biased;
        _ = lenta => panic!("esperou o disco"),
        _ = std::future::ready(()) => {}
    }
    let esvaziou = tokio::time::timeout(Duration::from_secs(60), registro.clone().esvaziar());
    esvaziou.await.unwrap().unwrap();
    assert!(registro.0.ajustes().unwrap().pausado);
    drop(registro);
    let _ = std::fs::remove_dir_all(pasta);
}

/// Quando a tarefa cancelada sai da conta, a gravação dela já está na fila.
#[tokio::test]
async fn a_conta_so_desce_depois_da_gravacao_na_fila() {
    let (pasta, registro) = com_o_sim("conta").await;
    for _ in 0..200 {
        let anotacao = registro.clone().anotar(Meio::Voz, SystemTime::now());
        let ficha = Ficha::nova(Some(anotacao.unwrap()), "desce".into());
        ficha.vai_acabar();
        let quantas = registro.1.0.subscribe();
        let outra = std::thread::spawn(move || ficha.acabar(Resultado::Parado));
        let limite = Instant::now() + Duration::from_secs(60);
        while *quantas.borrow() > 0 {
            assert!(Instant::now() < limite, "a conta não desceu");
            std::hint::spin_loop();
        }
        let ids: Vec<_> = registro
            .0
            .listar()
            .unwrap()
            .iter()
            .map(|um| um.id)
            .collect();
        assert_eq!(ids.len(), 1);
        outra.join().unwrap();
        registro.0.apagar_tudo(ids).unwrap();
    }
    drop(registro);
    let _ = std::fs::remove_dir_all(pasta);
}
