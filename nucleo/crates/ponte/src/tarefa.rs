//! Uma tarefa conduzida pelo Swift: ele lê a tela, e a ponte diz o próximo passo.
//!
//! Nada aqui clica nem abre. A execução em apps de verdade continua proibida até as outras
//! travas da issue 4 entrarem e a issue 114 aprovar um limite para a conferência do fim.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError, Weak};
use std::time::{Duration, Instant};

use interacoes::Resultado;
use plano::{
    Acao, Antigo, AppAberto, Conducao, Condutor, Duvida, Elemento, Escolhida, JaFeita, Motivo,
    Resposta, Rumo,
};
use risco::{Conferencia, Fim, citar};

use crate::cerebro::{Cancelamento, Cerebro, ErroCerebro, RUNTIME, fora_da_tela};
use crate::mascara::{Mascara, sem_marca, tem_marca};
use crate::registro::{Anotacao, Ficha};
use crate::uso::UsoDaChamada;

#[cfg(test)]
mod testes;

#[uniffi::remote(Record)]
pub struct Elemento {
    pub numero: u32,
    /// "botão", "campo", "link".
    pub papel: String,
    /// Num campo, o que está escrito nele.
    pub nome: String,
    /// O que separa dois elementos de mesmo nome, como a linha em que cada um está. Num campo, o
    /// rótulo. No alvo de um passo, o campo vem com os dois trocados.
    pub detalhe: Option<String>,
}

/// O que está no app da frente. Deixe de fora as janelas do M3gan OS que ficam por cima dele: as
/// regras de risco não sabem de que app é cada elemento.
#[derive(Clone, uniffi::Record)]
pub struct Tela {
    pub app: String,
    /// A do app da frente, como `com.apple.iCal`. Vazia (`nil`) se não se sabe. Sem ela, nada que
    /// peça o sim é feito, e a tarefa para na terceira tentativa.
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

/// O app que o macOS abriria para o que uma ação cita.
#[uniffi::remote(Record)]
pub struct AppAberto {
    pub identidade: String,
    /// Os nomes dele em cada idioma, como "Calendário" e "Calendar".
    pub nomes: Vec<String>,
}

/// Uma ação para mostrar à pessoa. Só um [`PassoLiberado`] pode ser executado.
#[derive(uniffi::Record)]
pub struct PassoMostrado {
    pub intencao: String,
    pub acao: Acao,
    /// O elemento em que a ação mexe.
    pub alvo: Option<Elemento>,
}

/// O que fazer agora e o que já foi feito.
#[derive(uniffi::Record)]
pub struct Andamento {
    pub agora: Agora,
    /// As ações feitas, em ordem, para mostrar. Nenhuma prova que a tarefa terminou.
    pub feitos: Vec<String>,
    /// O app ou o endereço que a próxima ação abre. Diga de quem ele é com
    /// [`TarefaEmAndamento::identificar`] antes da próxima leitura. Sem isso, a pessoa pode ter
    /// de confirmar um app que ela disse em outro idioma.
    pub citado: Option<String>,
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
        passo: PassoMostrado,
    },
    /// Mostre à pessoa o passo e os motivos do sim, um por linha. Vem pelo menos um. O sim ainda
    /// não libera o passo.
    Confirmar {
        pergunta: u64,
        passo: PassoMostrado,
        motivos: Vec<String>,
    },
    /// A tarefa chegou a um teto. O texto pergunta à pessoa se ela continua.
    Continuar { pergunta: u64, texto: String },
    /// A conferência achou prova de cada parte da tarefa. É o fim dela.
    Concluido,
    /// O modelo diz que acabou, e não dá para saber se a tarefa terminou. Também é o fim dela. O motivo
    /// só vem se foi uma falha que impediu a conferência.
    SemConfirmacao { motivo: Option<String> },
    /// A tarefa parou. O texto diz à pessoa por quê.
    Parar { texto: String },
}

