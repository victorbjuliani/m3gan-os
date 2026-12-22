use std::time::{Duration, SystemTime};

use rusqlite::Connection;
use rusqlite::types::{FromSql, ToSql};
use serde::Serialize;
use serde_json::json;

use crate::dados::{desde_1970, em_ms};
use crate::*;

#[test]
fn app_e_identificador_e_nao_titulo_de_janela() {
    let no_limite = format!("com.{}", "a".repeat(96));
    for certo in [
        "com.microsoft.Outlook",
        "br.com.exemplo-1.App_2",
        "exemplo.App",
        "com.apple.iWork.Pages",
        &no_limite,
    ] {
        let app = App::novo(certo).expect(certo);
        assert_eq!(serde_json::from_value::<App>(json!(certo)).unwrap(), app);
    }
    let longo = format!("{no_limite}a");
    for errado in [
        "",
        "Outlook",
        "Proposta final.docx - Word",
        "ana@exemplo.com",
        "com.exemplo.",
        "com..exemplo",
        "com.exemplo\nassunto",
        "com.açaí",
        "Contrato-Ana.docx",
        "relatorio.final.pdf",
        "FOTO.JPG",
        "Contrato.pages",
        &longo,
    ] {
        assert!(App::novo(errado).is_none(), "{errado}");
        assert!(
            serde_json::from_value::<App>(json!(errado)).is_err(),
            "{errado}"
        );
    }
}

#[test]
fn nome_de_documento_nao_e_app() {
    let extensoes = "csv doc docm docx dotx eml epub gif heic htm html jpeg jpg json key md mov \
        mp4 msg numbers odp ods odt pages pdf png pps ppsx ppt pptm pptx rtf tif tiff txt xls \
        xlsb xlsm xlsx xml zip";
    for extensao in extensoes.split_whitespace() {
        let nome = format!("Contrato-Ana.{extensao}");
        assert!(App::novo(&nome).is_none(), "{nome}");
        assert!(App::novo(&nome.to_uppercase()).is_none(), "{nome}");
    }
}

/// O nome é o mesmo no banco e no JSON, e volta para o mesmo valor.
fn confere<T: Copy + ToSql + FromSql + Serialize + PartialEq + std::fmt::Debug>(
    casos: &[(T, &str)],
) {
    let conexao = Connection::open_in_memory().unwrap();
    for &(valor, nome) in casos {
        let ler = |linha: &rusqlite::Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        let (texto, volta): (String, T) = conexao.query_row("SELECT ?1, ?1", [valor], ler).unwrap();
        assert_eq!((texto.as_str(), volta), (nome, valor));
        assert_eq!(serde_json::to_value(valor).unwrap(), nome);
    }
    let desconhecido = conexao.query_row("SELECT 'outro'", [], |linha| linha.get::<_, T>(0));
    assert!(desconhecido.is_err());
}

#[test]
fn cada_valor_tem_um_nome_fixo() {
    confere(&[
        (Origem::Voz, "voz"),
        (Origem::Texto, "texto"),
        (Origem::OutroPrograma, "outro_programa"),
    ]);
    confere(&[
        (Resultado::Concluido, "concluido"),
        (Resultado::SemConfirmacao, "sem_confirmacao"),
        (Resultado::Parado, "parado"),
        (Resultado::Recusado, "recusado"),
        (Resultado::Travou, "travou"),
    ]);
    confere(&[(Avaliacao::Boa, "boa"), (Avaliacao::Ruim, "ruim")]);
}

#[test]
fn o_meio_do_pedido_vira_a_origem() {
    assert_eq!(Origem::from(Meio::Voz), Origem::Voz);
    assert_eq!(Origem::from(Meio::Texto), Origem::Texto);
}

#[test]
fn interacao_vira_json_com_todos_os_campos() {
    let interacao = Interacao {
        id: Id(7),
        origem: Origem::Voz,
        pedido: "abre a agenda".into(),
        dados: Dados {
            quando: SystemTime::UNIX_EPOCH + Duration::from_millis(1_234),
            apps: vec![App::novo("com.exemplo.Agenda").unwrap()],
            passos: 3,
            resultado: Resultado::Concluido,
            duracao: Duration::from_millis(1_500),
            custo_em_microdolares: None,
            leu_de_fora: true,
        },
        corrige: Some(Id(5)),
        avaliacao: Some(Avaliacao::Boa),
        trabalho: Some("Projeto Girassol".into()),
    };
    let esperado = json!({
        "id": 7,
        "origem": "voz",
        "pedido": "abre a agenda",
        "quando_em_ms": 1_234,
        "apps": ["com.exemplo.Agenda"],
        "passos": 3,
        "resultado": "concluido",
        "duracao_em_ms": 1_500,
        "custo_em_microdolares": null,
        "leu_de_fora": true,
        "corrige": 5,
        "avaliacao": "boa",
        "trabalho": "Projeto Girassol",
    });
    assert_eq!(serde_json::to_value(interacao).unwrap(), esperado);
}

#[test]
fn horario_e_tempo_fora_da_faixa_nao_estouram() {
    let antes_de_1970 = SystemTime::UNIX_EPOCH - Duration::from_secs(1);
    assert_eq!(desde_1970(antes_de_1970), 0);
    assert_eq!(em_ms(Duration::MAX), i64::MAX);
}

/// Se `Interacao` ganhar `Debug`, os dois `impl` servem e isto deixa de compilar.
#[test]
fn interacao_nao_tem_debug() {
    trait Serve<T> {
        fn serve() {}
    }
    struct ComDebug;
    impl<T> Serve<()> for T {}
    impl<T: std::fmt::Debug> Serve<ComDebug> for T {}
    <Interacao as Serve<_>>::serve();
}
