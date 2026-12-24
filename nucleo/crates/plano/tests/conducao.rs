//! Uma tarefa conduzida por uma decisão a cada tela, com um modelo e um decisor de teste.

mod comum;

use std::sync::{Arc, Mutex};
use std::time::Duration;

use comum::{Modelo, Planos, modelo, plano, sem_escolha, tela};
use modelo::{Falha, Raciocinio};
use plano::{
    AppAberto, Conducao, Condutor, ConfiguracaoDaConducao, Decisor, Duvida, Proposta, Resposta,
    Risco, Rumo, SemAvaliacao, Tela,
};
use serde_json::Value;

const PEDIDO: &str = "mandar a proposta para a Marina";

/// Pede o sim para "Enviar" e recusa "Terminal". Guarda o começo e a identidade do que se abre.
#[derive(Default)]
struct Regras(Mutex<Vec<(Option<String>, Option<String>)>>);

impl Decisor for Regras {
    fn avaliar(&self, _: &Proposta) -> Result<Risco, SemAvaliacao> {
        panic!("a condução usa a outra pergunta")
    }

    fn na_conducao(
        &self,
        proposta: &Proposta,
        comeco: Option<&str>,
        aberto: Option<&AppAberto>,
    ) -> Result<Risco, SemAvaliacao> {
        assert_eq!(proposta.pedido, PEDIDO);
        let aberto = aberto.map(|app| format!("{} {:?}", app.identidade, app.nomes));
        let visto = (comeco.map(Into::into), aberto);
        self.0.lock().unwrap().push(visto);
        let intencao = &proposta.passo.intencao;
        let nome = proposta.elemento.map(|elemento| elemento.nome.as_str());
        Ok(match (intencao.as_str(), nome) {
            ("abrir Terminal", _) => Risco::Recusar("mexer no Terminal".into()),
            ("sem resposta", _) => return Err(SemAvaliacao),
            ("enviar", _) | (_, Some("Enviar" | "Senha")) => {
                Risco::Confirmar("isto envia algo".into())
            }
            _ => Risco::Livre,
        })
    }
}

struct Cena {
    modelo: Arc<Modelo>,
    regras: Arc<Regras>,
    conducao: Conducao,
    agora: Duration,
}

