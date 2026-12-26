//! A tela como lista de botões e campos.

use std::time::Duration;

use serde::Serialize;

use crate::relogio::{horas, mesmo_texto, relogio_andou_ate};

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
    /// A leitura foi cortada: podem faltar itens, e o texto fica escondido só nela. Contra uma
    /// destas, o que aparece ou some pode ser só o corte.
    pub incompleta: bool,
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
    pub(crate) fn e_o_app(&self, nome: &str, identidade: Option<&str>) -> bool {
        mesmo_app((&self.app, self.identidade.as_deref()), (nome, identidade))
    }

    /// Se a leitura diz de quem é o app. Só pelo nome, ele pode ser outro.
    pub(crate) fn sabe_o_app(&self) -> bool {
        conhecida(self.identidade.as_deref()).is_some()
    }

    /// Esta leitura com a identidade da anterior, se ela veio sem nenhuma no mesmo app.
    pub(crate) fn lembrando(&self, antes: &Self) -> Self {
        let mut tela = self.clone();
        if !self.sabe_o_app() && self.mesmo_app(antes) {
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

    /// Se nada mudou nos itens nem no texto, fora o relógio. O app e a janela são conferidos à parte.
    pub(crate) fn igual_fora_o_relogio(&self, vista: &Self, passou: Duration) -> bool {
        self.mesmos_itens(vista, passou) && mesmo_texto(&self.texto, &vista.texto, passou)
    }

    /// Se as duas foram lidas até o fim.
    pub(crate) fn comparavel(&self, vista: &Self) -> bool {
        !self.incompleta && !vista.incompleta
    }

    /// Se algo além do relógio mudou desde a `vista`. Outra janela é mudança em qualquer leitura.
    pub(crate) fn mudou(&self, vista: &Self, passou: Duration) -> bool {
        let igual = !self.comparavel(vista) || self.igual_fora_o_relogio(vista, passou);
        !self.mesma_janela(vista) || !igual
    }

    /// Se nada mudou nos itens desde a `vista`, fora um relógio que andou e pode ter parado.
    pub(crate) fn mesmos_itens(&self, vista: &Self, passou: Duration) -> bool {
        self.relogios(vista, passou, relogio_andou_ate).is_some()
    }

    /// Os itens que só mudaram por um relógio que `andou` certo. Vazio se algo mais mudou.
    pub(crate) fn relogios(
        &self,
        vista: &Self,
        passou: Duration,
        andou: impl Fn(&str, &str, u64) -> bool,
    ) -> Option<Vec<usize>> {
        let detalhe = |item: &Elemento| item.detalhe.clone().unwrap_or_default();
        let andou = |um: &str, visto: &str| um == visto || andou(um, visto, passou.as_secs());
        let pares = self.elementos.iter().zip(&vista.elementos).enumerate();
        let mudou: Vec<_> = pares.filter(|(_, (item, antes))| item != antes).collect();
        let relogio = |(_, (item, antes)): &(usize, (&Elemento, &Elemento))| {
            (item.numero, &item.papel) == (antes.numero, &antes.papel)
                && andou(&item.nome, &antes.nome)
                && andou(&detalhe(item), &detalhe(antes))
        };
        let iguais = self.elementos.len() == vista.elementos.len();
        (iguais && mudou.iter().all(relogio)).then(|| mudou.iter().map(|(n, _)| *n).collect())
    }

    /// Se a hora nova de um item já estava na tela: a lista pode ter andado uma linha, e quem age
    /// precisa de outra decisão. Isto não prova que uma ação funcionou.
    pub(crate) fn lista_andou(&self, vista: &Self) -> bool {
        let das = |item: &Elemento| {
            let detalhe = item.detalhe.as_deref().unwrap_or_default();
            [horas(&item.nome), horas(detalhe)].concat()
        };
        let vistas: Vec<_> = vista.elementos.iter().flat_map(das).collect();
        let mut pares = self.elementos.iter().zip(&vista.elementos);
        pares.any(|(item, antes)| {
            item != antes && das(item).iter().any(|hora| vistas.contains(hora))
        })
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
