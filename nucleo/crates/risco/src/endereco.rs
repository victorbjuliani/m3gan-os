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
/// site. `http://` fica, porque troca uma conexão protegida por outra que não é.
/// Com `@`, o `https://` também fica: sem ele, um site passaria pelo e-mail que a pessoa citou.
fn canonico(endereco: &str) -> String {
    let baixo = endereco.to_ascii_lowercase();
    let sem_https = baixo.strip_prefix("https://");
    let sem_https = sem_https
        .filter(|resto| !resto.contains('@'))
        .unwrap_or(&baixo);
    let sem_www = sem_https.strip_prefix("www.").unwrap_or(sem_https);
    let fim = sem_www.find(['/', '?', '#']).unwrap_or(sem_www.len());
    let resto = &endereco[endereco.len() - (sem_www.len() - fim)..];
    format!(
        "{}{}",
        &sem_www[..fim],
        if resto == "/" { "" } else { resto }
    )
}
