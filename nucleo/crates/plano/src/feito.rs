//! A lista do que já foi feito, que vai ao modelo em cada decisão.
//!
//! A de hoje leva a intenção de cada ação. A nova diz o que a ação fez e o que a tela mostrou, e só a
//! medição da issue 263 a liga: o app não tem como. A issue 274 apaga uma das duas.

use serde_json::{Value, json};

use crate::conducao::{EFEITO, Esconder, Origem};
use crate::decisao::Escolhida;
use crate::{Acao, Efeito};

/// O que veio de uma tela, na intenção, no item ou no efeito, se refaz antes de ir. O resto é texto
/// do código.
pub(crate) struct Feito {
    pub antes: String,
    pub intencao: Option<(String, Origem)>,
    pub depois: String,
    pub nova: Nova,
}

/// A mesma linha na lista nova. Sem ação, vale o aviso.
#[derive(Default)]
pub(crate) struct Nova {
    pub acao: Option<(Escolhida, Origem)>,
    pub efeito: Option<(Efeito, Origem)>,
    pub resultado: Option<&'static str>,
}

impl Feito {
    pub fn aviso(antes: String) -> Self {
        Self {
            antes,
            intencao: None,
            depois: String::new(),
            nova: Nova::default(),
        }
    }

    pub fn linha(&self, lista_nova: bool, esconder: &mut Esconder<'_>) -> Value {
        match &self.nova.acao {
            Some((acao, origem)) if lista_nova => self.nova.linha(acao, origem, esconder),
            _ => {
                let ver = |(texto, de): &(String, Origem)| de.rever(texto, None, esconder);
                let intencao = self.intencao.as_ref().map(ver).unwrap_or_default();
                format!("{}{intencao}{}", self.antes, self.depois).into()
            }
        }
    }
}

impl Nova {
    /// O formato não é o da resposta, para o modelo não o copiar. O corte vem depois da máscara.
    fn linha(&self, feita: &Escolhida, origem: &Origem, esconder: &mut Esconder<'_>) -> Value {
        let alvo = feita.alvo.as_ref().map(|(_, alvo)| alvo);
        let inteiro = alvo.map(|um| um.descricao()).unwrap_or_default();
        let (verbo, item) = match &feita.acao {
            Acao::Abrir(citado) => ("abrir ", citado.clone()),
            Acao::Clicar(_) => ("clicar em ", inteiro),
            // Nem o que foi digitado nem o que o campo já tinha: a tela diz como ele ficou.
            Acao::Escrever { .. } => {
                let nome = alvo.map(|um| format!("{}: {}", um.papel, um.nome));
                ("escrever em ", nome.unwrap_or_default())
            }
            Acao::Apertar(teclas) => ("apertar ", teclas.join("+")),
            Acao::Rolar(linhas) => ("rolar ", linhas.to_string()),
        };
        let item = origem.rever(&item, alvo.map(|_| EFEITO), esconder);
        let mut linha = json!({ "fez": format!("{verbo}{item}") });
        if let Some((efeito, origem)) = &self.efeito {
            let (como, texto) = match efeito {
                Efeito::Janela(titulo) => ("janela", titulo),
                Efeito::Aparece(texto) => ("mostrou", texto),
                Efeito::Some(texto) => ("sumiu", texto),
            };
            if !texto.is_empty() {
                linha[como] = origem.rever(texto, Some(EFEITO), esconder).into();
            }
        }
        if let Some(resultado) = self.resultado {
            linha["resultado"] = resultado.into();
        } else if linha.as_object().is_some_and(|linha| linha.len() == 1) {
            linha["resultado"] = "a tela já mostrava isso".into();
        }
        linha
    }
}
