use std::time::{Duration, Instant, SystemTime};

use rusqlite::Connection;

use super::registro::{Pasta, dados, encher, pedidos};
use crate::banco::migrar;
use crate::canal::INTERVALO;
use crate::*;

const DIA: Duration = Duration::from_secs(24 * 60 * 60);

fn dados_de(dias: u32) -> Dados {
    Dados {
        quando: SystemTime::now() - DIA * dias,
        ..dados()
    }
}

#[test]
fn pausa_vale_em_todos_os_caminhos_e_depois_de_reabrir() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let id = canal.registrar(Meio::Voz, "antes".into(), dados());
    canal.pausar().unwrap();
    drop(canal);

    let canal = pasta.abrir();
    assert!(canal.ajustes().unwrap().pausado);
    let feito_na_pausa = dados();
    canal.registrar(Meio::Voz, "voz".into(), dados());
    canal.registrar(Meio::Texto, "texto".into(), dados());
    canal.corrigir(id, Meio::Voz, "correção".into(), dados());
    canal.canal_de_fora().registrar("de fora".into(), dados());
    canal.avaliar(id, Avaliacao::Ruim);
    canal.indicar_trabalho(id, "Projeto".into());
    canal.retomar().unwrap();
    assert!(!canal.ajustes().unwrap().pausado);
    // Pedido feito na pausa que só terminou depois dela.
    canal.registrar(Meio::Voz, "começou na pausa".into(), feito_na_pausa);

    let lista = canal.listar().unwrap();
    assert_eq!(lista.len(), 1);
    assert_eq!(lista[0].pedido, "antes");
    assert_eq!(lista[0].avaliacao, None);
    assert_eq!(lista[0].trabalho, None);
    canal.registrar(Meio::Voz, "depois".into(), dados());
    assert_eq!(pedidos(&canal), ["depois", "antes"]);
    assert_eq!(canal.falhas(), 0);
}

#[test]
fn em_pausa_ainda_da_para_apagar_e_exportar() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let id = canal.registrar(Meio::Voz, "girassol".into(), dados());
    canal.pausar().unwrap();
    assert!(canal.exportar().unwrap().contains("girassol"));
    assert!(canal.apagar(id).unwrap());
    canal.apagar_tudo().unwrap();
    assert!(canal.ajustes().unwrap().pausado);
}

#[test]
fn apagar_tudo_leva_os_totais_e_mantem_os_ajustes() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.definir_prazo(30).unwrap();
    encher(&canal, &dados());
    canal.registrar(Meio::Voz, "velha".into(), dados_de(31));
    assert_eq!(canal.totais().unwrap().len(), 1);
    canal.apagar_tudo().unwrap();
    assert!(canal.listar().unwrap().is_empty());
    assert!(canal.totais().unwrap().is_empty());
    assert!(!pasta.contem("girassol"));
    assert!(!pasta.contem("com.exemplo"));
    let ajustes = canal.ajustes().unwrap();
    assert_eq!((ajustes.pausado, ajustes.prazo_em_dias), (false, 30));
}

#[test]
fn vencida_vira_so_numero_no_mes() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
    canal.registrar(Meio::Voz, "dentro do prazo".into(), dados_de(89));
    // Dia 10 de março de 2025, ao meio-dia, em UTC.
    let quando = SystemTime::UNIX_EPOCH + Duration::from_secs(1_741_608_000);
    let registrar = |passos, custo_em_microdolares| {
        let dados = Dados {
            quando,
            passos,
            custo_em_microdolares,
            ..dados()
        };
        canal.registrar(Meio::Voz, "girassol".into(), dados);
        canal.totais().unwrap()
    };
    let primeiro = registrar(1, None);
    assert_eq!(primeiro.len(), 1);
    assert_eq!(primeiro[0].custo_em_microdolares, None);
    registrar(2, Some(5));
    registrar(4, None);
    let depois = registrar(8, Some(6));
    let esperado = Total {
        mes: "2025-03".into(),
        origem: Origem::Voz,
        resultado: Resultado::Concluido,
        quantidade: 4,
        passos: 15,
        duracao_em_ms: 6000,
        custo_em_microdolares: Some(11),
    };
    assert_eq!(depois, [esperado]);
    assert_eq!(pedidos(&canal), ["dentro do prazo"]);
    assert!(!pasta.contem("girassol"));
}

