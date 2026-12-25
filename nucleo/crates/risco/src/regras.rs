//! O risco de cada passo.

use plano::{Acao, AppAberto, Decisor, Elemento, Proposta, Risco, SemAvaliacao, Tela};

use crate::gate::Veto;
use crate::texto::{Lista, conhecido, nossa, palavras};
use crate::{AppCitado, app_novo, dito, endereco, gate};

/// Está no nome do app e no do pacote de teste.
const PROPRIO_APP: &str = "m3gan";

/// O decisor de risco. Crie um só e guarde: a criação monta as listas, e a avaliação as usa.
pub struct Regras {
    lista: Lista,
}

impl Default for Regras {
    fn default() -> Self {
        // As regras são montadas no primeiro uso, que não pode ser um clique.
        gate::texto("");
        dito::endereco_novo("", "");
        Self {
            lista: Lista::nova(),
        }
    }
}

impl Regras {
    /// O risco pelo que a ação diz, sem comparar o app que ela abre com o pedido.
    fn sem_saber_do_app(&self, proposta: &Proposta) -> Risco {
        let Proposta {
            pedido,
            passo,
            elemento,
            tela,
        } = proposta;
        let para = citar(&passo.intencao);
        let risco = match &passo.acao {
            Acao::Abrir(alvo) if proprio(alvo) && (e_pacote(alvo) || !endereco::parece(alvo)) => {
                return recusar_proprio();
            }
            Acao::Abrir(alvo) if endereco::parece(alvo) => {
                if endereco::citado(pedido, alvo) {
                    return Risco::Livre;
                }
                nao_citado(alvo, &para)
            }
            Acao::Abrir(alvo) => {
                if !self.lista.suspeita(alvo) {
                    return Risco::Livre;
                }
                format!("Abrir {}, para {para}.", citar(alvo))
            }
            _ if proprio(&tela.app) => return recusar_proprio(),
            Acao::Rolar(_) => return Risco::Livre,
            Acao::Apertar(teclas) => {
                let Some(aviso) = gate::teclas(teclas) else {
                    return Risco::Livre;
                };
                let teclas = citar(&teclas.join(" + "));
                format!("Apertar {teclas} {}, para {para}. {aviso}", onde(tela))
            }
            Acao::Clicar(alvo) => {
                if !self.duvida(&[&passo.intencao, alvo], *elemento) {
                    return Risco::Livre;
                }
                let alvo = descrever(*elemento);
                format!("Clicar em {alvo} {}, para {para}.", onde(tela))
            }
            Acao::Escrever { alvo, texto } => {
                let aviso = match gate::texto(texto) {
                    Some(Veto::Recusar) => {
                        let motivo = "o texto a escrever parece um comando perigoso";
                        return Risco::Recusar(motivo.into());
                    }
                    Some(Veto::Confirmar) => {
                        " O texto é longo demais para eu checar ou pode apertar Enter e rodar um comando."
                    }
                    // Uma senha com "@" não é um e-mail, e o aviso contaria como ela é. O nome do
                    // campo vem da tela: ele só tira o aviso, e nunca a pergunta.
                    None if dito::endereco_novo(pedido, texto) => {
                        if de_senha(*elemento) {
                            ""
                        } else {
                            " O texto pode ter um e-mail ou um endereço que você não citou."
                        }
                    }
                    None if self.duvida(&[&passo.intencao, alvo], *elemento) => "",
                    None => return Risco::Livre,
                };
                let (alvo, tela) = sem_repetir(texto, *elemento, tela);
                format!(
                    "Escrever em {} {}.{aviso}",
                    descrever(alvo.as_ref()),
                    onde(&tela)
                )
            }
        };
        Risco::Confirmar(risco)
    }
}

impl Decisor for Regras {
    fn avaliar(
        &self,
        proposta: &Proposta,
        comeco: Option<&str>,
        aberto: Option<&AppAberto>,
    ) -> Result<Risco, SemAvaliacao> {
        let risco = self.sem_saber_do_app(proposta);
        let citado = match &proposta.passo.acao {
            // Um endereço já foi comparado com o pedido.
            Acao::Abrir(citado) if !endereco::parece(citado) => citado,
            _ => return Ok(risco),
        };
        let app = AppCitado {
            citado,
            identidade: aberto.map(|app| app.identidade.as_str()),
            nomes: aberto.map_or(&[], |app| &app.nomes),
        };
        if matches!(risco, Risco::Recusar(_)) || !app_novo(proposta.pedido, &app, comeco) {
            return Ok(risco);
        }
        let para = citar(&proposta.passo.intencao);
        Ok(Risco::Confirmar(nao_citado(citado, &para)))
    }
}

impl Regras {
    /// Os textos do modelo só aumentam o risco. Quem diz o que será clicado é o elemento.
    fn duvida(&self, do_modelo: &[&String], elemento: Option<&Elemento>) -> bool {
        let Some(elemento) = elemento else {
            return true;
        };
        let detalhe = elemento.detalhe.iter();
        let mut textos = do_modelo
            .iter()
            .copied()
            .chain([&elemento.nome, &elemento.papel])
            .chain(detalhe);
        !conhecido(&elemento.nome) || textos.any(|texto| self.lista.suspeita(texto))
    }
}

