use crate::{LIMITE, MARCA, mascarar};

#[test]
fn pedido_que_fala_de_segredo_sai_inteiro() {
    let nomes = [
        "senha",
        "senhas",
        "senha123",
        "SENHA",
        "contrassenha",
        "palavra-passe",
        "palavras passe",
        "password",
        "passwords",
        "passcode",
        "passcodes",
        "PIN",
        "PINs",
        "pin1234",
        "CVV",
        "cvvs",
        "cvc",
        "cvcs",
        "token",
        "tokens",
        "OTP",
        "API key",
        "segredo",
        "segredos",
        "palavra secreta",
        "palavras secretas",
        "frase de recuperação",
        "frases de recuperação",
        "credencial",
        "credenciais",
        "chave de API",
        "chave de acesso",
        "chave  de acesso",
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
        "código verificador",
        "código de desbloqueio",
        "códigos de verificação",
        "código do SMS",
        "código do WhatsApp",
    ];
    for nome in nomes {
        // O segredo pode vir antes ou depois da palavra.
        for pedido in [
            format!("a minha {nome}, margarida, e entra"),
            format!("usa margarida na {nome}"),
        ] {
            assert_eq!(mascarar(&pedido), MARCA, "{pedido}");
        }
    }
}

#[test]
fn codigo_ou_chave_com_indicio_tira_o_pedido_inteiro() {
    for pedido in [
        // O segredo depois, antes e no meio.
        "o código é margarida azul",
        "O Código É margarida",
        "o codigo eh margarida",
        "o co\u{301}digo e\u{301} margarida",
        "o código chegou. É margarida",
        "os códigos são margarida",
        "os códigos São margarida",
        "margarida, o código é",
        "o código era margarida",
        "o código foi margarida",
        "as chaves são margarida",
        "código do banco: margarida",
        "código=margarida",
        "margarida é o código da porta",
        "margarida é a chave do cofre",
        "o código margarida é esse",
        "usa margarida como código",
        "usa margarida como minha chave",
        "digita margarida no código",
        "digite o código margarida",
        "insere margarida no código",
        "insira margarida no código",
        "preenche o código com margarida",
        "informa o código margarida",
        // Algarismo, sozinho ou com letra.
        "o código 48 29 chegou",
        "o código 7 chegou",
        "o código 12AB chegou",
        "o código AB-12 chegou",
        "o código XK-12-QZ chegou",
        "chaves 12",
        // Número por extenso e letra ditada.
        "código quatro oito",
        "código Quatro Oito",
        "código quatro. oito",
        "código quatro-oito",
        "código quatro; oito; dois",
        "código quatro/oito/dois",
        "código um e três",
        "código vinte",
        "código duzentos",
        "código mil",
        "o código A dois B quatro",
        "o código dois A quatro B",
        "código bê três",
        "código a dois",
        "código três bê",
        "o código x k q chegou",
        "o código jota xis agá chegou",
        "o código XKQZ chegou",
    ] {
        assert_eq!(mascarar(pedido), MARCA, "{pedido}");
    }
}

#[test]
fn conhece_os_numeros_por_extenso() {
    let com_um = "zero um uma dois duas três tres quatro cinco seis meia sete oito nove";
    let com_dois = "dez onze doze treze quatorze catorze quinze dezesseis dezessete dezoito \
        dezenove vinte trinta quarenta cinquenta sessenta setenta oitenta noventa";
    let com_tres = "cem cento duzentos trezentos quatrocentos quinhentos seiscentos setecentos \
        oitocentos novecentos";
    for (nomes, algarismos) in [(com_um, 1), (com_dois, 2), (com_tres, 3), ("mil", 1)] {
        for nome in nomes.split_whitespace() {
            let repetir = |vezes| vec![nome; vezes].join(" ");
            let seis = format!("usa {} aí", repetir(6 / algarismos));
            assert_eq!(mascarar(&seis), "usa [oculto] aí", "{seis}");
            let menos = format!("usa {} aí", repetir(6 / algarismos - 1));
            assert_eq!(mascarar(&menos), menos);
            let codigo = format!("o código {nome} {nome} chegou");
            assert_eq!(mascarar(&codigo), MARCA, "{codigo}");
        }
    }
}

#[test]
fn conhece_as_letras_ditadas() {
    let nomes = "a z bê cê efe gê agá jota ka eme ene pê erre tê vê dáblio dabliu xis ípsilon zê";
    for nome in nomes.split_whitespace() {
        for codigo in [
            format!("o código {nome} três chegou"),
            format!("o código três {nome} chegou"),
            format!("o código {nome} {nome} {nome} chegou"),
        ] {
            assert_eq!(mascarar(&codigo), MARCA, "{codigo}");
        }
    }
}