/// Por que a ação pede o sim, na ordem em que a pessoa deve ler. O que veio da tela vai entre aspas.
fn motivos(proxima: &Escolhida, duvida: Duvida) -> Vec<String> {
    let feita = duvida.ja_feita.map(|JaFeita { intencao, mostrou }| {
        let depois = match mostrou.trim() {
            "" => String::new(),
            texto => format!(" Depois, a tela mostrou {}.", citar(texto)),
        };
        let feita = o_que_e(proxima, &intencao);
        format!("Já fiz isto uma vez: {feita}.{depois} Faço de novo?")
    });
    let parada = duvida.sem_efeito.map(|ultima| {
        let proxima = o_que_e(proxima, &proxima.intencao);
        format!("{} e não vi mudança. Posso {proxima}?", o_que_fiz(&ultima))
    });
    let motivos = [duvida.risco, feita, parada].into_iter().flatten();
    motivos.map(|texto| sem_marca(&texto)).collect()
}

fn nome(escolhida: &Escolhida) -> Option<&str> {
    let nome = escolhida.alvo.as_ref().map(|(_, alvo)| alvo.nome.trim());
    nome.filter(|nome| !nome.is_empty())
}

/// A ação pela intenção. Ao escrever, só o campo: a intenção pode repetir o texto, que pode ser uma
/// senha.
fn o_que_e(escolhida: &Escolhida, intencao: &str) -> String {
    match (&escolhida.acao, nome(escolhida)) {
        (Acao::Escrever { .. }, Some(nome)) => format!("escrever em {}", citar(nome)),
        (Acao::Escrever { .. }, None) => "escrever num campo sem nome".into(),
        _ => no_meio_da_frase(intencao),
    }
}

fn o_que_fiz(ultima: &Escolhida) -> String {
    match (&ultima.acao, nome(ultima)) {
        (Acao::Clicar(_), Some(nome)) => format!("Cliquei em {}", citar(nome)),
        (Acao::Clicar(_), None) => "Cliquei num item sem nome".into(),
        (Acao::Escrever { .. }, Some(nome)) => format!("Escrevi em {}", citar(nome)),
        (Acao::Escrever { .. }, None) => "Escrevi num campo sem nome".into(),
        (Acao::Abrir(citado), _) => format!("Abri {}", citar(citado)),
        (Acao::Apertar(teclas), _) if teclas.len() > 1 => "Apertei um atalho".into(),
        (Acao::Apertar(_), _) => "Apertei uma tecla".into(),
        (Acao::Rolar(_), _) => "Rolei a tela".into(),
    }
}

/// A intenção que o modelo escreveu, sem a maiúscula do começo e a pontuação do fim.
fn no_meio_da_frase(intencao: &str) -> String {
    let citada = citar(intencao.trim().trim_end_matches(['.', '?', '!']));
    let mut letras = citada.trim_matches(['“', '”']).chars();
    let comeco = letras.next().into_iter().flat_map(char::to_lowercase);
    comeco.chain(letras).collect()
}

impl From<Escolhida> for PassoMostrado {
    fn from(escolhida: Escolhida) -> Self {
        Self {
            intencao: sem_marca(&escolhida.intencao),
            acao: escolhida.acao,
            alvo: escolhida.alvo.map(|(_, alvo)| alvo),
        }
    }
}

/// O único passo que pode ser executado. Só a ponte cria um, e ele vale uma vez, até a próxima
/// leitura da tela, o cancelamento ou a tarefa ser solta. Quem executa recebe este tipo, e nunca
/// uma [`Execucao`], que qualquer código pode montar.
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
        // Quem cancela espera isto, e o registro conta o passo que saiu.
        let _em_chamada = self.controle.em_chamada();
        let liberado = &self.controle.liberado;
        let vale = liberado.compare_exchange(self.numero, 0, Ordering::SeqCst, Ordering::SeqCst);
        if self.controle.cancelamento.cancelado()? {
            return Err(ErroCerebro::Cancelado);
        }
        vale.map_err(|_| ErroCerebro::PassoVencido)?;
        self.controle.ficha.agiu();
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
    /// Se há uma [`Chamada`]. Quem cancela no meio dela deixa o registro para ela, que ainda vai
    /// contar o próprio uso.
    em_chamada: Mutex<bool>,
    ficha: Ficha,
    /// Para apagar o que ela guardou quando é cancelada.
    tarefa: OnceLock<Weak<TarefaEmAndamento>>,
}

