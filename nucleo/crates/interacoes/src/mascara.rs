//! Tira senha, código e número de cartão do texto. Na dúvida, tira a mais.

use std::ops::Range;
use std::sync::LazyLock;

use regex::Regex;

/// O que fica no lugar do segredo.
pub const MARCA: &str = "[oculto]";

/// Em caracteres. Segura um e-mail ou documento colado no pedido.
pub const LIMITE: usize = 500;

const UNIDADES: &str = "zero|dois|duas|tr[eê]\\p{M}*s|quatro|cinco|seis|meia|sete|oito|nove";
const DEZENAS: &str = "dez|onze|doze|treze|quatorze|catorze|quinze|dezesseis|dezessete|dezoito|\
    dezenove|vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa";
const CENTENAS: &str = "cem|cento|duzentos|trezentos|quatrocentos|quinhentos|seiscentos|\
    setecentos|oitocentos|novecentos";
/// Letra ditada, sozinha ou pelo nome, que não é palavra comum.
const LETRAS: &str = "[b-df-np-z]|be|ce|efe|ge|aga|jota|ka|eme|ene|pe|erre|dabli[ou]|xis|ipsilon|\
    ze";
/// Letra que também é palavra comum. Só conta no meio dos outros.
const COMUNS: &str = "a|e|o|de|ele|esse|que|te|ve";

struct Regras {
    /// O segredo pode vir antes ou depois destas palavras.
    segredo: Regex,
    /// Palavras comuns, que só contam com um indício de que o segredo está no pedido.
    suspeita: Regex,
    indicio: Regex,
    /// Código ditado: dois números, um número ao lado de uma letra, ou três símbolos.
    ditado: Regex,
    sigla: Regex,
    /// "São Paulo", "dígito" e "qual é o código", que não são indício.
    sem_indicio: Regex,
    cartao: Regex,
    /// As palavras que abrem uma carteira ou uma conta.
    frase: Regex,
    numero: Regex,
    entre_numeros: Regex,
    longa: Regex,
    palavra_comum: Regex,
}

static REGRAS: LazyLock<Regras> = LazyLock::new(|| {
    let regex = |texto: String| Regex::new(&texto).expect("regra fixa, coberta pelos testes");
    let codigo_de = "acesso|seguran|verifica|confirma|autentica|ativa|desbloqueio|sms|whatsapp";
    let chave_de = "api|acesso|seguran|secreta|privada|pix";
    let forte = format!("{UNIDADES}|{LETRAS}");
    let simbolo = format!("{forte}|{COMUNS}");
    Regras {
        segredo: regex(format!(
            r"\b(?:(?:contras)?senha\w*|palavras?[- ]passe|\w*password\w*|passcodes?|pins?\d*|cvvs?|cvcs?|tokens?|otp|api[ -]?key|segredos?|palavras? secretas?|frases? de recuperacao|credencia(?:l|is)|(?:chaves? (?:d[aeo] )?(?:{chave_de})|codigos? (?:d[aeo] )?(?:{codigo_de}))\w*)\b"
        )),
        suspeita: regex(r"\b(?:codigos?|chaves?)\b".into()),
        indicio: regex(format!(
            r"\d|[:=]|\b(?:eh|sao|sera|era|foi|como (?:\w+ )?(?:codigo|chave)|(?:digit|inform)(?:a|e|o|ar|ei|ou|ando)|insir[ao]|inser(?:e|ir|i|iu|indo)|preench(?:a|e|o|er|i|eu|endo)|{DEZENAS}|{CENTENAS}|mil)\b"
        )),
        ditado: regex(format!(
            r"\b(?:(?:{UNIDADES}|uma?)\W+(?:e )?(?:{forte}|uma?)|(?:{LETRAS})\W+(?:{UNIDADES}|uma?)|(?:{UNIDADES})\W+(?:a|te)|(?:a|te)\W+(?:{UNIDADES})|(?:{forte})\W+(?:{simbolo})\W+(?:{simbolo})|(?:{simbolo})\W+(?:{forte})\W+(?:{simbolo})|(?:{simbolo})\W+(?:{simbolo})\W+(?:{forte}))\b"
        )),
        sigla: regex(r"\b\p{Lu}{4,}\b".into()),
        sem_indicio: regex(
            r"S(?:ão|a\u{303}o|ao)\s+\p{Lu}|(?i:d(?:í|i\u{301})gito\b|qua(?:l\s+(?:é|e\u{301}|eh)|is\s+s(?:ão|a\u{303}o|ao))(?:\s+(?:[oa]s?|mesmo|meus?|minhas?|seus?|suas?|noss[oa]s?|ess[ea]s?|est[ea]s?|aquel[ea]s?)\s|\W*$))"
                .into(),
        ),
        cartao: regex(r"cart(?:ao|oes)".into()),
        frase: regex(
            r"\b(?:mnemonics?|(?:frases?|palavras?)(?:[ -]chave)?[ -](?:de[ -](?:recuperacao|seguranca|backup)|secretas?|semente|mnem[oô]nicas?)|(?:seed|recovery|secret|backup)[ -](?:phrases?|words?))\b"
                .into(),
        ),
        numero: regex(format!(
            r"(?i)(?<data>\b(?:(?:19|20)\d\d-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])|(?:0?[1-9]|[12]\d|3[01])[-.](?:0?[1-9]|1[0-2])[-.](?:19|20)\d\d)\b)|(?<digitos>\d+)|\b(?:(?<um>{UNIDADES}|uma?)|(?<mil>mil)|(?<dois>{DEZENAS})|{CENTENAS})\b"
        )),
        entre_numeros: regex(r"(?i)^[\s,;.\-]*(e\s+)?$".into()),
        longa: regex(r"[\w\-]{20,}".into()),
        palavra_comum: regex(r"^\p{L}[\p{Ll}\p{M}]*$".into()),
    }
});

