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