#[test]
fn numero_comprido_sai_sem_palavra_nenhuma() {
    for (pedido, esperado) in [
        ("usa 4111 1111 1111 1111", "usa [oculto]"),
        ("usa 4111-1111-1111-1111 agora", "usa [oculto] agora"),
        ("usa 4111.1111.1111.1111 agora", "usa [oculto] agora"),
        ("digita 482913", "digita [oculto]"),
        ("digita 482, 913 e entra", "digita [oculto] e entra"),
        ("digita 482; 913", "digita [oculto]"),
        ("quatro oito dois nove um três", "[oculto]"),
        ("quatro oito dois nove um tre\u{302}s", "[oculto]"),
        ("Quatro, oito, 2, nove, um e TRÊS", "[oculto]"),
        ("usa quarenta e oito vinte e nove treze", "usa [oculto]"),
        ("usa duzentos e trinta e um, cento e dois", "usa [oculto]"),
        (
            "usa 482913 e depois 913482 aí",
            "usa [oculto] e depois [oculto] aí",
        ),
        ("usa vinte três vinte três", "usa [oculto]"),
        ("em 2026-12-22 482913", "em 2026-12-22 [oculto]"),
        ("usa 482913 2026-12-22", "usa [oculto] 2026-12-22"),
        ("usa 482913 em 2026-12-22", "usa [oculto] em 2026-12-22"),
        ("usa sk-ABCDEFGHIJKLMNOPQ", "usa [oculto]"),
        ("usa abcdefghij-klmnopqrs", "usa [oculto]"),
        ("usa ABCDEFGHIJKLMNOPQRST", "usa [oculto]"),
    ] {
        assert_eq!(mascarar(pedido), esperado, "{pedido}");
    }
}

#[test]
fn perto_de_cartao_saem_tres_algarismos() {
    for (pedido, esperado) in [
        ("paga no cartão final 1234", "paga no cartão final [oculto]"),
        ("o cartao final 123", "o cartao final [oculto]"),
        (
            "o carta\u{303}o tre\u{302}s um meia",
            "o carta\u{303}o [oculto]",
        ),
        ("dos cartões, o 4829", "dos cartões, o [oculto]"),
        (
            "dos carto\u{303}es, o 4829",
            "dos carto\u{303}es, o [oculto]",
        ),
    ] {
        assert_eq!(mascarar(pedido), esperado, "{pedido}");
    }
}

#[test]
fn pedido_comum_passa_sem_mudanca() {
    for pedido in [
        "abre o relatório de 2026",
        "abre o relatório de 2026-12-22",
        "marca em 22-12-2026 14:30",
        "marca em 1.2.2026",
        "desenha uma resenha em 22/12/2026",
        "soma 12345 com um",
        "soma vinte e cinco mil",
        "procura voos entre 100 e 200 reais",
        "procura voos entre cem e duzentos reais",
        "compra dois cafés e três pães",
        "conta um, dois, três, quatro, cinco",
        "revisa o código da função e roda",
        "revisa os dois códigos",
        "revisa o código e três testes",
        "revisa o código, o três",
        "abre o código do Erasmo",
        "atualiza o código a setembro",
        "abre o relatorio-final",
        "marca dia trinta e um, vinte e duas horas",
        "o código algum dois",
        "abre o código do cliente São Paulo",
        "abre o co\u{301}digo do cliente Sa\u{303}o Paulo",
        "qual é o código do produto",
        "o código do café azul",
        "o código de ética da empresa",
        "o código x k chegou",
        "o código XQZ chegou",
        "o código abCDEF chegou",
        "o código CDEFab chegou",
        "o microcódigo 12 mudou",
        "chaveiro 12",
        "paga um café no cartão",
        "paga 50 reais no cartão",
        "abre o pinterest",
        "põe a chave na lista",
        "marca consulta com o otorrinolaringologista",
        "Desproporcionalmente caro",
        "marca com o otorrinolaringolo\u{301}gico",
        "responde ao WhatsApp da Ana: chego já",
        "abre o PowerPoint em TELA CHEIA",
    ] {
        assert_eq!(mascarar(pedido), pedido);
    }
}

#[test]
fn data_que_nao_existe_e_numero() {
    for pedido in [
        "2026-13-22",
        "2026-12-32",
        "32-12-2026",
        "22-13-2026",
        "4826-12-22",
    ] {
        assert_eq!(mascarar(pedido), MARCA, "{pedido}");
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
