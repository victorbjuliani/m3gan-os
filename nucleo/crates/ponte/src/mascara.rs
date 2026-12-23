//! Esconde do modelo o que na tela e no pedido tem jeito de senha, código, chave ou cartão. As
//! regras são as da caixa `interacoes`.
//!
//! O segredo e a palavra que fala dele costumam vir separados. Três regras escondem a mais:
//! - se a tela fala de segredo, toda palavra com jeito de senha sai, onde estiver;
//! - perto de um rótulo de segredo, só outros rótulos continuam à vista;
//! - o que foi escondido num lugar sai dos outros.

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

/// Comparações para procurar cada segredo no resto da tela, estimadas pelo tamanho dos textos.
/// Leva perto de um segundo.
const TETO: usize = 60_000_000;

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
        for linha in &linhas {
            unidades.push(Unidade {
                pedacos: pedacos.len()..pedacos.len() + 1,
                botao: false,
            });
            pedacos.push(&texto[linha.clone()]);
        }
        let fala: Vec<_> = pedacos.iter().map(|um| fala_de_segredo(um)).collect();
        let janela_fala = fala_de_segredo(&tela.janela);
        // Só o que pode virar uma busca pesa: perto de uma a cada oito bytes.
        let bytes: usize = pedacos.iter().map(|um| um.len()).sum();
        let pesados = pedacos.iter().zip(&fala);
        let pesados = pesados.filter(|(um, fala)| janela_fala || **fala || !sozinho(um).is_empty());
        let buscas: usize = pesados.map(|(um, _)| 1 + um.len() / 8).sum();
        if buscas * (pedacos.len() + bytes / 32) > TETO {
            return Err(DEMAIS);
        }
        let achados = achar(&tela.janela, &pedacos, &unidades, &fala);

        // O mesmo segredo pode aparecer em outro lugar da tela, sem ninguém que o anuncie.
        let escondidos = pedacos.iter().zip(&achados).zip(&fala);
        let escondidos = escondidos.flat_map(|((pedaco, achados), fala)| {
            let trechos = achados.iter().map(|onde| &pedaco[onde.clone()]);
            trechos.flat_map(move |trecho| valores(trecho, *fala))
        });
        let escondidos: HashSet<_> = escondidos.map(str::to_owned).collect();
        let alguem_fala = janela_fala || fala.contains(&true);
        let no_resto = |texto: &str, mut achados: Vec<_>| {
            achados.extend(repetidos(texto, &escondidos));
            if alguem_fala {
                achados.extend(com_jeito_de_senha(texto));
            }
            unir(achados)
        };
        let com_o_resto = |texto: &str| no_resto(texto, sozinho(texto));
        let achados = pedacos.iter().zip(achados);
        let achados: Vec<_> = achados.map(|(um, achados)| no_resto(um, achados)).collect();
        let mut achados = achados.into_iter();
        for elemento in &mut tela.elementos {
            let papel_fala = fala_de_segredo(&elemento.papel);
            if !papel_fala {
                elemento.papel = self.esconder(&elemento.papel, &com_o_resto(&elemento.papel));
            }
            let papel = papel_fala.then_some(&mut elemento.papel);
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
        tela.janela = self.esconder(&tela.janela, &com_o_resto(&tela.janela));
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
        // A procura pelas palavras do alvo acharia "Mostrar item oculto" ou outro escondido, e a
        // escolha rápida pode palpitar num item de que o modelo só vê a marca.
        let do_elemento = marcas(&elemento.nome);
        let citadas = proposta.passo.acao.alvo().map(marcas).unwrap_or_default();
        let so_marca = elemento.nome.starts_with('[') && elemento.nome.ends_with(']');
        let palpite = citadas.is_empty() && !do_elemento.is_empty() && so_marca;
        if palpite || citadas.iter().any(|uma| !do_elemento.contains(uma)) {
            let motivo = "o item que o plano cita está escondido do modelo de IA ou saiu da tela";
            return Ok(Risco::Recusar(motivo.into()));
        }
        let campos = [&elemento.papel, &elemento.nome].into_iter();
        let escondido = campos.chain(&elemento.detalhe).any(|um| tem_marca(um));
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

/// O que procurar no resto da tela. Se o trecho fala do segredo, qualquer palavra dele pode ser o
/// valor. Se está só ao lado, o trecho inteiro, o que vem depois de dois-pontos e os lados de "é".
fn valores(trecho: &str, fala: bool) -> Vec<&str> {
    let mut todos = vec![trecho];
    if fala {
        todos.extend(trecho.split(|um: char| um.is_whitespace() || ":=".contains(um)));
    } else {
        todos.extend(trecho.split([':', '=']).skip(1));
        todos.extend(trecho.split(" é ").chain(trecho.split(" e\u{301} ")));
    }
    let todos = todos.into_iter().map(|um| um.trim_matches(PONTAS));
    let todos = todos.filter(|um| um.chars().count() > 2 && !so_rotulo(um));
    todos.collect()
}

/// O que cerca uma palavra sem ser parte dela.
const PONTAS: &[char] = &[
    ' ', '\n', '\t', '\u{a0}', '.', ',', ':', ';', '!', '?', '…', '"', '\'', '“', '”', '‘', '’',
    '(', ')', '[', ']', '*',
];

/// As palavras com algarismo, símbolo ou maiúscula no meio, e um pedaço de até dois caracteres,
/// que pode ser uma caixa de um código.
fn com_jeito_de_senha(texto: &str) -> Vec<Range<usize>> {
    let inteiro = texto.trim();
    let caixa = inteiro.chars().count() < 3 && inteiro != "OK";
    let estranha = |um: char| !um.is_lowercase() && !"-/'’".contains(um);
    let palavras = texto.split_whitespace().filter(|uma| {
        let miolo = uma.trim_matches(PONTAS);
        caixa || miolo.chars().skip(1).any(estranha) && !so_rotulo(uma)
    });
    let onde = |uma: &str| uma.as_ptr() as usize - texto.as_ptr() as usize;
    palavras
        .map(|uma| onde(uma)..onde(uma) + uma.len())
        .collect()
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

/// Onde estão os segredos de cada pedaço da tela, em ordem de leitura.
fn achar(
    janela: &str,
    pedacos: &[&str],
    unidades: &[Unidade],
    fala: &[bool],
) -> Vec<Vec<Range<usize>>> {
    // "A" e "de" podem ser parte de um código.
    let rotulo = |um: &str| so_rotulo(um) && (um.chars().count() > 2 || um == "OK");
    let rotulos: Vec<_> = pedacos.iter().map(|um| rotulo(um)).collect();
    let mut achados: Vec<_> = pedacos.iter().map(|pedaco| sozinho(pedaco)).collect();
    // Junta as unidades, confere e devolve a cada pedaço a parte dele. Um rótulo continua à vista.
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
        for forma in ["Cód. de s", "cód. de s", "CÓD. DE S", "Cód. de S"] {
            junto = junto.replace(forma, "senha de s");
        }
        let segredos = segredos(&junto.replace('-', " "));
        for (qual, inicio) in quais.zip(inicios).filter(|(qual, _)| !rotulos[*qual]) {
            let fim = inicio + pedacos[qual].len();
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
    let do_nome = |unidade: usize| unidades[unidade].pedacos.end - 1;
    for qual in (0..total).filter(|qual| unidades[*qual].pedacos.clone().any(|um| fala[um])) {
        let nome = do_nome(qual);
        let detalhe_fala = (unidades[qual].pedacos.start..nome).any(|um| fala[um]);
        let alcance = match () {
            // O valor já está no campo.
            _ if detalhe_fala && !fala[nome] && !rotulos[nome] => 0,
            // "Alterar senha" num menu. Uma senha com jeito de senha já saiu.
            _ if !detalhe_fala && unidades[qual].botao && so_acao(pedacos[nome]) => 0,
            _ if rotulos[nome] => 3,
            // Uma frase costuma trazer o valor.
            _ => 2,
        };
        // Quantas unidades cabem no alcance. Um rótulo, como "Mostrar", não conta. Perto de um
        // rótulo de segredo, uma dica de três palavras ou mais também não.
        let ate_onde = |lado: &mut dyn Iterator<Item = usize>| {
            let mut restam = alcance;
            let cabem = lado.take(10).map(do_nome).take_while(|um| {
                let cabe = restam > 0;
                let dica = alcance == 3 && pedacos[*um].split_whitespace().count() > 2;
                restam -= usize::from(cabe && !dica && !rotulos[*um]);
                cabe
            });
            cabem.count()
        };
        let inicio = qual - ate_onde(&mut (0..qual).rev());
        let fim = qual + 1 + ate_onde(&mut (qual + 1..total));
        conferir("", inicio..fim);
    }
    let nomes: Vec<_> = (0..total).map(do_nome).collect();
    for onde in cartoes(&nomes.iter().map(|um| pedacos[*um]).collect::<Vec<_>>()) {
        onde.for_each(|qual| achados[nomes[qual]].push(0..pedacos[nomes[qual]].len()));
    }
    achados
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
