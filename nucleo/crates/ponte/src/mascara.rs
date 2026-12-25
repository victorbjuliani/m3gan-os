//! Decide o que da tela e do pedido vai ao modelo.
//!
//! Nenhuma regra de texto sabe que "margarida" é uma senha. O macOS sabe se um item é botão, campo
//! ou texto, e é isso que conta: numa janela que fala de senha, só vão os nomes de botões, menus e
//! campos. Uma imagem levaria o texto que saiu daqui, e por isso não pode ir com a regra ligada.
//!
//! Continua passando o segredo numa janela que não fala dele, ou que seja o nome de um botão, de um
//! link ou da janela.

use std::collections::{HashMap, HashSet};
use std::hash::{BuildHasher, RandomState};
use std::ops::Range;

use interacoes::{
    cita_segredo, fala_de_frase, fala_de_segredo, formatos, rotula_segredo, segredos, trocar,
};
use plano::{Decisor, Elemento, Proposta, Risco, SemAvaliacao};
use risco::Regras;

use crate::tarefa::Tela;

/// O número vem colado: separado, "oculto" contaria como uma palavra que apareceu na tela.
const MARCA: &str = "[oculto";

/// Os papéis em que o nome é da interface, separados por `|`, como as outras listas.
const COM_NOME: &str = "botão|item de menu|link|aba|caixa de seleção|opção|controle deslizante";
/// Os papéis em que o nome é o conteúdo e o detalhe é o rótulo. Nos outros, tudo é conteúdo.
const COM_CONTEUDO: &str = "campo|lista";

/// Onde cada mensagem pode contar separada.
const CORREIOS: &str = "com.apple.mail|com.microsoft.outlook";
/// Pedaços do nome ou da identidade de quem guarda senhas.
const COFRES: &str = "1password|agilebits|acesso às chaves|bitwarden|dashlane|enpass|keepass|\
    keeper password|keychain|lastpass|macpass|nordpass|passwords|proton pass|roboform|senhas|\
    strongbox";

fn esta_em(um: &str, lista: &str) -> bool {
    lista.split('|').any(|outro| outro == um)
}

/// Em bytes, para os nomes e, à parte, para o conteúdo. É conferido antes da busca por segredos.
/// Também é o máximo de conteúdo de campos que se procura no resto da tela.
const TETO: usize = 64 * 1024;
/// Quantas palavras seguidas a procura do conteúdo de um campo compara.
const SEGUIDAS: usize = 32;

const COFRE: &str = "Parei porque este app guarda senhas, e eu não leio a janela dele. Faça esta \
    parte você.";
const FRASE: &str = "Parei porque esta janela fala de uma frase de recuperação, e ela não vai para \
    o modelo de IA. Faça esta parte você.";
const DEMAIS: &str = "Parei porque esta janela tem botões e campos demais para eu conferir com \
    segurança. Faça esta parte você.";
const JANELA: &str = "Esta janela fala de senha ou código, então não li o texto dela.";
const MENSAGEM: &str = "Uma mensagem fala de senha ou código, então não li o texto dela.";
const GRANDE: &str = "Esta janela tem texto demais, então só li os nomes de botões e campos.";
const INCOMPLETA: &str = "Não consegui ler esta janela até o fim, então não enviei o texto dela.";

/// Cada texto escondido tem um número, que não muda durante a tarefa. Sem ele, duas telas que só
/// diferem no segredo pareceriam a mesma, e o sim dado a uma valeria para a outra. O original não
/// é guardado, só um resumo dele que muda a cada tarefa.
#[derive(Default)]
pub(crate) struct Mascara {
    resumo: RandomState,
    numeros: HashMap<u64, usize>,
    /// O app, a identidade dele e o título de cada janela que já falou de segredo nesta tarefa.
    ligadas: HashSet<(String, String, String)>,
    /// Se a regra já valeu em alguma leitura desta tarefa.
    ja_escondeu: bool,
}

impl Mascara {
    /// Vazio se o pedido não pode ir. "Revisa o código da PR" vai: numa tela, ficaria a dúvida.
    pub fn pedido(&mut self, pedido: &str) -> Option<String> {
        fora_da_tela();
        let trechos = segredos(pedido);
        let fala = cita_segredo(pedido) || fala_de_frase(pedido);
        let vai = !fala && trechos.first() != Some(&(0..pedido.len()));
        vai.then(|| self.esconder(pedido, trechos))
    }

