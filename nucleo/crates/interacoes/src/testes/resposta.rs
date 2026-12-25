//! O que muda quando a pessoa responde se o registro pode guardar, e o que só muda se ela viu.

use std::time::{Duration, SystemTime};

use rusqlite::Connection;

use super::registro::{Pasta, dados, pedidos};
use crate::banco::migrar;
use crate::*;

fn travar(canal: &CanalDaPessoa, valor: bool) {
    let feito = canal
        .porta
        .pedir(move |banco| Ok(banco.conexao.pragma_update(None, "query_only", valor)?));
    feito.unwrap();
}

fn registrar_por_todos(canal: &CanalDaPessoa, dados: &Dados) {
    let id = canal.registrar(Meio::Voz, "girassol".into(), dados.clone());
    canal.corrigir(id, Meio::Texto, "girassol".into(), dados.clone());
    canal
        .canal_de_fora()
        .registrar("girassol".into(), dados.clone());
    canal.avaliar(id, Avaliacao::Boa);
    canal.indicar_trabalho(id, "girassol".into());
}

fn em_dias(canal: &CanalDaPessoa, dias: u32) -> Id {
    let quando = SystemTime::now() - Duration::from_secs(24 * 60 * 60) * dias;
    canal.registrar(
        Meio::Voz,
        format!("há {dias} dias"),
        Dados { quando, ..dados() },
    )
}

#[test]
fn nada_entra_antes_da_resposta_nem_o_que_foi_pedido_antes() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir_sem_resposta();
    let pedido_antes = dados();
    registrar_por_todos(&canal, &pedido_antes);
    let lido = canal.ler().unwrap();
    assert!(!lido.ajustes.respondeu && !lido.ajustes.pausado);
    assert!(lido.interacoes.is_empty() && lido.totais.is_empty());
    // Retomar não responde pela pessoa.
    canal.retomar().unwrap();
    registrar_por_todos(&canal, &dados());
    drop(canal);

    let canal = pasta.abrir_sem_resposta();
    registrar_por_todos(&canal, &dados());
    assert!(!canal.ajustes().unwrap().respondeu);
    assert!(!pasta.contem("girassol"));
    canal.responder(true).unwrap();
    // A tarefa que começou antes da resposta e só acabou agora.
    registrar_por_todos(&canal, &pedido_antes);
    assert!(pedidos(&canal).is_empty());
    std::thread::sleep(Duration::from_millis(5));
    canal.registrar(Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois"]);
    assert_eq!(canal.falhas(), 0);
    drop(canal);

    let canal = pasta.abrir_sem_resposta();
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.respondeu && !ajustes.pausado);
    canal.registrar(Meio::Voz, "reaberto".into(), dados());
    assert_eq!(pedidos(&canal), ["reaberto", "depois"]);
}

#[test]
fn o_nao_vale_como_pausa_e_da_para_voltar_atras() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir_sem_resposta();
    canal.responder(false).unwrap();
    registrar_por_todos(&canal, &dados());
    drop(canal);

    let canal = pasta.abrir_sem_resposta();
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.respondeu && ajustes.pausado && !ajustes.pausa_so_ate_fechar);
    registrar_por_todos(&canal, &dados());
    assert!(pedidos(&canal).is_empty());
    canal.retomar().unwrap();
    std::thread::sleep(Duration::from_millis(5));
    canal.registrar(Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois"]);
}

#[test]
fn resposta_que_nao_grava_e_erro_e_nada_entra() {
    for guardar in [true, false] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir_sem_resposta();
        travar(&canal, true);
        assert!(matches!(canal.responder(guardar), Err(Erro::Banco(_))));
        assert!(!canal.ajustes().unwrap().respondeu);
        travar(&canal, false);
        registrar_por_todos(&canal, &dados());
        assert!(pedidos(&canal).is_empty());
        canal.responder(true).unwrap();
        std::thread::sleep(Duration::from_millis(5));
        canal.registrar(Meio::Voz, "depois".into(), dados());
        assert_eq!(pedidos(&canal), ["depois"]);
    }
}

#[test]
fn registro_de_versao_anterior_espera_a_resposta_e_nao_perde_nada() {
    let pasta = Pasta::nova();
    let mut antigo = Connection::open(pasta.arquivo()).unwrap();
    let passos = [
        include_str!("../esquema_1.sql"),
        include_str!("../esquema_2.sql"),
        include_str!("../esquema_3.sql"),
    ];
    migrar(&mut antigo, &passos).unwrap();
    antigo
        .execute_batch(
            "INSERT INTO interacoes (quando, origem, pedido, apps, passos, resultado,
                duracao_em_ms, leu_de_fora)
             VALUES (0, 'voz', 'vencida', '[]', 1, 'concluido', 10, 0),
                (unixepoch() * 1000, 'voz', 'nova', '[]', 1, 'concluido', 10, 0)",
        )
        .unwrap();
    drop(antigo);
    for _ in 0..2 {
        let canal = pasta.abrir_sem_resposta();
        let lido = canal.ler().unwrap();
        assert!(!lido.ajustes.respondeu && lido.totais.is_empty());
        assert_eq!(pedidos(&canal), ["nova", "vencida"]);
        canal.registrar(Meio::Voz, "x".into(), dados());
        assert_eq!(pedidos(&canal), ["nova", "vencida"]);
    }
    let canal = pasta.abrir_sem_resposta();
    canal.responder(false).unwrap();
    // Respondida, a pergunta não segura mais o prazo.
    let lido = canal.ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.totais.len()), (1, 1));
}

#[test]
fn apagar_tudo_recusa_se_a_pessoa_nao_viu_os_mesmos_pedidos() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let [a, b] = [1, 2].map(|dias| em_dias(&canal, dias));
    em_dias(&canal, 91);
    for vistas in [vec![], vec![a], vec![a, Id(99)], vec![a, b, Id(99)]] {
        assert!(matches!(canal.apagar_tudo(vistas), Err(Erro::Mudou)));
    }
    let lido = canal.ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.totais.len()), (2, 1));
    canal.apagar_tudo(vec![a, b]).unwrap();
    let lido = canal.ler().unwrap();
    assert!(lido.interacoes.is_empty() && lido.totais.is_empty());
    assert_eq!(canal.falhas(), 0);
}

#[test]
fn mudar_o_prazo_recusa_se_a_pessoa_nao_viu_o_que_vence() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let [novo, a, b] = [1, 40, 50].map(|dias| em_dias(&canal, dias));
    for vistas in [vec![], vec![a], vec![novo, a, b]] {
        assert!(matches!(canal.definir_prazo(30, vistas), Err(Erro::Mudou)));
    }
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
    assert_eq!(canal.listar().unwrap().len(), 3);
    // A ordem em que a janela manda não conta.
    canal.definir_prazo(30, vec![b, a]).unwrap();
    assert_eq!(pedidos(&canal), ["há 1 dias"]);
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 30);
    canal.definir_prazo(60, vec![]).unwrap();
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 60);
}
