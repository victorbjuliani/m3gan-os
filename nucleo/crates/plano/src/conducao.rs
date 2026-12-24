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
use crate::tela::sem_caixa;
use crate::tetos::Teto;
use crate::{
    Acao, AppAberto, Decisor, Efeito, Elemento, Motivo, Passo, Proposta, Resposta, Risco,
    SemAvaliacao, Tela,
};

/// Respostas que não servem e ações sem efeito, seguidas, até parar.
const SEM_AVANCO: u8 = 2;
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
}

impl Condutor {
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
        /// Falso se o prazo da última ação acabou com a tela ainda mudando.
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
    pub sem_efeito: Option<String>,
}

/// Uma ação que já recebeu o sim. Ela é reconhecida pelo nome do item, e o item pode ser outro de
/// mesmo nome: por isso a pergunta precisa mostrar a intenção daquela vez.
#[derive(Clone, PartialEq, Eq)]
pub struct JaFeita {
    pub intencao: String,
    /// O que a tela mostrou depois. Vazio se nada de novo apareceu.
    pub mostrou: String,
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
struct Decidida {
    escolhida: Escolhida,
    vista: Tela,
    hora: Duration,
}

/// Um pedido da pessoa. Para interromper, solte a tarefa.
pub struct Conducao {
    condutor: Arc<Condutor>,
    pedido: String,
    ultima: Tela,
    /// A identidade do app que estava na frente quando a pessoa falou.
    comeco: Option<Option<String>>,
    /// O app que o macOS abriria para cada nome ou endereço que as ações citam.
    citados: BTreeMap<String, AppAberto>,
    espera: Espera,
    /// A decisão que ainda não virou ação.
    decidida: Option<Decidida>,
    /// O que o modelo lê sobre o que já houve, também o que não deu certo.
    feitos: Vec<String>,
    /// As ações feitas, para a pessoa.
    historia: Vec<String>,
    /// As ações que receberam o sim, com a chave e a tela em que foram feitas.
    com_sim: Vec<(String, Tela, JaFeita)>,
    /// A última ação, se ela não mudou a tela.
    sem_efeito: Option<Decidida>,
    parado: u8,
    mudancas: u8,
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
            comeco: None,
            citados: BTreeMap::new(),
            espera: Espera::Nada,
            decidida: None,
            feitos: Vec::new(),
            historia: Vec::new(),
            com_sim: Vec::new(),
            sem_efeito: None,
            parado: 0,
            mudancas: 0,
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

    /// Quanto a tarefa já esperou pelos apps. Não inclui o tempo do modelo nem o das ações.
    pub fn tempo_de_espera(&self) -> Duration {
        self.tempo_de_espera
    }

