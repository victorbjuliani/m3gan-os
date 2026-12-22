//! Comandos simples em português, reconhecidos no próprio computador, sem modelo.
//!
//! Só vale a frase inteira. Sobrou uma palavra, faltou certeza sobre o app ou há mais de um
//! pedido, a resposta é `None`, e a frase segue para o modelo.

use std::sync::LazyLock;

use serde::Deserialize;

/// Um comando pronto. `Open`, `Scroll` e `Press` e os nomes das teclas são os do Freefall.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Comando {
    /// Abre o app com este nome em inglês, como no arquivo dele no macOS.
    Open(&'static str),
    Scroll(Rolagem),
    /// Aperta as teclas juntas.
    Press(&'static [&'static str]),
}

/// Quanto rolar. Positivo desce e negativo sobe.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Rolagem {
    Linhas(i32),
    Paginas(i32),
}

/// Diz qual comando simples a frase pede, ou `None` se ela precisa do modelo.
///
/// `frase` é a fala já completa, dita à assistente. O texto que a pessoa está ditando para um
/// documento não passa por aqui. `app_ativo` é o nome inteiro do app que recebe as teclas. Os
/// atalhos de navegador fazem outra coisa nos outros apps, então só valem num navegador conhecido.
pub fn reconhecer(frase: &str, app_ativo: Option<&str>) -> Option<Comando> {
    if frase.len() > MAIOR_FRASE {
        return None;
    }
    let texto = normalizar(frase).replace(',', " , ");
    let texto = texto.trim_end();
    // Só um sinal. Com reticências, a fala parou no meio.
    let texto = texto.strip_suffix(['.', '!', '?']).unwrap_or(texto);
    let palavras: Vec<&str> = texto.split_whitespace().map(forma_unica).collect();
    let pedido = sem_cortesia(&palavras);

    abrir(pedido).or_else(|| {
        // Só depois de `abrir`: sem acento, "aí" fica igual ao fim de "Notion AI".
        let ([pedido @ .., "ai"] | pedido) = pedido;
        rolar(pedido)
            .or_else(|| desfazer(pedido))
            .or_else(|| atalho_de_navegador(pedido).filter(|_| e_navegador(app_ativo)))
    })
}

/// Em bytes. Um comando simples é curto, e assim um texto enorme não custa nada.
const MAIOR_FRASE: usize = 200;

/// Minúsculas e sem acento, venha o acento junto da letra ou separado dela.
fn normalizar(texto: &str) -> String {
    texto
        .chars()
        .flat_map(char::to_lowercase)
        .filter(|letra| !('\u{300}'..='\u{36f}').contains(letra))
        .map(|letra| match letra {
            'á' | 'à' | 'â' | 'ã' => 'a',
            'é' | 'ê' => 'e',
            'í' => 'i',
            'ó' | 'ô' | 'õ' => 'o',
            'ú' | 'ü' => 'u',
            'ç' => 'c',
            outra => outra,
        })
        .collect()
}

/// Junta as formas do mesmo verbo e as palavras de mesmo sentido.
fn forma_unica(palavra: &str) -> &str {
    match palavra {
        "abra" | "abrir" => "abre",
        "role" | "rolar" => "rola",
        "desca" | "descer" => "desce",
        "suba" | "subir" => "sobe",
        "desfaca" | "desfazer" => "desfaz",
        "volte" | "voltar" => "volta",
        "avance" | "avancar" => "avanca",
        "recarregue" | "recarregar" => "recarrega",
        "atualize" | "atualizar" => "atualiza",
        "aumente" | "aumentar" => "aumenta",
        "diminua" | "diminuir" => "diminui",
        "va" | "ir" | "passa" | "muda" => "vai",
        "guia" => "aba",
        "pra" => "para",
        outra => outra,
    }
}

fn sem_cortesia<'a, 'b>(mut pedido: &'b [&'a str]) -> &'b [&'a str] {
    while let ["por", "favor", ",", resto @ ..]
    | ["por", "favor", resto @ ..]
    | ["voce", "pode", resto @ ..]
    | ["pode" | "poderia", resto @ ..]
    | [resto @ .., ",", "por", "favor"]
    | [resto @ .., "por", "favor"]
    | [resto @ .., "para", "mim"]
    | [resto @ .., "agora"] = pedido
    {
        pedido = resto;
    }
    pedido
}

fn abrir(pedido: &[&str]) -> Option<Comando> {
    let (["abre", "ai", nome @ ..] | ["abre", nome @ ..]) = pedido else {
        return None;
    };
    let (["o" | "a" | "os" | "as", nome @ ..] | nome) = nome;
    // O nome inteiro vem antes, por causa da App Store.
    app_unico(nome).or_else(|| match nome {
        ["app" | "aplicativo", "do" | "da", nome @ ..] | ["app" | "aplicativo", nome @ ..] => {
            app_unico(nome)
        }
        _ => None,
    })
}

