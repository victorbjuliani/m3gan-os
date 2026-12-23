//! Quando três falhas são do mesmo passo. Entre uma e outra, a tarefa sempre avança.

mod comum;

use comum::*;
use modelo::Pergunta;
use plano::{Resposta, Tela};

use Resposta::Nenhuma;

/// Um passo que falha.
#[derive(Clone, Debug)]
struct Tentativa {
    acao: String,
    app: &'static str,
    identidade: Option<&'static str>,
    /// O que há na tela, como "papel: nome" ou "papel: nome | detalhe".
    na_tela: Vec<&'static str>,
    /// A descrição do elemento que o modelo escolhe, se for perguntado.
    escolhe: &'static str,
    /// Falha porque um aviso de outro app aparece, e não pelo prazo.
    com_aviso: bool,
}

const TUDO: [&str; 6] = [
    "botão: Enviar",
    "botão: Excluir | Ana",
    "botão: Excluir | Bia",
    "botão: Salvar | na barra",
    "campo: Buscar",
    "botão: Buscar",
];

fn tentativa(acao: &str) -> Tentativa {
    Tentativa {
        acao: acao.into(),
        app: "Mail",
        identidade: None,
        na_tela: TUDO.into(),
        escolhe: "",
        com_aviso: false,
    }
}

impl Tentativa {
    fn escolhe(self, escolhe: &'static str) -> Self {
        Self { escolhe, ..self }
    }

    fn sem(mut self, fora: &str) -> Self {
        self.na_tela.retain(|nome| *nome != fora);
        self
    }

    fn em(self, app: &'static str) -> Self {
        Self { app, ..self }
    }

    fn de(self, identidade: &'static str) -> Self {
        let identidade = Some(identidade);
        Self { identidade, ..self }
    }

    fn tela(&self, etapa: usize) -> Tela {
        let nomes: Vec<_> = self
            .na_tela
            .iter()
            .map(|nome| nome.split_once(": ").unwrap())
            .collect();
        let so_nomes: Vec<_> = std::iter::once("Abrir")
            .chain(nomes.iter().map(|nome| nome.1))
            .collect();
        let mut tela = tela("Entrada", &so_nomes, &format!("Etapa{etapa}"));
        for (elemento, (papel, _)) in tela.elementos.iter_mut().skip(1).zip(nomes) {
            elemento.papel = papel.into();
        }
        tela.app = self.app.into();
        tela.identidade = self.identidade.map(Into::into);
        tela
    }
}

fn aviso() -> Tela {
    let mut aviso = tela("Aviso", &["Ok"], "");
    aviso.app = "WhatsApp".into();
    aviso
}