impl Controle {
    fn novo(ficha: Ficha) -> Arc<Self> {
        Arc::new_cyclic(|este: &Weak<Self>| {
            let este = este.clone();
            Self {
                cancelamento: Cancelamento::com(move || {
                    let Some(este) = este.upgrade() else { return };
                    let em_chamada = este.em_chamada();
                    if *em_chamada {
                        este.ficha.vai_acabar();
                    } else {
                        este.ficha.acabar(Resultado::Parado);
                        let tarefa = este.tarefa.get().and_then(Weak::upgrade);
                        if let (Some(tarefa), Ok(runtime)) = (tarefa, RUNTIME.as_ref()) {
                            // Uma prévia pode estar no meio, e a leitura que acabou, sendo solta.
                            runtime.spawn(async move { tarefa.dentro.lock().await.esquecer() });
                        }
                    }
                }),
                liberado: AtomicU64::new(0),
                em_chamada: Mutex::new(false),
                ficha,
                tarefa: OnceLock::new(),
            }
        })
    }

    fn em_chamada(&self) -> MutexGuard<'_, bool> {
        let em_chamada = self.em_chamada.lock();
        em_chamada.unwrap_or_else(PoisonError::into_inner)
    }

    fn entrar<'a>(&'a self, dentro: tokio::sync::MutexGuard<'a, Dentro>) -> Chamada<'a> {
        *self.em_chamada() = true;
        let controle = self;
        Chamada { dentro, controle }
    }
}

/// Uma leitura da tela em andamento. É solta depois do pedido ao modelo, com o uso dele já contado,
/// e é aqui que a tarefa que acabou ou foi cancelada entra no registro.
struct Chamada<'a> {
    dentro: tokio::sync::MutexGuard<'a, Dentro>,
    controle: &'a Controle,
}

impl Drop for Chamada<'_> {
    fn drop(&mut self) {
        let ficha = &self.controle.ficha;
        let mut em_chamada = self.controle.em_chamada();
        *em_chamada = false;
        if let Some(resultado) = self.dentro.acabou {
            ficha.acabar(resultado);
        } else if self.controle.cancelamento.cancelado() == Ok(true) {
            ficha.acabar(Resultado::Parado);
        } else if std::thread::panicking() {
            ficha.acabar(Resultado::Travou);
        } else {
            return;
        }
        self.dentro.esquecer();
    }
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
    /// Os apps que chegaram desde a última leitura.
    citados: Mutex<Vec<(String, Option<AppAberto>)>>,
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
    nova: Option<Arc<Condutor>>,
    mascara: Mascara,
    /// O que dizer à pessoa, se a tarefa parou. Ela não segue mais.
    parou: Option<String>,
    pedido: String,
    tarefa: Conducao,
    conferencia: Conferencia,
    /// A pergunta que está na tela e o que o sim a ela quer dizer.
    pergunta: Option<(u64, Pergunta)>,
    /// A leitura da pergunta aberta, como ela veio, e a hora dela. Não sai daqui.
    vista: Option<(plano::Tela, Duration)>,
    /// O que a conferência disse, se a tarefa acabou.
    fim: Option<Fim>,
    /// Como a tarefa entra no registro, se acabou ou parou.
    acabou: Option<Resultado>,
    /// Se a última leitura deu erro. Largada assim, a tarefa travou.
    falhou: bool,
    /// Ligado durante cada chamada. Se já estava, um pânico deixou a tarefa pela metade.
    no_meio: bool,
}

#[derive(Clone, Copy)]
enum Pergunta {
    Confirmar,
    Continuar,
}