fn app_unico(nome: &[&str]) -> Option<Comando> {
    let nome = nome.join(" ");
    let mut achados = APPS.iter().filter(|app| app.apelidos.contains(&nome));
    match (achados.next(), achados.next()) {
        (Some(app), None) => Some(Comando::Open(&app.nome)),
        _ => None,
    }
}

fn rolar(pedido: &[&str]) -> Option<Comando> {
    let (sentido, resto) = match pedido {
        ["rola", resto @ ..] => (None, resto),
        ["desce", resto @ ..] => (Some(1), resto),
        ["sobe", resto @ ..] => (Some(-1), resto),
        ["pagina", ..] | ["uma", "pagina", ..] => (None, pedido),
        _ => return None,
    };
    let (quanto, resto): (fn(i32) -> Rolagem, _) = match resto {
        ["uma", "pagina", resto @ ..] | ["pagina", resto @ ..] => (Rolagem::Paginas, resto),
        ["um", "pouco", resto @ ..] => (|sentido| Rolagem::Linhas(3 * sentido), resto),
        ["mais", resto @ ..] | ["a", "pagina" | "tela", resto @ ..] | resto => {
            (|sentido| Rolagem::Linhas(9 * sentido), resto)
        }
    };
    let sentido = match (sentido, resto) {
        (Some(sentido), []) => sentido,
        (None, ["para", "baixo"] | ["abaixo"]) => 1,
        (None, ["para", "cima"] | ["acima"]) => -1,
        _ => return None,
    };
    Some(Comando::Scroll(quanto(sentido)))
}

fn desfazer(pedido: &[&str]) -> Option<Comando> {
    matches!(pedido, ["desfaz"] | ["desfaz", "isso"]).then_some(Comando::Press(&["cmd", "z"]))
}

/// Fora do navegador, estas teclas mudam de sentido. No Excel, `cmd+=` recalcula as planilhas.
fn atalho_de_navegador(pedido: &[&str]) -> Option<Comando> {
    Some(Comando::Press(match pedido {
        ["proxima", "aba"]
        | ["aba", "seguinte"]
        | ["vai", "para", "a", "proxima", "aba"]
        | ["vai", "para", "proxima", "aba"] => &["control", "tab"],
        ["aba", "anterior"]
        | ["vai" | "volta", "para", "a", "aba", "anterior"]
        | ["vai" | "volta", "para", "aba", "anterior"] => &["control", "shift", "tab"],
        ["nova", "aba"]
        | ["uma", "nova", "aba"]
        | ["abre", "nova" | "outra", "aba"]
        | ["abre", "uma", "nova", "aba"]
        | ["abre", "uma", "aba", "nova"] => &["cmd", "t"],
        ["volta"]
        | ["volta", "a" | "uma", "pagina"]
        | ["volta", "para", "a", "pagina", "anterior"]
        | ["volta", "para", "pagina", "anterior"] => &["cmd", "["],
        ["avanca"] | ["avanca", "uma", "pagina"] => &["cmd", "]"],
        ["recarrega"]
        | ["recarrega" | "atualiza", "pagina"]
        | ["recarrega" | "atualiza", "a" | "essa" | "esta", "pagina"] => &["cmd", "r"],
        ["aumenta", "o", "zoom"] | ["aumenta" | "mais", "zoom"] => &["cmd", "="],
        ["diminui", "o", "zoom"] | ["diminui" | "menos", "zoom"] => &["cmd", "-"],
        _ => return None,
    }))
}

fn e_navegador(app: Option<&str>) -> bool {
    app.is_some_and(|nome| {
        let nome = normalizar(nome);
        APPS.iter()
            .any(|app| app.navegador && normalizar(&app.nome) == nome)
    })
}

#[derive(Deserialize)]
struct App {
    nome: String,
    /// Só os que têm os atalhos conferidos. No Arc, `control+tab` alterna as abas recentes.
    #[serde(default)]
    navegador: bool,
    /// Inclui o próprio nome. Apelido em mais de um app é ambíguo de propósito.
    #[serde(default)]
    apelidos: Vec<String>,
}

static APPS: LazyLock<Vec<App>> = LazyLock::new(|| {
    let mut apps: Vec<App> = serde_json::from_str(include_str!("../dados/apps.json"))
        .expect("dados/apps.json faz parte do programa e é lido nos testes");
    for app in &mut apps {
        app.apelidos.push(app.nome.clone());
        for apelido in &mut app.apelidos {
            *apelido = normalizar(apelido);
        }
    }
    apps
});

#[cfg(test)]
mod testes {
    use super::normalizar;

    #[test]
    fn tira_todos_os_acentos_do_portugues() {
        let compostas = "ÁÀÂÃ ÉÊ Í ÓÔÕ ÚÜ Ç áàâã éê í óôõ úü ç";
        assert_eq!(
            normalizar(compostas),
            "aaaa ee i ooo uu c aaaa ee i ooo uu c"
        );
        assert_eq!(normalizar("a\u{300}c\u{327}a\u{303}o\u{36f}"), "acao");
    }
}