/// Faz as tentativas e diz em qual a tarefa parou por repetir o mesmo passo, se parou.
async fn parou_na(tentativas: &[Tentativa]) -> Option<usize> {
    let mut planos: Planos = Vec::new();
    for (n, tentativa) in tentativas.iter().enumerate() {
        let avanca = clicar("Abrir", &format!("Etapa{}", n + 1));
        let falha = passo(
            &format!("tentativa {n}"),
            &tentativa.acao,
            r#"{"aparece": "Fim"}"#,
        );
        // Se a janela muda depois da falha, o plano feito nela é largado, e vem outro igual.
        let muda = n > 0 && {
            let antes = &tentativas[n - 1];
            let sabe = [antes, tentativa]
                .iter()
                .all(|uma| uma.identidade.is_some_and(|de| de != " "));
            let mudou = if sabe {
                antes.identidade != tentativa.identidade
            } else {
                antes.app != tentativa.app
            };
            antes.com_aviso || mudou
        };
        planos.extend(vec![plano(&[avanca, falha]); 1 + usize::from(muda)]);
    }
    let fim = clicar("Abrir", &format!("Etapa{}", tentativas.len() + 1));
    planos.extend(vec![plano(&[fim]); 2]);
    let escolhas: Vec<_> = tentativas
        .iter()
        .map(|tentativa| tentativa.escolhe)
        .collect();
    let modelo = modelo(planos, move |pergunta: &Pergunta| {
        let conteudo = &pergunta.pedido.conteudo;
        let vez = (0..escolhas.len()).find(|n| conteudo.contains(&format!("tentativa {n}")));
        let certa = |opcao: &String| opcao == escolhas[vez.unwrap()];
        opcao(pergunta.opcoes.iter().position(certa), 1.0)
    });
    let configuracao = com_tetos(true, r#"{"m": 0.9}"#, r#"{"planos": 50}"#);
    let mut cena = cena_com(modelo, regras(livre), configuracao);

    let mesmo_passo = |volta: &str| {
        let parou = volta.starts_with("parar");
        assert!(
            !parou || volta.contains("O mesmo passo falhou 3 vezes."),
            "{volta}"
        );
        parou
    };
    for (n, tentativa) in tentativas.iter().enumerate() {
        assert_eq!(cena.seguir(&tentativa.tela(n)).await, "agir Abrir em 1");
        let planos = cena.planos();
        let mut volta = cena.proximo(&tentativa.tela(n + 1), Nenhuma).await;
        if volta == "olhar" && cena.planos() == planos {
            // Só pediu para olhar de novo depois da escolha.
            volta = cena.proximo(&tentativa.tela(n + 1), Nenhuma).await;
        }
        if volta.starts_with("agir tentativa") {
            let depois = if tentativa.com_aviso {
                aviso()
            } else {
                tentativa.tela(n + 1)
            };
            volta = cena.proximo(&depois, Nenhuma).await;
        }
        if mesmo_passo(&volta) {
            return Some(n + 1);
        }
        assert_eq!(volta, "olhar");
        assert!(cena.planos() > planos, "o passo não falhou: {tentativa:?}");
    }
    let ultima = tentativas.last().unwrap();
    let volta = cena.seguir(&ultima.tela(tentativas.len())).await;
    assert_eq!(volta, "agir Abrir em 1");
    None
}

/// As duas ações que têm alvo, com o mesmo texto para escrever.
fn no_alvo(alvo: &str) -> [Tentativa; 2] {
    [
        tentativa(&format!(r#"{{"clicar": "{alvo}"}}"#)),
        tentativa(&format!(
            r#"{{"escrever": {{"alvo": "{alvo}", "texto": "oi"}}}}"#
        )),
    ]
}

/// Abrir um app falha sem ser de app nenhum, e não pode juntar as falhas dos outros.
fn abrir_loja() -> Tentativa {
    tentativa(r#"{"abrir": "Loja"}"#)
}

const ANA: &str = "botão: Excluir (Ana)";
const BIA: &str = "botão: Excluir (Bia)";
const SALVAR: &str = "botão: Salvar (na barra)";

/// O mesmo passo, escrito ou achado de três jeitos.
fn iguais() -> Vec<[Tentativa; 3]> {
    let mut iguais = Vec::new();
    for verbo in [0, 1] {
        let no = |alvo: &str| no_alvo(alvo)[verbo].clone();
        // Sem a Ana antes dele, o botão também muda de número.
        let sozinha = || no("Excluir").sem("botão: Excluir | Ana");
        let sem = |alvo: &str| no(alvo).sem("botão: Salvar | na barra");
        let agora = || no("Salvar agora").escolhe(SALVAR);
        iguais.extend([
            [no("Enviar"), no("Enviar"), no("Enviar")],
            // Outra caixa, e um nome que não existe e a escolha leva ao mesmo botão.
            [
                no("Enviar"),
                no(" ENVIAR "),
                no("Enviar agora").escolhe("botão: Enviar"),
            ],
            [
                no("Salvar"),
                no("Salvar"),
                no("Salvar agora").escolhe(SALVAR),
            ],
            [
                no("Salvar agora").escolhe(SALVAR),
                no("Salvar"),
                no("Salvar"),
            ],
            // Nome repetido: uma vez com o outro na tela, e depois sozinho.
            [
                no("Excluir").escolhe(BIA),
                no("Excluir").escolhe(BIA),
                no("Excluir").escolhe(BIA),
            ],
            [no("Excluir").escolhe(BIA), sozinha(), sozinha()],
            // O mesmo app com dois nomes.
            ["Mail", "Correio", "Mail"].map(|app| no("Enviar").em(app).de("com.apple.mail")),
            // A identidade só chega depois da primeira ou da segunda falha, ou some no meio.
            [no("Enviar"), no("Enviar").de("um"), no("Enviar").de("um")],
            [no("Enviar"), no("Enviar"), no("Enviar").de("um")],
            [no("Enviar").de("um"), no("Enviar"), no("Enviar").de("um")],
            [no("Falta"), no("Falta").de("um"), no("Falta").de("um")],
            // Uma identidade em branco é como nenhuma.
            [" ", " ", " "].map(|de| no("Enviar").de(de)),
            [no("Enviar"), no("Enviar").de(" "), no("Enviar")],
            // O alvo que nunca aparece, e o que falta só em algumas.
            [no("Falta"), no("falta"), no("Falta")],
            [sem("Salvar"), no("Salvar"), no("Salvar")],
            [no("Salvar"), no("Salvar"), sem("Salvar")],
            [sem("Salvar"), sem("Salvar"), no("Salvar")],
            // O mesmo com um nome parecido, que ora falta, ora leva ao botão.
            [sem("Salvar agora"), agora(), agora()],
            [agora(), agora(), sem("Salvar agora")],
            [sem("Salvar agora"), sem("Salvar agora"), agora()],
            // Os dois nomes levam ao mesmo botão.
            [agora(), no("Salvar"), sem("Salvar agora")],
            [no("Salvar"), agora(), sem("Salvar")],
            [sem("Salvar"), sem("Salvar agora"), agora()],
        ]);
    }
    iguais.extend([
        [r#"["cmd", "s"]"#, r#"["S", "cmd"]"#, r#"["Cmd", "s"]"#]
            .map(|teclas| tentativa(&format!(r#"{{"apertar": {teclas}}}"#))),
        ["3", "10", "1"].map(|linhas| tentativa(&format!(r#"{{"rolar": {linhas}}}"#))),
        ["", "um", "um"].map(|de| {
            let tecla = tentativa(r#"{"apertar": ["enter"]}"#);
            if de.is_empty() { tecla } else { tecla.de("um") }
        }),
        ["-3", "-10", "-1"].map(|linhas| tentativa(&format!(r#"{{"rolar": {linhas}}}"#))),
        ["Agenda", "agenda", " AGENDA "].map(|app| tentativa(&format!(r#"{{"abrir": "{app}"}}"#))),
        // Abrir é o mesmo passo, venha de onde vier.
        ["Mail", "Notas", "Fotos"].map(|app| tentativa(r#"{"abrir": "Agenda"}"#).em(app)),
    ]);
    iguais
}

#[tokio::test]
async fn tres_falhas_do_mesmo_passo_param_escrito_de_qualquer_jeito() {
    for iguais in iguais() {
        for com_aviso in [false, true] {
            let tentativas = iguais.clone().map(|uma| Tentativa { com_aviso, ..uma });
            assert_eq!(parou_na(&tentativas).await, Some(3), "{tentativas:#?}");
            let com_abrir = [&[abrir_loja()], &tentativas[..]].concat();
            assert_eq!(parou_na(&com_abrir).await, Some(4), "{com_abrir:#?}");
        }
    }
}

#[tokio::test]
async fn passos_diferentes_nao_se_somam() {
    let buscar = |verbo: usize, papel| no_alvo("Buscar")[verbo].clone().escolhe(papel);
    let mut diferentes = vec![
        tentativa(r#"{"escrever": {"alvo": "Enviar", "texto": "olá"}}"#),
        // Num campo, a caixa do texto faz diferença.
        tentativa(r#"{"escrever": {"alvo": "Enviar", "texto": "Oi"}}"#),
        // O que está escrito junto se parece com outra ação.
        tentativa(r#"{"clicar": "Falta: oi"}"#),
        tentativa(r#"{"apertar": ["1"]}"#),
        tentativa(r#"{"abrir": "Enviar"}"#),
        tentativa(r#"{"abrir": "Agenda"}"#),
    ];
    for verbo in [0, 1] {
        let no = |alvo: &str| no_alvo(alvo)[verbo].clone();
        diferentes.extend([
            no("Enviar"),
            no("Falta"),
            no("Outro"),
            no("Salvar"),
            no("Excluir").escolhe(ANA),
            no("Excluir").escolhe(BIA),
            buscar(verbo, "campo: Buscar"),
            buscar(verbo, "botão: Buscar"),
            no("Enviar").em("Notas"),
            no("Falta").em("Notas"),
            // Dois apps de mesmo nome.
            no("Enviar").de("um"),
            no("Enviar").de("outro"),
            no("Falta").de("um"),
            no("Falta").de("outro"),
        ]);
    }
    for acao in [
        r#"{"apertar": ["enter"]}"#,
        r#"{"apertar": ["cmd", "enter"]}"#,
        r#"{"apertar": ["enviar"]}"#,
        r#"{"rolar": 3}"#,
        r#"{"rolar": -3}"#,
    ] {
        diferentes.extend([tentativa(acao), tentativa(acao).em("Notas")]);
    }
    // Duas falhas de um e uma do outro: nenhum chega a três.
    for (n, um) in diferentes.iter().enumerate() {
        for (_, outro) in diferentes
            .iter()
            .enumerate()
            .filter(|(outro, _)| *outro != n)
        {
            // Sem uma das identidades, o mesmo nome é o mesmo app: estão em `iguais`.
            let falta = um.identidade.is_none() != outro.identidade.is_none();
            if falta
                && (&um.acao, um.app) == (&outro.acao, outro.app)
                && um.escolhe == outro.escolhe
            {
                continue;
            }
            let tentativas = [um.clone(), outro.clone(), um.clone()];
            assert_eq!(parou_na(&tentativas).await, None, "{tentativas:#?}");
            for com_abrir in [
                [&[abrir_loja()], &tentativas[..]].concat(),
                [&tentativas[..], &[abrir_loja()]].concat(),
            ] {
                assert_eq!(parou_na(&com_abrir).await, None, "{com_abrir:#?}");
            }
        }
    }
}

#[tokio::test]
async fn a_terceira_falha_para_com_qualquer_mistura_de_alvo_e_identidade() {
    for alvo in ["Salvar", "Salvar agora"] {
        for verbo in [0, 1] {
            let achou = no_alvo(alvo)[verbo].clone().escolhe(SALVAR);
            let faltou = achou.clone().sem("botão: Salvar | na barra");
            let formas = [
                achou.clone(),
                faltou.clone(),
                achou.de("um"),
                faltou.de("um"),
            ];
            // As 64 ordens de três falhas.
            for n in 0..64 {
                let tentativas = [n / 16, n / 4 % 4, n % 4].map(|forma| formas[forma].clone());
                assert_eq!(parou_na(&tentativas).await, Some(3), "{tentativas:#?}");
            }
        }
    }
}

#[tokio::test]
async fn uma_falha_sem_identidade_nao_junta_dois_apps_de_mesmo_nome() {
    for acao in [
        r#"{"clicar": "Enviar"}"#,
        r#"{"clicar": "Falta"}"#,
        r#"{"apertar": ["enter"]}"#,
        r#"{"rolar": 3}"#,
    ] {
        for vazia in [None, Some(" ")] {
            let sem = Tentativa {
                identidade: vazia,
                ..tentativa(acao)
            };
            let [um, outro] = ["um", "outro"].map(|de| tentativa(acao).de(de));
            let tentativas = [sem.clone(), um.clone(), outro.clone()];
            assert_eq!(parou_na(&tentativas).await, None, "{acao}");
            let tentativas = [sem, um, outro.clone(), outro];
            assert_eq!(parou_na(&tentativas).await, Some(4), "{acao}");
        }
    }
}

#[tokio::test]
async fn alvo_que_faltou_nao_junta_dois_elementos_de_mesmo_nome() {
    for verbo in [0, 1] {
        let no = |escolhe| no_alvo("Excluir")[verbo].clone().escolhe(escolhe);
        let falta = no("")
            .sem("botão: Excluir | Ana")
            .sem("botão: Excluir | Bia");
        assert_eq!(parou_na(&[falta.clone(), no(ANA), no(BIA)]).await, None);
        // Com mais uma do mesmo, chega a três.
        let tentativas = [falta, no(ANA), no(BIA), no(BIA)];
        assert_eq!(parou_na(&tentativas).await, Some(4));
        // Dois nomes que faltam só são o mesmo passo se um elemento os juntar.
        let sem = |alvo: &str| no_alvo(alvo)[verbo].clone().sem("botão: Salvar | na barra");
        let faltas = ["Salvar", "Salvar agora", "Salvar"].map(sem);
        assert_eq!(parou_na(&faltas).await, None);
        // E o elemento de outro app não os junta.
        let [um, outro, mais_um] = faltas;
        let fora = no_alvo("Salvar agora")[verbo]
            .clone()
            .escolhe(SALVAR)
            .em("Notas");
        assert_eq!(parou_na(&[fora, um, outro, mais_um]).await, None);
    }
}

#[tokio::test]
async fn a_identidade_conhecida_antes_de_outro_app_ainda_junta_as_falhas() {
    for acao in [
        r#"{"clicar": "Enviar"}"#,
        r#"{"clicar": "Falta"}"#,
        r#"{"rolar": 3}"#,
    ] {
        let sem = tentativa(acao);
        // Depois de passar por outro app, a leitura já não herda a identidade.
        let tentativas = [
            sem.clone().de("um"),
            sem.clone().em("Notas"),
            sem.clone(),
            sem,
        ];
        assert_eq!(parou_na(&tentativas).await, Some(4), "{acao}");
    }
}
