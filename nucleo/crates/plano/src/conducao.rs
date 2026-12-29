//! Uma tarefa conduzida por uma decisão a cada tela.
//!
//! O modelo só decide a próxima ação, sobre a tela que acabou de ser lida. Aqui se garante o
//! resto: a decisão velha não vale numa tela nova, o sim da pessoa vale uma vez, e a ação que não
//! mostrou efeito não é repetida nem contornada sem perguntar.

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Duration;

use modelo::{Falha, Medidor, ModeloEscolhido, Modelos, Provedor, Raciocinio};
use serde::Deserialize;

use crate::decisao::{Decisao, Escolhida, pedir_decisao, provou};
use crate::espera::{Leituras, Prazos, Reacao};
use crate::relogio::{cronometro_andou, relogio_andou_ate};
use crate::tela::{mesmo_app, sem_caixa};
use crate::{
    Acao, AppAberto, Decisor, Efeito, Elemento, Passo, Proposta, Risco, SemAvaliacao, Tela,
};

mod feito;
use feito::{Feito, Nova};

/// Respostas que não servem e ações sem efeito, seguidas, até parar.
const SEM_AVANCO: u8 = 2;
/// Quantas vezes a hora de um item precisa andar no tempo certo para ele ser um relógio.
const BATIDAS: u8 = 2;
/// Quantas vezes seguidas a tela pode mudar entre a decisão, ou o sim, e a ação.
const MUDANCAS: u8 = 3;

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ConfiguracaoDaConducao {
    pub modelo: ModeloEscolhido,
    #[serde(default)]
    pub prazos: Prazos,
    /// Quantas ações antes de perguntar à pessoa se continua.
    pub passos: u32,
}

/// O que as tarefas usam em comum.
pub struct Condutor {
    modelos: Modelos,
    prazos: Prazos,
    passos: u32,
    decisor: Arc<dyn Decisor>,
    lista_nova: bool,
}

impl Condutor {
    /// Liga a lista nova do que já foi feito. Só a medição da issue 263 chama: não vem da
    /// configuração, da pessoa nem da tela. A issue 274 apaga isto.
    #[doc(hidden)]
    pub fn com_a_lista_nova(mut self) -> Self {
        self.lista_nova = true;
        self
    }

    pub fn ligar(
        configuracao: ConfiguracaoDaConducao,
        provedores: &[Arc<dyn Provedor>],
        medidor: Medidor,
        decisor: Arc<dyn Decisor>,
    ) -> Result<Self, Falha> {
        let ConfiguracaoDaConducao {
            modelo,
            prazos,
            passos,
        } = configuracao;
        if prazos.acao == 0 || prazos.abrir == 0 || passos == 0 {
            return Err(Falha::Configuracao);
        }
        let papeis = modelo::Configuracao {
            plano: modelo.clone(),
            escolha: modelo,
        };
        Ok(Self {
            modelos: Modelos::ligar(papeis, provedores, medidor)?,
            prazos,
            passos,
            decisor,
            lista_nova: false,
        })
    }

    /// Veja [`Modelos::preparar`].
    pub async fn preparar(&self) -> Result<(), Falha> {
        self.modelos.preparar().await
    }
}

/// O que fazer agora.
pub enum Rumo {
    /// Chame de novo com a tela relida. Pensar levou tempo, e ela pode ter mudado.
    OlharDeNovo,
    /// O app ainda está reagindo. Leia a tela de novo daqui a pouco, sem fazer mais nada.
    Esperar,
    /// Execute uma vez só e chame de novo com a tela lida depois da ação.
    Agir(Escolhida),
    /// Mostre a dúvida à pessoa. Só execute depois do sim dela e de um [`Rumo::Agir`].
    Confirmar(Escolhida, Duvida),
    /// O modelo acha que acabou, o que não prova que a tarefa terminou. Se a conferência disser
    /// que falta algo, chame de novo.
    Conferir {
        /// Falso se o prazo da última ação acabou com a tela ainda mudando, ou se esta leitura foi
        /// cortada.
        assentou: bool,
    },
    Parar(Motivo),
}

/// Por que uma ação pede o sim da pessoa. Pelo menos um dos três vem.
#[derive(Clone, Default, PartialEq, Eq)]
pub struct Duvida {
    /// O texto das regras de risco.
    pub risco: Option<String>,
    /// A pessoa já disse sim a esta ação, e ela foi feita.
    pub ja_feita: Option<JaFeita>,
    /// A ação anterior, que não mudou a tela. Esta pode ser a mesma coisa por outro caminho.
    pub sem_efeito: Option<Box<Escolhida>>,
}