fn de_senha(campo: Option<&Elemento>) -> bool {
    let secreta = |uma: &String| {
        ["pin", "senha", "senhas"].contains(&uma.as_str()) || uma.contains("password")
    };
    let secreto = |texto: &String| palavras(texto).is_some_and(|uma| uma.iter().any(secreta));
    campo.is_some_and(|campo| secreto(&campo.papel) || secreto(&campo.nome))
}

fn proprio(app: &str) -> bool {
    let letras = app.chars().flat_map(char::to_lowercase);
    letras
        .filter_map(nossa)
        .collect::<String>()
        .contains(PROPRIO_APP)
}

/// "M3gan OS.app", com ou sem a pasta onde está.
fn e_pacote(alvo: &str) -> bool {
    alvo.trim_end_matches('/').to_lowercase().ends_with(".app")
}

fn recusar_proprio() -> Risco {
    Risco::Recusar("mexer nas janelas do próprio M3gan OS".into())
}

/// O texto a escrever pode ser uma senha. Por isso, o motivo não leva a intenção, que vem do
/// modelo e costuma repeti-lo, nem o que na tela já o mostra.
fn sem_repetir(texto: &str, alvo: Option<&Elemento>, tela: &Tela) -> (Option<Elemento>, Tela) {
    let texto = legivel(texto).to_lowercase();
    let trocar = |campo: &String| {
        let repete = texto.chars().count() > 2 && legivel(campo).to_lowercase().contains(&texto);
        if repete { "…".into() } else { campo.clone() }
    };
    let alvo = alvo.map(|alvo| Elemento {
        numero: alvo.numero,
        papel: trocar(&alvo.papel),
        nome: trocar(&alvo.nome),
        detalhe: alvo.detalhe.as_ref().map(trocar),
    });
    let tela = Tela {
        incompleta: false,
        app: trocar(&tela.app),
        identidade: None,
        janela: trocar(&tela.janela),
        elementos: Vec::new(),
        texto: String::new(),
    };
    (alvo, tela)
}

fn onde(tela: &Tela) -> String {
    format!(
        "no app {}, janela {}",
        citar(&tela.app),
        citar(&tela.janela)
    )
}

/// O elemento em palavras. A posição não diz nada à pessoa.
fn descrever(elemento: Option<&Elemento>) -> String {
    let Some(elemento) = elemento else {
        return "um elemento que não achei na tela".into();
    };
    let nome = match legivel(&elemento.nome) {
        nome if nome.is_empty() => "um elemento sem nome".into(),
        _ => citar(&elemento.nome),
    };
    let papel = citar(&elemento.papel);
    match &elemento.detalhe {
        Some(detalhe) => format!("{nome} (tipo {papel}, detalhe {})", citar(detalhe)),
        None => format!("{nome} (tipo {papel})"),
    }
}

fn nao_citado(alvo: &str, para: &str) -> String {
    format!("Abrir {}, que você não citou, para {para}.", citar(alvo))
}

/// Um texto do modelo ou da tela para a pessoa ler. As aspas mostram onde ele começa e acaba,
/// e nenhum deles pode trazer as suas.
pub fn citar(texto: &str) -> String {
    const MAXIMO: usize = 80;
    let texto = legivel(texto);
    match texto.char_indices().nth(MAXIMO) {
        Some((fim, _)) => format!("“{}…”", &texto[..fim]),
        None => format!("“{texto}”"),
    }
}

/// O texto numa linha, só com o que a pessoa lê sem dúvida. Letra de outro alfabeto vira "?",
/// e aspa some, porque o desenho de uma pode fazer parecer que o texto acabou. O apóstrofo só
/// fica entre letras, como em "d’água".
fn legivel(texto: &str) -> String {
    let nossa = |letra: char| {
        letra.is_ascii_alphanumeric() || matches!(letra, 'ª' | 'º' | '\u{c0}'..='\u{24f}')
    };
    let acento = |letra: &char| matches!(letra, '\u{300}'..='\u{36f}');
    let letras: Vec<_> = texto.chars().filter(|letra| !acento(letra)).collect();
    let vizinha = |n: usize| letras.get(n).copied().is_some_and(nossa);
    let trocar = |(n, &letra): (usize, &char)| match letra {
        '\'' | '’' if n > 0 && vizinha(n - 1) && vizinha(n + 1) => '’',
        '\'' | '"' | '`' => ' ',
        _ if nossa(letra) || letra.is_ascii_punctuation() || "°–—…·•€£".contains(letra) => {
            letra
        }
        _ if letra.is_alphanumeric() => '?',
        _ => ' ',
    };
    let limpo: String = letras.iter().enumerate().map(trocar).collect();
    limpo.split_whitespace().collect::<Vec<_>>().join(" ")
}
