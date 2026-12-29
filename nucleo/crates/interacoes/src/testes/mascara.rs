use crate::{
    LIMITE, MARCA, cita_segredo, fala_de_frase, fala_de_segredo, formatos, mascarar, palavra_comum,
    rotula_segredo, segredos, trocar,
};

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
        "api-key",
        "apikey",
        "DB_PASSWORD",
        "palavras São Senhas",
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
        "o código do comitê: margarida",
        "chave do comitê:margarida",
        "código do Tiete\u{302}=margarida",
        "código do José: margarida",
        "o código do cafe\u{301}: margarida",
        "código da Sé=margarida",
        "o código qual é margarida",
        "o código qual é azaleia",
        "o código qual é a: margarida",
        "o código qual é a, margarida",
        "o código qual é margarida azul",
        "o código qual é  margarida",
        "o código qual é, margarida",
        "os códigos quais são margarida",
        "margarida é o código da porta",
        "margarida é a chave do cofre",
        "o código margarida é esse",
        "usa margarida como código",
        "usa margarida como minha chave",
        "os códigos SÃO margarida",
        "o código será margarida",
        "o código do café é margarida",
        "qual é o código? é margarida",
        "usa margarida como  código",
        "digita margarida no código",
        "manda digitar margarida no código",
        "digite o código margarida",
        "insere margarida no código",
        "insira margarida no código",
        "insiro margarida no código",
        "manda inserir margarida no código",
        "preenche o código com margarida",
        "preencha o código com margarida",
        "manda preencher o código com margarida",
        "informa o código margarida",
        "informe o código margarida",
        "manda informar o código margarida",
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
        "código a-dois",
        "código um dois",
        "código jota um",
        "código uma xis",
        "código dois a",
        "o código K O Q chegou",
        "o código A E I O chegou",
        "o código E sete O nove chegou",
        "o código esse nove ele quatro chegou",
        "o código dê três quê cinco chegou",
        "o código e um x chegou",
        "o código jota vê xis chegou",
        "o código três vê oito chegou",
        "o código jota te xis chegou",
        "o código Tê um chegou",
        "o código um tê",
        "o código um te\u{302}",
        "na tecla tê, usa o código tê um aí",
        "o código qual é? margarida",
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
    let nomes = "b c d f g h i j k l m n p q r s t u v w x y z bê cê efe gê agá jota ka eme ene pê \
        erre tê te\u{302} dáblio dabliu xis ípsilon zê";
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
fn perguntar_qual_e_o_codigo_nao_e_indicio() {
    let quais = "o a os as mesmo meu meus minha minhas seu seus sua suas nosso nossos nossa \
        nossas esse esses essa essas este estes esta estas aquele aqueles aquela aquelas";
    for palavra in quais.split_whitespace() {
        for pergunta in ["qual é", "quais são"] {
            let pedido = format!("{pergunta} {palavra} código do projeto");
            assert_eq!(mascarar(&pedido), pedido);
        }
    }
}

#[test]
fn verbo_de_preencher_e_indicio() {
    let verbos = "digita digite digito digitar digitei digitou digitando informa informe informo \
        informar informei informou informando insira insiro insere inserir inseri inseriu \
        inserindo preencha preenche preencho preencher preenchi preencheu preenchendo";
    for verbo in verbos.split_whitespace() {
        let pedido = format!("{verbo} margarida no código");
        assert_eq!(mascarar(&pedido), MARCA, "{pedido}");
    }
}

#[test]
fn letra_que_e_palavra_comum_conta_no_meio_das_outras() {
    for nome in "a e o dê ele esse quê te vê".split_whitespace() {
        for codigo in [
            format!("o código {nome} jota {nome} chegou"),
            format!("o código jota {nome} {nome} chegou"),
            format!("o código {nome} {nome} jota chegou"),
        ] {
            assert_eq!(mascarar(&codigo), MARCA, "{codigo}");
        }
    }
}