/// Uma ação que já recebeu o sim. Ela é reconhecida pelo nome do item, e o item pode ser outro de
/// mesmo nome: por isso a pergunta precisa mostrar a intenção daquela vez.
#[derive(Clone, PartialEq, Eq)]
pub struct JaFeita {
    pub intencao: String,
    /// O que a tela mostrou depois. Vazio se nada de novo apareceu ou se uma das leituras foi cortada.
    pub mostrou: String,
}

/// O que a pessoa respondeu. Se ela disse não, solte a tarefa.
#[derive(Clone, Copy)]
pub enum Resposta {
    Nenhuma,
    /// Sim ao que [`Rumo::Confirmar`] mostrou.
    Sim,
    /// Sim, dado pela pessoa, ao que [`Motivo::Teto`] perguntou. Libera as mesmas ações de novo.
    Continuar,
}

pub enum Motivo {
    /// Com a ação que travou, se houve alguma.
    SemAvanco(Option<String>),
    Recusado(String),
    SemAvaliacao,
    /// A tela mudou três vezes seguidas entre a decisão, ou o sim, e a ação.
    TelaMudando,
    /// A pessoa disse sim, a ação foi feita, e a tela não mudou. Não dá para saber se funcionou.
    SemResposta(String),
    /// A tarefa só segue com [`Resposta::Continuar`].
    Teto {
        passos: u32,
        feitos: Vec<String>,
    },
}

impl Motivo {
    /// O texto que a pessoa lê.
    pub fn texto(&self) -> String {
        match self {
            Self::SemAvanco(None) => "Parei porque não consegui planejar esta tarefa.".into(),
            Self::SemAvanco(Some(passo)) => {
                format!("Tentei de dois jeitos e não consegui avançar. Parei neste passo: {passo}.")
            }
            Self::Recusado(motivo) => format!("Parei porque não posso fazer isto: {motivo}."),
            Self::SemResposta(feita) => {
                format!("Fiz isto e não vi o resultado: {feita}. Confira antes de pedir de novo.")
            }
            Self::SemAvaliacao => "Parei porque não consegui checar o risco do passo.".into(),
            Self::Teto { passos, feitos } => {
                let quantos = match passos {
                    1 => "1 passo".into(),
                    n => format!("{n} passos"),
                };
                // Só os últimos, porque o texto também é falado.
                let ultimos = &feitos[feitos.len().saturating_sub(3)..];
                let ultimos = match ultimos {
                    [] => String::new(),
                    _ => format!(" Por último, fiz: {}.", ultimos.join("; ")),
                };
                format!("Já fiz {quantos}, e a tarefa não terminou.{ultimos} Quer que eu continue?")
            }
            Self::TelaMudando => "Parei porque a tela não para de mudar. \
                Espere ela parar e peça outra vez."
                .into(),
        }
    }
}

enum Espera {
    Nada,
    /// A ação foi entregue. Diz se a pessoa disse sim a ela.
    Efeito(Decidida, bool, Leituras),
    Sim(Decidida, Duvida),
    /// O sim da pessoa para continuar depois do teto.
    Continuar,
}

/// Uma ação, a tela em que ela foi decidida e a hora da leitura.
#[derive(Clone)]
struct Decidida {
    escolhida: Escolhida,
    vista: Tela,
    /// De onde veio a `vista`.
    onde: Origem,
    /// A leitura em que o modelo escreveu a intenção. O app é lido outra vez antes de agir.
    escrita: Origem,
    hora: Duration,
}

/// A leitura de onde um texto veio.
#[derive(Clone, Default)]
pub struct Origem {
    pub app: String,
    pub identidade: Option<String>,
    /// O resumo do título como foi lido.
    pub titulo: u64,
    /// O número dela na tarefa, que só cresce.
    pub leitura: u64,
    /// Se a janela inteira já vinha escondida. O que ela mostrou não é mais segredo.
    pub escondida: bool,
}

/// Um texto guardado de uma tela anterior, que ainda vai ao modelo.
pub struct Antigo<'a> {
    pub texto: &'a str,
    pub origem: &'a Origem,
    /// Quantas letras vão do que a tela mostrou. A intenção, que o modelo escreveu, vai inteira.
    pub corte: Option<usize>,
}

pub type Esconder<'a> = dyn FnMut(Antigo) -> String + Send + 'a;

