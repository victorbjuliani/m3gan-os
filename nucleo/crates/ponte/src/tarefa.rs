//! Uma tarefa conduzida pelo Swift: ele lê a tela, e a ponte diz o próximo passo.
//!
//! Nada aqui clica nem abre. A execução em apps de verdade continua proibida até as outras
//! travas da issue 4 entrarem e a issue 114 aprovar um limite para a conferência do fim.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::Instant;

use plano::{Acao, Efeito, Elemento, Motivo, Passo, Planejador, Resposta, Tarefa, Volta};
use risco::{Conferencia, Fim};

use crate::cerebro::{Cancelamento, Cerebro, ErroCerebro, fora_da_tela};
use crate::mascara::{Mascara, tem_marca};
use crate::uso::{UsoDaChamada, Usos};

#[cfg(test)]
mod testes;

#[uniffi::remote(Record)]
pub struct Elemento {
    pub numero: u32,
    /// "botão", "campo", "link".
    pub papel: String,
    pub nome: String,
    /// O que separa dois elementos de mesmo nome, como a linha em que cada um está.
    pub detalhe: Option<String>,
}

/// O que está no app da frente. Deixe de fora as janelas do M3gan OS que ficam por cima dele: as
/// regras de risco não sabem de que app é cada elemento.
#[derive(Clone, uniffi::Record)]
pub struct Tela {
    pub app: String,
    /// A do app da frente, como `com.apple.iCal`. Vazia (`nil`) se não se sabe.
    pub identidade: Option<String>,
    pub janela: String,
    pub elementos: Vec<Elemento>,
    /// O texto que não é botão nem campo.
    pub texto: String,
    /// No Outlook e no Mail, cada mensagem da lista e o painel de leitura. Se uma fala de senha,
    /// some só ela. Sem isto, ou em outro app, some o texto da janela inteira.
    #[uniffi(default)]
    pub mensagens: Vec<Mensagem>,
    /// Se a leitura parou no meio. O que faltou pode ser um campo de senha, e o texto não vai.
    #[uniffi(default)]
    pub incompleta: bool,
}

#[derive(Clone, uniffi::Record)]
pub struct Mensagem {
    /// O número de cada elemento que é parte dela.
    pub elementos: Vec<u32>,
    /// O texto dela, que fica fora do texto da tela.
    pub texto: String,
}

/// O que sairia desta tela para o modelo, para a pessoa ver antes do primeiro envio de cada app.
#[derive(Default, uniffi::Record)]
pub struct Previa {
    pub pedido: String,
    pub app: String,
    pub janela: String,
    pub elementos: Vec<Elemento>,
    pub texto: String,
    pub aviso: Option<String>,
}

#[uniffi::remote(Enum)]
pub enum Acao {
    /// Um app ou um endereço. Um nome solto, como "localhost" ou "intranet", passou pelas regras
    /// de risco como app. Se não houver app com ele, a abertura falha: não o abra como endereço.
    Abrir(String),
    Clicar(String),
    Escrever {
        alvo: String,
        texto: String,
    },
    /// As teclas, apertadas juntas.
    Apertar(Vec<String>),
    /// Em linhas. Positivo desce.
    Rolar(i32),
}

/// O que a tela precisa mostrar depois do passo.
#[uniffi::remote(Enum)]
pub enum Efeito {
    Janela(String),
    Aparece(String),
    Some(String),
}

/// Um passo para mostrar à pessoa. Só um [`PassoLiberado`] pode ser executado.
#[derive(uniffi::Record)]
pub struct PassoDoPlano {
    pub intencao: String,
    pub acao: Acao,
    pub efeito: Efeito,
}

impl From<Passo> for PassoDoPlano {
    fn from(passo: Passo) -> Self {
        Self {
            intencao: passo.intencao,
            acao: passo.acao,
            efeito: passo.efeito,
        }
    }
}

/// O que fazer agora e o que falta do plano, só para mostrar. Logo depois de planejar, é o plano
/// inteiro.
#[derive(uniffi::Record)]
pub struct Andamento {
    pub agora: Agora,
    pub faltam: Vec<PassoDoPlano>,
    /// Quantos passos da tarefa já tiveram o efeito visto na tela.
    pub provados: u32,
    /// Diz à pessoa que o texto da tela não foi lido, e por quê.
    pub aviso: Option<String>,
}

