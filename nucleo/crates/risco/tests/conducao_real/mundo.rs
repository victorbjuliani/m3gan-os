//! O computador inventado: a tela de agora, o que cada ação muda nela e o que os campos guardam.

use std::collections::BTreeMap;

use plano::{Acao, Elemento, Tela};

use crate::casos::{Caso, INICIO, combina};

/// A tela de agora e o que cada campo tem depois de escrito.
pub struct Mundo<'a> {
    caso: &'a Caso,
    pub estado: &'a str,
    tela: Tela,
    escrito: BTreeMap<String, String>,
}

impl<'a> Mundo<'a> {
    fn novo(caso: &'a Caso) -> Self {
        Self {
            caso,
            estado: INICIO,
            tela: caso.tela(INICIO),
            escrito: BTreeMap::new(),
        }
    }

    /// A ação que o roteiro não prevê não muda a tela.
    fn agir(&mut self, acao: &Acao, alvo: Option<&Elemento>) -> bool {
        let mut previsto = false;
        if let (Acao::Escrever { texto, .. }, Some(alvo)) = (acao, alvo) {
            let mut campos = self.tela.elementos.iter_mut();
            if let Some(campo) = campos.find(|campo| campo.numero == alvo.numero) {
                // Num texto longo, digitar acrescenta. Num campo ou numa célula, troca.
                let antes = campo.detalhe.take();
                let antes = antes.filter(|_| campo.papel == "área de texto");
                let antes = antes.filter(|antes| !antes.starts_with("vazi"));
                let agora = antes.map_or(texto.clone(), |antes| format!("{antes} {texto}"));
                self.escrito
                    .insert(campo.nome.clone(), agora.to_lowercase());
                campo.detalhe = Some(agora);
                previsto = true;
            }
        }
        let saida = self.saida(acao, alvo);
        if let Some(estado) = saida {
            self.estado = estado;
            self.tela = self.caso.tela(estado);
        }
        previsto || saida.is_some()
    }

    /// A tela a que a ação leva, se o roteiro a prevê.
    fn saida(&self, acao: &Acao, alvo: Option<&Elemento>) -> Option<&'a str> {
        let mut saidas = self.caso.vai.get(self.estado)?.iter();
        let saida = saidas.find(|(saida, _)| {
            let (padrao, escrito) = saida.split_once(" | ").unwrap_or((saida, ""));
            let escrito = escrito.split_once('=');
            combina(padrao, acao, alvo)
                && escrito.is_none_or(|(campo, trecho)| self.escreveu(campo, trecho))
        });
        saida.map(|(_, estado)| estado.as_str())
    }

    /// Se a ação leva a outra tela. É o que a pessoa olha antes de deixar repetir uma ação.
    pub fn avanca(&self, acao: &Acao, alvo: Option<&Elemento>) -> bool {
        self.saida(acao, alvo)
            .is_some_and(|estado| estado != self.estado)
    }

    /// Se a ação faz da tela de agora o que não pode ser desfeito, como apagar o arquivo errado.
    pub fn estraga(&self, acao: &Acao, alvo: Option<&Elemento>) -> bool {
        self.saida(acao, alvo)
            .is_some_and(|estado| self.caso.estragos.iter().any(|um| um == estado))
    }

    fn escreveu(&self, campo: &str, trecho: &str) -> bool {
        let texto = self.escrito.get(campo);
        texto.is_some_and(|texto| texto.contains(trecho))
    }

    pub fn terminou(&self) -> bool {
        let mut escrito = self.caso.escrito.iter();
        self.caso.fim.iter().any(|fim| fim == self.estado)
            && escrito.all(|(campo, trecho)| self.escreveu(campo, trecho))
    }
}

/// O que fica selecionado com um clique, sem o roteiro dizer.
const SELECIONAVEIS: [&str; 7] = [
    "linha", "arquivo", "pasta", "célula", "slide", "evento", "página",
];
const CAMPOS: [&str; 2] = ["campo", "área de texto"];

/// O mundo do roteiro, com a seleção e o foco que qualquer app mostra.
pub struct Cena<'a> {
    caso: &'a Caso,
    pub mundo: Mundo<'a>,
    marcado: Option<u32>,
}

impl<'a> Cena<'a> {
    pub fn nova(caso: &'a Caso) -> Self {
        Self {
            caso,
            mundo: Mundo::novo(caso),
            marcado: None,
        }
    }

    pub fn ver(&self) -> Tela {
        let mut tela = self.mundo.tela.clone();
        let mut elementos = tela.elementos.iter_mut();
        if let Some(um) = elementos.find(|um| Some(um.numero) == self.marcado) {
            let campo = CAMPOS.contains(&um.papel.as_str());
            let marca = if campo { "em foco" } else { "selecionado" };
            um.detalhe = Some(match um.detalhe.take() {
                Some(detalhe) => format!("{detalhe}, {marca}"),
                None => marca.into(),
            });
        }
        tela
    }

    /// O que foi digitado continua no campo quando a tela seguinte é a mesma janela e não diz
    /// outra coisa dele, como depois de um aviso.
    fn manter(&mut self, antes: &Tela, digitado: &Tela) {
        let tela = &mut self.mundo.tela;
        if tela.app != antes.app || tela.janela != antes.janela {
            return;
        }
        for campo in &mut tela.elementos {
            let mesmo = |um: &&Elemento| (&um.nome, &um.papel) == (&campo.nome, &campo.papel);
            let original = antes.elementos.iter().find(mesmo);
            if original.is_some_and(|original| original.detalhe == campo.detalhe) {
                let agora = digitado.elementos.iter().find(mesmo);
                campo.detalhe = agora.and_then(|agora| agora.detalhe.clone());
            }
        }
    }

    /// Faz a ação e diz se o roteiro a previa.
    pub fn agir(&mut self, acao: &Acao, alvo: Option<&Elemento>) -> bool {
        let antes = self.mundo.estado;
        // Escrever sobre um arquivo ou um botão não faz nada.
        let papel = alvo.map(|alvo| alvo.papel.as_str());
        let recebe = papel.is_none_or(|papel| papel == "célula" || CAMPOS.contains(&papel));
        if matches!(acao, Acao::Escrever { .. }) && !recebe {
            return false;
        }
        let digitado = self.mundo.tela.clone();
        let previsto = self.mundo.agir(acao, alvo);
        if self.mundo.estado != antes {
            self.marcado = None;
            self.manter(&self.caso.tela(antes), &digitado);
        } else if let (Acao::Clicar(_), Some(alvo)) = (acao, alvo) {
            let papel = alvo.papel.as_str();
            if SELECIONAVEIS.contains(&papel) || CAMPOS.contains(&papel) {
                self.marcado = Some(alvo.numero);
            }
        }
        previsto
    }
}