/// Um pedido da pessoa. Para interromper, solte a tarefa.
pub struct Conducao {
    condutor: Arc<Condutor>,
    pedido: String,
    ultima: Tela,
    /// A última leitura de cada app depois da ação entregue, com a identidade que só elas deram.
    frente: BTreeMap<String, Tela>,
    /// Esta leitura. Fica vazia se quem chama não esconde nada.
    onde: Origem,
    /// A hora da `ultima` leitura.
    lida: Duration,
    /// A leitura em que a conta das batidas começou, com a hora dela.
    compasso: (Tela, Duration),
    /// Quantas vezes a hora de cada item andou no tempo certo, pela posição dele.
    batidas: BTreeMap<usize, u8>,
    /// A identidade do app que estava na frente quando a pessoa falou.
    comeco: Option<Option<String>>,
    /// O app que o macOS abriria para cada nome ou endereço que as ações citam.
    citados: BTreeMap<String, AppAberto>,
    espera: Espera,
    /// A decisão que ainda não virou ação.
    decidida: Option<Decidida>,
    /// O que o modelo lê sobre o que já houve, também o que não deu certo.
    feitos: Vec<Feito>,
    /// As ações feitas, para a pessoa.
    historia: Vec<String>,
    /// As que mostraram um resultado, com ele, para a conferência do fim.
    provados: Vec<Provado>,
    /// As ações que receberam o sim, com a chave e a tela em que foram feitas.
    com_sim: Vec<(String, Tela, JaFeita)>,
    /// A última ação, se ela não mudou a tela.
    sem_efeito: Option<Decidida>,
    /// A última ação de que não se viu o resultado.
    travou: Option<String>,
    parado: u8,
    mudancas: u8,
    /// Se a última delas foi por não saber de quem é o app, e não por outra tela.
    sem_o_app: bool,
    passos: u32,
    disse_fim: bool,
    assentou: bool,
    /// Uma ação com o sim da pessoa ficou sem efeito. A tarefa não segue mais.
    encerrada: Option<String>,
    tempo_de_espera: Duration,
}

impl Conducao {
    /// `pedido` é a fala da pessoa, e nunca um texto lido na tela.
    pub fn nova(condutor: Arc<Condutor>, pedido: String) -> Self {
        Self {
            condutor,
            pedido,
            ultima: Tela::default(),
            frente: BTreeMap::new(),
            onde: Origem::default(),
            lida: Duration::ZERO,
            compasso: Default::default(),
            batidas: BTreeMap::new(),
            comeco: None,
            citados: BTreeMap::new(),
            espera: Espera::Nada,
            decidida: None,
            feitos: Vec::new(),
            historia: Vec::new(),
            provados: Vec::new(),
            com_sim: Vec::new(),
            sem_efeito: None,
            travou: None,
            parado: 0,
            mudancas: 0,
            sem_o_app: false,
            passos: 0,
            disse_fim: false,
            assentou: true,
            encerrada: None,
            tempo_de_espera: Duration::ZERO,
        }
    }

    /// As ações feitas, em ordem, nas palavras do modelo. Nenhuma prova que a tarefa terminou.
    pub fn historia(&self) -> &[String] {
        &self.historia
    }

    /// As ações que mudaram a tela, em ordem, cada uma com o que apareceu depois dela. É o que a
    /// conferência do fim recebe. O efeito saiu da tela, e não do que o modelo esperava ver.
    pub fn provados(&self, esconder: &mut Esconder<'_>) -> Vec<Passo> {
        let provados = self.provados.iter();
        provados.map(|provado| provado.passo(esconder)).collect()
    }

    /// O app ou o endereço que a próxima ação abre, para quem chama dizer de quem ele é.
    pub fn citado(&self) -> Option<&str> {
        match &self.decidida.as_ref()?.escolhida.acao {
            Acao::Abrir(citado) => Some(citado),
            _ => None,
        }
    }

    /// Diz de quem é o app que o macOS abriria para `citado`. Sem saber, vale só o nome igual.
    pub fn identificar(&mut self, citado: &str, app: Option<AppAberto>) {
        match app {
            Some(app) => self.citados.insert(sem_caixa(citado), app),
            None => self.citados.remove(&sem_caixa(citado)),
        };
    }

    /// Desfaz a pergunta à pessoa se a `tela` não é a que ela viu `passou` antes. É para quem esconde
    /// uma parte das telas, que podem chegar iguais a [`Self::proximo`]. Aqui, elas vêm como são.
    pub fn conferir_a_pergunta(&mut self, vista: &Tela, tela: &Tela, passou: Duration) {
        let mesma = tela.mesma_janela(vista) && tela.e_a_mesma(vista, passou);
        if let (Espera::Sim(..), false) = (&self.espera, mesma) {
            self.espera = Espera::Nada;
            self.mudou(false);
        }
    }

    fn mudou(&mut self, sem_o_app: bool) {
        self.mudancas += 1;
        self.sem_o_app = sem_o_app;
    }