#[test]
fn codigo_ditado_aceita_qualquer_separador() {
    for ditado in [
        "três jota",
        "jota três",
        "a três",
        "três a",
        "te três",
        "três te",
        "três e três",
    ] {
        for separador in ["  ", "-", ", ", "/"] {
            let codigo = format!("o código {} chegou", ditado.replacen(' ', separador, 1));
            assert_eq!(mascarar(&codigo), MARCA, "{codigo}");
        }
    }
    for ditado in ["jota o e", "o jota e", "o e jota"] {
        for (um, dois) in [("-", " "), (" ", "-")] {
            let ditado = ditado.replacen(' ', "#", 1).replacen(' ', dois, 1);
            let codigo = format!("o código {} chegou", ditado.replace('#', um));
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
        ("usa sk-abcdef482913ghijklmnop aí", "usa [oculto] aí"),
        ("usa ghp_ABcd123456EFghIJkl aí", "usa [oculto] aí"),
        (
            "usa ABCDEFGHIJKLMNOPQRST e TSRQPONMLKJIHGFEDCBA",
            "usa [oculto] e [oculto]",
        ),
        ("usa quatro oito dois nove um E três", "usa [oculto]"),
        ("usa quatro oito dois nove um e  três", "usa [oculto]"),
        (
            "o número é vinte e três e quarenta e cinco e sessenta e sete",
            "o número é [oculto]",
        ),
        ("usa 48 e 29 e 13", "usa [oculto]"),
        ("usa 10 e 2 e 10 e 2", "usa [oculto]"),
        ("usa 4829-12-12-2026", "usa [oculto]"),
        ("usa 12-12-2026-4829", "usa [oculto]"),
        ("usa 4829.12.12.2026", "usa [oculto]"),
        ("usa 22.12.2026.4829", "usa [oculto]"),
        ("usa 2026-12-2299", "usa [oculto]"),
        ("usa 22-12-4826", "usa [oculto]"),
        ("usa A2026-12-22", "usa A[oculto]"),
        ("usa ABCDEFGHIJKLMNOPQRST", "usa [oculto]"),
        (
            "usa sk-inventada-1234567890 e 482913",
            "usa [oculto] e [oculto]",
        ),
        (
            "usa 482913 e sk-inventada-1234567890",
            "usa [oculto] e [oculto]",
        ),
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
        (
            "paga no cartão final quarenta e oito e vinte e nove",
            "paga no cartão final [oculto]",
        ),
        (
            "o cartão termina em 48 e 29",
            "o cartão termina em [oculto]",
        ),
        (
            "o cartão termina em 482 e 913",
            "o cartão termina em [oculto]",
        ),
        (
            "paga no cartão final mil e dois",
            "paga no cartão final [oculto]",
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
        "marca em 22-12-2026.",
        "abre nota-22-12-2026",
        "marca em 22.12.2026-feira",
        "marca em 1999-12-22",
        "marca em 2026-05-22",
        "marca em 2026-12-15",
        "marca em 2026-12-31",
        "marca em 31-12-2026",
        "marca em 15-12-2026",
        "marca em 22-05-2026",
        "marca em 22-12-1999",
        "soma alguma 12345",
        "abre a planilha de cem mil reais",
        "desenha uma resenha em 22/12/2026",
        "soma 12345 com um",
        "soma vinte e cinco mil",
        "procura voos entre 100 e 200 reais",
        "procura entre 1500 e 50 reais",
        "procura entre 50 e 1500 reais",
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
        "Qual é o código do produto",
        "qual é meu código",
        "qual é a minha chave",
        "me diz o código qual é",
        "me diz o código, qual é?",
        "quais  são os códigos do projeto",
        "Quais sa\u{303}o as chaves",
        "me diz os códigos quais sao",
        "confere o dígito do código de barras",
        "confere os dígitos três vezes no código",
        "confere o Di\u{301}gito do código de barras",
        "os códigos têm três erros",
        "qual eh o código",
        "qual e\u{301} o código",
        "qual  é o código",
        "qual é  o código",
        "qual é o código e qual é a chave",
        "abre o codigo do cliente Sao Paulo",
        "abre o código do cliente São  Paulo",
        "abre o código do milho",
        "vê um código de exemplo",
        "vê uma chave de fenda na loja",
        "entrega a chave a uma colega",
        "abre as informações do código do consumidor",
        "abre o código do certificado digital",
        "digitaliza o código de conduta",
        "revisa o código e o e-mail",
        "abre o código que ele te mandou",
        "usa a chave que ele te deu",
        "diz que ele te entrega a chave",
        "pede a ele que te dê a chave",
        "põe a chave e o que te pedi na lista",
        "revisa o código e a que ele mandou",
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

/// Uma frase por linha, com `\n` no lugar da quebra. Juntam as listas das revisões desta regra.
fn frases(arquivo: &str) -> Vec<String> {
    arquivo
        .lines()
        .map(|uma| uma.replace("\\n", "\n"))
        .collect()
}

#[test]
fn a_tela_que_fala_de_um_segredo_e_reconhecida_e_a_comum_nao() {
    let fala = |uma: &String| fala_de_segredo(uma) || fala_de_frase(uma);
    let mut calados = frases(include_str!("frases-de-segredo.txt"));
    calados.retain(|uma| !fala(uma));
    assert!(calados.is_empty(), "{calados:?}");
    let mut ligadas = frases(include_str!("frases-comuns.txt"));
    ligadas.retain(fala);
    assert!(ligadas.is_empty(), "{ligadas:?}");
}

#[test]
fn um_pedido_so_cita_o_codigo_que_e_um_segredo() {
    for pedido in [
        "revisa o código da PR",
        "revisa o código do login",
        "abre o código do pedido",
        "copy the code",
        "abre o VS Code",
        "security code review",
        "access code samples",
        "abre o código temporariamente",
        "postcode sent",
        "copy the consent code",
        "abre a apresentação do código",
        "copy the bypass code",
        "escreve um código para validar o formulário",
        "escreve código com validação",
        "manda o código por e-mail",
        "codificado de backup",
        "abre o código de loginterno",
        "acha a chave do produto no meu e-mail",
        "troca a chave do Wi-Fi",
        "faz uma lista de perguntas de segurança para o fornecedor",
        "manda o contrato com a minha assinatura eletrônica",
        "explica o que é JWT",
    ] {
        assert!(!cita_segredo(pedido), "{pedido}");
    }
    // "Cód." não é o "código" que `mascarar` já conhece.
    let de = [
        "acesso",
        "ativação",
        "autenticação",
        "autorização",
        "backup",
        "backups",
        "confirmação",
        "emergência",
        "entrada",
        "liberação",
        "login",
        "recuperação",
        "reserva",
        "segurança",
        "uso único",
        "uso unico",
        "validação",
        "verificação",
    ];
    let de = de.map(|nome| format!("usa o cód. de {nome} margarida"));
    let em_ingles = [
        "access",
        "activation",
        "auth",
        "authentication",
        "authorization",
        "backup",
        "confirmation",
        "6 digit",
        "login",
        "log in",
        "one-time",
        "pass",
        "recovery",
        "reset",
        "security",
        "sign in",
        "temporary",
        "unlock",
        "verification",
        "verify",
    ];
    let em_ingles = em_ingles.map(|nome| format!("the {nome} code margarida"));
    let outros = [
        "a minha senha é margarida",
        "o segundo fator é margarida",
        "a chave de backup é margarida",
        "usa os códigos de backup margarida",
        "usa o código login margarida",
        "usa o cód login margarida",
        "usa o código p/ login margarida",
        "usa o código para login margarida",
        "usa o código do seu login margarida",
        "usa o código de 6 dígitos margarida",
        "usa o código com seis dígitos margarida",
        "usa o código de 2 fatores margarida",
        "usa o código de dois fatores margarida",
        "usa o código de duas etapas margarida",
        "usa o código de 2 etapas margarida",
        "usa o código para confirmar acesso margarida",
        "usa o código para abrir a conta margarida",
        "usa o código para abrir o acesso margarida",
        "usa o código para abrir minha conta margarida",
        "usa o código para abrir sua conta margarida",
        "usa o código para abrir seu login margarida",
        "usa o código para provar a identidade margarida",
        "the backup codes margarida",
        "usa o código secreto margarida",
        "usa os códigos temporários margarida",
        "usa o código único margarida",
        "usa os códigos unicos margarida",
        "usa o código único de acesso margarida",
        "use the code you receive margarida",
        "use the code I'm receiving margarida",
        "use the code my phone receives margarida",
        "usa o código temporário margarida",
        "usa o código enviado margarida",
        "usa o código reenviado margarida",
        "enviamos o código margarida",
        "enviaremos o código margarida",
        "usa o código que recebi margarida",
        "usa o código que recebemos margarida",
        "usa o código que chegou margarida",
        "usa o código por sms margarida",
        "use the code sent margarida",
        "use the code received margarida",
        "use the code texted margarida",
        "use the code emailed margarida",
    ];
    for pedido in de
        .iter()
        .chain(&em_ingles)
        .map(String::as_str)
        .chain(outros)
    {
        assert!(cita_segredo(pedido), "{pedido}");
    }
}

#[test]
fn o_rotulo_de_um_campo_conta_com_uma_palavra_so() {
    let rotulos = [
        "Código",
        "Códigos",
        "Código do produto",
        "Cód.",
        "Códs.",
        "Cods.",
        "Chave",
        "Chaves",
        "Cartão",
        "Cartões",
        "Número do cartão",
        "Cart. de crédito",
        "Nº cart.",
        "Code",
        "Codes",
        "Key",
        "Keys",
        "Card number",
        "Credit card",
        "CARD_NUMBER",
        "CardNumber",
        "cardnumber",
        "CARDNUMBER",
        "creditcard",
        "CC number",
        "CC No.",
        "cc-number",
        "CCNumber",
        "ccnumber",
        "ccnum",
        "ccno",
        "cc num",
        "cardno",
        "cardinfo",
        "cardid",
        "numerodocartao",
        "numerocartao",
        "cartaodecredito",
        "cartaocredito",
        "Senha",
        "novasenha",
        "Nova_senha",
        "palavrapasse",
        "Token",
        "authtoken",
        "clientsecret",
        "secretkey",
        "privatekey",
        "licensekey",
        "smscode",
        "pincode",
        "accesscode",
        "verificationcode",
        "codigoacesso",
        "chavepix",
        "PWDs",
        "Código1",
        "cód1",
        "Code1",
        "Key1",
        "Chave1",
        "Card2",
        "Token1",
        "meusegredo",
        "userpwd",
        "CC nº",
        "CC número",
        "CC nr",
        "CC nro",
        "CC nbr",
        "cvvdocartao",
        "validadedocartao",
        "validadedoscartoes",
        "cartãodecrédito",
        "digiteocodigo",
        "meussegredos",
        "secretaccesskey",
        "keycode",
        "chavepixatual",
        "userapikey",
        "tokenid",
        "secretarn",
        "esenha",
        "accesskeypin",
        "alterarsenha",
        "alteresenha",
        "confirmacaodesenha",
        "jwttoken",
        "webhooksecret",
        "senhadasecretaria",
        "desenharsenha",
        "resenhasenha",
        "Secretariasenha",
        "secretarysecret",
        "tokenizarsenha",
        "Senha da secretária",
        "númerocartão",
        "Cards",
        "clientsecrets",
        "meusegredos",
        "novasenhas",
        "authtokens",
        "AWSKey",
        "JWTToken",
        "senhasecret",
        "OTP1",
        "Etapa1 OTP2",
        "SMSCode",
        "PINCode",
        "OTPCode",
        "SSHKey",
        "Palavra-chave",
        "Palavras-chave",
        "Nova palavra-chave",
        "Confirmar palavra-chave",
        "Barcode e código",
        "Clave",
        "Claves",
        "Clave bancaria",
        "Clave de solicitud",
        "Claves bancarias",
        "Assinatura eletrônica",
        "Assinatura eletronica",
        "Dados\nCartão",
        "Dados\ndo cartão\nde crédito",
    ];
    // Os nomes todos colados que passavam até a #205.
    let furo = "2facode bankcard cardexpiry cardholdernumber chavealeatoria chavenfe chavepixdestino \
                chavepublica consumerkey cvcatual cvvnumber dbpwd deploykey emailcode encryptionkey \
                giftcard giftcode invitecode keyphrase otpvalue passcodeconfirm phonecode \
                productkey publickey qrcode resetcode serialkey servicekey signincode stripekey \
                tokenizationkey tokenizedcard totpcode unlockcode usercredentials credencialdobanco \
                verifycode novopin userpin userpins smsotps codsdeacesso palavraspasse chavepixatual \
                credenciaisdobanco codpin meunovopin pindowifi mackey hmackey one_timecode VPNPin PUK passwd";
    let juntos = "backup digite mestra mfa privada master signing refresh repita acesso deacesso \
                  credito debito seguranca verificacao access activation api atual auth client confirm \
                  confirma confirmar confirmation confirme credit current da do debit id info license \
                  login meu minha my new nova novo num number numero número old pix private recovery \
                  repetir security session sms ssh sua user usuario valor value verification wifi";
    let colados: Vec<_> = juntos.split(' ').map(|um| format!("{um}cod")).collect();
    let rotulos = rotulos.into_iter().chain(furo.split_whitespace());
    let rotulos = rotulos.chain(colados.iter().map(String::as_str));
    let calados: Vec<_> = rotulos.filter(|um| !rotula_segredo(um)).collect();
    assert!(calados.is_empty(), "{calados:?}");
    let comuns = [
        "Nome",
        "Cc",
        "CC",
        "Cco",
        "Cidade",
        "Barcode",
        "Barcodes",
        "Cardápio",
        "Cardápios",
        "Cardíaco",
        "Cardiologia",
        "Chaveiro",
        "Chaveiros",
        "Discard",
        "Discard changes",
        "Discarded",
        "Barcode ou postcode",
        "Keyboard",
        "Keyboards",
        "Keynote",
        "Keynotes",
        "Keyword",
        "Keywords",
        "Postcard",
        "Postcards",
        "Postcode",
        "Postcodes",
        "Secretária",
        "Secretariado",
        "Codinome",
        "Teclado",
        "Cartaz",
        "Carteira",
        "Passeio",
        "Spin",
        "Scc nota",
        "Scc num",
        "Descart.",
        "Encc novo",
        "Cc nome",
        "Cc novo",
        "Decodificar",
        "Mensagem para Ricardo",
        "Mensagem para João Cardoso",
        "RICARDO",
        "Picard",
        "Chavez",
        "Mickey",
        "Monkey",
        "Hockey",
        "Resenha",
        "Escreva sua resenha",
        "Desenhar",
        "Desenhar e resenha",
        "Redesenhar",
        "Desenhado por",
        "Codec",
        "Video codec",
        "Encoder",
        "Decode",
        "Geocode",
        "Hotkey",
        "Keypad",
        "Tokenizer",
        "Tokenizar",
        "Tokenização",
        "Tokenised",
        "Secretary",
        "Wildcard",
        "Scorecard",
        "Cardboard",
        "Cardeal",
        "Barcode1",
        "Keyword2",
        "Keyboard2",
        "Postcode 1",
        "Palabra clave",
        "Palabras clave",
        "Clave de sol",
        "Clavelina",
        "Enclave",
        "Autoclaves",
        "Assinatura",
    ];
    let ligados: Vec<_> = comuns.iter().filter(|um| rotula_segredo(um)).collect();
    assert!(ligados.is_empty(), "{ligados:?}");
}

#[test]
fn uma_palavra_comum_so_fica_de_fora_inteira() {
    for palavra in include_str!("palavras-comuns.txt").lines() {
        for rotulo in [palavra.to_string(), format!("Nome: {palavra}12")] {
            assert!(!rotula_segredo(&rotulo), "{rotulo}");
        }
        for segredo in ["senha", "card", "chave", "code", "key"] {
            for colado in [format!("{palavra}{segredo}"), format!("{segredo}{palavra}")] {
                assert!(rotula_segredo(&colado), "{colado}");
            }
        }
    }
}

#[test]
fn os_nomes_de_uma_frase_de_recuperacao_sao_conhecidos() {
    let falas = [
        "Frase de recuperação",
        "Frase de segurança",
        "Frase de backup",
        "Frase secreta",
        "Frases secretas",
        "Frase-semente",
        "Palavras secretas",
        "Palavras-chave de recuperação",
        "Mnemônica",
        "Mnemônico",
        "Mnemonic",
        "Mnemonics",
        "Seed phrase",
        "Seed words",
        "Recovery phrase",
        "Secret phrase",
        "Backup phrase",
        "Mnemônicos",
        "Palavra de segurança",
        "Seed phrases",
        "recovery_phrase",
        "seed_phrase",
        "frase_de_recuperacao",
        "Recovery\u{2011}phrase",
        "Recovery seed",
        "Backup seed",
        "Semente de recuperação",
    ];
    let calados: Vec<_> = falas.iter().filter(|uma| !fala_de_frase(uma)).collect();
    assert!(calados.is_empty(), "{calados:?}");
    let comuns = [
        "Frase do dia",
        "Palavra-chave",
        "Segurança",
        "Passphrase",
        "Key words",
        "Backup WordPress",
        "Linseed words",
        "Semente de girassol",
        "Palavras\nSecretas",
    ];
    let ligados: Vec<_> = comuns.iter().filter(|uma| fala_de_frase(uma)).collect();
    assert!(ligados.is_empty(), "{ligados:?}");
}

#[test]
fn acha_os_formatos_em_qualquer_ponto_de_um_texto_longo() {
    let longo = "Oi, Ana. ".repeat(200);
    let chave = "sk-inventada-1234567890abc";
    let texto = format!("{longo}Pedido 482913, senha nova, {chave}, dia 14:30");
    let achados = formatos(&texto);
    let achados: Vec<_> = achados.iter().map(|onde| &texto[onde.clone()]).collect();
    assert_eq!(achados, ["482913", chave]);
    // Já `segredos` esconde o texto inteiro, como `mascarar`.
    assert_eq!(segredos(&texto).first(), Some(&(0..texto.len())));
    let mut vistos = Vec::new();
    let trocado = trocar("a bc d", &[2..4, 5..6], |um| {
        vistos.push(um.to_string());
        vistos.len().to_string()
    });
    assert_eq!(
        (trocado.as_str(), vistos.join(",").as_str()),
        ("a 1 2", "bc,d")
    );
}

#[test]
fn palavra_so_de_letras_e_comum_e_com_simbolo_nao() {
    for (palavra, comum) in [
        ("margarida", true),
        ("Margarida!", true),
        ("“Rosa”,", true),
        ("(‘rosa’)", true),
        ("«rosa»", true),
        ("‹rosa›", true),
        ("\"rosa\"", true),
        ("rosa?", true),
        ("rosa…", true),
        ("guarda-chuva", true),
        ("e/ou", true),
        ("d'água", true),
        ("d’água", true),
        // O acento num caractere separado, comum nos nomes de arquivo do Mac.
        ("marc\u{327}o", true),
        ("...", true),
        // Um sinal só, como entre as partes de um título.
        ("–", true),
        ("=", true),
        ("&", true),
        ("R$", true),
        ("lilas&", false),
        ("+margarida", false),
        ("margarida*", false),
        ("*&+!!", false),
        ("==", false),
        ("rosa_azul", false),
        ("rosa.azul", false),
        ("rosa(azul)", false),
        ("rosa@azul", false),
        ("US$", false),
        ("k9", false),
        ("٤٥١", false),
        ("Ⅷ", false),
    ] {
        for numeros in [false, true] {
            let e_comum = palavra_comum(palavra, &(0..palavra.len()), numeros);
            assert_eq!(e_comum, comum, "{palavra} {numeros}");
        }
    }
    // Sem os números, nem o do dia a dia.
    assert!(!palavra_comum("12", &(0..2), false));
}

#[test]
fn numero_do_dia_a_dia_e_comum_so_quando_esta_sozinho() {
    let e_comum = |texto: &str, palavra: &str| {
        let inicio = texto.find(palavra).unwrap();
        palavra_comum(texto, &(inicio..inicio + palavra.len()), true)
    };
    for comum in [
        "5",
        "12",
        "5.",
        "(12)",
        "\"12\"",
        "“12”?",
        "'12'",
        "‘12’",
        "[3],",
        "2?!",
        "3/4",
        "03/04",
        "31/12",
        "3/4/26",
        "03/04/2026,",
        "9h",
        "09h",
        "16h,",
        "6h30",
        "14h30.",
        "23h59",
        "0:45",
        "14:30",
        "14:30:05;",
        "0,50",
        "12,90",
        "123,45",
        "1.234,56",
        "482.913,45",
        "R$12,90",
        "(R$9,99).",
    ] {
        assert!(e_comum(comum, comum), "{comum}");
        let frase = format!("O dia {comum} é bom");
        assert!(e_comum(&frase, comum), "{frase}");
    }
    for outro in [
        "123",
        "2468",
        "a5",
        "5a",
        "½",
        "12%",
        "#12",
        "+12",
        "0/4",
        "32/4",
        "3/0",
        "3/13",
        "3/4/2",
        "3/4/026",
        "3/4/20267",
        "3/",
        "/4",
        "24h",
        "14h3",
        "14h60",
        "14h305",
        "h30",
        "24:00",
        "14:60",
        "14:3",
        "14:30:60",
        "1:20:30:40",
        "1234,56",
        "12,9",
        "12,905",
        "1.23",
        "1.2345",
        "1.234.56",
        "1.23,45",
        "1.234",
        "123.456",
        "R$1.234",
        "1.234.567,8",
        "1.234.567,89",
        "R$12",
        "$12,90",
        "US$12,90",
        "12-30",
        "3/4-5/4",
    ] {
        assert!(!e_comum(outro, outro), "{outro}");
    }
    // Só com sinais, linhas ou letras soltas até outro número, pode ser um pedaço de um código.
    for (texto, palavra) in [
        ("12 34", "12"),
        ("12 34", "34"),
        ("12, 34", "12"),
        ("12 - 34", "34"),
        ("12\n34", "34"),
        ("k9 34", "34"),
        ("34 9k", "34"),
        ("14:30 15:40", "15:40"),
        ("R$ 5,00 7,00", "5,00"),
        ("½ 34", "34"),
        ("34 ½", "34"),
        ("48 e 29", "48"),
        ("48 e 29", "29"),
        // A letra solta com acento, junto ou num caractere separado.
        ("48 é 29", "48"),
        ("48 e\u{301} 29", "29"),
        ("x 7 k 9", "7"),
        ("7 k x9", "7"),
        ("[oculto1] 34", "34"),
        ("34 [oculto1]", "34"),
    ] {
        assert!(!e_comum(texto, palavra), "{texto}: {palavra}");
    }
    for palavra in ["12", "R$", "3,40"] {
        assert!(e_comum("de 12 até R$ 3,40", palavra), "{palavra}");
    }
    for texto in ["3/4 às 14h30", "3/4 a\u{300}s 14h30", "3/4 o\u{303}e 14h30"] {
        assert!(e_comum(texto, "3/4") && e_comum(texto, "14h30"), "{texto}");
    }
}