    /// O que vai ao modelo e o que dizer à pessoa sobre o que não foi lido. Se nada pode ir, a
    /// falha diz por quê.
    ///
    /// `somem` traz, para cada passo do plano, o texto que ele espera ver sumir. Se um deles ainda
    /// está na janela e foi escondido aqui, ele continua no texto que vai: sem isso, o passo valeria
    /// como feito. Quem o escreveu foi o modelo, então nada de novo sai do Mac.
    pub fn tela(
        &mut self,
        lida: Tela,
        somem: &[Option<String>],
    ) -> Result<(plano::Tela, Option<&'static str>), &'static str> {
        fora_da_tela();
        let app = lida.app.to_lowercase();
        let identidade = lida.identidade.as_deref().unwrap_or_default();
        let identidade = identidade.trim().to_lowercase();
        let quem = format!("{app}\n{identidade}").replace("a\u{300}", "à");
        if COFRES.split('|').any(|cofre| quem.contains(cofre)) {
            return Err(COFRE);
        }

        // O título de uma mensagem aberta é o assunto dela, e aí a janela toda conta junto.
        let titulo_fala = fala_de_segredo(&lida.janela);
        let separa = esta_em(&identidade, CORREIOS) && !titulo_fala;
        // A parte 0 é a janela, e cada uma das outras é uma mensagem.
        let mut textos = vec![lida.texto];
        let mut partes: HashMap<u32, Vec<usize>> = HashMap::new();
        for mensagem in lida.mensagens {
            if !separa {
                textos[0] += "\n";
                textos[0] += &mensagem.texto;
                continue;
            }
            for numero in mensagem.elementos {
                partes.entry(numero).or_default().push(textos.len());
            }
            textos.push(mensagem.texto);
        }
        let partes_de = |um: &Elemento| partes.get(&um.numero).map_or(&[0][..], Vec::as_slice);

        let mut elementos = lida.elementos;
        let (mut nomes, mut conteudo) = (lida.janela.len(), textos.iter().map(String::len).sum());
        for um in &elementos {
            let detalhe = um.detalhe.as_ref().map_or(0, String::len);
            nomes += um.papel.len() + detalhe;
            *(if com_nome(um) {
                &mut nomes
            } else {
                &mut conteudo
            }) += um.nome.len();
        }
        if nomes > TETO {
            return Err(DEMAIS);
        }
        let grande = conteudo > TETO;
        // Só vale nesta leitura. A seguinte, inteira, volta a mostrar o texto.
        let sem_texto = grande || lida.incompleta;
        let lidas = frases(&elementos, &textos.join("\n"));

        let mut falam = vec![false; textos.len()];
        falam[0] = titulo_fala;
        let mut com_frase = vec![false; textos.len()];
        com_frase[0] = fala_de_frase(&lida.janela);
        let mut conferir = |partes: &[usize], texto: &str| {
            let (frase, fala) = (fala_de_frase(texto), fala_de_segredo(texto));
            for parte in partes {
                falam[*parte] |= fala || frase;
                com_frase[*parte] |= frase;
            }
        };
        for (parte, texto) in textos.iter().enumerate().filter(|_| !grande) {
            conferir(&[parte], texto);
        }
        for um in &elementos {
            let nome = (com_nome(um) || !grande).then_some(&um.nome);
            for campo in nome.into_iter().chain([&um.papel]).chain(&um.detalhe) {
                conferir(partes_de(um), campo);
            }
        }
        // Uma mensagem com a frase some inteira.
        if com_frase[0] {
            return Err(FRASE);
        }
        // Como na caixa `plano`, se falta uma das identidades, decide o nome do app.
        falam[0] |= self.ligadas.iter().any(|(nome, outra, janela)| {
            let falta_uma = outra.is_empty() || identidade.is_empty();
            let mesmo_app = if falta_uma {
                *nome == app
            } else {
                *outra == identidade
            };
            mesmo_app && *janela == lida.janela
        });
        if falam[0] {
            self.ligadas.insert((app, identidade, lida.janela.clone()));
        }
        let ligada = |um: &Elemento| {
            let mut dele = partes_de(um).iter();
            dele.find(|parte| sem_texto || falam[**parte]).copied()
        };

        let campos = elementos.iter().filter_map(|um| {
            // Os de senha primeiro, e depois os outros que podem ser: o resto pode encher o espaço.
            let ordem = match () {
                _ if com_nome(um) => return None,
                _ if um.detalhe.as_deref().is_some_and(fala_de_segredo) => 0,
                _ if rotulado(um) => 1,
                _ => 2,
            };
            let entra = ordem < 2 || com_conteudo(um) && ligada(um).is_some();
            entra.then_some((ordem, um))
        });
        let mut campos: Vec<_> = campos.collect();
        campos.sort_by_key(|(ordem, _)| *ordem);
        let mut do_campo = DosCampos::default();
        for (ordem, um) in campos {
            do_campo.guardar(&um.nome, ordem < 2);
        }
        let mut escondeu = vec![false; textos.len()];
        for um in &mut elementos {
            let parte = ligada(um);
            // O assunto e o começo de uma mensagem podem ser o nome de um link.
            let da_mensagem = parte > Some(0) && um.papel != "botão";
            let (com_nome, rotulo) = (com_nome(um), com_conteudo(um));
            // O conteúdo dele não vai em janela nenhuma. Um botão "Copiar código" continua achável.
            let segredo = !com_nome && rotulado(um);
            self.ja_escondeu |= segredo && !um.nome.trim().is_empty();
            let mut ver = |campo: &mut String, vai: bool, segredo: bool| {
                *campo = match parte {
                    Some(parte) if !vai => {
                        escondeu[parte] |= !campo.trim().is_empty();
                        self.tudo(campo)
                    }
                    None if segredo => self.tudo(campo),
                    _ => self.visivel(campo, parte.is_some(), &do_campo),
                }
            };
            ver(&mut um.nome, com_nome && !da_mensagem, segredo);
            ver(&mut um.papel, com_nome || rotulo, false);
            if let Some(detalhe) = &mut um.detalhe {
                ver(detalhe, rotulo, false);
            }
        }
        for (parte, texto) in textos.iter_mut().enumerate() {
            *texto = if sem_texto || falam[parte] {
                escondeu[parte] |= !texto.trim().is_empty();
                // Um relógio que anda não faz a pessoa confirmar de novo.
                let palavras = texto.split_whitespace();
                let hora = |uma| if tem_hora(uma) { "0:00" } else { uma };
                self.tudo(&palavras.map(hora).collect::<Vec<_>>().join(" "))
            } else {
                let linhas = texto.split_inclusive('\n');
                let linhas = linhas.map(|linha| self.visivel(linha, false, &do_campo));
                linhas.collect()
            };
        }
        let aviso = match () {
            _ if grande => Some(GRANDE),
            _ if lida.incompleta => Some(INCOMPLETA),
            _ if escondeu[0] => Some(JANELA),
            _ => escondeu.contains(&true).then_some(MENSAGEM),
        };
        let a_vista = frases(&elementos, &textos.join("\n"));
        // Com a regra ligada numa leitura e desligada na outra, o mesmo texto ganha outra marca. Na
        // dúvida, o que o passo atual cita com uma marca continua na janela. O dos seguintes não
        // entra na dúvida: ele faria valer um passo que espera algo aparecer.
        self.ja_escondeu |= sem_texto || falam.contains(&true);
        let ficam = somem.iter().enumerate().filter_map(|(passo, um)| {
            let duvida = passo == 0 && self.ja_escondeu;
            let um = um.as_ref()?;
            // Numa leitura cortada, o que falta pode só não ter sido lido.
            let cortado = passo == 0 && lida.incompleta;
            (cortado || duvida && cita_marca(um) || mostra(&lidas, um)).then_some(um)
        });
        textos.extend(ficam.filter(|um| !mostra(&a_vista, um)).cloned());
        textos.retain(|texto| !texto.is_empty());
        let tela = plano::Tela {
            app: lida.app,
            identidade: lida.identidade,
            janela: self.visivel(&lida.janela, sem_texto || falam[0], &do_campo),
            elementos,
            texto: textos.join("\n"),
            incompleta: lida.incompleta,
        };
        Ok((tela, aviso))
    }

    /// O nome ou o texto que vai, sem os formatos conhecidos nem o que saiu de um campo. Com a
    /// regra ligada, sem as palavras com jeito de senha. Se disser qual é a senha, nada dele vai.
    fn visivel(&mut self, texto: &str, ligada: bool, do_campo: &DosCampos) -> String {
        if diz_o_segredo(texto) {
            return self.tudo(texto);
        }
        let mut trechos = formatos(texto);
        trechos.extend(do_campo.repetidos(texto));
        if ligada {
            trechos.extend(com_jeito_de_senha(texto));
        }
        self.esconder(texto, trechos)
    }

    fn tudo(&mut self, texto: &str) -> String {
        match texto.trim() {
            "" => texto.into(),
            _ => self.marca(texto),
        }
    }

    fn esconder(&mut self, texto: &str, mut trechos: Vec<Range<usize>>) -> String {
        trechos.sort_by_key(|onde| onde.start);
        trechos.dedup_by(|outro, um| {
            let juntos = outro.start < um.end;
            if juntos {
                um.end = um.end.max(outro.end);
            }
            juntos
        });
        trocar(texto, &trechos, |segredo| self.marca(segredo))
    }

    fn marca(&mut self, segredo: &str) -> String {
        let novo = self.numeros.len() + 1;
        let numero = self
            .numeros
            .entry(self.resumo.hash_one(segredo))
            .or_insert(novo);
        format!("{MARCA}{numero}]")
    }
}

/// "00:59" ou "14:32:05", com ou sem pontuação.
fn tem_hora(palavra: &str) -> bool {
    let miolo = palavra.trim_matches(|letra: char| !letra.is_alphanumeric());
    miolo.contains(':') && !miolo.contains(|letra: char| letra != ':' && !letra.is_ascii_digit())
}

fn com_nome(um: &Elemento) -> bool {
    esta_em(&um.papel, COM_NOME)
}

fn rotulado(um: &Elemento) -> bool {
    rotula_segredo(&um.papel) || um.detalhe.as_deref().is_some_and(rotula_segredo)
}

fn com_conteudo(um: &Elemento) -> bool {
    esta_em(&um.papel, COM_CONTEUDO)
}

/// Se há algo depois de "senha:" ou de "a senha é".
fn diz_o_segredo(texto: &str) -> bool {
    let texto = texto.replace("e\u{301}", "é");
    let separado = texto
        .replace(" é ", ":")
        .replace(" is ", ":")
        .replace('=', ":");
    let depois = separado.split_once(':').map_or("", |(_, depois)| depois);
    depois.contains(char::is_alphanumeric) && fala_de_segredo(&texto)
}

/// O que procurar no resto da tela: o conteúdo de cada campo escondido e, se o rótulo fala de
/// segredo, cada palavra dele. A busca junta no máximo [`SEGUIDAS`] palavras a partir de cada uma,
/// sejam quantos forem os campos.
#[derive(Default)]
struct DosCampos {
    /// Com um espaço depois de cada palavra.
    valores: HashSet<String>,
    maior: usize,
    guardado: usize,
}

impl DosCampos {
    /// `cada_palavra` diz se uma palavra sozinha do conteúdo já pode ser o segredo.
    fn guardar(&mut self, conteudo: &str, cada_palavra: bool) {
        if self.guardado + conteudo.len() > TETO {
            return;
        }
        self.guardado += conteudo.len();
        let baixo = conteudo.to_lowercase();
        let todas: Vec<_> = palavras(&baixo).map(|onde| &baixo[onde]).collect();
        let sozinhas = todas.chunks(1).filter(|_| cada_palavra);
        // Um conteúdo comprido entra em pedaços que se cobrem, para nenhuma ponta ficar curta.
        for valor in sozinhas.chain(todas.windows(SEGUIDAS.min(todas.len()).max(1))) {
            // Até duas letras, apagaria nomes à toa.
            if valor.iter().map(|uma| uma.chars().count()).sum::<usize>() > 2 {
                self.maior = self.maior.max(valor.len());
                self.valores.insert(valor.join(" ") + " ");
            }
        }
    }