#[test]
fn totais_separam_mes_origem_e_resultado() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.definir_prazo(u16::MAX).unwrap();
    let marco = SystemTime::UNIX_EPOCH + Duration::from_secs(1_741_608_000);
    let em = |quando, resultado| Dados {
        quando,
        resultado,
        ..dados()
    };
    canal.registrar(Meio::Voz, "a".into(), em(marco, Resultado::Concluido));
    canal.registrar(Meio::Voz, "b".into(), em(marco, Resultado::Concluido));
    canal.registrar(Meio::Voz, "c".into(), em(marco, Resultado::Travou));
    canal.registrar(Meio::Texto, "d".into(), em(marco, Resultado::Concluido));
    let abril = marco + DIA * 31;
    canal.registrar(Meio::Voz, "e".into(), em(abril, Resultado::Concluido));
    assert_eq!(canal.listar().unwrap().len(), 5);
    canal.definir_prazo(90).unwrap();
    let totais = canal.totais().unwrap();
    assert_eq!(totais[0].mes, "2025-04", "o mês mais novo vem primeiro");
    let mut grupos: Vec<_> = totais
        .iter()
        .map(|t| (t.mes.as_str(), t.origem, t.resultado, t.quantidade))
        .collect();
    grupos.sort_by_key(|(mes, origem, _, quantidade)| (*mes, *origem as u8, -quantidade));
    assert_eq!(
        grupos,
        [
            ("2025-03", Origem::Voz, Resultado::Concluido, 2),
            ("2025-03", Origem::Voz, Resultado::Travou, 1),
            ("2025-03", Origem::Texto, Resultado::Concluido, 1),
            ("2025-04", Origem::Voz, Resultado::Concluido, 1),
        ]
    );
}

#[test]
fn vence_ao_abrir_e_ao_encurtar_o_prazo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    encher(&canal, &dados_de(11));
    let id = canal.registrar(Meio::Voz, "corrigida".into(), dados_de(11));
    canal.corrigir(id, Meio::Voz, "correção".into(), dados_de(2));
    assert_eq!(canal.listar().unwrap().len(), 122);
    canal.definir_prazo(10).unwrap();
    assert!(!pasta.contem("girassol"));
    assert!(!pasta.contem("Margarida"));
    let lista = canal.listar().unwrap();
    assert_eq!(lista.len(), 1);
    assert_eq!(lista[0].corrige, None);
    drop(canal);

    let direto = Connection::open(pasta.arquivo()).unwrap();
    direto
        .execute("UPDATE interacoes SET quando = 0", [])
        .unwrap();
    drop(direto);
    let _canal = pasta.abrir();
    assert!(!pasta.contem("correção"));
}

#[test]
fn vence_com_o_app_parado() {
    assert!(INTERVALO <= Duration::from_secs(60 * 60));
    let pasta = Pasta::nova();
    let canal = CanalDaPessoa::abrir_com(&pasta.0, Duration::from_millis(20)).unwrap();
    let quase = Dados {
        quando: SystemTime::now() - DIA * 90 + Duration::from_millis(500),
        ..dados()
    };
    canal.registrar(Meio::Voz, "girassol".into(), quase);
    assert_eq!(pedidos(&canal), ["girassol"]);
    let limite = Instant::now() + Duration::from_secs(20);
    while pasta.contem("girassol") {
        assert!(Instant::now() < limite, "não venceu sozinha");
        std::thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn exporta_em_json_sem_perder_campo() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(Meio::Voz, "velha".into(), dados_de(91));
    let id = canal.registrar(Meio::Voz, "abre a agenda".into(), dados());
    let json: serde_json::Value = serde_json::from_str(&canal.exportar().unwrap()).unwrap();
    let lida = &json["interacoes"][0];
    assert_eq!(lida["id"], id.0);
    assert_eq!(lida["origem"], "voz");
    assert_eq!(lida["pedido"], "abre a agenda");
    assert_eq!(lida["apps"][0], "com.exemplo.Agenda");
    assert_eq!(lida["resultado"], "concluido");
    assert_eq!(lida["duracao_em_ms"], 1500);
    assert!(lida["quando_em_ms"].as_i64().unwrap() > 1_700_000_000_000);
    assert_eq!(json["totais"][0]["quantidade"], 1);
}

#[test]
fn sem_conseguir_gravar_vale_a_pausa() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let travar = |valor: bool| {
        let feito = canal
            .porta
            .pedir(move |banco| Ok(banco.conexao.pragma_update(None, "query_only", valor)?));
        feito.unwrap();
    };
    travar(true);
    assert!(matches!(canal.pausar(), Err(Erro::Banco(_))));
    assert!(canal.ajustes().unwrap().pausado);
    assert!(canal.retomar().is_err());
    assert!(canal.ajustes().unwrap().pausado);
    // O prazo também não pôde ser aplicado, e isso aparece.
    assert!(canal.falhas() > 0);
    travar(false);
    let antes = canal.falhas();
    canal.registrar(Meio::Voz, "em pausa".into(), dados());
    canal.retomar().unwrap();
    assert!(pedidos(&canal).is_empty());
    assert_eq!(canal.falhas(), antes);
}

