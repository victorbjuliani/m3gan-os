//! O que é um endereço, e se foi a pessoa que o disse.

use crate::texto::conhecido;

/// Tudo o que não é claramente o nome de um app conta como endereço, inclusive um caminho de
/// arquivo.
pub fn parece(alvo: &str) -> bool {
    let de_nome = |letra: char| letra.is_alphanumeric() || " -+&'()".contains(letra);
    !conhecido(alvo) || !alvo.chars().all(de_nome)
}

/// O endereço inteiro precisa estar no pedido. Só o começo não basta: o resto pode levar a
/// outro lugar ou carregar um dado da pessoa.
pub fn citado(pedido: &str, alvo: &str) -> bool {
    let alvo = canonico(alvo);
    if alvo.is_empty() {
        return false;
    }
    pedido.split_whitespace().any(|parte| {
        let parte = parte.trim_start_matches(['"', '\'', '“', '(', '<']);
        let parte =
            parte.trim_end_matches(['"', '\'', '”', ')', '>', '.', ',', ';', ':', '!', '?']);
        canonico(parte) == alvo
    })
}

/// Sem `https://`, sem `www.` e sem a barra do fim do site. A caixa só não conta no nome do
/// site. `http://` fica, porque troca uma conexão protegida por outra que não é. Com `@`, nada
/// sai: um site passaria pelo e-mail que a pessoa citou.
pub fn canonico(endereco: &str) -> String {
    let baixo = endereco.to_ascii_lowercase();
    let mut site = baixo.as_str();
    if !site.contains('@') {
        site = site.strip_prefix("https://").unwrap_or(site);
        site = site.strip_prefix("www.").unwrap_or(site);
    }
    let fim = site.find(['/', '?', '#']).unwrap_or(site.len());
    let resto = &endereco[endereco.len() - (site.len() - fim)..];
    format!("{}{}", &site[..fim], if resto == "/" { "" } else { resto })
}