fn acao(intencao: &str, acao: &str) -> String {
    format!(r#"{{"intencao": "{intencao}", "acao": {acao}}}"#)
}

fn clicar(n: u32) -> String {
    acao(&format!("clicar no {n}"), &format!(r#"{{"clicar": {n}}}"#))
}

fn rolar() -> String {
    acao("descer", r#"{"rolar": 3}"#)
}

fn fim() -> String {
    r#"{"fim": "pronto"}"#.into()
}

fn ligar(modelo: Arc<Modelo>, regras: Arc<dyn Decisor>, passos: u32) -> Conducao {
    let configuracao: ConfiguracaoDaConducao = serde_json::from_value(serde_json::json!({
        "modelo": {"provedor": "teste", "modelo": "m"},
        "passos": passos,
    }))
    .unwrap();
    let condutor = Condutor::ligar(configuracao, &[modelo], Arc::new(|_| {}), regras);
    Conducao::nova(Arc::new(condutor.ok().unwrap()), PEDIDO.into())
}

fn cena_de(respostas: Planos, passos: u32) -> Cena {
    let modelo = modelo(respostas, sem_escolha);
    let regras = Arc::new(Regras::default());
    Cena {
        conducao: ligar(modelo.clone(), regras.clone(), passos),
        modelo,
        regras,
        agora: Duration::from_secs(100),
    }
}

fn cena(respostas: &[String]) -> Cena {
    let respostas = respostas
        .iter()
        .map(|linha| plano(std::slice::from_ref(linha)));
    cena_de(respostas.collect(), 40)
}

/// O rumo em texto. Os tipos não têm `Debug` de propósito.
fn contar(rumo: Result<Rumo, Falha>) -> String {
    match rumo {
        Err(falha) => format!("falha {falha:?}"),
        Ok(Rumo::OlharDeNovo) => "olhar".into(),
        Ok(Rumo::Esperar) => "esperar".into(),
        Ok(Rumo::Agir(escolhida)) => format!("agir: {}", escolhida.intencao),
        Ok(Rumo::Confirmar(escolhida, duvida)) => {
            let Duvida {
                risco,
                ja_feita,
                sem_efeito,
            } = duvida;
            let parte = |nome: &str, texto: Option<String>| {
                texto.map_or(String::new(), |texto| format!(" [{nome}: {texto}]"))
            };
            let porque = parte("risco", risco)
                + &parte(
                    "já feita",
                    ja_feita.map(|j| j.intencao + " > " + &j.mostrou),
                )
                + &parte("sem efeito", sem_efeito);
            format!("confirmar: {}{porque}", escolhida.intencao)
        }
        Ok(Rumo::Conferir { assentou }) => format!("conferir {assentou}"),
        Ok(Rumo::Parar(motivo)) => format!("parar: {}", motivo.texto()),
    }
}

impl Cena {
    /// Uma leitura só, tantos milissegundos depois da anterior.
    async fn ler(&mut self, tela: &Tela, depois: u64, resposta: Resposta) -> String {
        self.agora += Duration::from_millis(depois);
        contar(self.conducao.proximo(tela, self.agora, resposta).await)
    }

    /// Lê a mesma tela até a condução pedir algo além de olhar ou esperar.
    async fn seguir(&mut self, tela: &Tela) -> String {
        for _ in 0..100 {
            let rumo = self.ler(tela, 100, Resposta::Nenhuma).await;
            if rumo != "olhar" && rumo != "esperar" {
                return rumo;
            }
        }
        panic!("a tarefa não sai do lugar")
    }

    async fn sim(&mut self, tela: &Tela) -> String {
        self.ler(tela, 100, Resposta::Sim).await
    }

    fn pedidos(&self) -> usize {
        self.modelo.pedidos.lock().unwrap().len()
    }

    /// O que o modelo leu em "feitos" no último pedido, e se ele pensou.
    fn feitos(&self) -> (Vec<String>, bool) {
        let pedidos = self.modelo.pedidos.lock().unwrap();
        let (_, conteudo, raciocinio) = pedidos.last().unwrap();
        let conteudo: Value = serde_json::from_str(conteudo).unwrap();
        let feitos = serde_json::from_value(conteudo["feitos"].clone()).unwrap();
        (feitos, *raciocinio != Raciocinio::Desligado)
    }
}

fn entrada(texto: &str) -> Tela {
    tela("Entrada", &["Abrir", "Enviar", "Senha"], texto)
}

fn mensagem(texto: &str) -> Tela {
    tela("Mensagem", &["Voltar", "Enviar", "Senha"], texto)
}

#[tokio::test]
async fn cada_tela_nova_traz_outra_decisao_ate_o_modelo_dizer_que_acabou() {
    let mut cena = cena(&[clicar(1), clicar(1), fim()]);
    let (a, b, c) = (entrada(""), mensagem(""), entrada("Lida"));
    // Pensar levou tempo: a tela é relida antes de agir.
    assert_eq!(cena.ler(&a, 0, Resposta::Nenhuma).await, "olhar");
    assert_eq!(
        cena.ler(&a, 100, Resposta::Nenhuma).await,
        "agir: clicar no 1"
    );
    // Uma leitura com a mudança ainda não basta.
    assert_eq!(cena.ler(&b, 100, Resposta::Nenhuma).await, "esperar");
    assert_eq!(cena.ler(&b, 100, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.feitos(), (vec!["clicar no 1".into()], false));
    assert_eq!(cena.seguir(&b).await, "agir: clicar no 1");
    assert_eq!(cena.seguir(&c).await, "conferir true");
    assert_eq!(cena.pedidos(), 3);
    assert_eq!(cena.conducao.historia(), ["clicar no 1", "clicar no 1"]);
    assert_eq!(cena.conducao.tempo_de_espera(), Duration::from_millis(200));
}

/// O modelo dizer que acabou não encerra: a conferência pode dizer que falta.
#[tokio::test]
async fn se_a_conferencia_diz_que_falta_a_tarefa_decide_de_novo() {
    let mut cena = cena(&[fim(), clicar(1), fim(), fim()]);
    let (a, b) = (entrada(""), mensagem(""));
    assert_eq!(cena.seguir(&a).await, "conferir true");
    assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    let falta = "(você disse que acabou, e a conferência diz que falta uma parte)";
    assert_eq!(cena.feitos(), (vec![falta.into()], true));
    assert_eq!(cena.seguir(&b).await, "conferir true");
    assert!(!cena.feitos().1);
    assert_eq!(cena.seguir(&b).await, "conferir true");
    // Insistir que acabou não avança.
    let parou = "parar: Parei porque não consegui planejar esta tarefa.";
    assert_eq!(cena.seguir(&b).await, parou);
}

#[tokio::test]
async fn o_item_so_vale_na_tela_em_que_foi_escolhido() {
    // O item mudou de lugar entre a decisão e a ação, e há outra decisão.
    let mut cena = cena(&[clicar(1), clicar(2)]);
    let outra = tela("Entrada", &["Apagar", "Abrir"], "");
    assert_eq!(cena.ler(&entrada(""), 0, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.ler(&outra, 100, Resposta::Nenhuma).await, "olhar");
    assert_eq!(cena.seguir(&outra).await, "agir: clicar no 2");

    // Um texto que muda sozinho não muda o item. Outra janela ou outro app, sim.
    for (depois, igual) in [
        (entrada("3 novas"), true),
        (tela("Mensagem", &["Abrir", "Enviar"], ""), false),
        (tela("Entrada", &["Abrir | novo", "Enviar"], ""), false),
        (
            Tela {
                app: "Notas".into(),
                ..entrada("")
            },
            false,
        ),
    ] {
        let mut cena = self::cena(&[clicar(1), fim()]);
        cena.ler(&entrada(""), 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&depois, 100, Resposta::Nenhuma).await;
        assert_eq!(
            rumo,
            if igual {
                "agir: clicar no 1"
            } else {
                "conferir true"
            }
        );
    }
}

/// O número que veio com o item não segura a decisão: ela vale pelo lugar na lista.
#[tokio::test]
async fn o_item_que_mudou_de_lugar_pede_outra_decisao() {
    let mut cena = cena(&[clicar(1), fim()]);
    let antes = entrada("");
    let mut depois = entrada("");
    depois.elementos.swap(0, 1);
    cena.ler(&antes, 0, Resposta::Nenhuma).await;
    let rumo = cena.ler(&depois, 100, Resposta::Nenhuma).await;
    assert_eq!(rumo, "conferir true");
}

/// Uma tecla cai no que estiver em foco, e um aviso pode tê-lo levado. O relógio não conta.
#[tokio::test]
async fn apertar_uma_tecla_pede_a_tela_inteira_igual() {
    let enter = acao("confirmar", r#"{"apertar": ["return"]}"#);
    for (antes, depois, igual) in [
        (entrada("14:32:05"), entrada("14:32:06"), true),
        (entrada(""), entrada("Apagar tudo?"), false),
        (
            entrada(""),
            tela("Entrada", &["Abrir", "Enviar", "Apagar"], ""),
            false,
        ),
    ] {
        let mut cena = cena(&[enter.clone(), fim()]);
        cena.ler(&antes, 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&depois, 1000, Resposta::Nenhuma).await;
        assert_eq!(
            rumo,
            if igual {
                "agir: confirmar"
            } else {
                "conferir true"
            }
        );
    }
}

/// Uma tela que não para de mudar não gasta decisões para sempre.
#[tokio::test]
async fn a_tela_que_muda_sempre_para_a_tarefa() {
    let mut cena = cena(&[clicar(1), clicar(1), clicar(1), clicar(1)]);
    let telas: Vec<_> = (0..4)
        .map(|n| tela(&format!("Janela {n}"), &["Abrir"], ""))
        .collect();
    for tela in &telas[..3] {
        assert_eq!(cena.ler(tela, 100, Resposta::Nenhuma).await, "olhar");
    }
    let rumo = cena.ler(&telas[3], 100, Resposta::Nenhuma).await;
    assert!(
        rumo.starts_with("parar: Parei porque a tela não para de mudar"),
        "{rumo}"
    );
    assert_eq!(cena.pedidos(), 3);

    // Uma ação que anda zera a conta.
    let mut cena = self::cena(&vec![clicar(1); 6]);
    for tela in &telas[..3] {
        cena.ler(tela, 100, Resposta::Nenhuma).await;
    }
    assert_eq!(
        cena.ler(&telas[2], 100, Resposta::Nenhuma).await,
        "agir: clicar no 1"
    );
    for tela in [&telas[3], &telas[3], &telas[0], &telas[1]] {
        let rumo = cena.ler(tela, 100, Resposta::Nenhuma).await;
        assert!(["esperar", "olhar"].contains(&&*rumo), "{rumo}");
    }
}

#[tokio::test]
async fn o_sim_vale_uma_vez_para_a_pergunta_e_a_tela_que_a_pessoa_viu() {
    let mut cena = cena(&[clicar(2), clicar(2)]);
    let a = entrada("");
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    // Sem resposta, a pergunta fica, mesmo se a tela mudar, e nada mais é gasto.
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(cena.seguir(&mensagem("")).await, pergunta);
    let outra = cena.ler(&a, 100, Resposta::Continuar).await;
    assert_eq!((outra.as_str(), cena.pedidos()), (pergunta, 1));
    assert_eq!(cena.sim(&a).await, "agir: clicar no 2");

    // O sim dado a uma tela que já mudou não vale para a nova.
    let mut cena = self::cena(&[clicar(2), clicar(2)]);
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(cena.sim(&mensagem("")).await, "olhar");
    assert_eq!(cena.pedidos(), 2);
    assert_eq!(cena.sim(&mensagem("")).await, pergunta);
    assert_eq!(cena.sim(&mensagem("")).await, "agir: clicar no 2");
}

/// O item é o mesmo, e o que a pessoa aprovou já não é: o destinatário mudou, ou a lista andou.
#[tokio::test]
async fn o_sim_vale_so_com_a_tela_inteira_igual() {
    let itens = |nomes: &[&str], texto: &str| tela("Entrada", nomes, texto);
    for (antes, depois) in [
        (
            itens(&["Para | Marina", "Enviar"], ""),
            itens(&["Para | João", "Enviar"], ""),
        ),
        (
            itens(&["Voltar", "Enviar"], "Conversa com Marina"),
            itens(&["Voltar", "Enviar"], "Conversa com João"),
        ),
        (
            itens(&["Proposta", "Enviar", "Fatura", "Enviar"], ""),
            itens(
                &["Boleto", "Enviar", "Proposta", "Enviar", "Fatura", "Enviar"],
                "",
            ),
        ),
    ] {
        let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
        let mut cena = cena(&[clicar(2), clicar(2)]);
        assert_eq!(cena.seguir(&antes).await, pergunta);
        assert_eq!(cena.sim(&depois).await, "olhar");
        assert_eq!(cena.seguir(&depois).await, pergunta);

        // Entre a decisão e a pergunta, a intenção também já é velha.
        let mut cena = self::cena(&[clicar(2), fim()]);
        assert_eq!(cena.ler(&antes, 0, Resposta::Nenhuma).await, "olhar");
        assert_eq!(
            cena.ler(&depois, 100, Resposta::Nenhuma).await,
            "conferir true"
        );
    }
    // O motivo da pergunta sumiu, e o sim continua velho: a primeira ação fez efeito depois.
    let mut cena = cena(&[clicar(1), clicar(2), fim()]);
    let a = itens(&["Abrir", "Ler"], "");
    cena.seguir(&a).await;
    let pergunta = "confirmar: clicar no 2 [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    let reagiu = itens(&["Abrir", "Ler", "Nova"], "");
    assert_eq!(cena.sim(&reagiu).await, "conferir false");
    // O relógio que anda não gasta o sim.
    let mut cena = self::cena(&[clicar(2)]);
    cena.seguir(&entrada("14:32:05")).await;
    let sim = cena.ler(&entrada("14:32:35"), 30_000, Resposta::Sim).await;
    assert_eq!(sim, "agir: clicar no 2");
    // Uma tela que muda a cada pergunta para a tarefa.
    let mut cena = self::cena(&vec![clicar(2); 4]);
    for n in 0..3 {
        let nova = entrada(&n.to_string());
        assert_eq!(cena.ler(&nova, 0, Resposta::Nenhuma).await, "olhar");
    }
    let rumo = cena.ler(&entrada("3"), 0, Resposta::Nenhuma).await;
    assert!(rumo.starts_with("parar: Parei porque a tela"), "{rumo}");
}

/// Quando a lista muda, o item daquele lugar pode ser outro, ou ser para outra pessoa.
#[tokio::test]
async fn o_item_vale_so_com_a_lista_em_que_foi_escolhido() {
    let itens = |nomes: &[&str]| tela("Entrada", nomes, "");
    let antes = itens(&["Abrir", "Fatura", "Abrir"]);
    let mut papel = antes.clone();
    papel.elementos[1].papel = "link".into();
    let mut numero = antes.clone();
    numero.elementos[1].numero = 9;
    for (antes, depois, rumo) in [
        (
            &antes,
            itens(&["Abrir", "Boleto", "Abrir", "Fatura"]),
            "conferir true",
        ),
        // A lista encolheu.
        (&antes, itens(&["Abrir"]), "conferir true"),
        (
            &antes,
            itens(&["Abrir", "Fatura", "Abrir | 2"]),
            "conferir true",
        ),
        (&antes, papel, "conferir true"),
        (&antes, numero, "conferir true"),
        // Chegou outra mensagem, e cada linha tem a hora da anterior.
        (
            &itens(&["Responder | 10:01", "Responder | 10:02"]),
            itens(&["Responder | 10:02", "Responder | 10:03"]),
            "conferir true",
        ),
        (
            &antes,
            tela("Entrada", &["Abrir", "Fatura", "Abrir"], "1 nova"),
            "agir: clicar no 1",
        ),
    ] {
        let mut cena = cena(&[clicar(1), fim()]);
        cena.ler(antes, 0, Resposta::Nenhuma).await;
        assert_eq!(cena.ler(&depois, 3000, Resposta::Nenhuma).await, rumo);
    }
}

/// Escrever para a Marina não pode virar escrever para o João. O campo escolhido é o mesmo.
#[tokio::test]
async fn escrever_tambem_vale_so_com_a_lista_em_que_o_campo_foi_escolhido() {
    let escrever = acao("escrever", r#"{"escrever": {"item": 2, "texto": "oi"}}"#);
    let para = |nome: &str| tela("Entrada", &[&format!("Para | {nome}"), "Mensagem"], "");
    for (nome, rumo) in [("Marina", "agir: escrever"), ("João", "conferir true")] {
        let mut cena = cena(&[escrever.clone(), fim()]);
        cena.ler(&para("Marina"), 0, Resposta::Nenhuma).await;
        let depois = cena.ler(&para(nome), 100, Resposta::Nenhuma).await;
        assert_eq!(depois, rumo);
    }
}

/// Um aviso no texto não mostra que a ação funcionou depois do prazo.
#[tokio::test]
async fn um_aviso_que_chega_depois_nao_tira_a_duvida() {
    let mut cena = cena(&[clicar(1), rolar(), rolar()]);
    let a = entrada("");
    cena.seguir(&a).await;
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    let aviso = entrada("Bateria fraca");
    assert_eq!(cena.sim(&aviso).await, "olhar");
    assert_eq!(cena.seguir(&aviso).await, pergunta);
}

/// Rolar e abrir não dependem da lista. O sim para rolar, sim: a pessoa respondeu sobre a tela parada.
#[tokio::test]
async fn rolar_e_abrir_valem_com_a_lista_mudada_se_ninguem_perguntou() {
    let (a, outra) = (entrada(""), tela("Entrada", &["Abrir", "Nova"], ""));
    for acao in [rolar(), acao("descer", r#"{"abrir": "Notas"}"#)] {
        let mut cena = cena(&[acao, fim()]);
        cena.ler(&a, 0, Resposta::Nenhuma).await;
        let rumo = cena.ler(&outra, 100, Resposta::Nenhuma).await;
        assert_eq!(rumo, "agir: descer");
    }

    let mut cena = self::cena(&[clicar(1), rolar(), fim()]);
    cena.seguir(&a).await;
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(cena.sim(&outra).await, "conferir false");
}

/// Um aviso fez "Enviar" parecer feito, ou o envio deu certo: nos dois casos, decidir enviar de
/// novo diz à pessoa que já foi feito e o que a tela mostrou.
#[tokio::test]
async fn a_acao_que_ja_recebeu_o_sim_volta_a_perguntar_com_o_que_houve() {
    for (depois, mostrou) in [
        (entrada("Sem conexão"), "Sem conexão"),
        (
            tela(
                "Entrada",
                &["Abrir", "Enviar", "Senha", "Tentar | erro 5"],
                "x",
            ),
            "botão: Tentar (erro 5)",
        ),
        (mensagem(""), "Mensagem"),
    ] {
        let mut cena = cena(&[clicar(2), clicar(2), clicar(1)]);
        let a = entrada("");
        cena.seguir(&a).await;
        assert_eq!(cena.sim(&a).await, "agir: clicar no 2");
        let pergunta = format!(
            "confirmar: clicar no 2 [risco: isto envia algo] [já feita: clicar no 2 > {mostrou}]"
        );
        assert_eq!(cena.seguir(&depois).await, pergunta);
        assert_eq!(cena.sim(&depois).await, "agir: clicar no 2");
        // Outra ação não herda o aviso.
        assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    }
}

/// O mesmo nome em outro app é outra ação. Uma ação que nunca pediu o sim pode se repetir.
#[tokio::test]
async fn so_a_mesma_acao_no_mesmo_app_ja_foi_feita() {
    let mut cena = cena(&[clicar(2), clicar(2), clicar(1), clicar(1)]);
    let (a, notas) = (
        entrada(""),
        Tela {
            app: "Notas".into(),
            ..entrada("")
        },
    );
    cena.seguir(&a).await;
    cena.sim(&a).await;
    let pergunta = "confirmar: clicar no 2 [risco: isto envia algo]";
    assert_eq!(cena.seguir(&notas).await, pergunta);
    cena.sim(&notas).await;
    assert_eq!(cena.seguir(&mensagem("")).await, "agir: clicar no 1");
    let nova = tela("Mensagem", &["Voltar"], "2");
    assert_eq!(cena.seguir(&nova).await, "agir: clicar no 1");
}

/// O app é o mesmo pela identidade, também quando uma leitura vem sem ela ou com outro nome.
#[tokio::test]
async fn a_acao_ja_feita_e_achada_pela_identidade_do_app() {
    let em = |app: &str, identidade: Option<&str>, texto: &str| Tela {
        app: app.into(),
        identidade: identidade.map(Into::into),
        ..entrada(texto)
    };
    let id = Some("com.apple.mail");
    for depois in [em("Mail", None, "Sem rede"), em("Correio", id, "Sem rede")] {
        let mut cena = cena(&[clicar(2), clicar(2)]);
        let a = em("Mail", id, "");
        cena.seguir(&a).await;
        cena.sim(&a).await;
        let pergunta =
            "confirmar: clicar no 2 [risco: isto envia algo] [já feita: clicar no 2 > Sem rede]";
        assert_eq!(cena.seguir(&depois).await, pergunta);
    }
}

/// A mesma tecla de outro jeito, o app sem identidade na primeira vez e o mesmo app aberto de
/// outro lugar são a mesma ação.
#[tokio::test]
async fn a_acao_ja_feita_e_achada_escrita_de_outro_jeito() {
    let teclas = |teclas: &str| acao("enviar", &format!(r#"{{"apertar": {teclas}}}"#));
    let abrir = |nome: &str| acao("enviar", &format!(r#"{{"abrir": "{nome}"}}"#));
    let escrever = |item: u32, texto: &str| {
        let escrever = format!(r#"{{"escrever": {{"item": {item}, "texto": "{texto}"}}}}"#);
        acao("enviar", &escrever)
    };
    let itens = ["Para", "Abrir", "Enviar", "PARA"];
    let sem = tela("Entrada", &itens, "");
    let com = |texto: &str| Tela {
        identidade: Some("com.apple.mail".into()),
        ..tela("Entrada", &itens, texto)
    };
    let notas = Tela {
        app: "Notas".into(),
        ..entrada("")
    };
    let pedidas = r#"["cmd", "return"]"#;
    for (primeira, segunda, depois, achou) in [
        (
            teclas(pedidas),
            teclas(r#"["return", "cmd"]"#),
            com("1"),
            true,
        ),
        (
            teclas(pedidas),
            teclas(r#"["Cmd", "Return"]"#),
            com("1"),
            true,
        ),
        (
            teclas(pedidas),
            teclas(r#"["command", "enter"]"#),
            com("1"),
            true,
        ),
        (
            teclas(r#"["cmd", "backspace"]"#),
            teclas(r#"["⌘", "delete"]"#),
            com("1"),
            true,
        ),
        (
            teclas(r#"["cmd", "delete"]"#),
            teclas(r#"["cmd", "forwarddelete"]"#),
            com("1"),
            false,
        ),
        (
            teclas(r#"["alt", "esc"]"#),
            teclas(r#"["option", "escape"]"#),
            com("1"),
            true,
        ),
        (escrever(1, "oi"), escrever(1, "tchau"), com("1"), false),
        (escrever(1, "oi"), escrever(4, "oi"), com("1"), true),
        (
            teclas(r#"["ctrl", "d"]"#),
            teclas(r#"["control", "d"]"#),
            com("1"),
            true,
        ),
        (teclas(pedidas), teclas(r#"["cmd", "d"]"#), com("1"), false),
        (teclas(pedidas), teclas(pedidas), notas.clone(), false),
        (abrir("Notas"), abrir(" notas"), notas.clone(), true),
        (abrir("Notas"), abrir("Mail"), notas, false),
    ] {
        let mut cena = cena(&[primeira, segunda.clone()]);
        cena.seguir(&sem).await;
        assert_eq!(cena.sim(&sem).await, "agir: enviar");
        let pergunta = cena.seguir(&depois).await;
        assert!(pergunta.starts_with("confirmar: enviar"), "{pergunta}");
        assert_eq!(pergunta.contains("já feita: enviar"), achou, "{segunda}");
    }
}

#[tokio::test]
async fn a_pergunta_repetida_mostra_o_que_houve_na_ultima_vez() {
    let mut cena = cena(&vec![clicar(2); 3]);
    let telas = [entrada(""), entrada("Sem rede"), entrada("Caixa cheia")];
    cena.seguir(&telas[0]).await;
    cena.sim(&telas[0]).await;
    cena.seguir(&telas[1]).await;
    cena.sim(&telas[1]).await;
    let pergunta = cena.seguir(&telas[2]).await;
    assert!(
        pergunta.ends_with("[já feita: clicar no 2 > Caixa cheia]"),
        "{pergunta}"
    );
}

/// Se o motivo mudou depois da pergunta, a pessoa disse sim a outra coisa.
#[tokio::test]
async fn o_sim_nao_vale_para_um_motivo_que_a_pessoa_nao_leu() {
    struct Muda(Mutex<u32>);
    impl Decisor for Muda {
        fn avaliar(&self, _: &Proposta) -> Result<Risco, SemAvaliacao> {
            Err(SemAvaliacao)
        }
        fn na_conducao(
            &self,
            _: &Proposta,
            _: Option<&str>,
            _: Option<&AppAberto>,
        ) -> Result<Risco, SemAvaliacao> {
            let mut vez = self.0.lock().unwrap();
            *vez += 1;
            Ok(Risco::Confirmar(format!("motivo {}", (*vez).min(2))))
        }
    }
    let mut cena = cena(&[]);
    let modelo = modelo(vec![plano(&[clicar(1)])], sem_escolha);
    cena.conducao = ligar(modelo, Arc::new(Muda(Mutex::default())), 40);
    let a = entrada("");
    let pergunta = |n: u32| format!("confirmar: clicar no 1 [risco: motivo {n}]");
    assert_eq!(cena.seguir(&a).await, pergunta(1));
    assert_eq!(cena.sim(&a).await, pergunta(2));
    assert_eq!(cena.sim(&a).await, "agir: clicar no 1");
}

/// O texto escrito pode ser uma senha. Nem o que apareceu no campo volta na pergunta.
#[tokio::test]
async fn a_pergunta_repetida_nao_mostra_o_que_foi_escrito() {
    let escrever = acao(
        "preencher",
        r#"{"escrever": {"item": 3, "texto": "margarida"}}"#,
    );
    let mut cena = cena(&[escrever.clone(), escrever]);
    let a = entrada("");
    cena.seguir(&a).await;
    cena.sim(&a).await;
    let depois = tela("Entrada", &["Abrir", "Enviar", "Senha | margarida"], "");
    let pergunta = "confirmar: preencher [risco: isto envia algo] [já feita: preencher > ]";
    assert_eq!(cena.seguir(&depois).await, pergunta);
}

/// A pessoa disse sim, e a tela não mudou: repetir ou contornar poderia enviar duas vezes.
#[tokio::test]
async fn a_acao_com_o_sim_que_nao_mudou_a_tela_encerra_a_tarefa() {
    let mut cena = cena(&[clicar(2), clicar(1)]);
    let a = entrada("");
    cena.seguir(&a).await;
    cena.sim(&a).await;
    let parou =
        "parar: Fiz isto e não vi o resultado: clicar no 2. Confira antes de pedir de novo.";
    assert_eq!(cena.seguir(&a).await, parou);
    // Nem outra tela nem outro sim fazem a tarefa voltar.
    assert_eq!(cena.sim(&mensagem("")).await, parou);
    let outra = cena.ler(&a, 100, Resposta::Continuar).await;
    assert_eq!((outra.as_str(), cena.pedidos()), (parou, 1));
    let historia = cena.conducao.historia();
    assert_eq!(historia, ["clicar no 2, mas não vi o resultado"]);
}

/// Uma janela que ficou vazia até o prazo pode estar travada. Ela não mostra o resultado.
#[tokio::test]
async fn a_tela_vazia_no_fim_do_prazo_nao_mostra_o_resultado() {
    let (a, vazia) = (entrada(""), tela("Entrada", &[], ""));
    let mut cena = cena(&[clicar(2)]);
    cena.seguir(&a).await;
    cena.sim(&a).await;
    assert!(
        cena.seguir(&vazia)
            .await
            .starts_with("parar: Fiz isto e não vi")
    );

    let mut cena = self::cena(&[clicar(1), rolar()]);
    cena.seguir(&a).await;
    let pergunta = "confirmar: descer [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&vazia).await, pergunta);
    assert_eq!(cena.feitos().0, ["clicar no 1 (a tela ficou vazia)"]);
    let historia = cena.conducao.historia();
    assert_eq!(historia, ["clicar no 1, mas não vi o resultado"]);

    // Se ela volta igual, a primeira ação continua sem efeito.
    let mut cena = self::cena(&[clicar(1), rolar(), rolar()]);
    cena.seguir(&a).await;
    assert_eq!(cena.seguir(&vazia).await, pergunta);
    assert_eq!(cena.sim(&a).await, "olhar");
    assert_eq!(cena.seguir(&a).await, pergunta);
}

/// Só o relógio andou: o clique não fez nada.
#[tokio::test]
async fn o_relogio_que_anda_nao_e_o_resultado() {
    let mut cena = cena(&[clicar(1), rolar()]);
    assert_eq!(cena.seguir(&entrada("14:32:05")).await, "agir: clicar no 1");
    let mut rumo = "esperar".to_owned();
    for segundo in 6..30 {
        if rumo != "esperar" && rumo != "olhar" {
            break;
        }
        let tela = entrada(&format!("14:32:{segundo:02}"));
        rumo = cena.ler(&tela, 1000, Resposta::Nenhuma).await;
    }
    assert_eq!(rumo, "confirmar: descer [sem efeito: clicar no 1]");
}

/// O campo formatou o telefone, ou escondeu a senha. A tela mudou, e nada disso é dito errado.
#[tokio::test]
async fn um_campo_que_muda_o_texto_nao_conta_como_tela_parada() {
    let escrever = |item: u32| {
        let escrever = format!(r#"{{"escrever": {{"item": {item}, "texto": "11987"}}}}"#);
        acao("preencher", &escrever)
    };
    let a = entrada("");
    let depois = tela("Entrada", &["Abrir | 11 987", "Enviar", "Senha | •••"], "");
    for (item, com_sim) in [(1, false), (3, true)] {
        let mut cena = cena(&[escrever(item), rolar(), "x".into()]);
        cena.seguir(&a).await;
        if com_sim {
            assert_eq!(cena.sim(&a).await, "agir: preencher");
        }
        assert_eq!(cena.seguir(&depois).await, "agir: descer");
        let feito = "preencher (a tela mudou, mas não mostrou o resultado)";
        assert_eq!(cena.feitos(), (vec![feito.into()], true));
        let historia = cena.conducao.historia();
        assert_eq!(historia, ["preencher, mas não vi o resultado"]);
    }
    // Duas seguidas param a tarefa.
    let mut cena = cena(&[escrever(1), escrever(1)]);
    cena.seguir(&a).await;
    assert_eq!(cena.seguir(&depois).await, "agir: preencher");
    let outra = tela("Entrada", &["Abrir | 1 1987", "Enviar", "Senha"], "");
    let parou =
        "parar: Tentei de dois jeitos e não consegui avançar. Parei neste passo: preencher.";
    assert_eq!(cena.seguir(&outra).await, parou);
    // Depois de uma ação que deu certo, a parada não fala mais do campo.
    let mut cena = self::cena(&[escrever(1), rolar(), "x".into(), "x".into()]);
    cena.seguir(&a).await;
    assert_eq!(cena.seguir(&depois).await, "agir: descer");
    let parou = "parar: Parei porque não consegui planejar esta tarefa.";
    assert_eq!(cena.seguir(&outra).await, parou);
}

/// Pausar a música com o botão e, sem ver mudança, com o espaço, faria ela voltar a tocar.
#[tokio::test]
async fn depois_de_uma_acao_sem_efeito_a_proxima_na_mesma_tela_pergunta() {
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    let mut cena = cena(&[clicar(1), espaco, clicar(1)]);
    let a = entrada("");
    assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    let pergunta = "confirmar: apertar espaço [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&a).await, pergunta);
    assert_eq!(
        cena.feitos(),
        (vec!["clicar no 1 (a tela não mudou)".into()], true)
    );
    assert_eq!(cena.sim(&a).await, "agir: apertar espaço");
    // Com efeito, a dúvida acaba.
    assert_eq!(cena.seguir(&entrada("Parada")).await, "agir: clicar no 1");
}

/// O app pode reagir depois do prazo. A dúvida é só da tela parada.
#[tokio::test]
async fn a_reacao_que_chega_depois_do_prazo_tira_a_duvida() {
    let mut cena = cena(&[clicar(1), clicar(2), clicar(1)]);
    let a = tela("Entrada", &["Abrir", "Ler"], "");
    cena.seguir(&a).await;
    let mut rumo = "esperar".to_owned();
    while rumo == "esperar" {
        rumo = cena.ler(&a, 100, Resposta::Nenhuma).await;
    }
    assert_eq!((rumo.as_str(), cena.pedidos()), ("olhar", 2));
    let depois = tela("Entrada", &["Abrir", "Ler", "Nova"], "");
    // A decisão tomada antes da reação também já não vale.
    assert_eq!(cena.seguir(&depois).await, "agir: clicar no 1");

    // Os mesmos itens em outra janela também são outra tela.
    let mut cena = self::cena(&[clicar(1), clicar(2), clicar(2)]);
    cena.seguir(&a).await;
    let mut rumo = "esperar".to_owned();
    while rumo == "esperar" {
        rumo = cena.ler(&a, 100, Resposta::Nenhuma).await;
    }
    let outra = tela("Outra", &["Abrir", "Ler"], "");
    assert_eq!(cena.seguir(&outra).await, "agir: clicar no 2");
}

#[tokio::test]
async fn a_mesma_acao_sem_efeito_nao_e_feita_de_novo() {
    let itens = tela("Entrada", &["Abrir", "Ler", "Abrir"], "");
    let espaco = acao("apertar espaço", r#"{"apertar": ["space"]}"#);
    // Outra tecla e outro item de mesmo nome são outras ações.
    for (uma, outra) in [(rolar(), espaco), (clicar(1), clicar(3))] {
        let mut cena = self::cena(&[uma, outra]);
        cena.seguir(&itens).await;
        let pergunta = cena.seguir(&itens).await;
        assert!(pergunta.contains("[sem efeito: "), "{pergunta}");
    }
    // A intenção escrita de outro jeito não faz dela outra ação.
    let mut cena = cena(&[rolar(), acao("descer mais", r#"{"rolar": 3}"#)]);
    let a = entrada("");
    assert_eq!(cena.seguir(&a).await, "agir: descer");
    let parou = "parar: Tentei de dois jeitos e não consegui avançar. Parei neste passo: descer.";
    assert_eq!(cena.seguir(&a).await, parou);
    assert_eq!(cena.conducao.historia().len(), 1);
}

#[tokio::test]
async fn duas_respostas_que_nao_servem_param_a_tarefa() {
    let parou = "parar: Parei porque não consegui planejar esta tarefa.";
    let cortada = || {
        Ok(vec![
            Ok("{\"intencao\": ".into()),
            Err(Falha::RespostaCortada),
        ])
    };
    let casos: [(Planos, &str); 3] = [
        (
            vec![plano(&["não sei".into()]); 2],
            "a resposta não era um objeto JSON",
        ),
        (vec![plano(&[clicar(9)]); 2], "não há item 9 na tela"),
        (vec![cortada(), cortada()], "a resposta veio cortada"),
    ];
    for (respostas, porque) in casos {
        let mut cena = cena_de(respostas, 40);
        assert_eq!(cena.seguir(&entrada("")).await, parou);
        let feito = format!("(nada foi feito: {porque})");
        assert_eq!(cena.feitos(), (vec![feito], true));
    }
    // Uma que serve, no meio, com efeito, zera a conta.
    let mut cena = cena(&["x".into(), clicar(1), "x".into(), clicar(1)]);
    assert_eq!(cena.seguir(&entrada("")).await, "agir: clicar no 1");
    assert_eq!(cena.seguir(&mensagem("")).await, "agir: clicar no 1");
}

/// A resposta pode vir em várias linhas, com uma explicação antes.
#[tokio::test]
async fn a_resposta_em_varias_linhas_e_lida_inteira() {
    let linhas = [
        "Vou abrir.".into(),
        "```json".into(),
        clicar(1),
        "```".into(),
    ];
    let mut cena = cena_de(vec![plano(&linhas)], 40);
    assert_eq!(cena.seguir(&entrada("")).await, "agir: clicar no 1");
}

/// A falha do modelo volta como erro, sem perder o que já houve.
#[tokio::test]
async fn a_falha_do_modelo_volta_e_chamar_de_novo_tenta_outra_vez() {
    let no_meio = Ok(vec![Err(Falha::SemRede)]);
    let respostas = vec![Err(Falha::LimiteDeUso), no_meio, plano(&[clicar(1)])];
    let mut cena = cena_de(respostas, 40);
    let a = entrada("");
    assert_eq!(cena.seguir(&a).await, "falha LimiteDeUso");
    assert_eq!(cena.seguir(&a).await, "falha SemRede");
    assert_eq!(cena.seguir(&a).await, "agir: clicar no 1");
    assert_eq!(cena.feitos(), (vec![], false));
}

#[tokio::test]
async fn o_teto_de_acoes_so_segue_com_o_sim_da_pessoa() {
    let mut cena = cena_de(vec![plano(&[clicar(1)]); 5], 2);
    let telas = [entrada(""), mensagem("")];
    assert_eq!(cena.seguir(&telas[0]).await, "agir: clicar no 1");
    assert_eq!(cena.seguir(&telas[1]).await, "agir: clicar no 1");
    let teto = "parar: Já fiz 2 passos, e a tarefa não terminou. Por último, fiz: clicar no 1; \
                clicar no 1. Quer que eu continue?";
    assert_eq!(cena.seguir(&telas[0]).await, teto);
    assert_eq!(cena.sim(&telas[0]).await, teto);
    assert_eq!(cena.pedidos(), 2);
    assert_eq!(cena.ler(&telas[0], 100, Resposta::Continuar).await, "olhar");
    assert_eq!(cena.seguir(&telas[0]).await, "agir: clicar no 1");

    // Depois de continuar, a mesma ação sem efeito não sai, e o modelo lê por quê.
    let ler = tela("Entrada", &["Abrir", "Ler", "Fechar"], "");
    let respostas = [clicar(1), clicar(1), fim()].map(|linha| plano(&[linha]));
    let mut cena = cena_de(respostas.into(), 1);
    cena.seguir(&ler).await;
    assert!(cena.seguir(&ler).await.starts_with("parar: Já fiz 1 passo"));
    cena.ler(&ler, 100, Resposta::Continuar).await;
    assert_eq!(cena.seguir(&ler).await, "conferir false");
    let porque = "(não repetido, porque não mudou a tela: clicar no 1)";
    assert_eq!(cena.feitos().0[1], porque);

    // Continuar também esquece a falta de avanço de antes.
    let respostas = [clicar(1), "x".into(), clicar(3)].map(|linha| plano(&[linha]));
    let mut cena = cena_de(respostas.into(), 1);
    cena.seguir(&ler).await;
    assert!(cena.seguir(&ler).await.starts_with("parar: Já fiz 1 passo"));
    cena.ler(&ler, 100, Resposta::Continuar).await;
    let pergunta = "confirmar: clicar no 3 [sem efeito: clicar no 1]";
    assert_eq!(cena.seguir(&ler).await, pergunta);
}

#[tokio::test]
async fn o_que_o_decisor_recusa_ou_nao_avalia_nao_segue() {
    let abrir = acao("abrir Terminal", r#"{"abrir": "Terminal"}"#);
    for (resposta, parou) in [
        (
            abrir,
            "parar: Parei porque não posso fazer isto: mexer no Terminal.",
        ),
        (
            acao("sem resposta", r#"{"rolar": 1}"#),
            "parar: Parei porque não consegui checar o risco do passo.",
        ),
    ] {
        assert_eq!(cena(&[resposta]).seguir(&entrada("")).await, parou);
    }
}

/// Um decisor que só conhece o plano único não libera nada na condução, nem abrir um app que a
/// pessoa não citou.
#[tokio::test]
async fn o_decisor_sem_a_pergunta_nova_nao_libera_nada() {
    struct Antigo;
    impl Decisor for Antigo {
        fn avaliar(&self, _: &Proposta) -> Result<Risco, SemAvaliacao> {
            Ok(Risco::Livre)
        }
    }
    for resposta in [clicar(1), acao("abrir", r#"{"abrir": "Calendário"}"#)] {
        let mut cena = cena(&[]);
        let modelo = modelo(vec![plano(&[resposta])], sem_escolha);
        cena.conducao = ligar(modelo, Arc::new(Antigo), 40);
        let rumo = cena.seguir(&entrada("")).await;
        assert_eq!(
            rumo,
            "parar: Parei porque não consegui checar o risco do passo."
        );
    }
}

fn no(app: &str, identidade: Option<&str>) -> Tela {
    Tela {
        app: app.into(),
        identidade: identidade.map(Into::into),
        ..tela("Janela", &["Ok"], "")
    }
}

#[tokio::test]
async fn abrir_leva_as_identidades_ao_decisor_e_a_prova() {
    let abrir = acao("abrir a agenda", r#"{"abrir": "Calendar"}"#);
    let mut cena = cena(&[abrir.clone(), abrir, fim()]);
    let (mail, agenda) = (
        no("Mail", Some("com.apple.mail")),
        no("Calendário", Some("com.apple.iCal")),
    );
    assert_eq!(cena.conducao.citado(), None);
    cena.ler(&mail, 0, Resposta::Nenhuma).await;
    assert_eq!(cena.conducao.citado(), Some("Calendar"));
    let app = AppAberto {
        identidade: "com.apple.iCal".into(),
        nomes: vec!["Calendário".into()],
    };
    cena.conducao.identificar(" calendar", Some(app));
    assert_eq!(cena.seguir(&mail).await, "agir: abrir a agenda");
    assert_eq!(cena.conducao.citado(), None);
    // O app pode demorar mais que um clique para abrir, e um aviso não prova que ele abriu.
    for _ in 0..40 {
        let aviso = Tela {
            texto: "Bateria fraca".into(),
            ..mail.clone()
        };
        assert_eq!(cena.ler(&aviso, 100, Resposta::Nenhuma).await, "esperar");
    }
    // O começo continua a ser o Mail, também quando a leitura vem sem identidade.
    assert_eq!(cena.seguir(&agenda).await, "agir: abrir a agenda");
    let comeco = Some("com.apple.mail".to_owned());
    let aberto = Some(r#"com.apple.iCal ["Calendário"]"#.to_owned());
    let vistos = cena.regras.0.lock().unwrap().clone();
    assert_eq!(vistos, [(comeco.clone(), aberto.clone()), (comeco, aberto)]);
    cena.conducao.identificar("Calendar", None);
    assert_eq!(cena.seguir(&no("Calendário", None)).await, "conferir false");
}

/// Uma leitura que perdeu a identidade do app continua a ser do mesmo app.
#[tokio::test]
async fn a_leitura_sem_identidade_lembra_a_anterior() {
    let abrir = acao("abrir a agenda", r#"{"abrir": "Calendar"}"#);
    let mut cena = cena(&[abrir, fim()]);
    let app = AppAberto {
        identidade: "com.apple.iCal".into(),
        nomes: vec![],
    };
    cena.conducao.identificar("Calendar", Some(app));
    cena.seguir(&no("Mail", None)).await;
    let com = no("Calendário", Some("com.apple.iCal"));
    assert_eq!(cena.ler(&com, 100, Resposta::Nenhuma).await, "esperar");
    assert_eq!(cena.seguir(&no("Calendário", None)).await, "conferir true");
}

#[tokio::test]
async fn sem_identidade_no_comeco_o_decisor_sabe_que_falta() {
    let mut cena = cena(&[clicar(1), clicar(1)]);
    cena.seguir(&no("Mail", None)).await;
    cena.seguir(&no("Notas", Some("com.apple.Notes"))).await;
    assert_eq!(*cena.regras.0.lock().unwrap(), [(None, None), (None, None)]);
}

/// Uma janela vazia ainda pode estar se montando, e uma nova pode demorar como uma página.
#[tokio::test]
async fn a_espera_acaba_com_a_tela_parada_ou_no_prazo() {
    let vazia = tela("Mensagem", &[], "");
    for (depois, leituras, fim) in [
        (mensagem(""), 2, "conferir true"),
        (entrada("Lida"), 2, "conferir true"),
        (entrada(""), 16, "conferir false"),
        // O prazo de abrir, de 5 segundos.
        (vazia, 51, "conferir false"),
    ] {
        let mut cena = cena(&[clicar(1), self::fim()]);
        cena.seguir(&entrada("")).await;
        for _ in 1..leituras {
            assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, "esperar");
        }
        assert_eq!(cena.ler(&depois, 100, Resposta::Nenhuma).await, fim);
    }
}

#[test]
fn a_configuracao_sem_prazo_sem_passos_ou_sem_modelo_e_recusada() {
    let com = |mudar: &str| {
        let mut bruta: Value = serde_json::from_str(
            r#"{"modelo": {"provedor": "teste", "modelo": "m"}, "passos": 1}"#,
        )
        .unwrap();
        let mudanca: Value = serde_json::from_str(mudar).unwrap();
        bruta
            .as_object_mut()
            .unwrap()
            .extend(mudanca.as_object().unwrap().clone());
        let configuracao: ConfiguracaoDaConducao = serde_json::from_value(bruta).unwrap();
        let provedores: [Arc<dyn modelo::Provedor>; 1] = [modelo(vec![], sem_escolha)];
        let regras = Arc::new(Regras::default());
        Condutor::ligar(configuracao, &provedores, Arc::new(|_| {}), regras).err()
    };
    assert_eq!(com("{}"), None);
    for ruim in [
        r#"{"passos": 0}"#,
        r#"{"prazos": {"acao": 0}}"#,
        r#"{"prazos": {"abrir": 0}}"#,
        r#"{"modelo": {"provedor": "outro", "modelo": "m"}}"#,
    ] {
        assert_eq!(com(ruim), Some(Falha::Configuracao), "{ruim}");
    }
}

#[tokio::test]
async fn preparar_repassa_a_falha_da_chave() {
    let configuracao = r#"{"modelo": {"provedor": "teste", "modelo": "m"}, "passos": 1}"#;
    let configuracao = serde_json::from_str(configuracao).unwrap();
    let modelo = modelo(vec![], sem_escolha);
    let regras = Arc::new(Regras::default());
    let condutor = Condutor::ligar(configuracao, &[modelo], Arc::new(|_| {}), regras);
    let preparou = condutor.ok().unwrap().preparar().await;
    assert_eq!(preparou, Err(Falha::ChaveInvalida));
}