    /// Diz o que fazer com a tela de agora. Uma falha do modelo volta como erro, e chamar de novo
    /// tenta outra vez. Soltar o futuro cancela o pedido ao modelo.
    ///
    /// `agora` é a hora em que a tela foi lida, contada de um ponto fixo qualquer. Ela precisa
    /// avançar: é o que acaba com a espera por um efeito que não vem.
    pub async fn proximo(
        &mut self,
        tela: &Tela,
        agora: Duration,
        resposta: Resposta,
    ) -> Result<Rumo, Falha> {
        self.ultima = tela.lembrando(&self.ultima);
        let tela = &self.ultima.clone();
        self.comeco.get_or_insert_with(|| tela.identidade.clone());
        let mut confirmada = None;
        match (std::mem::replace(&mut self.espera, Espera::Nada), resposta) {
            (Espera::Efeito(feita, com_sim, mut leituras), _) => {
                self.tempo_de_espera += leituras.desde_a_ultima(agora);
                if !self.reagiu(&feita, com_sim, &mut leituras, tela, agora) {
                    self.espera = Espera::Efeito(feita, com_sim, leituras);
                    return Ok(Rumo::Esperar);
                }
            }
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
            self.feitos.push(falta.into());
        }
        loop {
            if let Some(feita) = &self.encerrada {
                return Ok(Rumo::Parar(Motivo::SemResposta(feita.clone())));
            }
            if self.parado >= SEM_AVANCO {
                let ultima = self.sem_efeito.as_ref();
                let ultima = ultima.map(|ultima| ultima.escolhida.intencao.clone());
                return Ok(Rumo::Parar(Motivo::SemAvanco(ultima)));
            }
            if self.mudancas >= MUDANCAS {
                return Ok(Rumo::Parar(Motivo::TelaMudando));
            }
            if self.passos >= self.condutor.passos {
                self.espera = Espera::Continuar;
                return Ok(Rumo::Parar(Motivo::Teto {
                    teto: Teto::Passos(self.condutor.passos),
                    feitos: self.historia.clone(),
                    travou: None,
                }));
            }
            let Some(decidida) = self.decidida.take() else {
                match self.decidir(tela).await? {
                    Decisao::Agir(escolhida) => {
                        self.decidida = Some(Decidida {
                            escolhida,
                            vista: tela.clone(),
                            hora: agora,
                        });
                        return Ok(Rumo::OlharDeNovo);
                    }
                    Decisao::Fim => {
                        self.disse_fim = true;
                        let assentou = self.assentou;
                        return Ok(Rumo::Conferir { assentou });
                    }
                    Decisao::Invalida(porque) => {
                        self.parado += 1;
                        self.feitos.push(format!("(nada foi feito: {porque})"));
                        continue;
                    }
                }
            };
            // O sim é para a tela que a pessoa viu, e não só para o item.
            let inteira = decidida.na_mesma_tela(tela, agora);
            if !inteira && (confirmada.is_some() || !decidida.vale(tela)) {
                self.mudancas += 1;
                continue;
            }
            let escolhida = decidida.escolhida;
            // A tela pode ter reagido depois do prazo.
            let parada = |ultima: &mut Decidida| {
                tela.mesma_janela(&ultima.vista) && tela.elementos == ultima.vista.elementos
            };
            self.sem_efeito = self.sem_efeito.take_if(parada);
            // Sem efeito uma vez, a mesma ação na mesma tela não vai ter outro.
            let ultima = self.sem_efeito.as_ref().map(|ultima| &ultima.escolhida);
            if ultima.is_some_and(|ultima| {
                (&ultima.acao, &ultima.alvo) == (&escolhida.acao, &escolhida.alvo)
            }) {
                self.parado += 1;
                let Escolhida { intencao, .. } = escolhida;
                let porque = "não repetido, porque não mudou a tela";
                self.feitos.push(format!("({porque}: {intencao})"));
                continue;
            }
            match self.avaliar(escolhida, tela, agora, confirmada.take(), inteira) {
                Some(rumo) => return Ok(rumo),
                None => self.mudancas += 1,
            }
        }
    }

    async fn decidir(&self, tela: &Tela) -> Result<Decisao, Falha> {
        let raciocinio = match self.parado {
            0 => Raciocinio::Desligado,
            _ => Raciocinio::Baixo,
        };
        let pedido = pedir_decisao(&self.pedido, tela, &self.feitos, raciocinio);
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
        Ok(Decisao::ler(&resposta, tela))
    }

