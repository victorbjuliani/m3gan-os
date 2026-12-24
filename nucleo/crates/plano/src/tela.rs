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

#[derive(Clone, Default, PartialEq, Eq)]
pub struct Tela {
    pub app: String,
    /// O que o macOS dá ao app da frente e não muda com o idioma, como `com.apple.iCal`. Não vai
    /// para o modelo nem para o texto que a pessoa lê.
    pub identidade: Option<String>,
    pub janela: String,
    pub elementos: Vec<Elemento>,
    /// O texto que não é botão nem campo.
    pub texto: String,
}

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

    pub(crate) fn e_o_app(&self, nome: &str, identidade: Option<&str>) -> bool {
        mesmo_app((&self.app, self.identidade.as_deref()), (nome, identidade))
    }

    /// Esta leitura com a identidade da anterior, se ela veio sem nenhuma no mesmo app.
    pub(crate) fn lembrando(&self, antes: &Self) -> Self {
        let mut tela = self.clone();
        if conhecida(self.identidade.as_deref()).is_none() && self.mesmo_app(antes) {
            tela.identidade.clone_from(&antes.identidade);
        }
        tela
    }

    pub(crate) fn mesmo_app(&self, outra: &Self) -> bool {
        self.e_o_app(&outra.app, outra.identidade.as_deref())
    }

    pub(crate) fn mesma_janela(&self, outra: &Self) -> bool {
        self.mesmo_app(outra) && self.janela == outra.janela
    }

    /// Se é a tela que a pessoa viu, fora o app e a janela, conferidos à parte.
    pub(crate) fn e_a_mesma(&self, vista: &Self, passou: Duration) -> bool {
        self.elementos == vista.elementos && mesmo_texto(&self.texto, &vista.texto, passou)
    }

    /// Se os itens são os mesmos, fora o relógio que anda num deles. Não serve para o sim da pessoa.
    pub(crate) fn mesmos_itens(&self, vista: &Self, passou: Duration) -> bool {
        // "1:07" também pode ser o tempo de uma música, em minutos e segundos.
        let mesmo = |um: &str, visto: &str| {
            mesmo_texto(um, visto, passou) || mesmo_texto(um, visto, passou * 60)
        };
        let mut pares = self.elementos.iter().zip(&vista.elementos);
        self.elementos.len() == vista.elementos.len()
            && pares.all(|(um, visto)| {
                let detalhes = [um, visto].map(|item| item.detalhe.as_deref().unwrap_or_default());
                (um.numero, &um.papel) == (visto.numero, &visto.papel)
                    && mesmo(&um.nome, &visto.nome)
                    && mesmo(detalhes[0], detalhes[1])
            })
    }

    pub(crate) fn tem_titulo(&self, titulo: &str) -> bool {
        palavras(&self.janela).contains(&palavras(titulo))
    }
}

/// Compara o nome e a identidade de dois apps. O nome só conta quando falta uma das identidades,
/// e aí precisa ser igual por inteiro. Um app sem nada não é igual a nenhum.
pub(crate) fn mesmo_app(um: (&str, Option<&str>), outro: (&str, Option<&str>)) -> bool {
    match (conhecida(um.1), conhecida(outro.1)) {
        (Some(um), Some(outro)) => um == outro,
        _ => !sem_caixa(um.0).is_empty() && sem_caixa(um.0) == sem_caixa(outro.0),
    }
}

/// Uma identidade vazia é o mesmo que nenhuma.
pub(crate) fn conhecida(identidade: Option<&str>) -> Option<String> {
    let identidade = identidade.map(sem_caixa);
    identidade.filter(|identidade| !identidade.is_empty())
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
