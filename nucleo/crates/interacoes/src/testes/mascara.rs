use crate::{LIMITE, MARCA, mascarar};

#[test]
fn pedido_que_fala_de_segredo_sai_inteiro() {
    let nomes = [
        "senha",
        "senhas",
        "SENHA",
        "contrassenha",
        "palavra-passe",
        "palavras passe",
        "password",
        "passwords",
        "passcode",
        "PIN",
        "CVV",
        "cvc",
        "token",
        "credencial",
        "credenciais",
        "chave de API",
        "chave de acesso",
        "chave de segurança",
        "chave da api",
        "chaves secreta",
        "chave privada",
        "chave pix",
        "código de acesso",
        "código de segurança",
        "codigo de seguranca",
        "co\u{301}digo de verificac\u{327}a\u{303}o",
        "código de confirmação",
        "código de autenticação",
        "código de ativação",
        "código de desbloqueio",
        "códigos de verificação",
        "código do SMS",
        "código do WhatsApp",
    ];
    for nome in nomes {
        // O segredo pode vir antes ou depois da palavra.
        for pedido in [
            format!("a minha {nome} é margarida, e entra"),
            format!("usa margarida como {nome}"),
            format!("{nome}: margarida"),
        ] {
            assert_eq!(mascarar(&pedido), MARCA, "{pedido}");
        }
    }
}

#[test]
fn perto_de_codigo_chave_ou_cartao_sai_so_o_segredo() {
    for (pedido, esperado) in [
        ("digita 4829 no código", "digita [oculto] no código"),
        ("o código 48 29 chegou", "o código [oculto] chegou"),
        ("o codigo AB12 chegou", "o codigo [oculto] chegou"),
        ("digita o código XKQZ aí", "digita o código [oculto] aí"),
        ("o código x k q z chegou", "o código [oculto] chegou"),
        ("o código é margarida azul", "o código é [oculto]"),
        ("O CÓDIGO É MARGARIDA", "O CÓDIGO É [oculto]"),
        ("o código é margarida\nazul", "o código é [oculto]"),
        ("o codigo eh margarida", "o codigo eh [oculto]"),
        ("os códigos são margarida", "os códigos são [oculto]"),
        (
            "o co\u{301}digo e\u{301} margarida",
            "o co\u{301}digo e\u{301} [oculto]",
        ),
        ("código do banco: margarida", "código do banco: [oculto]"),
        ("código=margarida", "código= [oculto]"),
        ("a chave é margarida", "a chave é [oculto]"),
        ("código quatro oito", "código [oculto]"),
        ("código vinte e três, quarenta", "código [oculto]"),
        ("paga no cartão final 1234", "paga no cartão final [oculto]"),
        ("o cartao final 1234", "o cartao final [oculto]"),
        (
            "o carta\u{303}o tre\u{302}s um meia",
            "o carta\u{303}o [oculto]",
        ),
        (
            "um dos cartões termina em 12",
            "um dos cartões termina em [oculto]",
        ),
    ] {
        assert_eq!(mascarar(pedido), esperado, "{pedido}");
    }
}

#[test]
fn numero_comprido_sai_sem_palavra_nenhuma() {
    for (pedido, esperado) in [
        ("usa 4111 1111 1111 1111", "usa [oculto]"),
        ("usa 4111-1111-1111-1111 agora", "usa [oculto] agora"),
        ("usa 4111.1111.1111.1111 agora", "usa [oculto] agora"),
        ("digita 482913", "digita [oculto]"),
        ("quatro oito dois nove um três", "[oculto]"),
        ("Quatro, oito, 2, nove, um e TRÊS", "[oculto]"),
        ("usa sk-ABCDEFGHIJKLMNOPQ", "usa [oculto]"),
    ] {
        assert_eq!(mascarar(pedido), esperado, "{pedido}");
    }
}

#[test]
fn conhece_os_numeros_por_extenso() {
    let nomes = "zero um uma dois duas três tres quatro cinco seis meia sete oito nove dez onze \
        doze treze quatorze catorze quinze dezesseis dezessete dezoito dezenove vinte trinta \
        quarenta cinquenta sessenta setenta oitenta noventa cem cento duzentos trezentos \
        quatrocentos quinhentos seiscentos setecentos oitocentos novecentos mil";
    for nome in nomes.split_whitespace() {
        let pedido = format!("digita o código {nome} {nome} aí");
        assert_eq!(mascarar(&pedido), "digita o código [oculto] aí", "{nome}");
    }
}

#[test]
fn pedido_comum_passa_sem_mudanca() {
    for pedido in [
        "abre o relatório de 2026",
        "soma 12345 com um",
        "desenha uma resenha em 22/12/2026",
        "compra dois cafés e três pães",
        "conta um, dois, três, quatro, cinco",
        "revisa o código da função e roda",
        "paga um café no cartão",
        "abre o pinterest",
        "põe a chave na lista",
        "responde ao WhatsApp da Ana: chego já",
        "abre o PowerPoint em TELA CHEIA",
    ] {
        assert_eq!(mascarar(pedido), pedido);
    }
}

#[test]
fn texto_longo_e_cortado_so_depois_da_mascara() {
    let colado = format!("resume isto: {}", "á ".repeat(LIMITE));
    assert_eq!(mascarar(&colado).chars().count(), LIMITE);
    // O corte cairia no meio do número e deixaria "4829".
    let no_corte = format!("{}482913", "á ".repeat((LIMITE - 4) / 2));
    assert!(!mascarar(&no_corte).contains('4'));
}
