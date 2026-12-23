//! Esconde do modelo o que na tela e no pedido tem jeito de senha, código, chave ou cartão. As
//! regras são as da caixa `interacoes`.
//!
//! Na tela, o segredo e a palavra que fala dele costumam vir separados: em outro campo, em outra
//! linha ou no título da janela. Aqui cada pedaço é conferido junto com quem o anuncia.

use std::collections::{HashMap, HashSet};
use std::ops::Range;

use interacoes::{fala_de_frase, fala_de_segredo, segredos, so_acao, so_rotulo, trocar};
use plano::{Decisor, Proposta, Risco, SemAvaliacao, Tela};
use risco::Regras;

const MARCA: &str = "[oculto ";

/// Os papéis em que "Criar senha" é uma ação, e não o rótulo de um valor ao lado.
const BOTOES: [&str; 2] = ["botão", "item de menu"];

/// Um elemento, com o papel, o detalhe e o nome, ou uma linha do texto.
struct Unidade {
    pedacos: Range<usize>,
    botao: bool,
}

const FRASE: &str = "Parei porque esta tela fala de uma frase de recuperação, e ela não vai para o \
    modelo de IA. Faça esta parte você.";
const DEMAIS: &str = "Parei porque esta tela tem segredos demais para eu esconder com segurança, \
    e ela não vai para o modelo de IA. Faça esta parte você.";

/// Comparações na busca de repetições. Leva perto de um segundo.
const TETO: usize = 30_000_000;

/// Se a tela fala de uma frase de recuperação. Ela não pode ir ao modelo nem mascarada.
fn tem_frase(tela: &Tela) -> bool {
    let elementos = tela.elementos.iter();
    let campos = elementos.flat_map(|um| [&um.papel, &um.nome].into_iter().chain(&um.detalhe));
    let mut campos = campos.chain([&tela.janela, &tela.texto]);
    campos.any(|um| fala_de_frase(um))
}

/// Cada texto escondido tem um número, que não muda durante a tarefa. Sem ele, duas telas que
/// só diferem no segredo pareceriam a mesma, e o sim dado a uma valeria para a outra. Os
/// originais ficam só na memória.
#[derive(Default)]
pub(crate) struct Mascara {
    numeros: HashMap<String, usize>,
}

impl Mascara {
    /// Vazio se não sobra nada do pedido.
    pub fn pedido(&mut self, pedido: &str) -> Option<String> {
        fora_da_tela();
        let trechos = sozinho(pedido);
        let sobra = !fala_de_frase(pedido) && trechos.first() != Some(&(0..pedido.len()));
        sobra.then(|| self.esconder(pedido, &trechos))
    }

    /// Sem uma tela segura, devolve o que dizer à pessoa.
    pub fn tela(&mut self, mut tela: Tela) -> Result<Tela, &'static str> {
        fora_da_tela();
        if tem_frase(&tela) {
            return Err(FRASE);
        }
        let texto = std::mem::take(&mut tela.texto);
        let linhas = separar(&texto);
        // O rótulo de um campo fica no detalhe, e por isso vem antes do nome. O papel só entra
        // se também falar de segredo.
        let (mut pedacos, mut unidades) = (Vec::new(), Vec::new());
        for elemento in &tela.elementos {
            let inicio = pedacos.len();
            let papel = Some(&elemento.papel).filter(|um| fala_de_segredo(um));
            let campos = papel.into_iter().chain(&elemento.detalhe);
            let campos = campos.chain([&elemento.nome]).filter(|um| !vazio(um));
            pedacos.extend(campos.map(String::as_str));
            unidades.push(Unidade {
                pedacos: inicio..pedacos.len(),
                botao: BOTOES.contains(&elemento.papel.to_lowercase().as_str()),
            });
        }
        // Um elemento sem nome não pode ficar entre o rótulo e o valor.
        unidades.retain(|unidade| !unidade.pedacos.is_empty());
        let elementos = unidades.len();
        for linha in &linhas {
            unidades.push(Unidade {
                pedacos: pedacos.len()..pedacos.len() + 1,
                botao: false,
            });
            pedacos.push(&texto[linha.clone()]);
        }
        let mut achados = achar(&tela.janela, &pedacos, &unidades, elementos);

        // O mesmo segredo pode aparecer em outro lugar da tela, sem ninguém que o anuncie.
        let escondidos = pedacos.iter().zip(&achados).flat_map(|(pedaco, achados)| {
            let trechos = achados.iter().map(|onde| &pedaco[onde.clone()]);
            trechos.flat_map(valores)
        });
        let escondidos: HashSet<_> = escondidos.map(str::to_owned).collect();
        if escondidos.len() * pedacos.len() > TETO {
            return Err(DEMAIS);
        }
        for (pedaco, achados) in pedacos.iter().zip(&mut achados) {
            achados.extend(repetidos(pedaco, &escondidos));
        }
        let com_repetidos = |texto: &str| {
            let mut achados = sozinho(texto);
            achados.extend(repetidos(texto, &escondidos));
            unir(achados)
        };