#[derive(uniffi::Enum)]
pub enum Agora {
    /// Leia a tela de novo e chame outra vez. Pensar levou tempo, e ela pode ter mudado.
    OlharDeNovo,
    /// O app ainda está reagindo. Leia a tela de novo daqui a pouco, sem fazer mais nada.
    Esperar,
    /// Execute e chame de novo com a tela lida depois da ação.
    Agir {
        liberado: Arc<PassoLiberado>,
        passo: PassoDoPlano,
        /// O elemento em que o passo mexe, só para mostrar.
        alvo: Option<Elemento>,
    },
    /// Mostre o motivo à pessoa. O sim dela ainda não libera o passo.
    Confirmar {
        pergunta: u64,
        passo: PassoDoPlano,
        alvo: Option<Elemento>,
        motivo: String,
    },
    /// Pergunte à pessoa qual destes é o alvo.
    Escolher {
        pergunta: u64,
        opcoes: Vec<Elemento>,
    },
    /// A tarefa chegou a um teto. O texto pergunta à pessoa se ela continua.
    Continuar { pergunta: u64, texto: String },
    /// A conferência achou prova de cada parte da tarefa. É o fim dela.
    Concluido,
    /// O plano acabou, e não dá para saber se a tarefa terminou. Também é o fim dela. O motivo
    /// só vem se foi uma falha que impediu a conferência.
    SemConfirmacao { motivo: Option<String> },
    /// A tarefa parou. O texto diz à pessoa por quê.
    Parar { texto: String },
}

/// O que a pessoa respondeu à pergunta que viu. Se ela disse não, cancele a tarefa.
#[derive(Clone, Copy, uniffi::Record)]
pub struct RespostaDaPessoa {
    /// O número que veio com a pergunta. Se ela já saiu da tela, a resposta é descartada.
    pub pergunta: u64,
    pub escolha: Escolha,
}

#[derive(Clone, Copy, uniffi::Enum)]
pub enum Escolha {
    Sim,
    /// A posição na lista de [`Agora::Escolher`].
    Opcao {
        posicao: u32,
    },
}

/// O único passo que pode ser executado. Só a ponte cria um, e ele vale uma vez, até a próxima
/// leitura da tela ou o cancelamento. Quem executa recebe este tipo, e nunca uma [`Execucao`],
/// que qualquer código pode montar.
#[derive(uniffi::Object)]
pub struct PassoLiberado {
    numero: u64,
    acao: Acao,
    alvo: Option<Elemento>,
    controle: Arc<Controle>,
}

#[derive(uniffi::Record)]
pub struct Execucao {
    pub acao: Acao,
    /// O elemento da ação, na tela que acabou de ser lida.
    pub alvo: Option<Elemento>,
}

#[uniffi::export]
impl PassoLiberado {
    /// No Swift, use `tirar()`, que diz se a `Task` de quem executa foi cancelada. Se foi, a
    /// tarefa inteira é cancelada.
    pub fn tirar_se(&self, cancelada: bool) -> Result<Execucao, ErroCerebro> {
        if cancelada {
            self.controle.cancelamento.cancelar()?;
        }
        let liberado = &self.controle.liberado;
        let vale = liberado.compare_exchange(self.numero, 0, Ordering::SeqCst, Ordering::SeqCst);
        if self.controle.cancelamento.cancelado()? {
            return Err(ErroCerebro::Cancelado);
        }
        vale.map_err(|_| ErroCerebro::PassoVencido)?;
        Ok(Execucao {
            acao: self.acao.clone(),
            alvo: self.alvo.clone(),
        })
    }
}

struct Controle {
    cancelamento: Arc<Cancelamento>,
    /// O número do passo que pode ser executado. Zero é nenhum.
    liberado: AtomicU64,
}

/// Os números não se repetem entre tarefas, para a resposta de uma não valer em outra.
static NUMEROS: AtomicU64 = AtomicU64::new(1);

fn numero() -> u64 {
    NUMEROS.fetch_add(1, Ordering::SeqCst)
}