#[uniffi::export]
impl Cerebro {
    /// `pedido` é a fala da pessoa, e nunca um texto lido na tela. O que não pode ir ao modelo é
    /// escondido antes, e o nome de um elemento pode voltar como "[oculto1]". Quem mostra ou
    /// executa acha o elemento pelo número dele, para a pessoa ver o nome de verdade.
    ///
    /// Com `anotacao`, a tarefa entra no registro uma vez, quando acaba, para ou é cancelada. A que
    /// ficou no meio entra quando este objeto é solto.
    #[uniffi::method(default(anotacao = None))]
    pub fn nova_tarefa(
        &self,
        pedido: String,
        anotacao: Option<Arc<Anotacao>>,
    ) -> Result<Arc<TarefaEmAndamento>, ErroCerebro> {
        let ficha = Ficha::nova(anotacao, pedido.clone());
        let condutor = Arc::new(self.condutor(ficha.usos.medidor(false))?);
        let tarefa = Arc::new(TarefaEmAndamento {
            dentro: tokio::sync::Mutex::new(Dentro {
                mascara: Mascara::default(),
                parou: None,
                tarefa: Conducao::nova(condutor.clone(), String::new()),
                nova: Some(condutor),
                pedido,
                conferencia: self.conferencia(ficha.usos.medidor(true))?,
                pergunta: None,
                vista: None,
                fim: None,
                acabou: None,
                falhou: false,
                no_meio: false,
            }),
            citados: Mutex::default(),
            controle: Controle::novo(ficha),
            inicio: Instant::now(),
        });
        let _ = tarefa.controle.tarefa.set(Arc::downgrade(&tarefa));
        Ok(tarefa)
    }
}

#[uniffi::export]
impl TarefaEmAndamento {
    /// Diz qual app o macOS abriria para o [`Andamento::citado`]. Sem saber, passe `nil`: vale só o
    /// nome igual.
    pub fn identificar(&self, citado: String, app: Option<AppAberto>) -> Result<(), ErroCerebro> {
        self.citados().push((citado, app));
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
        Ok(self.controle.ficha.usos.todos())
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
                    aviso: Some(motivo),
                    ..Previa::default()
                },
            })
        };
        fora_da_tela(&cancelamento, previa).await
    }

    /// No Swift, use `proximo(tela:sim:)`, que cancela a tarefa se a `Task` for cancelada
    /// durante a chamada. `sim` é o número da pergunta que a pessoa aprovou. Se ela já saiu da
    /// tela, ele é descartado. Se a pessoa disse não, cancele a tarefa. Enquanto ela pensa, não
    /// chame: se a tela mudar, a pergunta se perde, e na terceira vez a tarefa para.
    ///
    /// Uma falha do modelo ao decidir não acaba com a tarefa, e chamar de
    /// novo tenta outra vez. Na conferência do fim, ela vira `SemConfirmacao`. Depois de
    /// `Interno`, a tarefa não segue mais.
    pub async fn proximo_ate(
        self: Arc<Self>,
        tela: Tela,
        sim: Option<u64>,
    ) -> Result<Andamento, ErroCerebro> {
        let lida = self.inicio.elapsed();
        let cancelamento = self.controle.cancelamento.clone();
        let proximo = async move {
            let livre = self.dentro.try_lock().map_err(|_| ErroCerebro::Ocupada)?;
            let mut chamada = self.controle.entrar(livre);
            let dentro = &mut *chamada.dentro;
            self.controle.liberado.store(0, Ordering::SeqCst);
            if std::mem::replace(&mut dentro.no_meio, true) {
                return Err(ErroCerebro::Interno);
            }
            // A mesma comparação de uma tela à vista. A escondida não diz se só a hora mudou.
            let crua = como_veio(&tela);
            if let Some((vista, hora)) = dentro.vista.take() {
                let passou = lida.saturating_sub(hora);
                dentro.tarefa.conferir_a_pergunta(&vista, &crua, passou);
                dentro.vista = Some((vista, hora));
            }
            let tela = dentro.esconder(tela);
            // Só aqui, porque a máscara leva tempo. Sobra o instante entre conferir e o pedido sair.
            if self.controle.cancelamento.cancelado()? {
                return Err(ErroCerebro::Cancelado);
            }
            for (citado, app) in std::mem::take(&mut *self.citados()) {
                dentro.tarefa.identificar(&citado, app);
            }
            let resposta = dentro.traduzir(sim);
            let aviso = tela.as_ref().ok().and_then(|(_, aviso)| *aviso);
            let agora = match (dentro.fim, tela) {
                (Some(fim), _) => Ok(acabar(fim)),
                (None, Err(motivo)) => {
                    dentro.acabou.get_or_insert(Resultado::Recusado);
                    dentro.parou = Some(motivo.clone());
                    Ok(Agora::Parar { texto: motivo })
                }
                (None, Ok((mut tela, _))) => {
                    let identidade = tela.identidade.as_deref();
                    self.controle.ficha.passou_por(identidade);
                    rotulo_no_nome(&mut tela.elementos);
                    let mut rever = |antigo: Antigo| dentro.mascara.rever(antigo);
                    let rumo = dentro.tarefa.proximo(&tela, lida, resposta, &mut rever);
                    match rumo.await {
                        Ok(rumo) => Ok(dentro.mostrar(rumo, &tela, &self.controle).await),
                        Err(falha) => Err(falha),
                    }
                }
            };
            dentro.no_meio = false;
            dentro.vista = match &agora {
                Ok(Agora::Confirmar { .. }) => dentro.vista.take().or(Some((crua, lida))),
                _ => None,
            };
            dentro.falhou = agora.is_err();
            let agora = agora?;
            let feitos = dentro.tarefa.historia().iter();
            Ok(Andamento {
                agora,
                feitos: feitos.map(|feito| sem_marca(feito)).collect(),
                citado: dentro.tarefa.citado().map(Into::into),
                aviso: aviso.map(Into::into),
            })
        };
        fora_da_tela(&cancelamento, proximo).await
    }
}

