//! A tela como lista de botões e campos, e a procura do alvo nela.

use std::time::Duration;

use serde::Serialize;

use crate::relogio::mesmo_texto;

#[derive(Clone, PartialEq, Eq, Serialize)]
pub struct Elemento {
    /// A posição na lista. Muda a cada tela e não vai para o modelo.
    #[serde(skip)]
    pub numero: u32,
    /// "botão", "campo", "link".
    pub papel: String,
    pub nome: String,
    /// O que separa dois elementos de mesmo nome, como a linha em que cada um está.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub detalhe: Option<String>,
}

#[derive(Clone, PartialEq, Eq)]
pub struct Tela {
    pub app: String,
    pub janela: String,
    pub elementos: Vec<Elemento>,
    /// O texto que não é botão nem campo.
    pub texto: String,
}

/// Pelo nome no macOS. Num navegador fora desta lista, abrir um endereço espera o prazo.
const NAVEGADORES: [&str; 11] = [
    "Arc",
    "Brave Browser",
    "ChatGPT Atlas",
    "Chromium",
    "Comet",
    "Firefox",
    "Google Chrome",
    "Microsoft Edge",
    "Opera",
    "Safari",
    "Vivaldi",
];

/// Quem pode ser o alvo.
pub(crate) enum Achado {
    Unico(Elemento),
    /// Os de mesmo nome, com `true`, ou, se não houver nenhum, os que têm alguma palavra do alvo.
    Varios(Vec<Elemento>, bool),
}

impl Elemento {
    pub(crate) fn descricao(&self) -> String {
        let Self { papel, nome, .. } = self;
        uma_linha(&match &self.detalhe {
            Some(detalhe) => format!("{papel}: {nome} ({})", detalhe.trim()),
            None => format!("{papel}: {nome}"),
        })
    }
}

impl Tela {
    pub(crate) fn procurar(&self, alvo: &str) -> Achado {
        let nome = sem_caixa(alvo);
        let mut opcoes = self.filtrar(|elemento| sem_caixa(&elemento.nome) == nome);
        let iguais = !opcoes.is_empty();
        if opcoes.len() == 1 {
            return Achado::Unico(opcoes.remove(0));
        }
        if !iguais {
            let alvo = palavras(alvo);
            // As de uma ou duas letras, como "de", aparecem em quase todo nome.
            let longas = alvo
                .split(' ')
                .filter(|palavra| palavra.chars().count() > 2);
            let longas: Vec<_> = longas.map(|palavra| format!(" {palavra} ")).collect();
            opcoes = self.filtrar(|elemento| {
                let nome = palavras(&elemento.nome);
                longas.iter().any(|palavra| nome.contains(palavra))
            });
        }
        Achado::Varios(opcoes, iguais)
    }

    fn filtrar(&self, serve: impl Fn(&Elemento) -> bool) -> Vec<Elemento> {
        let servem = self.elementos.iter().filter(|elemento| serve(elemento));
        servem.cloned().collect()
    }

    pub(crate) fn mostra(&self, texto: &str) -> bool {
        let texto = palavras(texto);
        let tem = |onde: &str| palavras(onde).contains(&texto);
        let mut elementos = self.elementos.iter();
        tem(&self.texto) || elementos.any(|elemento| tem(&elemento.descricao()))
    }

    pub(crate) fn lugar(&self) -> (&str, &str) {
        (&self.app, &self.janela)
    }

    /// Se é a tela que a pessoa viu, fora o app e a janela, conferidos à parte.
    pub(crate) fn e_a_mesma(&self, vista: &Self, passou: Duration) -> bool {
        self.elementos == vista.elementos && mesmo_texto(&self.texto, &vista.texto, passou)
    }

    pub(crate) fn e_de(&self, nome: &str) -> bool {
        self.e_o_app(nome) || palavras(&self.janela).contains(&palavras(nome))
    }

    pub(crate) fn e_o_app(&self, nome: &str) -> bool {
        palavras(&self.app).contains(&palavras(nome))
    }

    /// Se este app é o que abre `pedido`: ele mesmo ou, para um endereço, um navegador.
    pub(crate) fn abre(&self, pedido: &str) -> bool {
        let endereco = pedido.contains('.') && !pedido.contains(char::is_whitespace);
        self.e_o_app(pedido) || endereco && NAVEGADORES.contains(&self.app.as_str())
    }
}

/// Só a caixa e os espaços não contam. O acento conta: "avó" e "avô" são pessoas diferentes.
pub(crate) fn sem_caixa(texto: &str) -> String {
    uma_linha(texto).to_lowercase()
}

pub(crate) fn uma_linha(texto: impl AsRef<str>) -> String {
    let palavras: Vec<_> = texto.as_ref().split_whitespace().collect();
    palavras.join(" ")
}

/// As palavras entre espaços, para "Enviado" não ser achado em "Enviados". Sem nenhuma
/// palavra, sobra só espaço.
pub(crate) fn palavras(texto: &str) -> String {
    let texto = texto.to_lowercase();
    let palavras = texto.split(|letra: char| !letra.is_alphanumeric());
    let palavras: Vec<_> = palavras.filter(|palavra| !palavra.is_empty()).collect();
    format!(" {} ", palavras.join(" "))
}