    /// Diz de onde vem a próxima leitura e como o título dela chega. Quem o esconde pode esconder mais
    /// do mesmo título, e sem isto ela pareceria outra janela.
    pub fn identificar_a_leitura(&mut self, origem: Origem, janela: &str) {
        let feita = match &mut self.espera {
            Espera::Efeito(feita, ..) | Espera::Sim(feita, _) => Some(feita),
            Espera::Nada | Espera::Continuar => None,
        };
        let outras = self.decidida.iter_mut().chain(&mut self.sem_efeito);
        for uma in feita.into_iter().chain(outras) {
            if uma.onde.titulo == origem.titulo {
                uma.vista.janela = janela.into();
            }
        }
        self.onde = origem;
    }

    /// Apaga tudo o que a tarefa guardou, menos a história, que é da pessoa. É para quando ela acaba.
    pub fn esquecer(&mut self) {
        let historia = std::mem::take(&mut self.historia);
        *self = Self::nova(self.condutor.clone(), String::new());
        self.historia = historia;
    }

    /// Quanto a tarefa já esperou pelos apps. Não inclui o tempo do modelo nem o das ações.
    pub fn tempo_de_espera(&self) -> Duration {
        self.tempo_de_espera
    }

    /// Diz o que fazer com a tela de agora. Uma falha do modelo volta como erro, e chamar de novo
    /// tenta outra vez. Soltar o futuro cancela o pedido ao modelo.
    ///
    /// `agora` é a hora em que a tela foi lida, contada de um ponto fixo qualquer. Ela precisa
    /// avançar: é o que acaba com a espera por um efeito que não vem.
    ///
    /// Um segredo pode ter aparecido antes do que o denuncia. Por isso, cada texto das telas
    /// anteriores passa por `esconder`, e não há outro caminho até o modelo.
    pub async fn proximo(
        &mut self,
        tela: &Tela,
        agora: Duration,
        resposta: Resposta,
        esconder: &mut Esconder<'_>,
    ) -> Result<Rumo, Falha> {
        self.notar_relogios(tela, agora);
        // A identidade lembrada vem do nome, e outro app pode ter o mesmo. Para o sim e para os
        // motivos de perguntar, vale a leitura como veio.
        let (lida, sabe_o_app) = (tela, tela.sabe_o_app());
        self.ultima = tela.lembrando(&self.ultima);
        let tela = &self.ultima.clone();
        self.comeco.get_or_insert_with(|| tela.identidade.clone());
        let mut confirmada = None;
        match (std::mem::replace(&mut self.espera, Espera::Nada), resposta) {
            (Espera::Efeito(feita, com_sim, mut leituras), _) => {
                self.tempo_de_espera += leituras.desde_a_ultima(agora);
                if !self.reagiu(&feita, com_sim, &mut leituras, lida, agora) {
                    self.espera = Espera::Efeito(feita, com_sim, leituras);
                    return Ok(Rumo::Esperar);
                }
            }
            // Nem o sim nem a pergunta valem para um app que só se conhece pelo nome.
            (Espera::Sim(..), _) if !sabe_o_app => self.mudou(true),
            (Espera::Sim(decidida, duvida), Resposta::Sim) => {
                confirmada = Some(duvida);
                self.decidida = Some(decidida);
            }
            // A pessoa ainda não respondeu. A pergunta fica, sem gastar outra decisão.
            (Espera::Sim(decidida, duvida), _) => {
                let rumo = Rumo::Confirmar(decidida.escolhida.clone(), duvida.clone());
                self.espera = Espera::Sim(decidida, duvida);
                return Ok(rumo);
            }
            (Espera::Continuar, Resposta::Continuar) => (self.passos, self.parado) = (0, 0),
            _ => {}
        }
        if std::mem::take(&mut self.disse_fim) {
            // Quem chama de novo é porque a conferência não aceitou o fim.
            self.parado += 1;
            let falta = "(você disse que acabou, e a conferência diz que falta uma parte)";
            self.feitos.push(Feito::aviso(falta.into()));
        }
        loop {
            if let Some(feita) = &self.encerrada {
                return Ok(Rumo::Parar(Motivo::SemResposta(feita.clone())));
            }
            if self.parado >= SEM_AVANCO {
                return Ok(Rumo::Parar(Motivo::SemAvanco(self.travou.clone())));
            }
            if self.mudancas >= MUDANCAS {
                return Ok(Rumo::Parar(match self.sem_o_app {
                    true => Motivo::SemAvaliacao,
                    false => Motivo::TelaMudando,
                }));
            }
            if self.passos >= self.condutor.passos {
                self.espera = Espera::Continuar;
                return Ok(Rumo::Parar(Motivo::Teto {
                    passos: self.condutor.passos,
                    feitos: self.historia.clone(),
                }));
            }
            let Some(decidida) = self.decidida.take() else {
                match self.decidir(tela, esconder).await? {
                    Decisao::Agir(escolhida) => {
                        self.decidida = Some(Decidida {
                            escolhida,
                            vista: tela.clone(),
                            onde: self.onde.clone(),
                            escrita: self.onde.clone(),
                            hora: agora,
                        });
                        return Ok(Rumo::OlharDeNovo);
                    }
                    Decisao::Fim => {
                        self.disse_fim = true;
                        return Ok(Rumo::Conferir {
                            assentou: self.assentou && !tela.incompleta,
                        });
                    }
                    Decisao::Invalida(porque) => {
                        self.parado += 1;
                        let nada = format!("(nada foi feito: {porque})");
                        self.feitos.push(Feito::aviso(nada));
                        continue;
                    }
                }
            };
            // O sim é para a tela que a pessoa viu, no app em que ela estava, e não só para o item.
            let inteira = sabe_o_app && decidida.na_mesma_tela(tela, agora);
            if !inteira && (confirmada.is_some() || !self.vale(&decidida, tela, agora)) {
                self.mudou(false);
                continue;
            }
            let (escolhida, escrita) = (decidida.escolhida, decidida.escrita);
            // A tela pode ter reagido depois do prazo. Vazia, ela ainda não mostrou nada.
            let parada = |ultima: &mut Decidida| {
                let passou = agora.saturating_sub(ultima.hora);
                let igual =
                    !tela.comparavel(&ultima.vista) || tela.mesmos_itens(&ultima.vista, passou);
                tela.elementos.is_empty() || lida.mesma_janela(&ultima.vista) && igual
            };
            self.sem_efeito = self.sem_efeito.take_if(parada);
            // Sem efeito uma vez, a mesma ação na mesma tela não vai ter outro.
            let ultima = self.sem_efeito.as_ref().map(|ultima| &ultima.escolhida);
            if ultima.is_some_and(|ultima| {
                (&ultima.acao, &ultima.alvo) == (&escolhida.acao, &escolhida.alvo)
            }) {
                self.parado += 1;
                self.feitos.push(Feito {
                    antes: "(não repetido, porque não mudou a tela: ".into(),
                    intencao: Some((escolhida.intencao.clone(), escrita.clone())),
                    depois: ")".into(),
                    nova: Nova {
                        acao: Some((escolhida, escrita)),
                        efeito: None,
                        resultado: Some("não repetido, porque não mudou a tela"),
                    },
                });
                continue;
            }
            let escolhida = (escolhida, escrita);
            match self.avaliar(escolhida, [tela, lida], agora, confirmada.take(), inteira) {
                Some(rumo) => return Ok(rumo),
                None => self.mudou(!sabe_o_app),
            }
        }
    }