        let mut achados = achados.into_iter().map(unir);
        for elemento in &mut tela.elementos {
            let papel = &mut elemento.papel;
            let papel = if fala_de_segredo(papel) {
                Some(papel)
            } else {
                *papel = self.esconder(papel, &com_repetidos(papel));
                None
            };
            let campos = papel.into_iter().chain(&mut elemento.detalhe);
            let campos = campos.chain([&mut elemento.nome]);
            for campo in campos.filter(|um| !vazio(um)) {
                *campo = self.esconder(campo, &achados.next().unwrap_or_default());
            }
        }
        let no_texto = linhas.iter().zip(achados).flat_map(|(linha, achados)| {
            let aqui = |onde: Range<usize>| onde.start + linha.start..onde.end + linha.start;
            achados.into_iter().map(aqui).collect::<Vec<_>>()
        });
        tela.texto = self.esconder(&texto, &no_texto.collect::<Vec<_>>());
        tela.janela = self.esconder(&tela.janela, &com_repetidos(&tela.janela));
        Ok(tela)
    }

    fn esconder(&mut self, texto: &str, trechos: &[Range<usize>]) -> String {
        trocar(texto, trechos, |segredo| {
            let novo = self.numeros.len() + 1;
            let numero = self.numeros.entry(segredo.into()).or_insert(novo);
            format!("{MARCA}{numero}]")
        })
    }
}

/// As regras de risco leem o nome já escondido, sem a palavra que as faria perguntar. Por isso,
/// mexer num elemento com algo escondido nunca é livre.
#[derive(Default)]
pub(crate) struct RegrasComMascara(Regras);

impl Decisor for RegrasComMascara {
    fn avaliar(&self, proposta: &Proposta) -> Result<Risco, SemAvaliacao> {
        let risco = self.0.avaliar(proposta)?;
        let Some(elemento) = proposta.elemento else {
            return Ok(risco);
        };
        // A procura pelas palavras do alvo acharia "Mostrar item oculto" ou outro escondido.
        let do_elemento = marcas(&elemento.nome);
        let citadas = proposta.passo.acao.alvo().map(marcas).unwrap_or_default();
        if citadas.iter().any(|uma| !do_elemento.contains(uma)) {
            let motivo = "o item escondido que o plano cita não está na tela";
            return Ok(Risco::Recusar(motivo.into()));
        }
        let escondido =
            tem_marca(&elemento.nome) || elemento.detalhe.as_deref().is_some_and(tem_marca);
        Ok(match risco {
            Risco::Livre if escondido => Risco::Confirmar(
                "Este passo mexe num item com um texto que eu escondi, porque parece um segredo. \
                Confira na tela qual é antes de dizer sim."
                    .into(),
            ),
            risco => risco,
        })
    }
}

/// O número de cada marca no texto, mesmo copiada errado pelo modelo.
fn marcas(texto: &str) -> Vec<String> {
    let texto = texto.to_lowercase().replace(char::is_whitespace, "");
    let depois = texto.split("[oculto").skip(1);
    let numeros = depois.map(|um| um.split(']').next().unwrap_or_default());
    numeros.map(str::to_owned).collect()
}

pub(crate) fn tem_marca(texto: &str) -> bool {
    !marcas(texto).is_empty()
}

/// Os segredos que o próprio texto mostra.
fn sozinho(texto: &str) -> Vec<Range<usize>> {
    if so_rotulo(texto) {
        return Vec::new();
    }
    segredos(texto)
}

/// O que procurar no resto da tela: o trecho escondido, o que vem depois de dois-pontos ou de "é",
/// e as palavras com jeito de senha.
fn valores(trecho: &str) -> impl Iterator<Item = &str> {
    let depois = trecho.split([':', '=']).skip(1);
    let lados = trecho.split(" é ").chain(trecho.split(" e\u{301} "));
    let palavras = trecho.split_whitespace().filter(|um| parece_senha(um));
    let todos = depois.chain(lados).chain(palavras);
    let todos = todos.map(|um| um.trim_matches(|um| " \n\t.,;!?".contains(um)));
    let todos = [trecho.trim()].into_iter().chain(todos);
    todos.filter(|um| um.chars().count() > 2 && !so_rotulo(um))
}

/// Uma palavra só, com algarismo, símbolo ou maiúscula no meio.
fn parece_senha(texto: &str) -> bool {
    let miolo = texto.trim().trim_end_matches([':', '.', ',', '…']);
    let estranha = |um: char| !um.is_lowercase();
    !miolo.contains(char::is_whitespace) && miolo.chars().skip(1).any(estranha)
}