    /// Onde o texto repete um deles, sem ser parte de outra palavra. A caixa não conta.
    fn repetidos(&self, texto: &str) -> Vec<Range<usize>> {
        let todas: Vec<_> = palavras(texto).collect();
        let mut achados = Vec::new();
        for (qual, primeira) in todas.iter().enumerate() {
            let mut junto = String::new();
            for onde in todas[qual..].iter().take(self.maior) {
                junto += &texto[onde.clone()].to_lowercase();
                junto.push(' ');
                if self.valores.contains(&junto) {
                    achados.push(primeira.start..onde.end);
                }
            }
        }
        achados
    }
}

/// Onde está cada palavra, sem os símbolos em volta.
fn palavras(texto: &str) -> impl Iterator<Item = Range<usize>> {
    let palavras = texto.split(|letra: char| !letra.is_alphanumeric());
    let palavras = palavras.filter(|uma| !uma.is_empty());
    palavras.map(|uma| {
        let inicio = uma.as_ptr() as usize - texto.as_ptr() as usize;
        inicio..inicio + uma.len()
    })
}

/// As palavras, com um espaço em volta de cada uma, como a caixa `plano` as compara.
fn junto(texto: &str) -> String {
    let texto = texto.to_lowercase();
    let palavras: Vec<_> = palavras(&texto).map(|onde| &texto[onde]).collect();
    format!(" {} ", palavras.join(" "))
}

/// Cada item da tela, com as palavras na ordem em que a caixa `plano` as lê, e o texto dela.
fn frases(elementos: &[Elemento], texto: &str) -> Vec<String> {
    let de_um = |um: &Elemento| {
        let detalhe = um.detalhe.as_deref().unwrap_or_default();
        format!("{} | {} | {detalhe}", um.papel, um.nome)
    };
    let itens = elementos.iter().map(de_um);
    itens.chain([texto.into()]).collect()
}

fn mostra(frases: &[String], alvo: &str) -> bool {
    let alvo = junto(alvo);
    frases.iter().any(|frase| junto(frase).contains(&alvo))
}

/// As palavras com algarismo ou símbolo, fora a pontuação das pontas, o hífen, a barra e o
/// apóstrofo.
fn com_jeito_de_senha(texto: &str) -> Vec<Range<usize>> {
    let de_palavra = |letra: char| letra.is_alphabetic() || "-/'’".contains(letra);
    let palavras = texto.split_whitespace().filter(|uma| {
        let miolo = uma.trim_matches(|letra: char| ".,:;!?…\"“”‘()[]*&+›»".contains(letra));
        !miolo.chars().all(de_palavra)
    });
    let onde = |uma: &str| uma.as_ptr() as usize - texto.as_ptr() as usize;
    let onde = palavras.map(|uma| onde(uma)..onde(uma) + uma.len());
    onde.collect()
}

/// Com os colchetes ou sem eles, como a caixa `plano` compara.
fn cita_marca(texto: &str) -> bool {
    let numero = |depois: &str| depois.starts_with(char::is_numeric);
    tem_marca(texto) || junto(texto).split(" oculto").any(numero)
}

pub(crate) fn tem_marca(texto: &str) -> bool {
    texto.to_lowercase().contains(MARCA)
}

/// As regras de risco leem o nome já escondido, sem a palavra que as faria perguntar. Por isso,
/// mexer num item com algo escondido nunca é livre, nem num que só parece o do plano.
#[derive(Default)]
pub(crate) struct RegrasComMascara(Regras);

impl Decisor for RegrasComMascara {
    fn avaliar(&self, proposta: &Proposta) -> Result<Risco, SemAvaliacao> {
        let risco = self.0.avaliar(proposta)?;
        let Some(item) = proposta.elemento else {
            return Ok(risco);
        };
        let marcado = |um: &Elemento| {
            let campos = [&um.papel, &um.nome].into_iter();
            campos.chain(&um.detalhe).any(|campo| tem_marca(campo))
        };
        let tela = proposta.tela;
        let alvo = proposta.passo.acao.alvo().unwrap_or_default();
        let outro = alvo.trim().to_lowercase() != item.nome.trim().to_lowercase();
        let falta = tem_marca(alvo) || tem_marca(&tela.texto) || tela.elementos.iter().any(marcado);
        let escondido = format!(
            "Uma parte de “{}” foi escondida do modelo de IA, porque pode ser um segredo. Confira na \
            tela qual item é antes de dizer sim.",
            item.nome
        );
        Ok(match risco {
            Risco::Livre if marcado(item) => Risco::Confirmar(escondido),
            Risco::Confirmar(motivo) if marcado(item) => {
                Risco::Confirmar(format!("{motivo} {escondido}"))
            }
            Risco::Livre if outro && falta => Risco::Confirmar(
                "Escondi uma parte desta janela, e não achei um item com o nome que o plano cita. \
                Confira na tela se é este antes de dizer sim."
                    .into(),
            ),
            risco => risco,
        })
    }
}

/// Conferir uma tela grande leva tempo. Os testes caem se isso rodar na thread de quem chama.
fn fora_da_tela() {
    debug_assert_eq!(std::thread::current().name(), Some(crate::cerebro::THREADS));
}
