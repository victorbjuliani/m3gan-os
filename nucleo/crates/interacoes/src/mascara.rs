//! Tira senha, código e número de cartão do texto. Na dúvida, tira a mais.

use std::borrow::Cow;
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

/// O que vem antes de "key" e depois de "chave" quando se fala de um segredo.
const CHAVES_EM_INGLES: &str = "access|auth|authentication|backup|decryption|encryption|master|\
    private|recovery|security|signing|ssh|unlock";
const CHAVES: &str = "assinatura|autenticacao|backup|criptogra\\w+|desbloqueio|encriptacao|filevault|\
    login|mestr[ae]s?|recuperacao|reserva|ssh";
/// Os nomes que só contam numa tela. Num pedido, "acha a chave do produto" e "as perguntas de
/// segurança do trabalho" são comuns, e a tarefa pararia. Um contrato também cita a assinatura
/// eletrônica: ela só conta com quem a digita, ou como rótulo de um campo.
const DE_TELA: &str = "chaves? ?(?:(?:d[aeo]s?|para) ?(?:(?:minha|seu|sua) )?(?:ativacao|licencas?|\
    produtos?|redes?|wi ?fi)|wi ?fi|wpa\\d?)|\
    (?:activation|licen[cs]e|network|product|registration|serial|wi ?fi|wpa\\d?) ?keys?|jwt|\
    (?:perguntas?|respostas?) (?:de seguranca|secretas?)|security (?:answer|question)s?|\
    (?:altere|cadastre|confirme|crie|digite|entre com|esquec(?:eu|i)|informe|insira|preencha|recupere|redefina|\
    repita|troque) (?:aqui )?(?:a )?(?:minha |nova |sua )*assinatura eletr[oô]nica|\
    \\w*(?:passw[oö]rt|kennw[oö]rt|wachtwoord)\\w*|mots? ?de ?passe|parol[ae] d.ordine|\
    codic[ei] (?:di |d.)?(?:accesso|sicurezza|verifica)|\
    \\w+(?:ier|stell|tig)ungscodes?|(?:sicherheits|zugangs|einmal)codes?|\
    (?:cambi|confirm|digit|escrib|ingres|introdu|olvid|recuper|rep[ei]t)\\w* (?:la )?clave|\
    (?:mi|nueva|su|tu) clave|claves? (?:actual|del? (?:acceso|cajero|red|seguridad|usuario|wi ?fi)|\
    incorrecta|personal|privadas?|secretas?)|\
    (?:codigos?|codes?) (?:abaixo|below)(?:\\W*|\\b\\D*: ?)(?:[a-z] )?\\d(?:[ .–]?\\d){3,7}";
/// Estes não têm borda de palavra. No fim, o japonês com o sinal em caractere separado, e a senha em
/// coreano, que também começa "criptografia".
const SEM_BORDA: &str = "^(?:alterar|cadastrar|confirmar|criar|desbloquear|digitar|recuperar|redefinir|trocar) \
    (?:a )?(?:minha |nova |sua )*assinatura eletr[oô]nica|\
    ^(?:minha|sua) assinatura eletr[oô]nica\\W*$|\
    ^(?:bearer|claves?)\\W*$|\\bclaves?:|authorization\\W*bearer|парол|密码|密碼|(?:パ|ハ\u{309a})スワー(?:ド|ト\u{3099})|비밀 ?번호|암호(?:[^화]|$)";
/// O começo das palavras que, na mesma linha de "duas etapas", falam de entrar numa conta.
const ENTRAR: &str = "acess|aprov|ativ|autentic|configur|confirm|entra|prote|segur|valid|\
    approv|auth|enabl|log|secur|sign|turn|verif";
/// Os códigos que, pelo nome, são um segredo, depois e antes da palavra.
const CODIGO_DE: &str = "acesso|ativacao|autenticacao|autorizacao|backups?|confirmacao|emergencia|\
    entrada|liberacao|login|recuperacao|reserva|seguranca|uso [uú]nico|validacao|verificacao";
const CODE_DE: &str = "access|activation|auth|authentication|authorization|backup|confirmation|digit|\
    log ?in|one time|pass|recovery|reset|security|sign in|temporary|unlock|verification|verify";
/// As palavras que, no rótulo de um campo, falam de um segredo em qualquer lugar de um nome colado,
/// como em "alterarsenha" e "stripekey". Na dúvida, contam.
const DENTRO: &str = "card|cart(?:ao|oes)|chave|code|codigo|credential|credencia(?:l|is)|cv[cv]|key|\
    palavras?passe|pwd|secret|segredo|senha|token";