/// Onde o texto repete algo já escondido na mesma tela, sem ser parte de outra palavra.
fn repetidos(texto: &str, escondidos: &HashSet<String>) -> Vec<Range<usize>> {
    let iguais = escondidos.iter().flat_map(|um| texto.match_indices(um));
    let iguais = iguais.map(|(inicio, um)| inicio..inicio + um.len());
    let soltos = iguais.filter(|onde| {
        let antes = texto[..onde.start].ends_with(char::is_alphanumeric);
        !antes && !texto[onde.end..].starts_with(char::is_alphanumeric)
    });
    soltos.collect()
}

/// Onde estão os segredos de cada pedaço da tela, em ordem de leitura. As `elementos` primeiras
/// unidades são os elementos, e as outras, as linhas.
fn achar(
    janela: &str,
    pedacos: &[&str],
    unidades: &[Unidade],
    elementos: usize,
) -> Vec<Vec<Range<usize>>> {
    let fala: Vec<_> = pedacos.iter().map(|um| fala_de_segredo(um)).collect();
    // "A" e "de" podem ser parte de um código.
    let rotulo = |um: &str| so_rotulo(um) && (um.chars().count() > 2 || um == "OK");
    let rotulos: Vec<_> = pedacos.iter().map(|um| rotulo(um)).collect();
    let do_nome = |unidade: usize| unidades[unidade].pedacos.end - 1;
    let codigos = (0..unidades.len()).map(|um| de_codigo(pedacos[do_nome(um)]));
    let codigos: Vec<_> = codigos.collect();
    let mut achados: Vec<_> = pedacos.iter().map(|pedaco| sozinho(pedaco)).collect();
    // Junta as unidades, confere e devolve a cada pedaço a parte dele. Um rótulo continua à
    // vista, e uma parte de código sai inteira.
    let mut conferir = |antes: &str, quais: Range<usize>| {
        let quais = unidades[quais.start].pedacos.start..unidades[quais.end - 1].pedacos.end;
        let mut junto = antes.to_owned();
        let mut inicios = Vec::new();
        for pedaco in &pedacos[quais.clone()] {
            junto.push(' ');
            inicios.push(junto.len());
            junto += pedaco;
        }
        // "Cód. de segurança" vira algo que as regras conhecem, com os mesmos bytes.
        let junto = junto.replace('-', " ").replace("Cód. de s", "senha de s");
        let segredos = segredos(&junto.replace("cód. de s", "senha de s"));
        for (qual, inicio) in quais.zip(inicios).filter(|(qual, _)| !rotulos[*qual]) {
            let tamanho = pedacos[qual].len();
            if de_codigo(pedacos[qual]) || parece_senha(pedacos[qual]) {
                achados[qual].push(0..tamanho);
            }
            let fim = inicio + tamanho;
            let dele = segredos
                .iter()
                .map(|onde| onde.start.max(inicio)..onde.end.min(fim));
            let dele = dele.filter(|onde| onde.start < onde.end);
            achados[qual].extend(dele.map(|onde| onde.start - inicio..onde.end - inicio));
        }
    };
    let total = unidades.len();
    if fala_de_segredo(janela) {
        (0..total).for_each(|qual| conferir(janela, qual..qual + 1));
    }
    for qual in (0..total).filter(|qual| unidades[*qual].pedacos.clone().any(|um| fala[um])) {
        let nome = do_nome(qual);
        let detalhe_fala = (unidades[qual].pedacos.start..nome).any(|um| fala[um]);
        // O valor já está no campo, ou é um botão no meio de outros: só um código continua ali.
        let fechado = match detalhe_fala {
            true => !fala[nome] && !rotulos[nome],
            false => unidades[qual].botao && so_acao(pedacos[nome]),
        };
        // A senha que o botão "Gerar senha" criou.
        let ao_lado = !detalhe_fala && qual + 1 < total && parece_senha(pedacos[do_nome(qual + 1)]);
        // Entre o rótulo e o valor pode haver uma dica ou um botão como "Mostrar".
        let no_meio = (qual + 1..total)
            .take(3)
            .map(do_nome)
            .take_while(|um| rotulos[*um] || pedacos[*um].split_whitespace().count() > 2);
        let vizinho = match () {
            _ if fechado && !ao_lado => qual + 1,
            _ if rotulos[nome] && !unidades[qual].botao => qual + 3 + no_meio.count(),
            _ => qual + 2,
        };
        let vizinho = vizinho.min(total);
        let fim = vizinho + partes(codigos[vizinho..].iter());
        let inicio = match () {
            _ if fechado => qual,
            // Um rótulo pode vir depois do código, mas não de um texto qualquer.
            _ if rotulos[nome] => qual - partes(codigos[..qual].iter().rev()),
            _ if qual == 0 || qual == elementos => qual,
            // Uma frase pode vir depois do valor: "margarida" e "é a sua senha".
            _ => qual - 1,
        };
        conferir("", inicio..fim);
    }
    let nomes: Vec<_> = (0..total).map(do_nome).collect();
    for onde in cartoes(&nomes.iter().map(|um| pedacos[*um]).collect::<Vec<_>>()) {
        onde.for_each(|qual| achados[nomes[qual]].push(0..pedacos[nomes[qual]].len()));
    }
    achados
}

