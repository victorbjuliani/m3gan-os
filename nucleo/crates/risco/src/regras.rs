//! O risco de cada passo.

use plano::{Acao, Decisor, Elemento, Proposta, Risco, SemAvaliacao, Tela};

use crate::gate::Veto;
use crate::texto::{Lista, conhecido, invisivel, palavras};
use crate::{endereco, gate};

/// Está no nome do app e no do pacote de teste.
const PROPRIO_APP: &str = "m3gan";

/// O decisor de risco. Crie um só e guarde: a criação monta as listas, e a avaliação as usa.
pub struct Regras {
    lista: Lista,
}

impl Default for Regras {
    fn default() -> Self {
        // As regras do Freefall são montadas no primeiro uso, que não pode ser um clique.
        gate::texto("");
        Self {
            lista: Lista::nova(),
        }
    }
}

impl Decisor for Regras {
    fn avaliar(&self, proposta: &Proposta) -> Result<Risco, SemAvaliacao> {
        let Proposta {
            pedido,
            passo,
            elemento,
            tela,
        } = proposta;
        let para = citar(&passo.intencao);
        let onde = onde(tela);
        let risco = match &passo.acao {
            Acao::Abrir(alvo) if endereco::parece(alvo) => {
                if endereco::citado(pedido, alvo) {
                    return Ok(Risco::Livre);
                }
                format!("Abrir “{}”, que você não citou, para: {para}.", citar(alvo))
            }
            Acao::Abrir(alvo) if proprio(alvo) => return Ok(recusar_proprio()),
            Acao::Abrir(alvo) => {
                if !self.lista.suspeita(alvo) {
                    return Ok(Risco::Livre);
                }
                format!("Abrir “{}”, para: {para}.", citar(alvo))
            }
            _ if proprio(&tela.app) => return Ok(recusar_proprio()),
            Acao::Rolar(_) => return Ok(Risco::Livre),
            Acao::Apertar(teclas) => {
                let Some(aviso) = gate::teclas(teclas) else {
                    return Ok(Risco::Livre);
                };
                let teclas = citar(&teclas.join(" + "));
                format!("Apertar {teclas} {onde}, para: {para}. {aviso}")
            }
            Acao::Clicar(alvo) => {
                if !self.duvida(&[&passo.intencao, alvo], *elemento) {
                    return Ok(Risco::Livre);
                }
                format!("Clicar em {} {onde}, para: {para}.", descrever(*elemento))
            }
            Acao::Escrever { alvo, texto } => {
                // O texto pode ser uma senha, então o motivo não o repete.
                let aviso = match gate::texto(texto) {
                    Some(Veto::Recusar) => {
                        let motivo = "o texto a escrever parece um comando perigoso";
                        return Ok(Risco::Recusar(motivo.into()));
                    }
                    Some(Veto::Confirmar) => {
                        " O texto é longo demais para eu checar ou pode apertar Enter e rodar um comando."
                    }
                    None if self.duvida(&[&passo.intencao, alvo], *elemento) => "",
                    None => return Ok(Risco::Livre),
                };
                let campo = descrever(*elemento);
                format!("Escrever em {campo} {onde}, para: {para}.{aviso}")
            }
        };
        Ok(Risco::Confirmar(risco))
    }
}

impl Regras {
    /// Os textos do plano só aumentam o risco. Quem diz o que será clicado é o elemento.
    fn duvida(&self, plano: &[&String], elemento: Option<&Elemento>) -> bool {
        let Some(elemento) = elemento else {
            return true;
        };
        let detalhe = elemento.detalhe.iter();
        let mut textos = plano
            .iter()
            .copied()
            .chain([&elemento.nome, &elemento.papel])
            .chain(detalhe);
        !conhecido(&elemento.nome) || textos.any(|texto| self.lista.suspeita(texto))
    }
}

fn proprio(app: &str) -> bool {
    palavras(app).is_some_and(|palavras| palavras.concat().contains(PROPRIO_APP))
}

fn recusar_proprio() -> Risco {
    Risco::Recusar("mexer nas janelas do próprio M3gan OS".into())
}

fn onde(tela: &Tela) -> String {
    format!(
        "no app “{}”, janela “{}”",
        citar(&tela.app),
        citar(&tela.janela)
    )
}

/// O elemento em palavras. A posição não diz nada à pessoa.
fn descrever(elemento: Option<&Elemento>) -> String {
    let Some(elemento) = elemento else {
        return "um elemento que não achei na tela".into();
    };
    let papel = match &elemento.detalhe {
        Some(detalhe) => format!("{}, {}", citar(&elemento.papel), citar(detalhe)),
        None => citar(&elemento.papel),
    };
    match citar(&elemento.nome) {
        nome if nome.is_empty() => format!("um elemento sem nome ({papel})"),
        nome => format!("“{nome}” ({papel})"),
    }
}

/// Um texto do modelo ou da tela para a pessoa ler, numa linha curta e sem o que possa
/// escondê-lo ou fazer parecer que ele acabou.
fn citar(texto: &str) -> String {
    const MAXIMO: usize = 80;
    let visivel = |letra: &char| !invisivel(*letra) && !"“”".contains(*letra);
    let visiveis: String = texto.chars().filter(visivel).collect();
    let linha = visiveis.split_whitespace().collect::<Vec<_>>().join(" ");
    match linha.char_indices().nth(MAXIMO) {
        Some((fim, _)) => format!("{}…", &linha[..fim]),
        None => linha,
    }
}