/// O começo dos nomes comuns que têm uma delas dentro. Só ele sai antes da busca.
const COMECO_COMUM: &str =
    "clave de sol\\b|palabras? clave|resenha|(?:re)?desenh|secretar[iy]|tokeni[sz]";
/// Os nomes comuns que saem só como palavra inteira, já sem os acentos: "ricardosenha" conta. São os
/// mais usados em português e em inglês. Um nome raro, como "Keyse", esconde o campo.
const COMUM_INTEIRO: &str = "ricc?ard(?:[aio]|inho|ina)?|cardo[sz][ao]|cardenas|cardea(?:l|is)|cardiff|\
    cardina(?:ls?|is)|cardiac(?:[ao]s?)?|cardio|cardiolog(?:ia|y|ist|ista)|cardiovascular(?:es)?|\
    (?:mio|peri|taqui|tachy)cardi[ao]|cardapios?|cardumes?|cardigans?|cardiga|cardassian(?:[ao]s?)?|\
    picard|bacardi|placards?|discard(?:s|ed|ing)?|(?:flash|post|score|wild)cards?|cardboard|\
    chavez|chave(?:iro|ta|amento|na)s?|(?:en|de|trans)code(?:[sd]|rs?)?|code(?:d|rs?|cs?|in[ae]|x)|\
    codenames?|nicodem(?:us|os?)|sacode|(?:bar|geo|hard|post)codes?|unicode|xcode|psicodehlic[ao]s?|\
    (?:mon|tur|don|joc|whis|lac)keys?|mic?key|hockey|smokey|hawkeye|hickey|sharkey|rickey|\
    h?okey|malarkey|key(?:board|note|stone|stroke|hole|pad|word|chain|frame)s?|key(?:ed|es|nes|ll?a)|\
    crikey|starkey|dickey|hotkeys?";
/// Estas são curtas demais para contar dentro de outro nome: "opinião" tem "pin". Contam inteiras, ou
/// coladas a outra ou a uma de [`JUNTO`].
const DE_CAMPO: &str = "cods?|otps?|pins?";
const JUNTO: &str = "(?:de)?(?:acesso|credito|debito|seguranca|verificacao)|access|activation|api|atual|\
    auth|backup|client|confirm(?:a|ar|ation|e)?|credit|current|d[ao]|debit|digite|id|info|license|\
    login|master|mestra|meu|mfa|minha|my|new|nov[ao]|num|number|n[uú]mero|old|pix|privada|private|\
    recovery|refresh|repetir|repita|security|session|signing|sms|ssh|sua|user|usuario|valor|value|\
    verification|wifi";
/// Os usos de "código" e de "code" que não são um segredo. Os outros, na dúvida, contam: "Escreva o
/// código" pode vir antes de "que enviamos".
const DEPOIS_DE_CODIGO: &str = "fonte|postal|civil|penal|tributario|fiscal|aberto|limpo|promocional|\
    de (?:acessibilidade|area|barras|conduta|cupom|desconto|erro|ehtica|rastreio)|\
    (?:d[aeo]s? )?(?:api|clientes?|fornecedor(?:es)?|ite(?:m|ns)|materia(?:l|is)|pais|produtos?|projeto)|\
    (?:de|dos?) pedidos?";
const ANTES_DE_CODIGO: &str = "bloco|editor|exemplo|linhas?|qualidade|trecho";
const ANTES_DE_CODE: &str = "source|zip|postal|area|country|error|exit|status|promo|discount|\
    coupon|product|item|vs|visual studio|claude";
const DEPOIS_DE_CODE: &str = "of conduct|review|blocks?|editor|quality|samples?|snippets?";

struct Regras {
    /// O segredo pode vir antes ou depois destas palavras.
    segredo: Regex,
    /// Outros nomes de segredo, para saber se uma tela fala de um.
    outros_nomes: Regex,
    de_tela: Regex,
    /// Duas linhas da mesma frase: a de baixo começa com minúscula ou é só um número, ou a de cima
    /// termina numa ligação. Uma palavra só em minúscula, com outra embaixo, são duas colunas.
    partida: Regex,
    /// "Chave de rede elétrica" e "palavras-chave do produto", que não são uma senha.
    comum_de_tela: Regex,
    passos: Regex,
    entrar: Regex,
    colado: Regex,
    codigo: Regex,
    /// Um código que alguém mandou, seja qual for o nome dele.
    chegou: Regex,
    codigo_de_acesso: Regex,
    codigo_comum: Regex,
    /// O que, num rótulo de campo, também pode ser de um segredo.
    de_campo: Regex,
    comuns_do_campo: Regex,
    /// "SMSCode" e "Code1".
    sigla_ou_numero: Regex,
    /// As palavras que abrem uma carteira ou uma conta.
    frase: Regex,
    /// Palavras comuns, que só contam com um indício de que o segredo está no pedido.
    suspeita: Regex,
    indicio: Regex,
    /// Código ditado: dois números, um número ao lado de uma letra, ou três símbolos.
    ditado: Regex,
    sigla: Regex,
    /// "São Paulo", "dígito" e "qual é o código", que não são indício.
    sem_indicio: Regex,
    cartao: Regex,
    numero: Regex,
    entre_numeros: Regex,
    longa: Regex,
    palavra_comum: Regex,
    numero_comum: Regex,
    so_letras: Regex,
}