    async fn decidir(&self, tela: &Tela, esconder: &mut Esconder<'_>) -> Result<Decisao, Falha> {
        let raciocinio = match self.parado {
            0 => Raciocinio::Desligado,
            _ => Raciocinio::Baixo,
        };
        // Antes, uma vez: quem esconde pode aprender com uma intenção o que tirar de outra que vem antes.
        let _: Vec<_> = (self.feitos.iter().map(|feito| feito.linha(false, esconder))).collect();
        let nova = self.condutor.lista_nova;
        let feitos = self.feitos.iter().map(|feito| feito.linha(nova, esconder));
        let feitos: Vec<_> = feitos.collect();
        let pedido = pedir_decisao(&self.pedido, tela, &feitos, raciocinio, nova);
        let mut linhas = self.condutor.modelos.planejar(&pedido).await?;
        let mut resposta = String::new();
        while let Some(linha) = linhas.proxima_linha().await {
            match linha {
                Ok(linha) => resposta = resposta + &linha + "\n",
                Err(Falha::RespostaCortada | Falha::RespostaInvalida) => {
                    return Ok(Decisao::Invalida("a resposta veio cortada".into()));
                }
                Err(falha) => return Err(falha),
            }
        }
        Ok(Decisao::ler(&resposta, tela, &feitos))
    }

    fn aberto(&self, escolhida: &Escolhida) -> Option<&AppAberto> {
        let Acao::Abrir(citado) = &escolhida.acao else {
            return None;
        };
        self.citados.get(&sem_caixa(citado))
    }

