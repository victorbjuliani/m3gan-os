//! Tira senha, código e número de cartão do texto. Na dúvida, tira a mais.

use std::sync::LazyLock;

use regex::{Captures, Regex};

/// O que fica no lugar do segredo.
pub const MARCA: &str = "[oculto]";

/// Em caracteres. Segura um e-mail ou documento colado no pedido.
pub const LIMITE: usize = 500;

const UNIDADES: &str = "zero|uma?|dois|duas|tr[eê]\\p{M}*s|quatro|cinco|seis|meia|sete|oito|nove";
const DEZENAS: &str = "dez|onze|doze|treze|quatorze|catorze|quinze|dezesseis|dezessete|dezoito|\
    dezenove|vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa";
const CENTENAS: &str = "cem|cento|duzentos|trezentos|quatrocentos|quinhentos|seiscentos|\
    setecentos|oitocentos|novecentos";
/// Letra ditada, sozinha ou pelo nome. Ficam de fora as que também são palavra comum.
const LETRAS: &str = "[a-df-np-z]|be|ce|efe|ge|aga|jota|ka|eme|ene|pe|erre|te|ve|dabli[ou]|\
    xis|ipsilon|ze";

struct Regras {
    /// O segredo pode vir antes ou depois destas palavras.
    segredo: Regex,
    /// Palavras comuns, que só contam com um indício de que o segredo está no pedido.
    suspeita: Regex,
    indicio: Regex,
    sigla: Regex,
    /// "São Paulo" e "qual é o código", que não são indício.
    sem_indicio: Regex,
    e_acentuado: Regex,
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
    Regras {
        segredo: regex(format!(
            r"\b(?:(?:contras)?senha\w*|palavras?[- ]passe|passwords?|passcodes?|pins?\d*|cvvs?|cvcs?|tokens?|otp|api\s+key|segredos?|palavras?\s+secretas?|frases?\s+de\s+recuperacao|credencia(?:l|is)|(?:chaves?\s+(?:d[aeo]\s+)?(?:{chave_de})|codigos?\s+(?:d[aeo]\s+)?(?:{codigo_de}))\w*)\b"
        )),
        suspeita: regex(r"\b(?:codigos?|chaves?)\b".into()),
        indicio: regex(format!(
            r"\d|[:=]|\b(?:(?:eh|sao|era|foi)\b|como\s+(?:\w+\s+)?(?:codigo|chave)|(?:digit|insir|inser|preench|inform)[aeo]|(?:{DEZENAS}|{CENTENAS}|mil)\b|(?:{UNIDADES})\W+(?:e\s+)?(?:{UNIDADES}|{LETRAS})\b|(?:{LETRAS})\W+(?:{UNIDADES})\b|(?:{LETRAS})(?:\W+(?:{LETRAS})\b){{2}})"
        )),
        sigla: regex(r"\b\p{Lu}{4,}\b".into()),
        sem_indicio: regex(
            r"\bS(?:ão|a\u{303}o)\s+\p{Lu}|(?i:\bqual\s+(?:é|e\u{301}|eh)\b)".into(),
        ),
        e_acentuado: regex(r"(?i)(?:é|e\u{301})(?:\W|$)".into()),
        cartao: regex(r"\bcart(?:ao|oes)\b".into()),
        numero: regex(format!(
            r"(?i)(?<data>\b(?:(?:19|20)\d\d-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])|(?:0?[1-9]|[12]\d|3[01])[-.](?:0?[1-9]|1[0-2])[-.](?:19|20)\d\d)\b)|(?<digitos>\d+)|\b(?:(?<um>{UNIDADES}|mil)|(?<dois>{DEZENAS})|{CENTENAS})\b"
        )),
        entre_numeros: regex(r"(?i)^[\s,;.\-]*(e\s+)?$".into()),
        longa: regex(r"[\w\-]{20,}".into()),
        palavra_comum: regex(r"^\p{L}[\p{Ll}\p{M}]*$".into()),
    }
});

/// Devolve o texto sem os segredos e com até [`LIMITE`] caracteres.
///
/// Só reconhece o que tem jeito de segredo. Passam uma palavra comum ao lado de "código",
/// sem outro indício, e um número curto sem nada que o anuncie.
pub fn mascarar(texto: &str) -> String {
    let regras = &*REGRAS;
    let simples = simplificar(texto);
    let suspeito = regras.suspeita.is_match(&simples)
        && (regras.indicio.is_match(&simples) || regras.sigla.is_match(texto));
    if suspeito || regras.segredo.is_match(&simples) {
        return MARCA.into();
    }
    // Perto de "cartão", os quatro dígitos finais e o código de três também saem.
    let minimo = if regras.cartao.is_match(&simples) {
        3
    } else {
        6
    };
    let sem_numeros = trocar_numeros(texto, minimo);
    let sem_chaves = regras
        .longa
        .replace_all(&sem_numeros, |achado: &Captures<'_>| {
            // "otorrinolaringologista" também passa de 20 letras.
            let comum = regras.palavra_comum.is_match(&achado[0]);
            if comum {
                achado[0].to_owned()
            } else {
                MARCA.to_owned()
            }
        });
    sem_chaves.chars().take(LIMITE).collect()
}

/// Minúsculas, sem os acentos que o vocabulário usa e com "é" escrito "eh" para não se confundir com "e". Aceita o
/// acento em caractere separado, comum no macOS.
fn simplificar(texto: &str) -> String {
    let texto = REGRAS.sem_indicio.replace_all(texto, "");
    let texto = REGRAS.e_acentuado.replace_all(&texto, "eh ");
    let sem_acento = |letra| match letra {
        'á' | 'ã' => Some('a'),
        'ê' => Some('e'),
        'í' => Some('i'),
        'ó' | 'õ' => Some('o'),
        'ç' => Some('c'),
        '\u{300}'..='\u{36f}' => None,
        _ => Some(letra),
    };
    texto
        .to_lowercase()
        .chars()
        .filter_map(sem_acento)
        .collect()
}

/// Troca pela marca cada sequência de números, em algarismo ou por extenso, que soma pelo
/// menos `minimo` algarismos.
fn trocar_numeros(texto: &str, minimo: usize) -> String {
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
        let algarismos = match () {
            _ if achado.name("data").is_some() => 0,
            _ if achado.name("digitos").is_some() => numero.len(),
            _ if achado.name("um").is_some() => 1,
            _ if achado.name("dois").is_some() => 2,
            _ => 3,
        };
        let (inicio, fim, soma, ultimo) = atual;
        let entre = REGRAS.entre_numeros.captures(&texto[fim..numero.start()]);
        let com_e = entre.as_ref().is_some_and(|entre| entre.get(1).is_some());
        // "vinte e três" são dois algarismos, e "cem e duzentos", dois números.
        let composto = com_e && ultimo > algarismos;
        let segue = entre.is_some() && (!com_e || composto || (ultimo, algarismos) == (1, 1));
        atual = if soma > 0 && algarismos > 0 && segue {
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