/// Um pedido da pessoa em andamento.
#[derive(uniffi::Object)]
pub struct TarefaEmAndamento {
    dentro: tokio::sync::Mutex<Dentro>,
    usos: Usos,
    /// As identidades que chegaram desde a última leitura.
    citados: Mutex<Vec<(String, Option<String>)>>,
    controle: Arc<Controle>,
    /// Só avança, ao contrário da hora do dia.
    inicio: Instant,
}

const PEDIDO_COM_SEGREDO: &str = "Parei porque o seu pedido fala de senha ou traz um código, e \
    isso não vai para o modelo de IA. Peça de outro jeito ou faça esta parte você.";
const PASSO_COM_SEGREDO: &str = "Parei porque este passo usa um dado que eu escondi do modelo de \
    IA. Faça esta parte você.";

struct Dentro {
    /// Até a primeira leitura, o pedido ainda não passou pela máscara, e a tarefa não o tem.
    nova: Option<Arc<Planejador>>,
    mascara: Mascara,
    /// O motivo, se a tarefa parou por causa de um segredo.
    parou: Option<&'static str>,
    pedido: String,
    tarefa: Tarefa,
    conferencia: Conferencia,
    /// A pergunta que está na tela e o que o sim a ela quer dizer.
    pergunta: Option<(u64, Pergunta)>,
    /// O que a conferência disse, se a tarefa acabou.
    fim: Option<Fim>,
    /// Ligado durante cada chamada. Se já estava, um pânico deixou a tarefa pela metade.
    no_meio: bool,
}

#[derive(Clone, Copy)]
enum Pergunta {
    Confirmar,
    Escolher,
    Continuar,
}

#[uniffi::export]
impl Cerebro {
    /// `pedido` é a fala da pessoa, e nunca um texto lido na tela. O que não pode ir ao modelo é
    /// escondido antes, e o nome de um elemento pode voltar como "[oculto1]". Quem mostra ou
    /// executa acha o elemento pelo número dele, para a pessoa ver o nome de verdade.
    pub fn nova_tarefa(&self, pedido: String) -> Result<Arc<TarefaEmAndamento>, ErroCerebro> {
        let usos = Usos::default();
        let planejador = Arc::new(self.planejador(usos.medidor(false))?);
        Ok(Arc::new(TarefaEmAndamento {
            dentro: tokio::sync::Mutex::new(Dentro {
                mascara: Mascara::default(),
                parou: None,
                tarefa: Tarefa::nova(planejador.clone(), String::new()),
                nova: Some(planejador),
                pedido,
                conferencia: self.conferencia(usos.medidor(true))?,
                pergunta: None,
                fim: None,
                no_meio: false,
            }),
            usos,
            citados: Mutex::default(),
            controle: Arc::new(Controle {
                cancelamento: Cancelamento::new()?,
                liberado: AtomicU64::new(0),
            }),
            inicio: Instant::now(),
        }))
    }
}

#[uniffi::export]
impl TarefaEmAndamento {
    /// Diz de quem é o app que o macOS abriu, ou abriria, para `citado`: o app, o endereço ou a
    /// janela que está num passo. Pode ser antes ou depois de executar. Sem saber, passe `nil`.
    pub fn identificar(
        &self,
        citado: String,
        identidade: Option<String>,
    ) -> Result<(), ErroCerebro> {
        self.citados().push((citado, identidade));
        Ok(())
    }

    /// Para a tarefa e não tem volta: fecha o pedido ao modelo, e o passo que ainda não foi
    /// tirado deixa de valer. No ator que chamou `proximo`, nada mais é entregue. Cancelando de
    /// outra thread, uma resposta que já estava saindo ainda pode chegar.
    pub fn cancelar(&self) -> Result<(), ErroCerebro> {
        self.controle.cancelamento.cancelar()
    }

    /// O uso de cada chamada ao modelo que já acabou. A de um pedido cancelado chega logo depois
    /// do cancelamento.
    pub fn usos(&self) -> Result<Vec<UsoDaChamada>, ErroCerebro> {
        Ok(self.usos.todos())
    }