    /// Conta as batidas de cada cronômetro. Ele precisa andar certo desde a leitura anterior e desde
    /// o começo da conta: mensagens que chegam em sequência andam depressa ou devagar demais.
    fn notar_relogios(&mut self, tela: &Tela, agora: Duration) {
        let desde = |(vista, hora): (&Tela, Duration)| {
            let andaram = tela.relogios(vista, agora.saturating_sub(hora), cronometro_andou);
            let igual = tela.mesma_janela(vista) && tela.comparavel(vista);
            andaram.filter(|_| igual && !tela.lista_andou(vista))
        };
        let andaram = desde((&self.ultima, self.lida));
        let certo = desde((&self.compasso.0, self.compasso.1)).is_some();
        self.lida = agora;
        match andaram {
            Some(quais) if certo => {
                for qual in quais {
                    let batidas = self.batidas.entry(qual).or_default();
                    *batidas = batidas.saturating_add(1);
                }
            }
            _ => {
                self.batidas.clear();
                self.compasso = (tela.clone(), agora);
            }
        }
    }

    /// Se a decisão ainda serve para uma tela que mudou um pouco. O item só vale com a lista em que
    /// foi escolhido, fora um relógio já conhecido. Uma tecla cai no que estiver em foco, e por isso
    /// pede também o mesmo texto.
    fn vale(&self, decidida: &Decidida, tela: &Tela, agora: Duration) -> bool {
        let Decidida {
            escolhida, vista, ..
        } = decidida;
        let passou = agora.saturating_sub(decidida.hora);
        let conhecido = |qual: &usize| self.batidas.get(qual) >= Some(&BATIDAS);
        let relogios = tela.relogios(vista, passou, relogio_andou_ate);
        let lista = relogios.is_some_and(|quais| quais.iter().all(conhecido));
        let serve = match (&escolhida.acao, &escolhida.alvo) {
            (Acao::Abrir(_) | Acao::Rolar(_), _) => true,
            (Acao::Apertar(_), _) => lista && tela.igual_fora_o_relogio(vista, passou),
            (_, alvo) => {
                let alvo = alvo.as_ref();
                lista && alvo.is_some_and(|(n, alvo)| tela.elementos.get(*n) == Some(alvo))
            }
        };
        serve && tela.mesma_janela(vista)
    }

