//! Tira senha, código e número de cartão do texto. Na dúvida, tira a mais.

use std::sync::LazyLock;

use regex::Regex;

/// O que fica no lugar do segredo.
pub const MARCA: &str = "[oculto]";

/// Em caracteres. Segura um e-mail ou documento colado no pedido.
pub const LIMITE: usize = 500;

// `\p{M}*` aceita o acento escrito como caractere separado, comum no macOS.
const CODIGO: &str = r"c[oó]\p{M}*digos?";
const NUMERO: &str = r"(?:\d+|\b(?:zero|uma?|dois|duas|tr[eê]\p{M}*s|quatro|cinco|seis|meia|sete|oito|nove|dez|onze|doze|treze|quatorze|catorze|quinze|dezesseis|dezessete|dezoito|dezenove|vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|cento|duzentos|trezentos|quatrocentos|quinhentos|seiscentos|setecentos|oitocentos|novecentos|mil)\b)";
const ENTRE: &str = r"[\s,.\-]+(?:e\s+)?";

struct Regras {
    /// O segredo pode vir antes ou depois destas palavras: o pedido inteiro sai.
    segredo: Regex,
    /// Seis números seguidos, em algarismo ou por extenso, ou uma chave comprida.
    sempre: Regex,
    /// Palavras comuns que também anunciam um segredo.
    suspeita: Regex,
    depois_de_codigo: Regex,
    perto_de_suspeita: Regex,
}

static REGRAS: LazyLock<Regras> = LazyLock::new(|| {
    let regex = |texto: String| Regex::new(&texto).expect("regra fixa, coberta pelos testes");
    Regras {
        segredo: regex(format!(
            r"(?i)\b(?:(?:contras)?senhas?|palavras?[- ]passe|passwords?|passcode|pin|cvv|cvc|token|credencia(?:l|is)|chaves? (?:d[aeo] )?(?:api|acesso|seguran\w*|secreta|privada|pix)|{CODIGO} (?:d[aeo] )?(?:acesso|seguran|verifica|confirma|autentica|ativa|desbloqueio|sms|whatsapp)\w*)\b"
        )),
        sempre: regex(format!(
            r"(?i)\d(?:[ .\-]?\d){{5,}}|{NUMERO}(?:{ENTRE}{NUMERO}){{5,}}|[\w\-]{{20,}}"
        )),
        suspeita: regex(format!(
            r"(?i)\b(?:{CODIGO}|chaves?|cart[aã]\p{{M}}*o|cart[oõ]\p{{M}}*es)\b"
        )),
        depois_de_codigo: regex(format!(
            r"(?is)(\b(?:{CODIGO}|chaves?)\b.*?(?:\b(?:é|e\p{{M}}+|eh|são)\b|[:=]))\s*\S.*"
        )),
        perto_de_suspeita: regex(format!(
            r"(?i){NUMERO}(?:{ENTRE}{NUMERO})+|\w*\d\w*|(?-i:\b\p{{Lu}}{{4,}}\b)|\b\p{{L}}(?:\s+\p{{L}}\b){{2,}}"
        )),
    }
});

/// Devolve o texto sem os segredos e com até [`LIMITE`] caracteres. Só reconhece o que
/// tem jeito de segredo: uma palavra comum ditada como código, sem "é" antes, passa.
pub fn mascarar(texto: &str) -> String {
    let regras = &*REGRAS;
    if regras.segredo.is_match(texto) {
        return MARCA.into();
    }
    let mut limpo = regras.sempre.replace_all(texto, MARCA).into_owned();
    if regras.suspeita.is_match(texto) {
        let cortado = regras
            .depois_de_codigo
            .replace(&limpo, format!("$1 {MARCA}"));
        limpo = regras
            .perto_de_suspeita
            .replace_all(&cortado, MARCA)
            .into_owned();
    }
    limpo.chars().take(LIMITE).collect()
}