/// Quantas unidades seguidas parecem partes de um código. O teto segura uma tela feita para esta
/// conta demorar.
fn partes<'a>(codigos: impl Iterator<Item = &'a bool>) -> usize {
    codigos.take(20).take_while(|um| **um).count()
}

/// Um pedaço curto, sem espaço, como "482", "K" ou "ABCD".
fn de_codigo(texto: &str) -> bool {
    let texto = texto.trim();
    let limite = match () {
        _ if texto.contains(|letra: char| letra.is_ascii_digit()) => 12,
        _ if !texto.contains(char::is_lowercase) => 4,
        _ => 2,
    };
    !texto.contains(char::is_whitespace) && (1..=limite).contains(&texto.chars().count())
}

/// Vizinhos só de algarismos que, juntos, têm o tamanho, o começo e o dígito de controle de um
/// cartão. Quatro números seguidos de uma planilha têm tudo isso em 3% das vezes.
fn cartoes(pedacos: &[&str]) -> Vec<Range<usize>> {
    let mut achados = Vec::new();
    for inicio in 0..pedacos.len() {
        let mut algarismos = Vec::new();
        for (fim, pedaco) in pedacos.iter().enumerate().skip(inicio).take(16) {
            let deste: Option<Vec<_>> = pedaco.trim().chars().map(|um| um.to_digit(10)).collect();
            let Some(deste) = deste else {
                break;
            };
            algarismos.extend(deste);
            let dobrados = algarismos
                .iter()
                .rev()
                .enumerate()
                .map(|(n, um)| match n % 2 {
                    0 => *um,
                    _ => um * 2 / 10 + um * 2 % 10,
                });
            let bandeira = matches!(
                algarismos[..],
                [2, 2..=7, ..] | [3, 0 | 4..=8, ..] | [4, ..]
            ) || matches!(algarismos[..], [5, 0..=5, ..] | [6, 0..=5, ..]);
            let tamanho = matches!(algarismos.len(), 14..=16);
            if tamanho && bandeira && dobrados.sum::<u32>() % 10 == 0 {
                achados.push(inicio..fim + 1);
            }
        }
    }
    achados
}

/// Onde começa e acaba cada linha ou frase, com os espaços do fim. Uma palavra curta com ponto,
/// como "Dr." ou "Profa.", não acaba a frase.
fn separar(texto: &str) -> Vec<Range<usize>> {
    let (mut trechos, mut inicio) = (Vec::new(), 0);
    let (mut letras, mut maiuscula, mut fim_de_frase, mut corta) = (0, false, false, false);
    for (aqui, letra) in texto.char_indices() {
        if letra.is_whitespace() {
            corta |= fim_de_frase || letra == '\n';
            letras = 0;
            continue;
        }
        if corta {
            trechos.push(inicio..aqui);
            (inicio, corta) = (aqui, false);
        }
        fim_de_frase =
            "!?".contains(letra) || letra == '.' && letras > if maiuscula { 5 } else { 2 };
        maiuscula = if letras == 0 {
            letra.is_uppercase()
        } else {
            maiuscula
        };
        letras += 1;
    }
    trechos.push(inicio..texto.len());
    trechos.retain(|onde| !vazio(&texto[onde.clone()]));
    trechos
}

/// Nada escrito, ou só um símbolo de enfeite, como "›" ou "---".
fn vazio(texto: &str) -> bool {
    let texto = texto.trim();
    let enfeite = texto.chars().count() < 3 || texto.chars().all(|um| texto.starts_with(um));
    enfeite && !texto.contains(char::is_alphanumeric)
}

/// Em ordem e sem sobreposição.
fn unir(mut trechos: Vec<Range<usize>>) -> Vec<Range<usize>> {
    trechos.sort_by_key(|onde| onde.start);
    let mut unidos: Vec<Range<usize>> = Vec::new();
    for onde in trechos {
        match unidos.last_mut() {
            Some(ultimo) if onde.start < ultimo.end => ultimo.end = ultimo.end.max(onde.end),
            _ => unidos.push(onde),
        }
    }
    unidos
}

/// Mascarar uma tela grande leva tempo. Os testes caem se isso rodar na thread de quem chama.
fn fora_da_tela() {
    debug_assert_eq!(std::thread::current().name(), Some(crate::cerebro::THREADS));
}