#[test]
fn banco_da_primeira_versao_ganha_pausa_e_prazo() {
    let pasta = Pasta::nova();
    let mut antigo = Connection::open(pasta.arquivo()).unwrap();
    migrar(&mut antigo, &[include_str!("../esquema_1.sql")]).unwrap();
    antigo
        .execute_batch(
            "INSERT INTO interacoes (quando, origem, pedido, apps, passos, resultado,
                duracao_em_ms, leu_de_fora)
             VALUES (unixepoch() * 1000, 'voz', 'abre a agenda', '[]', 1, 'concluido', 10, 0)",
        )
        .unwrap();
    drop(antigo);
    let canal = pasta.abrir();
    assert_eq!(pedidos(&canal), ["abre a agenda"]);
    let ajustes = canal.ajustes().unwrap();
    assert_eq!((ajustes.pausado, ajustes.prazo_em_dias), (false, 90));
}

/// Prende uma interação por uma regra que só é conferida no COMMIT.
fn prender(canal: &CanalDaPessoa) {
    let sql = "CREATE TABLE preso (
            id INTEGER REFERENCES interacoes (id) DEFERRABLE INITIALLY DEFERRED);
        INSERT INTO preso SELECT id FROM interacoes;";
    let feito = canal
        .porta
        .pedir(move |banco| Ok(banco.conexao.execute_batch(sql)?));
    feito.unwrap();
}

#[test]
fn commit_recusado_ao_apagar_tudo_e_erro_e_nao_apaga() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(Meio::Voz, "velha".into(), dados_de(91));
    canal.registrar(Meio::Voz, "nova".into(), dados());
    prender(&canal);
    assert!(matches!(canal.apagar_tudo(), Err(Erro::Banco(_))));
    assert_eq!(pedidos(&canal), ["nova"]);
    assert_eq!(canal.totais().unwrap().len(), 1);
}

#[test]
fn commit_recusado_ao_vencer_nao_conta_nem_apaga() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(Meio::Voz, "nova".into(), dados_de(10));
    prender(&canal);
    assert!(matches!(canal.definir_prazo(5), Err(Erro::Banco(_))));
    assert!(canal.totais().unwrap().is_empty());
    assert_eq!(pedidos(&canal), ["nova"]);
    assert!(canal.falhas() > 0);
}

#[test]
fn total_que_nao_da_para_ler_e_erro_na_lista_e_na_exportacao() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(Meio::Voz, "velha".into(), dados_de(91));
    assert_eq!(canal.totais().unwrap().len(), 1);
    drop(canal);
    let direto = Connection::open(pasta.arquivo()).unwrap();
    let sql = "UPDATE totais SET resultado = 'outro'";
    direto.execute(sql, []).unwrap();
    drop(direto);
    let canal = pasta.abrir();
    assert!(canal.totais().is_err());
    assert!(canal.exportar().is_err());
}

#[test]
fn prazo_que_nao_grava_e_erro() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    let rodar = |sql: &'static str| {
        let feito = canal
            .porta
            .pedir(move |banco| Ok(banco.conexao.execute_batch(sql)?));
        feito.unwrap();
    };
    rodar("CREATE TEMP TRIGGER u BEFORE UPDATE ON ajustes BEGIN SELECT RAISE(ABORT, 'u'); END;");
    assert!(matches!(canal.definir_prazo(5), Err(Erro::Banco(_))));
    assert_eq!(canal.ajustes().unwrap().prazo_em_dias, 90);
}

#[test]
fn sem_somar_nos_totais_nao_apaga() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(Meio::Voz, "x".into(), dados_de(10));
    let feito = canal.porta.pedir(|banco| {
        let sql = "CREATE TEMP TRIGGER i BEFORE INSERT ON totais
            BEGIN SELECT RAISE(ABORT, 'i'); END;";
        Ok(banco.conexao.execute_batch(sql)?)
    });
    feito.unwrap();
    assert!(matches!(canal.definir_prazo(5), Err(Erro::Banco(_))));
    assert_eq!(pedidos(&canal), ["x"]);
}

#[test]
fn sem_apagar_nao_soma_nos_totais() {
    let pasta = Pasta::nova();
    let canal = pasta.abrir();
    canal.registrar(Meio::Voz, "x".into(), dados_de(10));
    let feito = canal.porta.pedir(|banco| {
        let sql = "CREATE TEMP TRIGGER d BEFORE DELETE ON interacoes
            BEGIN SELECT RAISE(ABORT, 'd'); END;";
        Ok(banco.conexao.execute_batch(sql)?)
    });
    feito.unwrap();
    assert!(matches!(canal.definir_prazo(5), Err(Erro::Banco(_))));
    assert!(canal.totais().unwrap().is_empty());
}