    pub fn cancelamento(&self) -> Result<Arc<Cancelamento>, ErroCerebro> {
        Ok(self.controle.cancelamento.clone())
    }

    /// O que [`Self::proximo_ate`] mandaria desta tela, sem chamar o modelo. Se nada pode ir, só
    /// vem o aviso.
    pub async fn previa(self: Arc<Self>, tela: Tela) -> Result<Previa, ErroCerebro> {
        let cancelamento = self.controle.cancelamento.clone();
        let previa = async move {
            let mut dentro = self.dentro.try_lock().map_err(|_| ErroCerebro::Ocupada)?;
            Ok(match dentro.esconder(tela) {
                Ok((tela, aviso)) => Previa {
                    pedido: dentro.pedido.clone(),
                    app: tela.app,
                    janela: tela.janela,
                    elementos: tela.elementos,
                    texto: tela.texto,
                    aviso: aviso.map(Into::into),
                },
                Err(motivo) => Previa {
                    aviso: Some(motivo.into()),
                    ..Previa::default()
                },
            })
        };
        fora_da_tela(&cancelamento, previa).await
    }

    /// No Swift, use `proximo(tela:resposta:)`, que cancela a tarefa se a `Task` for cancelada
    /// durante a chamada. Uma falha do modelo ao planejar não acaba com a tarefa, e chamar de
    /// novo tenta outra vez. Na conferência do fim, ela vira `SemConfirmacao`. Depois de
    /// `Interno`, a tarefa não segue mais.
    pub async fn proximo_ate(
        self: Arc<Self>,
        tela: Tela,
        resposta: Option<RespostaDaPessoa>,
    ) -> Result<Andamento, ErroCerebro> {
        let agora = self.inicio.elapsed();
        let cancelamento = self.controle.cancelamento.clone();
        let proximo = async move {
            let mut dentro = self.dentro.try_lock().map_err(|_| ErroCerebro::Ocupada)?;
            self.controle.liberado.store(0, Ordering::SeqCst);
            if std::mem::replace(&mut dentro.no_meio, true) {
                return Err(ErroCerebro::Interno);
            }
            let tela = dentro.esconder(tela);
            for (citado, identidade) in std::mem::take(&mut *self.citados()) {
                dentro.tarefa.identificar(&citado, identidade);
            }
            let resposta = dentro.traduzir(resposta);
            let aviso = tela.as_ref().ok().and_then(|(_, aviso)| *aviso);
            let agora = match (dentro.fim, tela) {
                (Some(fim), _) => Ok(acabar(fim)),
                (None, Err(motivo)) => {
                    dentro.parou = Some(motivo);
                    let texto = motivo.into();
                    Ok(Agora::Parar { texto })
                }
                (None, Ok((tela, _))) => {
                    match dentro.tarefa.proximo(&tela, agora, resposta).await {
                        Ok(volta) => Ok(dentro.mostrar(volta, &tela, &self.controle).await),
                        Err(falha) => Err(falha),
                    }
                }
            };
            dentro.no_meio = false;
            let agora = agora?;
            let faltam = dentro.tarefa.passos().cloned().map(Into::into).collect();
            let provados = dentro.tarefa.provados().len() as u32;
            Ok(Andamento {
                agora,
                faltam,
                provados,
                aviso: aviso.map(Into::into),
            })
        };
        fora_da_tela(&cancelamento, proximo).await
    }
}