    /// Lê a reação do app à ação `feita`. Falso se ele ainda está reagindo.
    fn reagiu(
        &mut self,
        feita: &Decidida,
        com_sim: bool,
        leituras: &mut Leituras,
        tela: &Tela,
        agora: Duration,
    ) -> bool {
        let Decidida {
            escolhida,
            vista,
            hora,
            onde,
            escrita,
        } = feita;
        // Uma janela nova pode ser uma página que ainda carrega.
        if !tela.mesma_janela(vista) {
            leituras.alongar(self.condutor.prazos.abrir);
        }
        let passou = agora.saturating_sub(*hora);
        let nome = sem_caixa(&tela.app);
        let antes = self.frente.get(&nome);
        let frente = antes.map_or_else(|| tela.clone(), |antes| tela.lembrando(antes));
        self.frente.insert(nome, frente.clone());
        let identidade = self.aberto(escolhida).map(|app| app.identidade.as_str());
        // Uma janela sem elementos ainda pode estar se montando, e não prova nada.
        let cheia = !tela.elementos.is_empty();
        // Um app abriu com a identidade que o macOS deu, mesmo que ela falte na última leitura.
        let depois = identidade.map_or(tela, |_| &frente);
        let provou = cheia && provou(escolhida, identidade, vista, depois, passou);
        let reacao = leituras.ler(tela, agora, provou);
        if matches!(reacao, Reacao::LerDeNovo) {
            return false;
        }
        self.assentou = matches!(reacao, Reacao::Assentou);
        let intencao = escolhida.intencao.clone();
        let efeito = efeito(vista, tela);
        let (Efeito::Janela(novo) | Efeito::Aparece(novo) | Efeito::Some(novo)) = &efeito;
        // O que sumiu era da tela anterior.
        let do_efeito = match efeito {
            Efeito::Some(_) => onde,
            _ => &self.onde,
        };
        let ficou = novo.is_empty().then(|| match () {
            _ if tela.mudou(vista, passou) => "a tela mudou",
            _ if !tela.comparavel(vista) => "não deu para ler a tela até o fim",
            _ => "a tela já mostrava isso",
        });
        let feito = |como: Option<&'static str>, efeito| Feito {
            antes: String::new(),
            intencao: Some((intencao.clone(), escrita.clone())),
            depois: como.map(|como| format!(" ({como})")).unwrap_or_default(),
            nova: Nova {
                acao: Some((escolhida.clone(), escrita.clone())),
                efeito,
                resultado: como.or(ficou),
            },
        };
        if com_sim {
            // O texto escrito pode ser uma senha, e a pergunta não pode repeti-lo.
            let mostrou = match escolhida.acao {
                Acao::Escrever { .. } => String::new(),
                _ => novidade(vista, tela),
            };
            let feita = JaFeita {
                intencao: intencao.clone(),
                mostrou,
            };
            self.com_sim
                .push((escolhida.acao.chave(), vista.clone(), feita));
        }
        if provou {
            let mostrou = Some((efeito.clone(), do_efeito.clone()));
            self.feitos.push(feito(None, mostrou));
            self.provados.push(Provado {
                passo: Passo {
                    intencao: intencao.clone(),
                    acao: escolhida.acao.clone(),
                    efeito,
                },
                da_acao: escrita.clone(),
                do_efeito: do_efeito.clone(),
            });
            self.historia.push(intencao);
            (self.parado, self.mudancas, self.sem_efeito, self.travou) = (0, 0, None, None);
            return true;
        }
        self.historia
            .push(format!("{intencao}, mas não vi o resultado"));
        self.travou = Some(intencao.clone());
        self.parado += 1;
        // Um campo pode mudar o jeito do que foi escrito, como num telefone. Algo aconteceu.
        if cheia && tela.mudou(vista, passou) {
            let mudou = "a tela mudou, mas não mostrou o resultado";
            let mostrou = Some((efeito, do_efeito.clone()));
            self.feitos.push(feito(Some(mudou), mostrou));
            return true;
        }
        let como = match () {
            _ if !cheia => "a tela ficou vazia",
            _ if !tela.comparavel(vista) => "não deu para ler a tela até o fim",
            _ => "a tela não mudou",
        };
        self.feitos.push(feito(Some(como), None));
        self.encerrada = com_sim.then_some(intencao);
        self.sem_efeito = Some(Decidida {
            escolhida: escolhida.clone(),
            vista: if cheia { tela } else { vista }.clone(),
            onde: if cheia { &self.onde } else { onde }.clone(),
            escrita: escrita.clone(),
            hora: agora,
        });
        true
    }

    /// O único lugar que entrega uma ação, sempre depois do decisor. Vazio se ela pede o sim e a
    /// tela não é mais a `inteira` em que foi decidida: a pessoa leria uma intenção velha.
    fn avaliar(
        &mut self,
        (escolhida, escrita): (Escolhida, Origem),
        [tela, lida]: [&Tela; 2],
        agora: Duration,
        confirmada: Option<Duvida>,
        inteira: bool,
    ) -> Option<Rumo> {
        let passo = Passo {
            intencao: escolhida.intencao.clone(),
            acao: escolhida.acao.clone(),
            // A ação ainda não foi feita, e nenhuma regra olha para o efeito.
            efeito: Efeito::Aparece(String::new()),
        };
        let proposta = Proposta {
            pedido: &self.pedido,
            passo: &passo,
            elemento: escolhida.alvo.as_ref().map(|(_, alvo)| alvo),
            tela,
        };
        let comeco = self.comeco.as_ref().and_then(Option::as_deref);
        let (decisor, aberto) = (&self.condutor.decisor, self.aberto(&escolhida));
        let risco = match decisor.avaliar(&proposta, comeco, aberto) {
            Err(SemAvaliacao) => return Some(Rumo::Parar(Motivo::SemAvaliacao)),
            Ok(Risco::Recusar(motivo)) => return Some(Rumo::Parar(Motivo::Recusado(motivo))),
            Ok(Risco::Confirmar(motivo)) => Some(motivo),
            Ok(Risco::Livre) => None,
        };
        let acao = &escolhida.acao;
        let (esta, abre) = (acao.chave(), matches!(acao, Acao::Abrir(_)));
        let mut antes = self.com_sim.iter().rev();
        let ja_feita = antes.find(|(chave, onde, _)| {
            // Abrir é o mesmo em qualquer app.
            *chave == esta && (abre || lida.mesmo_app(onde))
        });
        let ultima = self.sem_efeito.as_ref();
        let duvida = Duvida {
            risco,
            ja_feita: ja_feita.map(|(_, _, feita)| feita.clone()),
            sem_efeito: ultima.map(|ultima| Box::new(ultima.escolhida.clone())),
        };
        let pede = duvida != Duvida::default();
        if pede && !inteira {
            return None;
        }
        let agir = escolhida.clone();
        let decidida = Decidida {
            escolhida,
            vista: lida.clone(),
            onde: self.onde.clone(),
            escrita,
            hora: agora,
        };
        // O sim vale para a pergunta que a pessoa leu, e só uma vez.
        if pede && confirmada.as_ref() != Some(&duvida) {
            self.espera = Espera::Sim(decidida, duvida.clone());
            return Some(Rumo::Confirmar(agir, duvida));
        }
        self.passos += 1;
        self.frente.clear();
        let prazos = self.condutor.prazos;
        let leituras = Leituras::nova(match agir.acao {
            Acao::Abrir(_) => prazos.abrir,
            _ => prazos.acao,
        });
        self.espera = Espera::Efeito(decidida, pede, leituras);
        Some(Rumo::Agir(agir))
    }
}

