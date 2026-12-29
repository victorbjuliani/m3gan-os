//! O que o registro guarda. Os tipos com texto da pessoa não têm `Debug`, para o texto não
//! ir parar num log.

use std::time::{Duration, SystemTime};

use rusqlite::types::{Assign, FromSql, FromSqlError, FromSqlResult, ToSql, ValueRef};
use serde::{Deserialize, Serialize, Serializer};

/// Enum gravado e exportado pelo nome.
macro_rules! nomes {
    ($(#[$doc:meta])* $tipo:ident { $($variante:ident = $nome:literal),+ $(,)? }) => {
        $(#[$doc])*
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
        pub enum $tipo {
            $(#[serde(rename = $nome)] $variante),+
        }

        impl ToSql for $tipo {
            fn to_sql(&self, saida: Assign<'_>) -> rusqlite::Result<()> {
                match self { $(Self::$variante => $nome),+ }.to_sql(saida)
            }
        }

        impl FromSql for $tipo {
            fn column_result(valor: ValueRef<'_>) -> FromSqlResult<Self> {
                match valor.as_str()? {
                    $($nome => Ok(Self::$variante),)+
                    _ => Err(FromSqlError::InvalidType),
                }
            }
        }
    };
}

nomes!(Origem {
    Voz = "voz",
    Texto = "texto",
    OutroPrograma = "outro_programa",
});

nomes!(Resultado {
    Concluido = "concluido",
    SemConfirmacao = "sem_confirmacao",
    Parado = "parado",
    Recusado = "recusado",
    Travou = "travou",
});

nomes!(Avaliacao {
    Boa = "boa",
    Ruim = "ruim",
});

/// Como a pessoa fez o pedido.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Meio {
    Voz,
    Texto,
}

impl From<Meio> for Origem {
    fn from(meio: Meio) -> Self {
        match meio {
            Meio::Voz => Self::Voz,
            Meio::Texto => Self::Texto,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
pub struct Id(pub i64);

/// O momento em que a pessoa fez um pedido, sem depender do relógio. Se ela responder, pausar ou
/// retomar depois disso, ou se o registro for aberto de novo, o pedido fica de fora.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Marca(pub(crate) u64);

/// Identificador que o sistema informa para um app, como `com.microsoft.Outlook`. Nome de
/// arquivo e título de janela, que podem trazer texto da tela, não passam.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(try_from = "String")]
pub struct App(String);

const EXTENSOES: &[&str] = &[
    "csv", "doc", "docm", "docx", "dotx", "eml", "epub", "gif", "heic", "htm", "html", "jpeg",
    "jpg", "json", "key", "md", "mov", "mp4", "msg", "numbers", "odp", "ods", "odt", "pages",
    "pdf", "png", "pps", "ppsx", "ppt", "pptm", "pptx", "rtf", "tif", "tiff", "txt", "xls", "xlsb",
    "xlsm", "xlsx", "xml", "zip",
];

impl App {
    pub fn novo(identificador: &str) -> Option<Self> {
        let parte_valida = |parte: &str| {
            !parte.is_empty()
                && parte
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"-_".contains(&b))
        };
        // "com.apple.iWork.Pages" é um app, e "Contrato.pages", um documento.
        let documento = !identificador.starts_with("com.apple.")
            && EXTENSOES.iter().any(|extensao| {
                let fim = identificador.rsplit('.').next();
                fim.is_some_and(|fim| fim.eq_ignore_ascii_case(extensao))
            });
        let valido = identificador.len() <= 100
            && identificador.contains('.')
            && identificador.split('.').all(parte_valida)
            && !documento;
        valido.then(|| Self(identificador.into()))
    }

    pub fn identificador(&self) -> &str {
        &self.0
    }
}

impl TryFrom<String> for App {
    type Error = &'static str;

    fn try_from(identificador: String) -> Result<Self, Self::Error> {
        Self::novo(&identificador).ok_or("não é identificador de app")
    }
}

/// Como a tarefa correu. Nenhum campo aceita texto livre.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct Dados {
    /// Quando a pessoa fez o pedido, e não quando a tarefa acabou.
    #[serde(rename = "quando_em_ms", serialize_with = "exportar_instante")]
    pub quando: SystemTime,
    pub apps: Vec<App>,
    pub passos: u32,
    pub resultado: Resultado,
    #[serde(rename = "duracao_em_ms", serialize_with = "exportar_duracao")]
    pub duracao: Duration,
    /// Vazio quando não se sabe. Comando sem modelo custa zero.
    pub custo_em_microdolares: Option<u32>,
    /// A tarefa leu conteúdo de fora, como e-mail ou página.
    pub leu_de_fora: bool,
}

#[derive(Clone, PartialEq, Eq, Serialize)]
pub struct Interacao {
    pub id: Id,
    pub origem: Origem,
    pub pedido: String,
    #[serde(flatten)]
    pub dados: Dados,
    pub corrige: Option<Id>,
    pub avaliacao: Option<Avaliacao>,
    pub trabalho: Option<String>,
}

/// Soma das interações vencidas de um mês, com a mesma origem e o mesmo resultado.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct Total {
    /// `AAAA-MM`, na hora local do computador quando a interação venceu.
    pub mes: String,
    pub origem: Origem,
    pub resultado: Resultado,
    pub quantidade: i64,
    pub passos: i64,
    pub duracao_em_ms: i64,
    /// Soma dos custos conhecidos. Vazio se nenhum era.
    pub custo_em_microdolares: Option<i64>,
    /// Quantas estavam sem custo conhecido. Vazio num total antigo, de quando isso não era
    /// contado.
    pub sem_custo: Option<i64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub struct Ajustes {
    pub pausado: bool,
    /// A pausa não pôde ser gravada: ao reabrir o app, o registro volta a guardar. Falso até a
    /// pessoa responder.
    pub pausa_so_ate_fechar: bool,
    pub prazo_em_dias: u16,
    /// Falso até a pessoa dizer se o registro pode guardar.
    pub respondeu: bool,
}

/// O que ainda se sabe de um registro que não se lê inteiro, por dano no arquivo.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Estrago {
    /// Vazio se a lista não se lê.
    pub ids: Option<Vec<Id>>,
    /// Verdadeiro também quando não dá para saber.
    pub tem_totais: bool,
    pub pausado: bool,
    pub respondeu: bool,
    /// Vazio se o prazo que a pessoa escolheu não se lê mais.
    pub prazo_em_dias: Option<u16>,
}

/// Tudo o que está guardado, lido de uma vez.
#[derive(Clone, PartialEq, Eq, Serialize)]
pub struct Registro {
    /// Da mais nova para a mais antiga.
    pub interacoes: Vec<Interacao>,
    /// O que sobrou das interações vencidas, por mês, origem e resultado.
    pub totais: Vec<Total>,
    pub ajustes: Ajustes,
    /// Quando foi achado cada pedido ou total do arquivo que não deu para ler. Ficam guardados à parte
    /// e somem quando passa o prazo desde esse dia, ou com [`crate::CanalDaPessoa::apagar_tudo`]. Na
    /// cópia exportada, vai só quantos são.
    #[serde(serialize_with = "exportar_quantos")]
    pub ilegiveis: Vec<SystemTime>,
}

pub(crate) fn em_ms(duracao: Duration) -> i64 {
    duracao.as_millis().try_into().unwrap_or(i64::MAX)
}

pub(crate) fn desde_1970(instante: SystemTime) -> i64 {
    em_ms(
        instante
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap_or_default(),
    )
}

fn exportar_instante<S: Serializer>(instante: &SystemTime, saida: S) -> Result<S::Ok, S::Error> {
    saida.serialize_i64(desde_1970(*instante))
}

fn exportar_quantos<S: Serializer>(ilegiveis: &[SystemTime], saida: S) -> Result<S::Ok, S::Error> {
    ilegiveis.len().serialize(saida)
}

fn exportar_duracao<S: Serializer>(duracao: &Duration, saida: S) -> Result<S::Ok, S::Error> {
    saida.serialize_i64(em_ms(*duracao))
}