impl TarefaEmAndamento {
    fn citados(&self) -> MutexGuard<'_, Vec<(String, Option<String>)>> {
        self.citados.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl Dentro {
    /// O pedido, só na primeira vez, e a tela. Depois de parar por causa de um segredo, nenhuma
    /// outra tela é lida.
    fn esconder(
        &mut self,
        tela: Tela,
    ) -> Result<(plano::Tela, Option<&'static str>), &'static str> {
        if let Some(planejador) = self.nova.take() {
            let pedido = self.mascara.pedido(&self.pedido);
            self.parou = pedido.is_none().then_some(PEDIDO_COM_SEGREDO);
            self.pedido = pedido.unwrap_or_default();
            self.tarefa = Tarefa::nova(planejador, self.pedido.clone());
        }
        self.parou.map_or(Ok(()), Err)?;
        let somem = self.tarefa.passos().map(|passo| match &passo.efeito {
            Efeito::Some(texto) => Some(texto.clone()),
            Efeito::Janela(_) | Efeito::Aparece(_) => None,
        });
        self.mascara.tela(tela, &somem.collect::<Vec<_>>())
    }

    /// Cada pergunta vale até a próxima leitura da tela.
    fn traduzir(&mut self, resposta: Option<RespostaDaPessoa>) -> Resposta {
        let pergunta = self.pergunta.take();
        let Some((RespostaDaPessoa { pergunta, escolha }, (atual, tipo))) = resposta.zip(pergunta)
        else {
            return Resposta::Nenhuma;
        };
        match (tipo, escolha) {
            _ if pergunta != atual => Resposta::Nenhuma,
            (Pergunta::Confirmar, Escolha::Sim) => Resposta::Sim,
            (Pergunta::Continuar, Escolha::Sim) => Resposta::Continuar,
            (Pergunta::Escolher, Escolha::Opcao { posicao }) => Resposta::Opcao(posicao as usize),
            _ => Resposta::Nenhuma,
        }
    }

    fn perguntar(&mut self, tipo: Pergunta) -> u64 {
        let numero = numero();
        self.pergunta = Some((numero, tipo));
        numero
    }

    async fn mostrar(
        &mut self,
        volta: Volta,
        tela: &plano::Tela,
        controle: &Arc<Controle>,
    ) -> Agora {
        match volta {
            Volta::Agir(passo, _) | Volta::Confirmar(passo, ..) if usa_escondido(&passo) => {
                self.parou = Some(PASSO_COM_SEGREDO);
                Agora::Parar {
                    texto: PASSO_COM_SEGREDO.into(),
                }
            }
            Volta::OlharDeNovo => Agora::OlharDeNovo,
            Volta::Esperar => Agora::Esperar,
            Volta::Agir(passo, alvo) => {
                let numero = numero();
                controle.liberado.store(numero, Ordering::SeqCst);
                let controle = controle.clone();
                let liberado = Arc::new(PassoLiberado {
                    numero,
                    acao: passo.acao.clone(),
                    alvo: alvo.clone(),
                    controle,
                });
                let passo = passo.into();
                Agora::Agir {
                    liberado,
                    passo,
                    alvo,
                }
            }
            Volta::Confirmar(passo, alvo, motivo) => Agora::Confirmar {
                pergunta: self.perguntar(Pergunta::Confirmar),
                passo: passo.into(),
                alvo,
                motivo,
            },
            Volta::Perguntar(opcoes) => Agora::Escolher {
                pergunta: self.perguntar(Pergunta::Escolher),
                opcoes,
            },
            Volta::Conferir { assentou } => {
                // Uma tela que ainda muda não prova o fim.
                let tela = assentou.then_some(tela);
                let provados = self.tarefa.provados();
                let fim = self
                    .conferencia
                    .conferir(&self.pedido, provados, tela)
                    .await;
                self.fim = (fim != Fim::Falta).then_some(fim);
                acabar(fim)
            }
            Volta::Parar(motivo) => {
                let texto = motivo.texto();
                match motivo {
                    Motivo::Teto { .. } => Agora::Continuar {
                        pergunta: self.perguntar(Pergunta::Continuar),
                        texto,
                    },
                    _ => Agora::Parar { texto },
                }
            }
        }
    }
}

fn acabar(fim: Fim) -> Agora {
    match fim {
        Fim::Concluida(_) => Agora::Concluido,
        // A tarefa segue, com outro plano.
        Fim::Falta => Agora::OlharDeNovo,
        Fim::SemConfirmacao(falha) => Agora::SemConfirmacao {
            motivo: falha.map(|falha| falha.to_string()),
        },
    }
}

/// Se o passo escreveria ou abriria um texto que foi escondido. O original não volta: as regras
/// de risco não o viram.
fn usa_escondido(passo: &Passo) -> bool {
    match &passo.acao {
        Acao::Abrir(texto) | Acao::Escrever { texto, .. } => tem_marca(texto),
        Acao::Clicar(_) | Acao::Apertar(_) | Acao::Rolar(_) => false,
    }
}