/// Devolve o texto sem os segredos e com até [`LIMITE`] caracteres.
///
/// Só reconhece o que tem jeito de segredo. Passam uma palavra comum ao lado de "código",
/// sem outro indício, um símbolo só ditado perto dela e um número curto sem nada que o
/// anuncie.
pub fn mascarar(texto: &str) -> String {
    let texto = trocar(texto, &segredos(texto), |_| MARCA.into());
    texto.chars().take(LIMITE).collect()
}

/// Onde estão os segredos, em bytes e em ordem. Vale o que [`mascarar`] reconhece.
pub fn segredos(texto: &str) -> Vec<Range<usize>> {
    let regras = &*REGRAS;
    let simples = simplificar(texto);
    let inteiro = 0..texto.len();
    if regras.segredo.is_match(&simples) {
        return vec![inteiro];
    }
    if regras.suspeita.is_match(&simples) {
        let resto = simplificar(&regras.sem_indicio.replace_all(texto, " "));
        let indicios = [&regras.indicio, &regras.ditado];
        if indicios.iter().any(|regra| regra.is_match(&resto)) || regras.sigla.is_match(texto) {
            return vec![inteiro];
        }
    }
    // "otorrinolaringologista" também passa de 20 letras.
    let chaves = regras.longa.find_iter(texto).map(|achado| achado.range());
    let comum = |onde: &Range<usize>| regras.palavra_comum.is_match(&texto[onde.clone()]);
    let mut achados: Vec<_> = chaves.filter(|onde| !comum(onde)).collect();
    // Os números de uma chave já saíram. O que fica no lugar dela tem o mesmo tamanho.
    let sem_chaves = trocar(texto, &achados, |chave| "\0".repeat(chave.len()));
    achados.extend(numeros(&sem_chaves, regras.cartao.is_match(&simples)));
    achados.sort_by_key(|onde| onde.start);
    achados
}

/// Troca cada trecho pelo que `marca` devolver.
pub fn trocar(
    texto: &str,
    trechos: &[Range<usize>],
    mut marca: impl FnMut(&str) -> String,
) -> String {
    let mut saida = String::new();
    let mut copiado = 0;
    for onde in trechos {
        saida += &texto[copiado..onde.start];
        saida += &marca(&texto[onde.clone()]);
        copiado = onde.end;
    }
    saida + &texto[copiado..]
}

/// As palavras de um rótulo que nomeia um segredo sem mostrar nenhum, como "Senha atual". Já no
/// formato de [`simplificar`].
const DE_ROTULO: &str = "senha senhas password passcode pin cvv cvc codigo codigos cod code chave token cartao card \
    número numero number verificacao verification confirmacao seguranca security acesso access api wifi wi fi rede \
    a o as os da de do das dos e em na no ou para por com sem que sua suas seu seus minha meu nova novo atual antiga \
    abre abrir tela pagina campo confirmar confirme digite digitar insira informe repita validar ajuda help conta \
    account email mail usuario user nome name telefone proximo next fechar close back sign up entrar continuar \
    cancelar voltar avancar sair acessar login ok your my new current confirm enter type \
    mostrar mostra ocultar exibir ver copiar enviar reenviar show hide copy send resend";
/// As de um botão que mexe no segredo e não fica ao lado dele, como "Alterar senha".
const DE_ACAO: &str = "alterar altera mudar muda trocar troca redefinir redefine recuperar recupera criar cria \
    definir gerar esqueci esqueceu perdi salvar lembrar change reset forgot save remember create";
/// As que nomeiam o segredo. Depois delas, uma palavra solta pode ser o valor, mesmo que esteja
/// na lista: "muda a senha para acesso". Ligada por uma destas outras, não: "senha do wifi".
const NOMES: &str =
    "senha senhas password passcode pin cvv cvc codigo codigos cod code chave token cartao card";
const LIGACOES: &str = "da de do das dos em na no sua seu minha meu wi";
const QUAL_DELAS: &str = "atual antiga nova novo eh";