static REGRAS: LazyLock<Regras> = LazyLock::new(|| {
    let regex = |texto: String| Regex::new(&texto).expect("regra fixa, coberta pelos testes");
    let codigo_de = "acesso|seguran|verifica|confirma|autentica|ativa|desbloqueio|sms|whatsapp";
    let chave_de = "api|acesso|seguran|secreta|privada|pix";
    let forte = format!("{UNIDADES}|{LETRAS}");
    let simbolo = format!("{forte}|{COMUNS}");
    let ponta = r#"[.,:;!?…"“”'‘’()\[\]‹›«»]*"#;
    let data = r"(?:0?[1-9]|[12]\d|3[01])/(?:0?[1-9]|1[0-2])(?:/(?:\d\d)?\d\d)?";
    let hora = r"(?:[01]?\d|2[0-3])(?:h(?:[0-5]\d)?|(?::[0-5]\d){1,2})";
    Regras {
        segredo: regex(format!(
            r"\b(?:(?:contras)?senha\w*|palavras?[- ]passe|\w*password\w*|passcodes?|pins?\d*|cvvs?|cvcs?|tokens?|otp|api[ -]?key|segredos?|palavras? secretas?|frases? de recuperacao|credencia(?:l|is)|(?:chaves? (?:d[aeo] )?(?:{chave_de})|codigos? (?:d[aeo] )?(?:{codigo_de}))\w*)\b"
        )),
        // Estas, até `frase`, leem uma linha por vez, já com espaço no lugar de `_` e de hífen.
        outros_nomes: regex(format!(
            r"\b(?:contrase(?:nh?|ñ)as?|pass ?phrases?|pass ?keys?|passwd|pwd|credentials?|secrets?|otps|(?:cvv|cvc)2|puk\d?|csc|cvn|api ?keys|(?:{CHAVES_EM_INGLES}) keys?|chaves? (?:(?:d[aeo]|para) )?(?:{CHAVES})|2fa|mfa|(?:2|two|dual|multi) ?factor|(?:2|dois) fatores|multi ?fator|authenticator|autenticador|os (?:\d+|{UNIDADES}) digitos|segundo fator|second factor)\b|\bp\.i\.n\b"
        )),
        de_tela: regex(format!(r"\b(?:{DE_TELA})\b|{SEM_BORDA}")),
        comum_de_tela: regex(r"chaves? d[ae]s? redes? eleh?trica|palavras? chaves? d[eo]s? produto".into()),
        partida: regex(r"(?i: (?:d[aeo]|para)|^\W*authorization\W*)\n|(?:^\P{Ll}.*|\s.*)\n\p{Ll}|\n(?:\p{L}-)?\d[\d .–-]*$".into()),
        passos: regex(r"\b(?:(?:em )?(?:2|dois|duas|dos) (?:pasos|passos|etapas)|(?:2|two|multi) ?step)".into()),
        entrar: regex(format!(r"\b(?:{ENTRAR})")),
        colado: regex(r"(\p{Ll})(\p{Lu})".into()),
        codigo: regex(r"\b(?:codigos?|cod|codes?)\b".into()),
        chegou: regex(r"\b(?:(?:re)?envi(?:ad|amos|aremos)|receb[ei]|chegou|sms|sent|receiv|texted|emailed)".into()),
        codigo_de_acesso: regex(format!(
            r"\b(?:(?:{CODE_DE}) codes?|(?:codigos?|cod\.?) (?:(?:(?:de|p/|para|do seu) )?(?:{CODIGO_DE})|(?:de|com) (?:\d+|{UNIDADES}) digitos|(?:secreto|temporario|[uú]nico)s?|de (?:2|duas) etapas|para \w+ (?:[ao] )?(?:(?:minha|sua|seu) )?(?:acesso|conta|identidade|login)))\b"
        )),
        codigo_comum: regex(format!(
            r"\b(?:(?:codigos?|cod\.?) (?:{DEPOIS_DE_CODIGO})|(?:{ANTES_DE_CODIGO}) de codigos?|(?:{ANTES_DE_CODE}) codes?|codes? (?:{DEPOIS_DE_CODE}))\b|^(?:copiar codigo|copy code)$|\b(?:(?:execut|revis|test)\w*(?: d?[oe])? codigos?|(?:review|run|test)\w*(?: the)? codes?)(?:$| (?:abaixo|below)\b)"
        )),
        de_campo: regex(format!(
            r"\b(?:{JUNTO})*(?:{DE_CAMPO})(?:{JUNTO}|{DE_CAMPO})*\b|{DENTRO}|\bclaves?\b|assinatura eletr[oô]nica|\bcart\.|\bcc ?n(?:[oº]|[uú]m\w*|b?r|ro)\b"
        )),
        comuns_do_campo: regex(format!(
            r"\b(?:{COMECO_COMUM}|(?:{COMUM_INTEIRO})\d*\b)"
        )),
        sigla_ou_numero: regex(r"(\p{Lu})(\p{Lu}\p{Ll})|(\p{L})(\d)".into()),
        frase: regex(
            r"\b(?:mnem[oô]nic(?:s|[ao]s?)?|(?:frases?|palavras?)(?: chave)? (?:(?:d[ae]|para) (?:acesso|recuperacao|seguranca|backup)|secretas?|semente)|semente de recuperacao|(?:seed|recovery|secret|backup) ?(?:phrases?|words)|(?:12|24|doze) palavras|(?:12|24) word|(?:recovery|backup) seed)\b"
                .into(),
        ),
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
        numero: regex(format!(
            r"(?i)(?<data>\b(?:(?:19|20)\d\d-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])|(?:0?[1-9]|[12]\d|3[01])[-.](?:0?[1-9]|1[0-2])[-.](?:19|20)\d\d)\b)|(?<digitos>\d+)|\b(?:(?<um>{UNIDADES}|uma?)|(?<mil>mil)|(?<dois>{DEZENAS})|{CENTENAS})\b"
        )),
        entre_numeros: regex(r"(?i)^[\s,;.\-]*(e\s+)?$".into()),
        longa: regex(r"[\w\-]{20,}".into()),
        palavra_comum: regex(r"^\p{L}[\p{Ll}\p{M}]*$".into()),
        numero_comum: regex(format!(
            r"^{ponta}(?:{data}|{hora}|\d\d?|(?:R\$)?\d{{1,3}}(?:\.\d{{3}})?,\d\d){ponta}$"
        )),
        so_letras: regex(format!(
            r"^(?:{ponta}[\p{{L}}\p{{M}}\-/'’]*{ponta}|[^\p{{L}}\p{{N}}]|R\$)$"
        )),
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
    formatos(texto)
}

/// Onde estão os números de seis algarismos ou mais, os de cartão e as chaves compridas, que se
/// conhecem pela forma. Em bytes e em ordem.
pub fn formatos(texto: &str) -> Vec<Range<usize>> {
    let regras = &*REGRAS;
    // "otorrinolaringologista" também passa de 20 letras.
    let chaves = regras.longa.find_iter(texto).map(|achado| achado.range());
    let comum = |onde: &Range<usize>| regras.palavra_comum.is_match(&texto[onde.clone()]);
    let mut achados: Vec<_> = chaves.filter(|onde| !comum(onde)).collect();
    // Os números de uma chave já saíram. O que fica no lugar dela tem o mesmo tamanho.
    let sem_chaves = trocar(texto, &achados, |chave| "\0".repeat(chave.len()));
    achados.extend(numeros(
        &sem_chaves,
        regras.cartao.is_match(&simplificar(texto)),
    ));
    achados.sort_by_key(|onde| onde.start);
    achados
}

/// Troca cada trecho pelo que `marca` devolver. Eles precisam vir em ordem e sem se sobrepor, como
/// em [`segredos`] e [`formatos`]. Senão, há pânico.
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

/// Se o texto cita senha, PIN, chave de API ou outro nome de segredo, com ou sem o segredo.
/// "Chave" e "cartão" sozinhos são comuns demais.
pub fn cita_segredo(texto: &str) -> bool {
    alguma_frase(texto, |linha| {
        REGRAS.segredo.is_match(linha)
            || REGRAS.outros_nomes.is_match(linha)
            || REGRAS
                .passos
                .find(linha)
                .is_some_and(|achado| achado.len() == linha.len() || REGRAS.entrar.is_match(linha))
            || REGRAS.codigo.is_match(linha) && REGRAS.chegou.is_match(linha)
            || REGRAS.codigo_de_acesso.is_match(&sem_usos_comuns(linha))
    })
}

fn sem_usos_comuns(linha: &str) -> Cow<'_, str> {
    REGRAS.codigo_comum.replace_all(linha, " ")
}

/// Se uma tela pode falar de um segredo: o que [`cita_segredo`] acha e qualquer frase com "código"
/// ou "code" que não seja um uso comum. Na dúvida, fala. Uma linha só com a palavra é o título de
/// uma coluna ou de uma aba, e não conta.
pub fn fala_de_segredo(texto: &str) -> bool {
    cita_segredo(texto)
        || alguma_frase(texto, |linha| {
            let resto = REGRAS.comum_de_tela.replace_all(linha, " ");
            REGRAS.de_tela.is_match(&resto)
        })
        || alguma_linha(texto, |linha| {
            let resto = sem_usos_comuns(linha);
            let mut palavras = resto.split(|letra: char| !letra.is_alphanumeric());
            REGRAS.codigo.is_match(&resto)
                && palavras.any(|uma| !uma.is_empty() && !REGRAS.codigo.is_match(uma))
        })
}

/// Se é o rótulo de um campo que pode guardar um segredo. Num campo, "Código", "Chave" e "Cartão"
/// sozinhos também contam, e "Palavra-chave", que em Portugal é uma senha. "Cc" é a cópia de um
/// e-mail.
pub fn rotula_segredo(texto: &str) -> bool {
    let separado = REGRAS.sigla_ou_numero.replace_all(texto, "$1$3 $2$4");
    let de_campo = |linha: &str| {
        let resto = REGRAS.comuns_do_campo.replace_all(linha, " ");
        REGRAS.de_campo.is_match(&resto)
    };
    let conta = |texto: &str| fala_de_segredo(texto) || alguma_linha(texto, de_campo);
    conta(texto) || conta(&separado)
}

/// Se o texto fala de uma frase de recuperação. Cada palavra dela é comum, e nenhuma regra acha
/// onde ela termina.
pub fn fala_de_frase(texto: &str) -> bool {
    alguma_frase(texto, |linha| REGRAS.frase.is_match(linha))
}

/// Se a palavra não parece uma senha: só tem letras, com a pontuação de uma frase, ou é um sinal só. Com
/// `numeros`, também o número do dia a dia, como "3/4", "14h30", "1.234,56" e "página 12". Só com sinais
/// e letras soltas até o número mais perto, ele pode ser um pedaço de código.
pub fn palavra_comum(texto: &str, palavra: &Range<usize>, numeros: bool) -> bool {
    let sinal = |um: char| !um.is_alphanumeric() && !('\u{300}'..='\u{36f}').contains(&um);
    let numero = |uma: &str| uma.contains(char::is_numeric);
    let conta = |uma: &&str| numero(uma) || uma.matches(char::is_alphabetic).nth(1).is_some();
    let antes = || texto[..palavra.start].rsplit(sinal).find(conta);
    let depois = || texto[palavra.end..].split(sinal).find(conta);
    let perto = || antes().is_some_and(numero) || depois().is_some_and(numero);
    let esta = &texto[palavra.clone()];
    REGRAS.so_letras.is_match(esta) || numeros && REGRAS.numero_comum.is_match(esta) && !perto()
}

/// O segundo hífen é o que não quebra linha, comum em página de ajuda. Um nome colado, como
/// "clientSecret", também é lido com um espaço no meio.
fn alguma_linha(texto: &str, regra: impl Fn(&str) -> bool) -> bool {
    let regra = |linha: &str| regra(&simplificar(linha).replace(['_', '-', '\u{2011}'], " "));
    let mut linhas = texto.lines();
    linhas.any(|linha| regra(linha) || regra(&REGRAS.colado.replace_all(linha, "$1 $2")))
}

/// Como [`alguma_linha`], e também cada linha com a de baixo, se a frase continua nela. "Código" e
/// "Entrada" são duas colunas.
fn alguma_frase(texto: &str, regra: impl Fn(&str) -> bool) -> bool {
    let linhas = texto.lines().map(str::trim);
    let linhas: Vec<_> = linhas.filter(|linha| !linha.is_empty()).collect();
    let duas = linhas.windows(2).map(|duas| duas.join("\n"));
    let mut partidas = duas.filter(|duas| REGRAS.partida.is_match(duas));
    alguma_linha(texto, &regra)
        || partidas.any(|duas| alguma_linha(&duas.replace('\n', " "), &regra))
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