impl Origem {
    /// Se é a mesma janela. A comparação dos apps é a do sim.
    pub fn mesma_janela(&self, outra: &Self) -> bool {
        let (um, outro) = [self, outra]
            .map(|uma| (uma.app.as_str(), uma.identidade.as_deref()))
            .into();
        self.titulo == outra.titulo && (um == outro || mesmo_app(um, outro))
    }

    /// O corte vem depois: um pedaço de um segredo não seria reconhecido.
    fn rever(&self, texto: &str, corte: Option<usize>, esconder: &mut Esconder<'_>) -> String {
        let visto = esconder(Antigo {
            texto,
            origem: self,
            corte,
        });
        visto.chars().take(corte.unwrap_or(usize::MAX)).collect()
    }
}

/// Um passo com o efeito inteiro, e as leituras da intenção e do efeito.
struct Provado {
    passo: Passo,
    da_acao: Origem,
    do_efeito: Origem,
}

impl Provado {
    fn passo(&self, esconder: &mut Esconder<'_>) -> Passo {
        let mut ver = |texto| self.do_efeito.rever(texto, Some(EFEITO), esconder);
        let efeito = match &self.passo.efeito {
            Efeito::Janela(titulo) => Efeito::Janela(ver(titulo)),
            Efeito::Aparece(texto) => Efeito::Aparece(ver(texto)),
            Efeito::Some(texto) => Efeito::Some(ver(texto)),
        };
        Passo {
            intencao: self.da_acao.rever(&self.passo.intencao, None, esconder),
            acao: self.passo.acao.clone(),
            efeito,
        }
    }
}

impl Decidida {
    /// Se a tela é a mesma por inteiro. O relógio que anda não conta.
    fn na_mesma_tela(&self, tela: &Tela, agora: Duration) -> bool {
        let passou = agora.saturating_sub(self.hora);
        // Numa leitura cortada pode faltar o que a pessoa não viu.
        let leitura = tela.incompleta == self.vista.incompleta;
        leitura && tela.mesma_janela(&self.vista) && tela.e_a_mesma(&self.vista, passou)
    }
}

/// Em letras. A conferência não precisa da página inteira para achar a prova.
const EFEITO: usize = 300;

/// O que a tela de depois mostra que a de antes não mostrava.
fn efeito(antes: &Tela, depois: &Tela) -> Efeito {
    if !depois.mesma_janela(antes) {
        return Efeito::Janela(depois.janela.clone());
    }
    let tudo = |tela: &Tela| {
        let itens = tela.elementos.iter().map(Elemento::descricao);
        itens.chain(linhas(tela).map(Into::into)).collect()
    };
    let (novo, ficou): (_, Vec<String>) = (novidade(antes, depois), tudo(depois));
    match tudo(antes).iter().find(|um| !ficou.contains(um)) {
        Some(um) if novo.is_empty() && depois.comparavel(antes) => Efeito::Some(um.clone()),
        _ => Efeito::Aparece(novo),
    }
}

/// O texto solto, sem as linhas em branco.
fn linhas(tela: &Tela) -> impl Iterator<Item = &str> {
    tela.texto.lines().filter(|linha| !linha.trim().is_empty())
}

/// O título novo, o texto de um item ou as linhas novas do texto solto.
fn novidade(antes: &Tela, depois: &Tela) -> String {
    if !depois.mesma_janela(antes) {
        return depois.janela.clone();
    }
    if !depois.comparavel(antes) {
        return String::new();
    }
    let havia: Vec<_> = antes.elementos.iter().map(Elemento::descricao).collect();
    let mut descricoes = depois.elementos.iter().map(Elemento::descricao);
    let novo = descricoes.find(|item| !havia.contains(item));
    novo.unwrap_or_else(|| {
        let havia: Vec<_> = linhas(antes).collect();
        let novas = linhas(depois).filter(|linha| !havia.contains(linha));
        novas.collect::<Vec<_>>().join("\n")
    })
}