/// Se o texto só nomeia o segredo, sem mostrar nada que possa ser ele.
pub fn so_rotulo(texto: &str) -> bool {
    let simples = simplificar(texto);
    let miolo = simples.trim_matches(|um| " .,;:?!()*".contains(um));
    let de_palavra = |um: char| um.is_alphanumeric() || " -/.,'’".contains(um);
    let (mut antes, mut nomeou) = ("", false);
    let mut palavras = palavras(miolo).peekable();
    palavras.peek().is_some()
        && miolo.chars().all(de_palavra)
        && palavras.all(|palavra| {
            let ligada = [palavra, antes].iter().any(|uma| esta_em(uma, LIGACOES));
            let qual = esta_em(palavra, QUAL_DELAS);
            let solta = esta_em(antes, "eh para por") || nomeou && !ligada && !qual;
            nomeou |= esta_em(palavra, NOMES);
            antes = palavra;
            !solta && (qual || esta_em(palavra, DE_ROTULO) || esta_em(palavra, DE_ACAO))
        })
}

/// Se é o texto de um botão que mexe no segredo. Com dois-pontos, é o rótulo de um campo.
pub fn so_acao(texto: &str) -> bool {
    let simples = simplificar(texto);
    let acao = palavras(&simples).any(|palavra| esta_em(palavra, DE_ACAO));
    acao && !simples.ends_with(':') && so_rotulo(texto)
}

/// Se o texto fala de senha, código, chave ou cartão, com ou sem o segredo.
pub fn fala_de_segredo(texto: &str) -> bool {
    let simples = simplificar(texto).replace("cod. ", "codigo ");
    let regras = &*REGRAS;
    let quais = [&regras.segredo, &regras.suspeita, &regras.cartao];
    quais.iter().any(|regra| regra.is_match(&simples))
}

/// Se o texto fala de uma frase de recuperação. Cada palavra dela é comum, e nenhuma regra acha
/// onde ela termina.
pub fn fala_de_frase(texto: &str) -> bool {
    REGRAS.frase.is_match(&simplificar(texto))
}

fn palavras(simples: &str) -> impl Iterator<Item = &str> {
    let palavras = simples.split(|letra: char| !letra.is_alphanumeric());
    palavras.filter(|palavra| !palavra.is_empty())
}

fn esta_em(palavra: &str, lista: &str) -> bool {
    lista.split_whitespace().any(|outra| outra == palavra)
}

/// Minúsculas com um espaço só entre palavras, sem os acentos que o vocabulário usa. Aceita
/// o acento em caractere separado, comum no macOS.
fn simplificar(texto: &str) -> String {
    let texto = texto
        .to_lowercase()
        .replace("e\u{301}", "é")
        .replace("e\u{302}", "ê")
        // Para não confundir "é" com "e", nem a letra "tê" com o pronome "te".
        .replace('é', "eh")
        .replace("tê", "t");
    let sem_acento = |letra| match letra {
        'á' | 'ã' => Some('a'),
        'ê' => Some('e'),
        'í' => Some('i'),
        'ó' | 'õ' => Some('o'),
        'ç' => Some('c'),
        '\u{300}'..='\u{36f}' => None,
        _ => Some(letra),
    };
    let texto: String = texto.chars().filter_map(sem_acento).collect();
    texto.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Acha cada sequência de seis algarismos ou mais, contando os ditos por
/// extenso. Perto de "cartão" bastam três, para pegar o final do número e o código de trás.
fn numeros(texto: &str, perto_de_cartao: bool) -> Vec<Range<usize>> {
    let (minimo, mil) = if perto_de_cartao { (3, 3) } else { (6, 1) };
    let mut achados = Vec::new();
    // Início, fim, algarismos da sequência e algarismos do último número dela.
    let mut atual = (0, 0, 0, 0);
    let mut fechar = |(inicio, fim, soma, _): (usize, usize, usize, usize)| {
        if soma >= minimo {
            achados.push(inicio..fim);
        }
    };
    for achado in REGRAS.numero.captures_iter(texto) {
        let numero = achado.get_match();
        let tem = |nome| achado.name(nome).is_some();
        // Data grudada em outro número não é data.
        let antes = &texto.as_bytes()[..numero.start()];
        let depois = &texto.as_bytes()[numero.end()..];
        let solta = !matches!(antes, [.., b'0'..=b'9', b'-' | b'.'])
            && !matches!(depois, [b'-' | b'.', b'0'..=b'9', ..]);
        let algarismos = match () {
            _ if tem("data") && solta => 0,
            _ if tem("data") || tem("digitos") => numero.len(),
            _ if tem("um") => 1,
            _ if tem("mil") => mil,
            _ if tem("dois") => 2,
            _ => 3,
        };
        let (inicio, fim, soma, ultimo) = atual;
        let entre = REGRAS.entre_numeros.captures(&texto[fim..numero.start()]);
        let com_e = entre.as_ref().is_some_and(|entre| entre.get(1).is_some());
        // "vinte e três" são dois algarismos, e "cem e duzentos", dois números.
        let composto = com_e && ultimo > algarismos && !tem("digitos");
        let junta = !com_e || composto || perto_de_cartao || ultimo.max(algarismos) < 3;
        atual = if soma > 0 && algarismos > 0 && entre.is_some() && junta {
            let mais = if composto { 0 } else { algarismos };
            (inicio, numero.end(), soma + mais, algarismos)
        } else {
            fechar(atual);
            (numero.start(), numero.end(), algarismos, algarismos)
        };
    }
    fechar(atual);
    achados
}
