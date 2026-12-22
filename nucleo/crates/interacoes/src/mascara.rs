//! Tira senha, código e número de cartão do texto. Na dúvida, tira a mais.

use std::sync::LazyLock;

use regex::{Captures, Regex};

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
    e_acentuado: Regex,
    t_ditado: Regex,
    cartao: Regex,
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
            r"S(?:ão|a\u{303}o|ao)\s+\p{Lu}|(?i:d(?:í|i\u{301})gitos?|qua(?:l\s+(?:é|e\u{301}|eh)|is\s+s(?:ão|a\u{303}o|ao))(?:\s+(?:[oa]s?|mesmo|meus?|minhas?|seus?|suas?|noss[oa]s?|ess[ea]s?|est[ea]s?|aquel[ea]s?)\s|\W*$))"
                .into(),
        ),
        e_acentuado: regex(r"(?i)(?:é|e\u{301})(\W|$)".into()),
        t_ditado: regex(r"(?i)t(?:ê|e\u{302})(\W|$)".into()),
        cartao: regex(r"cart(?:ao|oes)".into()),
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
    let regras = &*REGRAS;
    let simples = simplificar(texto);
    if regras.segredo.is_match(&simples) {
        return MARCA.into();
    }
    if regras.suspeita.is_match(&simples) {
        let resto = simplificar(&regras.sem_indicio.replace_all(texto, " "));
        let indicios = [&regras.indicio, &regras.ditado];
        if indicios.iter().any(|regra| regra.is_match(&resto)) || regras.sigla.is_match(texto) {
            return MARCA.into();
        }
    }
    let sem_chaves = regras.longa.replace_all(texto, |achado: &Captures<'_>| {
        // "otorrinolaringologista" também passa de 20 letras.
        let comum = regras.palavra_comum.is_match(&achado[0]);
        if comum {
            achado[0].to_owned()
        } else {
            MARCA.to_owned()
        }
    });
    let sem_numeros = trocar_numeros(&sem_chaves, regras.cartao.is_match(&simples));
    sem_numeros.chars().take(LIMITE).collect()
}

/// Minúsculas com um espaço só entre palavras, sem os acentos que o vocabulário usa. O "é"
/// vira "eh", para não se confundir com "e". Aceita o acento em caractere separado, comum
/// no macOS.
fn simplificar(texto: &str) -> String {
    let texto = REGRAS.e_acentuado.replace_all(texto, "eh$1");
    // "tê" é a letra, e "te", o pronome.
    let texto = REGRAS.t_ditado.replace_all(&texto, "t$1");
    let sem_acento = |letra| match letra {
        'á' | 'ã' => Some('a'),
        'ê' => Some('e'),
        'í' => Some('i'),
        'ó' | 'õ' => Some('o'),
        'ç' => Some('c'),
        '\u{300}'..='\u{36f}' => None,
        _ => Some(letra),
    };
    let texto: String = texto
        .to_lowercase()
        .chars()
        .filter_map(sem_acento)
        .collect();
    texto.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Troca pela marca cada sequência de seis algarismos ou mais, contando os ditos por
/// extenso. Perto de "cartão" bastam três, para pegar o final do número e o código de trás.
fn trocar_numeros(texto: &str, perto_de_cartao: bool) -> String {
    let (minimo, mil) = if perto_de_cartao { (3, 3) } else { (6, 1) };
    let mut saida = String::new();
    let mut copiado = 0;
    // Início, fim, algarismos da sequência e algarismos do último número dela.
    let mut atual = (0, 0, 0, 0);
    let mut fechar = |(inicio, fim, soma, _): (usize, usize, usize, usize)| {
        if soma >= minimo {
            saida.push_str(&texto[copiado..inicio]);
            saida.push_str(MARCA);
            copiado = fim;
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
    saida + &texto[copiado..]
}