impl Drop for TarefaEmAndamento {
    fn drop(&mut self) {
        let dentro = self.dentro.get_mut();
        let resultado = match () {
            _ if dentro.parou.is_some() => Resultado::Recusado,
            _ if dentro.falhou => Resultado::Travou,
            _ => Resultado::Parado,
        };
        // O passo que ainda não saiu deixa de valer, porque não entraria no registro.
        let _em_chamada = self.controle.em_chamada();
        self.controle.liberado.store(0, Ordering::SeqCst);
        self.controle.ficha.acabar(resultado);
    }
}

impl TarefaEmAndamento {
    fn citados(&self) -> MutexGuard<'_, Vec<(String, Option<AppAberto>)>> {
        self.citados.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl Dentro {
    /// O pedido, só na primeira vez, e a tela. Depois de parar, nenhuma outra tela é lida.
    fn esconder(&mut self, tela: Tela) -> Result<(plano::Tela, Option<&'static str>), String> {
        if let Some(condutor) = self.nova.take() {
            let pedido = self.mascara.pedido(&self.pedido);
            self.parou = pedido.is_none().then(|| PEDIDO_COM_SEGREDO.into());
            self.pedido = pedido.unwrap_or_default();
            self.tarefa = Conducao::nova(condutor, self.pedido.clone());
        }
        self.parou.clone().map_or(Ok(()), Err)?;
        let tela = self.mascara.tela(tela);
        if let Ok((tela, _)) = &tela {
            self.tarefa
                .identificar_a_leitura(self.mascara.esta.clone(), &tela.janela);
        }
        if self.acabou.is_some() {
            self.esquecer();
        }
        tela.map_err(Into::into)
    }

    /// O texto das telas e os resumos do que foi escondido só vivem enquanto a tarefa dura.
    fn esquecer(&mut self) {
        self.tarefa.esquecer();
        self.mascara = Mascara::default();
        self.vista = None;
    }

    /// Cada pergunta vale até a próxima leitura da tela.
    fn traduzir(&mut self, sim: Option<u64>) -> Resposta {
        match self.pergunta.take() {
            Some((atual, Pergunta::Confirmar)) if sim == Some(atual) => Resposta::Sim,
            Some((atual, Pergunta::Continuar)) if sim == Some(atual) => Resposta::Continuar,
            _ => Resposta::Nenhuma,
        }
    }

    fn perguntar(&mut self, tipo: Pergunta) -> u64 {
        let numero = numero();
        self.pergunta = Some((numero, tipo));
        numero
    }

    async fn mostrar(&mut self, rumo: Rumo, tela: &plano::Tela, controle: &Arc<Controle>) -> Agora {
        match rumo {
            Rumo::Agir(passo) | Rumo::Confirmar(passo, _) if usa_escondido(&passo.acao) => {
                self.parou = Some(PASSO_COM_SEGREDO.into());
                self.acabou = Some(Resultado::Recusado);
                let texto = PASSO_COM_SEGREDO.into();
                Agora::Parar { texto }
            }
            Rumo::OlharDeNovo => Agora::OlharDeNovo,
            Rumo::Esperar => Agora::Esperar,
            Rumo::Agir(passo) => {
                let numero = numero();
                controle.liberado.store(numero, Ordering::SeqCst);
                let controle = controle.clone();
                let passo = PassoMostrado::from(passo);
                let liberado = Arc::new(PassoLiberado {
                    numero,
                    acao: passo.acao.clone(),
                    alvo: passo.alvo.clone(),
                    controle,
                });
                Agora::Agir { liberado, passo }
            }
            Rumo::Confirmar(passo, duvida) => Agora::Confirmar {
                pergunta: self.perguntar(Pergunta::Confirmar),
                motivos: motivos(&passo, duvida),
                passo: passo.into(),
            },
            Rumo::Conferir { assentou } => {
                // Uma tela que ainda muda não prova o fim.
                let tela = assentou.then_some(tela);
                let mut rever = |antigo: Antigo| self.mascara.rever(antigo);
                let provados = &self.tarefa.provados(&mut rever);
                let fim = self
                    .conferencia
                    .conferir(&self.pedido, provados, tela)
                    .await;
                self.fim = (fim != Fim::Falta).then_some(fim);
                self.acabou = match fim {
                    Fim::Concluida(_) => Some(Resultado::Concluido),
                    Fim::SemConfirmacao(_) => Some(Resultado::SemConfirmacao),
                    Fim::Falta => None,
                };
                acabar(fim)
            }
            Rumo::Parar(motivo) => {
                let texto = sem_marca(&motivo.texto());
                self.acabou = match motivo {
                    // Espera a pessoa dizer se continua.
                    Motivo::Teto { .. } => None,
                    Motivo::Recusado(_) => Some(Resultado::Recusado),
                    // A ação foi feita, e a tela não mostrou o que ela fez.
                    Motivo::SemResposta(_) => Some(Resultado::SemConfirmacao),
                    _ => Some(Resultado::Travou),
                };
                match motivo {
                    Motivo::Teto { .. } => Agora::Continuar {
                        pergunta: self.perguntar(Pergunta::Continuar),
                        texto,
                    },
                    _ => {
                        self.parou = Some(texto.clone());
                        Agora::Parar { texto }
                    }
                }
            }
        }
    }
}

/// Quem conduz a tarefa espera o rótulo do campo no nome dele, que não muda quando se escreve.
fn rotulo_no_nome(elementos: &mut [Elemento]) {
    for um in elementos.iter_mut().filter(|um| um.papel == "campo") {
        let rotulo = um.detalhe.take().unwrap_or_default();
        let escrito = std::mem::replace(&mut um.nome, rotulo);
        um.detalhe = (!escrito.is_empty()).then_some(escrito);
    }
}

fn acabar(fim: Fim) -> Agora {
    match fim {
        Fim::Concluida(_) => Agora::Concluido,
        // A tarefa segue, com outra decisão.
        Fim::Falta => Agora::OlharDeNovo,
        Fim::SemConfirmacao(falha) => Agora::SemConfirmacao {
            motivo: falha.map(|falha| falha.to_string()),
        },
    }
}

/// A leitura inteira, com cada mensagem e os itens dela no texto, para comparar com outra.
fn como_veio(tela: &Tela) -> plano::Tela {
    let mut texto = tela.texto.clone();
    for uma in &tela.mensagens {
        texto += &format!("\n{:?} {}", uma.elementos, uma.texto);
    }
    plano::Tela {
        app: tela.app.clone(),
        identidade: tela.identidade.clone(),
        janela: tela.janela.clone(),
        elementos: tela.elementos.clone(),
        texto,
        incompleta: tela.incompleta,
    }
}

/// Se o passo escreveria ou abriria um texto que foi escondido. O original não volta: as regras
/// de risco não o viram.
fn usa_escondido(acao: &Acao) -> bool {
    match acao {
        Acao::Abrir(texto) | Acao::Escrever { texto, .. } => tem_marca(texto),
        Acao::Clicar(_) | Acao::Apertar(_) | Acao::Rolar(_) => false,
    }
}
