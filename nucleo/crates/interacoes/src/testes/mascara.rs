use crate::{LIMITE, MARCA, fala_de_frase, fala_de_segredo, formatos, mascarar, segredos, trocar};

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

#[test]
fn os_nomes_de_um_segredo_ligam_a_regra_da_tela() {
    let falas = [
        "Senha",
        "SENHAS SALVAS",
        "Nova_senha",
        "Sua senha expira em 3 dias",
        "PIN",
        "P.I.N.",
        "PIN_CODE",
        "PUK",
        "CVV",
        "CVV2",
        "CVC2",
        "Token",
        "access_token",
        "ACCESS_TOKEN",
        "token_api",
        "OTP",
        "OTPs",
        "Passwd",
        "PWD",
        "API key",
        "API keys",
        "API_KEY",
        "secret_key",
        "Client secret",
        "API secret",
        "Credentials",
        "Passkey",
        "Passkeys",
        "Passphrase",
        "Password",
        "Contrasenha",
        "Contraseña",
        "Contrasena",
        "Cód. de confirmação",
        "Cód. de ativação",
        "Contra-senha",
        "Chave de API",
        "Private key",
        "Access keys",
        "Security key",
        "Encryption key",
        "Master key",
        "Recovery key",
        "SSH key",
        "Chave de recuperação",
        "Chave de criptografia",
        "Chave mestra",
        "Chaves mestras",
        "Chave SSH",
        "2FA",
        "MFA code",
        "Two-factor",
        "2-factor authentication",
        "Multi-factor authentication",
        "2-step verification",
        "Two-step verification",
        "Autenticação de dois fatores",
        "Verificação em dois passos",
        "Verificação em duas etapas",
        "Verificação em 2 etapas",
        "O segundo fator é margarida",
        "Código de acesso",
        "Códigos de acesso",
        "Código para acesso",
        "Código de segurança",
        "Cód. de segurança",
        "Cód de segurança",
        "Cod. verificação",
        "Código de verificação",
        "Código p/ verificação",
        "Código para autenticação",
        "Código de confirmação",
        "Código de autenticação",
        "Código do app autenticador",
        "Código de autorização",
        "Código de validação",
        "Código de liberação",
        "Código de ativação",
        "Código de entrada",
        "Código de login",
        "Código único",
        "Código de uso único",
        "Código de uso unico",
        "Código de recuperação",
        "Códigos de backup",
        "Códigos de reserva",
        "Código temporário",
        "Código enviado por SMS",
        "Código que enviamos",
        "Código recebido",
        "Código por SMS",
        "Digite o código que enviamos para o seu celular",
        "Código de 6 dígitos",
        "Código de três dígitos",
        "Código de quatro dígitos",
        "Código de seis dígitos",
        "Seu código é",
        "Enviamos um código para você",
        "Mandaram seu código",
        "Access code",
        "Security code",
        "Verification code",
        "Verify code",
        "Confirmation code",
        "Authentication code",
        "Authenticator code",
        "Auth code",
        "Login code",
        "Sign-in code",
        "One-time code",
        "Backup codes",
        "Recovery codes",
        "Activation code",
        "Unlock code",
        "Pass code",
        "Enter the 6-digit code",
        "Enter the code we sent you",
        "The code we texted",
        "Codes we emailed",
        "Credential",
        "Passphrases",
        "Secrets",
        "Contraseñas",
        "Contrasenhas",
        "APIKeys",
        "Cód.segurança",
        "Códigos únicos",
        "Código unico",
        "2factor",
        "Verificação de 2 fatores",
        "Verificação com dois fatores",
        "Confirmação em duas etapas",
        "Login em duas etapas",
        "Acesso em dois passos",
        "Two-step login",
        "Two-step sign-in",
        "Two-step authentication",
        "Multi-step verification",
        "We sent you a code",
        "We sent a code to your phone",
        "We’ve sent a code to your email",
        "We've sent a code",
        "We texted you a code",
        "We emailed you a new code",
        "We just sent codes",
        "Enter the code sent to your phone",
        "Enter the code we just sent you",
        "Your code was sent",
        "Six-digit code",
        "Four-digit code",
        "Eight-digit code",
        "Authorization code",
        "Enviaremos um código para o seu celular",
        "Vamos enviar um código para o seu celular",
        "Enviamos um novo código",
        "Enviamos códigos",
        "O código foi enviado para o seu celular",
        "Código que você recebeu por SMS",
        "Código que mandamos",
        "Código via SMS",
        "Código por e-mail",
        "Código por email",
        "Código via e-mail",
        "Código com 6 dígitos",
        "Código numérico de 6 dígitos",
        "Código de oito dígitos",
        "Código do aplicativo autenticador",
        "Código secreto",
        "Códigos temporários",
        "Use este código para acessar sua conta",
        "Código para confirmar seu e-mail",
        "Código para verificar sua conta",
        "Código para validar seu telefone",
        "Código para ativar sua conta",
        "Código para liberar o acesso",
        "Código para autenticar sua conta",
        "Código para autorizar a compra",
        "Código para autorizar o pagamento",
        "Código para recuperar sua conta",
        "Código de dois fatores",
        "Códigos de duas etapas",
        "Autenticação por dois fatores",
        "Autenticação via dois fatores",
        "Verificação de segurança em duas etapas",
        "Validação em duas etapas",
        "Autenticação 2 fatores",
        "Two-step code",
        "Two-step codes",
        "Chave criptográfica",
        "Chaves criptográficas",
        "Código com oito dígitos",
        "Código que você vai receber",
        "O código será enviado",
        "Código por WhatsApp",
        "Código por mensagem",
        "Vamos te enviar um código",
        "Vamos mandar um código",
        "Você receberá um código",
        "Enviamos um e-mail com o código",
        "Enviamos um email com o código",
        "Enviamos um SMS com um código",
        "We'll send you a code",
        "We\u{2019}ll text you a code",
        "We will email your code",
        "We have sent the code",
        "Enter the code we've sent",
        "Enter the code we\u{2019}ve sent",
        "Enter the code we have sent you",
        "The code has been sent",
        "We sent a 6-digit code",
        "Código que te enviamos",
        "Código do seu app autenticador",
        "Pass phrase",
        "Pass-key",
        "Second factor",
        "Your code is",
        "Temporary code",
        "Reset code",
        "SMS code",
        "6\u{2011}digit code",
        "One\u{2011}time code",
        "Sign\u{2011}in code",
        "Two\u{2011}factor authentication",
        "2\u{2011}step verification",
        "Bem-vinda\nVerificação em duas etapas\nContinuar",
    ];
    let calados: Vec<_> = falas.iter().filter(|uma| !fala_de_segredo(uma)).collect();
    assert!(calados.is_empty(), "{calados:?}");
    let comuns = [
        "Código",
        "Código do produto",
        "Código postal",
        "Código-fonte",
        "Código\nAções\nEnviar",
        "O código é aberto",
        "Code",
        "Codes of conduct",
        "Source code",
        "Key",
        "Keyboard keys",
        "Chave",
        "Palavra-chave",
        "Chaveiro",
        "Cartão de visita",
        "Secretária",
        "Segundo fato",
        "Dois fatos",
        "Passagem",
        "Compartilhar",
        "Spinner",
        "Enviamos um convite",
        "Digitos",
        "Mandamos um presente",
        "Inscrição em 2 passos",
        "Finalize em dois passos",
        "A dois passos do metrô",
        "Processo seletivo em duas etapas",
        "Prova em 2 etapas",
        "Os dois fatores de risco",
        "Two-step process",
        "2-step guide",
        "Multi-step form",
        "Código\nValidade\nPreço",
        "Código\nEntrada",
        "Código\nEnviado em",
        "Código\nAtivo",
        "Login\nCode",
        "O código valida o CPF",
        "O código libera a memória",
        "O código recupera a sessão",
        "Código acessa a API",
        "Código de acessibilidade",
        "Código de validade",
        "Código de uso do solo",
        "Código para uso interno",
        "Código por região",
        "Barcode sent to the printer",
        "We sent the invoice",
        "O código recebeu uma atualização",
        "Escreva código com segurança",
        "Código com backup",
        "Escreva código em dois passos",
        "We sent you a discount code",
        "We sent the source code",
        "Enviamos a nota da compra com código",
        "Enviamos o produto código 12",
    ];
    let ligados: Vec<_> = comuns.iter().filter(|uma| fala_de_segredo(uma)).collect();
    assert!(ligados.is_empty(), "{ligados:?}");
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
        "Secret word",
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
