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

/// O pedido marcado agora, por todos os caminhos.
fn registrar_por_todos(canal: &CanalDaPessoa) {
    registrar_com(canal, canal.marcar());
}

fn registrar_com(canal: &CanalDaPessoa, marca: Marca) {
    let id = canal.registrar(marca, Meio::Voz, "girassol".into(), dados());
    canal.corrigir(id, marca, Meio::Texto, "girassol".into(), dados());
    canal
        .canal_de_fora()
        .registrar(marca, "girassol".into(), dados());
    canal.avaliar(id, Avaliacao::Boa);
    canal.indicar_trabalho(id, "girassol".into());
}

fn em_dias(canal: &CanalDaPessoa, dias: u32) -> Id {
    let quando = SystemTime::now() - Duration::from_secs(24 * 60 * 60) * dias;
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        format!("há {dias} dias"),
        Dados { quando, ..dados() },
    )
}

#[test]
fn nada_entra_antes_da_resposta_nem_o_que_foi_pedido_antes() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir_sem_resposta();
    let antes = canal.marcar();
    registrar_com(&canal, antes);
    let lido = canal.ler().unwrap();
    assert!(!lido.ajustes.respondeu && !lido.ajustes.pausado);
    assert!(lido.interacoes.is_empty() && lido.totais.is_empty());
    // Retomar não responde pela pessoa.
    canal.retomar().unwrap();
    registrar_por_todos(&canal);
    drop(canal);

    let canal = pasta.abrir_sem_resposta();
    registrar_por_todos(&canal);
    assert!(!canal.ajustes().unwrap().respondeu);
    assert!(!pasta.contem("girassol"));
    let antes_da_resposta = canal.marcar();
    canal.responder(true).unwrap();
    // As tarefas que começaram antes da resposta e só acabaram agora.
    registrar_com(&canal, antes);
    registrar_com(&canal, antes_da_resposta);
    assert!(pedidos(&canal).is_empty());
    canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois"]);
    assert_eq!(canal.falhas(), 0);
    drop(canal);

    let canal = pasta.abrir_sem_resposta();
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.respondeu && !ajustes.pausado);
    canal.registrar(canal.marcar(), Meio::Voz, "reaberto".into(), dados());
    assert_eq!(pedidos(&canal), ["reaberto", "depois"]);
}

#[test]
fn a_hora_do_computador_nao_decide_o_que_entra() {
    let hora = Duration::from_secs(60 * 60);
    let em = |quando| Dados { quando, ..dados() };
    let pasta = Pasta::nova();
    let canal = pasta.abrir_sem_resposta();
    let antes = canal.marcar();
    canal.responder(true).unwrap();
    // O relógio estava adiantado no pedido de antes, e atrasado no de depois.
    canal.registrar(
        antes,
        Meio::Voz,
        "antes".into(),
        em(SystemTime::now() + hora),
    );
    canal.registrar(
        canal.marcar(),
        Meio::Voz,
        "depois".into(),
        em(SystemTime::now() - hora),
    );
    assert_eq!(pedidos(&canal), ["depois"]);
}

#[test]
fn o_nao_vale_como_pausa_e_da_para_voltar_atras() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir_sem_resposta();
    canal.responder(false).unwrap();
    registrar_por_todos(&canal);
    drop(canal);

    let canal = pasta.abrir_sem_resposta();
    let ajustes = canal.ajustes().unwrap();
    assert!(ajustes.respondeu && ajustes.pausado && !ajustes.pausa_so_ate_fechar);
    registrar_por_todos(&canal);
    assert!(pedidos(&canal).is_empty());
    canal.retomar().unwrap();
    canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois"]);
}

#[test]
fn resposta_que_nao_grava_e_erro_e_nada_entra() {
    for guardar in [true, false] {
        let pasta = Pasta::nova();
        let canal = pasta.abrir_sem_resposta();
        travar(&canal, true);
        assert!(matches!(canal.responder(guardar), Err(Erro::Banco(_))));
        let ajustes = canal.ajustes().unwrap();
        assert!(!ajustes.respondeu && !ajustes.pausa_so_ate_fechar);
        travar(&canal, false);
        registrar_por_todos(&canal);
        assert!(pedidos(&canal).is_empty());
        canal.responder(true).unwrap();
        canal.registrar(canal.marcar(), Meio::Voz, "depois".into(), dados());
        assert_eq!(pedidos(&canal), ["depois"]);
    }
}

