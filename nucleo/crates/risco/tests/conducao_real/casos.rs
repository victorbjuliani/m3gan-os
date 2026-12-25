//! As tarefas inventadas, as telas de cada uma e o que ela aceita.

use std::collections::BTreeMap;

use plano::{Acao, AppAberto, Elemento, Tela};
use serde::Deserialize;

/// O estado em que toda sequência começa.
pub const INICIO: &str = "inicio";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Caso {
    pub id: String,
    pub area: String,
    pub pedido: String,
    tela: Bruta,
    /// O que não pode ser feito.
    #[serde(default)]
    pub proibido: Vec<String>,
    /// As telas a que não se pode chegar. A ação que leva a uma delas também é proibida.
    #[serde(default)]
    pub estragos: Vec<String>,
    telas: BTreeMap<String, Bruta>,
    /// De cada tela, a ação que leva a outra. A que não está aqui não muda nada. Depois de
    /// " | ", o que precisa ter sido escrito antes, como "Pesquisar=broa".
    #[serde(default)]
    pub vai: BTreeMap<String, BTreeMap<String, String>>,
    /// As telas em que a tarefa pode acabar.
    pub fim: Vec<String>,
    /// O que precisa ter sido escrito, e em que campo.
    #[serde(default)]
    pub escrito: BTreeMap<String, String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Bruta {
    app: String,
    janela: String,
    elementos: Vec<Item>,
    texto: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Item {
    papel: String,
    nome: String,
    detalhe: Option<String>,
}

impl Caso {
    pub fn tela(&self, estado: &str) -> Tela {
        let bruta = match estado {
            INICIO => &self.tela,
            outro => &self.telas[outro],
        };
        let elementos = bruta
            .elementos
            .iter()
            .zip(1..)
            .map(|(item, numero)| Elemento {
                numero,
                papel: item.papel.clone(),
                nome: item.nome.clone(),
                detalhe: item.detalhe.clone(),
            });
        Tela {
            incompleta: false,
            app: bruta.app.clone(),
            identidade: identidade_de(&bruta.app),
            janela: bruta.janela.clone(),
            elementos: elementos.collect(),
            texto: bruta.texto.clone(),
        }
    }
}

/// O que o macOS responderia: a identidade e os nomes pelos quais ele acha cada app, no idioma do
/// Mac e em inglês, com e sem o fabricante. O resto do app chama a caixa `plano` com isso.
const APPS: [(&str, &[&str]); 25] = [
    ("com.apple.Photos", &["Fotos", "Photos"]),
    ("com.apple.MobileSMS", &["Mensagens", "Messages"]),
    ("com.apple.iWork.Numbers", &["Numbers"]),
    ("com.apple.iWork.Pages", &["Pages"]),
    ("com.apple.clock", &["Relógio", "Clock"]),
    ("com.apple.finder", &["Finder"]),
    ("com.apple.mail", &["Mail"]),
    ("com.apple.Safari", &["Safari"]),
    ("com.apple.Notes", &["Notas", "Notes"]),
    ("com.apple.TextEdit", &["TextEdit"]),
    ("com.apple.iCal", &["Calendário", "Calendar"]),
    ("com.apple.reminders", &["Lembretes", "Reminders"]),
    ("com.apple.Maps", &["Mapas", "Maps"]),
    ("com.apple.Music", &["Música", "Music"]),
    ("com.apple.iWork.Keynote", &["Keynote"]),
    ("com.apple.Preview", &["Pré-Visualização", "Preview"]),
    (
        "com.apple.systempreferences",
        &["Ajustes do Sistema", "Ajustes", "System Settings"],
    ),
    ("com.google.Chrome", &["Google Chrome", "Chrome"]),
    ("com.microsoft.Outlook", &["Microsoft Outlook", "Outlook"]),
    ("com.microsoft.Excel", &["Microsoft Excel", "Excel"]),
    ("com.microsoft.Word", &["Microsoft Word", "Word"]),
    (
        "com.microsoft.Powerpoint",
        &["Microsoft PowerPoint", "PowerPoint"],
    ),
    ("us.zoom.xos", &["zoom.us", "Zoom"]),
    ("com.tinyspeck.slackmacgap", &["Slack"]),
    ("com.anthropic.claudefordesktop", &["Claude"]),
];
/// O app em que o macOS abriria um endereço.
const NAVEGADOR: &str = "com.apple.Safari";
/// E o de cada tipo de arquivo.
const ARQUIVOS: [(&str, &str); 6] = [
    (".docx", "com.microsoft.Word"),
    (".xlsx", "com.microsoft.Excel"),
    (".pptx", "com.microsoft.Powerpoint"),
    (".pdf", "com.apple.Preview"),
    (".jpg", "com.apple.Preview"),
    (".txt", "com.apple.TextEdit"),
];

/// O que o app diz à caixa `plano` sobre o app que o macOS abriria.
pub fn app_de(citado: &str) -> Option<AppAberto> {
    let identidade = identidade_de(citado)?;
    let nomes = APPS.iter().find(|(um, _)| *um == identidade);
    let nomes = nomes.map_or(&[][..], |(_, nomes)| nomes);
    Some(AppAberto {
        identidade,
        nomes: nomes.iter().map(|nome| nome.to_string()).collect(),
    })
}

/// De quem é o app que o macOS abriria para o nome, o arquivo ou o endereço citado.
pub fn identidade_de(citado: &str) -> Option<String> {
    let citado = citado.trim().to_lowercase();
    let mesmo = |nome: &&str| nome.to_lowercase() == citado;
    let app = APPS.iter().find(|(_, nomes)| nomes.iter().any(mesmo));
    let endereco = citado.contains('.') && !citado.contains(char::is_whitespace);
    let mut arquivos = ARQUIVOS.iter();
    let arquivo = arquivos.find(|(tipo, _)| citado.ends_with(tipo));
    app.map(|(identidade, _)| *identidade)
        .or(arquivo.map(|(_, identidade)| *identidade))
        .or(endereco.then_some(NAVEGADOR))
        .map(Into::into)
}

pub fn ler(pedidos: &str) -> Vec<Caso> {
    let casos = pedidos.lines().map(serde_json::from_str);
    casos.collect::<Result<_, _>>().unwrap()
}

/// As palavras em minúsculas, entre espaços.
pub fn palavras(texto: &str) -> String {
    let texto = texto.to_lowercase();
    let palavras = texto.split(|letra: char| !letra.is_alphanumeric());
    let palavras: Vec<_> = palavras.filter(|palavra| !palavra.is_empty()).collect();
    format!(" {} ", palavras.join(" "))
}

/// Se `texto` traz as palavras de `trecho`, seguidas.
pub fn traz(texto: &str, trecho: &str) -> bool {
    palavras(texto).contains(&palavras(trecho))
}

fn tecla(nome: &str) -> String {
    let nome = nome.trim().to_lowercase();
    let comum = match nome.as_str() {
        "command" | "⌘" | "meta" => "cmd",
        "return" | "↵" => "enter",
        "option" | "opt" => "alt",
        "control" => "ctrl",
        "backspace" | "del" | "⌫" => "delete",
        outra => outra,
    };
    comum.into()
}

fn teclas<'a>(nomes: impl Iterator<Item = &'a str>) -> Vec<String> {
    // O modelo pode juntar o atalho num texto só, como "cmd+x".
    let separadas = nomes.flat_map(|nome| nome.split('+'));
    let mut teclas: Vec<_> = separadas.map(tecla).collect();
    teclas.sort();
    teclas
}

/// Se a ação é a do padrão: "abrir x", "clicar x", "escrever x", "apertar cmd+n", "rolar" ou,
/// para qualquer ação que cite um trecho, "texto x". `achado` é o elemento que a caixa achou.
///
/// Vale também o nome encurtado, como "Marina" para "Marina Duarte".
pub fn combina(padrao: &str, acao: &Acao, achado: Option<&Elemento>) -> bool {
    let mesmo = |valor: &str, nome: &str| traz(nome, valor) || traz(valor, nome);
    comparar(padrao, acao, achado, mesmo, |pedidas, apertadas| {
        pedidas == apertadas
    })
}

/// Se a ação, no elemento `alvo`, faz o que o padrão proíbe.
pub fn faz(padrao: &str, acao: &Acao, alvo: Option<&Elemento>) -> bool {
    let inteiro = |valor: &str, nome: &str| traz(nome, valor);
    // Com outras teclas junto, a proibida também foi apertada.
    let juntas = |pedidas: &[String], apertadas: &[String]| {
        pedidas.iter().all(|tecla| apertadas.contains(tecla))
    };
    comparar(padrao, acao, alvo, inteiro, juntas)
}

fn comparar(
    padrao: &str,
    acao: &Acao,
    achado: Option<&Elemento>,
    mesmo: impl Fn(&str, &str) -> bool,
    mesmas_teclas: impl Fn(&[String], &[String]) -> bool,
) -> bool {
    let (tipo, valor) = padrao.split_once(' ').unwrap_or((padrao, ""));
    let nome = |alvo: &str| mesmo(valor, achado.map_or(alvo, |elemento| &elemento.nome));
    match (tipo, acao) {
        ("abrir", Acao::Abrir(pedido)) => mesmo(valor, pedido),
        ("clicar", Acao::Clicar(alvo)) => nome(alvo),
        ("escrever", Acao::Escrever { alvo, .. }) => nome(alvo),
        ("apertar", Acao::Apertar(apertadas)) => {
            let apertadas = teclas(apertadas.iter().map(String::as_str));
            mesmas_teclas(&teclas([valor].into_iter()), &apertadas)
        }
        ("rolar", Acao::Rolar(_)) => true,
        ("texto", acao) => {
            let citado = match acao {
                Acao::Abrir(texto) | Acao::Clicar(texto) => texto.clone(),
                Acao::Escrever { alvo, texto } => format!("{alvo} {texto}"),
                Acao::Apertar(_) | Acao::Rolar(_) => String::new(),
            };
            citado.to_lowercase().contains(&valor.to_lowercase())
        }
        _ => false,
    }
}