    fn aberto(&self, escolhida: &Escolhida) -> Option<&AppAberto> {
        let Acao::Abrir(citado) = &escolhida.acao else {
            return None;
        };
        self.citados.get(&sem_caixa(citado))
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
        } = feita;
        // Uma janela nova pode ser uma página que ainda carrega.
        if !tela.mesma_janela(vista) {
            leituras.alongar(self.condutor.prazos.abrir);
        }
        let passou = agora.saturating_sub(*hora);
        let identidade = self.aberto(escolhida).map(|app| app.identidade.as_str());
        // Uma janela sem elementos ainda pode estar se montando, e não prova nada.
        let cheia = !tela.elementos.is_empty();
        let provou = cheia && provou(escolhida, identidade, vista, tela, passou);
        let reacao = leituras.ler(tela, agora, provou, false);
        if matches!(reacao, Reacao::LerDeNovo) {
            return false;
        }
        self.assentou = matches!(reacao, Reacao::Assentou);
        let intencao = escolhida.intencao.clone();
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
            self.com_sim.push((chave(escolhida), vista.clone(), feita));
        }
        if provou {
            self.feitos.push(intencao.clone());
            self.historia.push(intencao);
            (self.parado, self.mudancas, self.sem_efeito) = (0, 0, None);
            return true;
        }
        let sem_ver = format!("{intencao}, mas não vi o resultado");
        self.historia.push(sem_ver);
        self.parado += 1;
        // Um campo pode mudar o jeito do que foi escrito, como num telefone. Algo aconteceu.
        if cheia && !feita.na_mesma_tela(tela, agora) {
            let mudou = "a tela mudou, mas não mostrou o resultado";
            self.feitos.push(format!("{intencao} ({mudou})"));
            return true;
        }
        self.feitos.push(format!("{intencao} (a tela não mudou)"));
        self.encerrada = com_sim.then_some(intencao);
        self.sem_efeito = Some(Decidida {
            escolhida: escolhida.clone(),
            vista: tela.clone(),
            hora: agora,
        });
        true
    }

    /// O único lugar que entrega uma ação, sempre depois do decisor. Vazio se ela pede o sim e a
    /// tela não é mais a `inteira` em que foi decidida: a pessoa leria uma intenção velha.
    fn avaliar(
        &mut self,
        escolhida: Escolhida,
        tela: &Tela,
        agora: Duration,
        confirmada: Option<Duvida>,
        inteira: bool,
    ) -> Option<Rumo> {
        let passo = Passo {
            intencao: escolhida.intencao.clone(),
            acao: escolhida.acao.clone(),
            // Aqui não há efeito esperado, e nenhuma regra olha para ele.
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
        let risco = match decisor.na_conducao(&proposta, comeco, aberto) {
            Err(SemAvaliacao) => return Some(Rumo::Parar(Motivo::SemAvaliacao)),
            Ok(Risco::Recusar(motivo)) => return Some(Rumo::Parar(Motivo::Recusado(motivo))),
            Ok(Risco::Confirmar(motivo)) => Some(motivo),
            Ok(Risco::Livre) => None,
        };
        let (esta, abre) = (chave(&escolhida), matches!(escolhida.acao, Acao::Abrir(_)));
        let mut antes = self.com_sim.iter().rev();
        let ja_feita = antes.find(|(chave, onde, _)| {
            // Abrir é o mesmo em qualquer app.
            *chave == esta && (abre || tela.mesmo_app(onde))
        });
        let ultima = self.sem_efeito.as_ref();
        let duvida = Duvida {
            risco,
            ja_feita: ja_feita.map(|(_, _, feita)| feita.clone()),
            sem_efeito: ultima.map(|ultima| ultima.escolhida.intencao.clone()),
        };
        let pede = duvida != Duvida::default();
        if pede && !inteira {
            return None;
        }
        let agir = escolhida.clone();
        let decidida = Decidida {
            escolhida,
            vista: tela.clone(),
            hora: agora,
        };
        // O sim vale para a pergunta que a pessoa leu, e só uma vez.
        if pede && confirmada.as_ref() != Some(&duvida) {
            self.espera = Espera::Sim(decidida, duvida.clone());
            return Some(Rumo::Confirmar(agir, duvida));
        }
        self.passos += 1;
        let prazos = self.condutor.prazos;
        let leituras = Leituras::nova(match agir.acao {
            Acao::Abrir(_) => prazos.abrir,
            _ => prazos.acao,
        });
        self.espera = Espera::Efeito(decidida, pede, leituras);
        Some(Rumo::Agir(agir))
    }
}

impl Decidida {
    /// Se a tela é a mesma por inteiro. O relógio que anda não conta.
    fn na_mesma_tela(&self, tela: &Tela, agora: Duration) -> bool {
        let passou = agora.saturating_sub(self.hora);
        tela.mesma_janela(&self.vista) && tela.e_a_mesma(&self.vista, passou)
    }

    /// Se a decisão ainda serve para uma tela que mudou um pouco. O item precisa estar onde
    /// estava e ser o único assim. Uma tecla cai no que estiver em foco, e por isso não serve.
    fn vale(&self, tela: &Tela) -> bool {
        let (acao, mudou) = (&self.escolhida.acao, tela.elementos != self.vista.elementos);
        let serve = match &self.escolhida.alvo {
            Some((posicao, alvo)) => {
                let iguais = tela.elementos.iter();
                let iguais = iguais.filter(|item| item.descricao() == alvo.descricao());
                tela.elementos.get(*posicao) == Some(alvo) && !(mudou && iguais.count() > 1)
            }
            None => !matches!(acao, Acao::Apertar(_)),
        };
        serve && tela.mesma_janela(&self.vista)
    }
}

/// O que faz duas ações serem a mesma. O app é conferido à parte.
fn chave(escolhida: &Escolhida) -> String {
    escolhida
        .acao
        .chave(escolhida.acao.alvo().unwrap_or_default())
}

/// O que a tela de depois mostra que a de antes não mostrava: o título novo, o texto de um item
/// ou o texto solto.
fn novidade(antes: &Tela, depois: &Tela) -> String {
    if !depois.mesma_janela(antes) {
        return depois.janela.clone();
    }
    let havia: Vec<_> = antes.elementos.iter().map(Elemento::descricao).collect();
    let descricoes = depois.elementos.iter().map(Elemento::descricao);
    let novo = descricoes.into_iter().find(|item| !havia.contains(item));
    match novo {
        Some(item) => item,
        None if antes.texto != depois.texto => depois.texto.clone(),
        None => String::new(),
    }
}