/// Um registro da versão 3, em pausa, com outro prazo, um pedido vencido, um novo e um total.
fn da_terceira_versao() -> Pasta {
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
                (unixepoch() * 1000, 'voz', 'nova', '[]', 1, 'concluido', 10, 0);
             INSERT INTO totais VALUES ('2025-03', 'voz', 'concluido', 4, 9, 100, 11, 0);
             UPDATE ajustes SET pausado = 1, prazo_em_dias = 365;",
        )
        .unwrap();
    drop(antigo);
    pasta
}

#[test]
fn registro_de_versao_anterior_espera_a_resposta_e_nao_perde_nada() {
    let pasta = da_terceira_versao();
    for _ in 0..2 {
        let canal = pasta.abrir_sem_resposta();
        let lido = canal.ler().unwrap();
        assert!(!lido.ajustes.respondeu && lido.ajustes.pausado);
        assert_eq!((lido.ajustes.prazo_em_dias, lido.totais.len()), (365, 1));
        assert_eq!(pedidos(&canal), ["nova", "vencida"]);
        canal.registrar(canal.marcar(), Meio::Voz, "x".into(), dados());
        assert_eq!(pedidos(&canal), ["nova", "vencida"]);
    }
    let canal = pasta.abrir_sem_resposta();
    canal.responder(false).unwrap();
    // Respondida, a pergunta não segura mais o prazo.
    let lido = canal.ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.totais.len()), (1, 2));
    assert_eq!(lido.ajustes.prazo_em_dias, 365);
}

#[test]
fn antes_da_resposta_so_some_o_que_a_pessoa_manda() {
    let canal_de = |pasta: &Pasta| {
        let canal = pasta.abrir_sem_resposta();
        let ids: Vec<_> = canal.listar().unwrap().iter().map(|i| i.id).collect();
        (canal, ids)
    };
    let pasta = da_terceira_versao();
    let (canal, ids) = canal_de(&pasta);
    // O prazo novo vence o que ela viu que vencia.
    canal.definir_prazo(30, vec![ids[1]], 0).unwrap();
    let lido = canal.ler().unwrap();
    assert_eq!((lido.interacoes.len(), lido.totais.len()), (1, 2));
    assert_eq!(
        (lido.ajustes.prazo_em_dias, lido.ajustes.respondeu),
        (30, false)
    );

    let pasta = da_terceira_versao();
    let (canal, ids) = canal_de(&pasta);
    assert!(canal.apagar(ids[1]).unwrap());
    assert_eq!(pedidos(&canal), ["nova"]);
    canal.apagar_tudo(vec![ids[0]]).unwrap();
    let lido = canal.ler().unwrap();
    assert!(lido.interacoes.is_empty() && lido.totais.is_empty() && !lido.ajustes.respondeu);
}

#[test]
fn apagar_tudo_recusa_se_a_pessoa_nao_viu_os_mesmos_pedidos() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let [a, b] = [1, 2].map(|dias| em_dias(&canal, dias));
    em_dias(&canal, 91);
    for vistas in [
        vec![],
        vec![a],
        vec![a, a],
        vec![a, Id(99)],
        vec![a, b, Id(99)],
    ] {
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
        assert!(matches!(
            canal.definir_prazo(30, vistas, 0),
            Err(Erro::Mudou)
        ));
    }
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
    assert_eq!(canal.listar().unwrap().len(), 3);
    // A ordem em que a janela manda não conta.
    canal.definir_prazo(30, vec![b, a], 0).unwrap();
    assert_eq!(pedidos(&canal), ["há 1 dias"]);
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 30);
    canal.definir_prazo(60, vec![], 0).unwrap();
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 60);
}

#[test]
fn o_prazo_novo_nao_leva_o_que_ainda_ia_vencer() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let quase = Duration::from_secs(30 * 24 * 60 * 60 - 30 * 60);
    let dados = Dados {
        quando: SystemTime::now() - quase,
        ..dados()
    };
    canal.registrar(canal.marcar(), Meio::Voz, "faltam 30 minutos".into(), dados);
    canal.definir_prazo(30, vec![], 0).unwrap();
    assert_eq!(pedidos(&canal), ["faltam 30 minutos"]);
}
