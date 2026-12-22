//! O caminho de cada chamada paga: reserva antes, valor depois.

use std::path::Path;
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use modelo::{Medidor, Papel, Uso};
use rusqlite::Connection;

use crate::livro::{Chamada, Erro, Livro, PASSOS, Pendencia};
use crate::precos::{ModeloConhecido, Precos, TETO};
use crate::resumo::Resumo;
use crate::texto::{aviso, percentual};

/// A porcentagem do limite em que a pessoa é avisada e a em que o modelo mais caro sai.
const AVISO: u128 = 70;
const SEM_O_MAIS_CARO: u128 = 90;

fn chegou(valor: u64, porcentagem: u128, limite: u64) -> bool {
    u128::from(valor) * 100 >= u128::from(limite) * porcentagem
}

/// Diz o dia de hoje no horário do computador, como 2026-12-22.
pub(crate) type Relogio = Box<dyn Fn(&Connection) -> rusqlite::Result<String> + Send + Sync>;

pub(crate) fn dia_local(conexao: &Connection) -> rusqlite::Result<String> {
    conexao.query_row("SELECT date('now', 'localtime')", [], |linha| linha.get(0))
}

/// O gasto com IA. As funções esperam o disco: não chame na thread da tela.
pub struct Gasto(pub(crate) Arc<Conta>);

pub(crate) struct Conta {
    livro: Mutex<Livro>,
    precos: Precos,
    hoje: Relogio,
    proximo_passo: AtomicI64,
}

impl Conta {
    pub(crate) fn livro(&self) -> MutexGuard<'_, Livro> {
        self.livro.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl Gasto {
    /// `pasta` é a pasta de dados do app e já existe. `modelos` são todos os que podem ser
    /// usados, e pelo menos um precisa ter preço. Se outra cópia do app estiver aberta,
    /// espera até 1 segundo e devolve erro.
    pub fn abrir(pasta: &Path, modelos: Vec<ModeloConhecido>) -> Result<Self, Erro> {
        Self::abrir_com(pasta, modelos, Box::new(dia_local))
    }

    pub(crate) fn abrir_com(
        pasta: &Path,
        modelos: Vec<ModeloConhecido>,
        hoje: Relogio,
    ) -> Result<Self, Erro> {
        Ok(Self(Arc::new(Conta {
            precos: Precos::novos(modelos).ok_or(Erro::SemPreco)?,
            livro: Mutex::new(Livro::abrir(pasta, PASSOS)?),
            hoje,
            proximo_passo: AtomicI64::new(1),
        })))
    }

    /// `limite` vale para a soma dos provedores. `renovacao` é o dia em que o mês vira. Num
    /// mês que não tem esse dia, ele vira no último.
    pub fn definir_limite(&self, limite: u64, renovacao: u8) -> Result<(), Erro> {
        if !(1..=TETO).contains(&limite) || !(1..=31).contains(&renovacao) {
            return Err(Erro::AjusteInvalido);
        }
        self.0.livro().definir_limite(limite, renovacao)
    }

    /// O aviso de 70%, uma vez por mês e por limite escolhido. Chame no fim de cada tarefa e
    /// mostre o que vier.
    pub fn aviso(&self) -> Result<Option<String>, Erro> {
        let mut livro = self.0.livro();
        let hoje = (self.0.hoje)(&livro.conexao)?;
        let mes = livro.mes(&hoje)?;
        let gasto = mes.resumo.total.mes.total;
        match mes.resumo.limite {
            Some(limite) if !mes.avisado && chegou(gasto, AVISO, limite) => {
                livro.marcar_aviso(&mes.inicio)?;
                Ok(Some(aviso(gasto, limite)))
            }
            _ => Ok(None),
        }
    }

    /// O gasto de hoje e o do mês, que começa na renovação.
    pub fn resumo(&self) -> Result<Resumo, Erro> {
        let mut livro = self.0.livro();
        let hoje = (self.0.hoje)(&livro.conexao)?;
        Ok(livro.mes(&hoje)?.resumo)
    }

    /// Começa um passo da tarefa, se ele couber no limite, e reserva o valor previsto da
    /// primeira chamada. Depois disso o passo vai até o fim: o limite só é conferido de novo
    /// no passo seguinte. Antes de cada uma das outras chamadas, use [`Passo::mais_uma`].
    pub fn comecar_passo(&self, papel: Papel, modelo: &str) -> Result<Passo, Erro> {
        let dia = (self.0.hoje)(&self.0.livro().conexao)?;
        let passo = Passo(Arc::new(Aberto {
            conta: self.0.clone(),
            id: self.0.proximo_passo.fetch_add(1, Ordering::Relaxed),
            dia,
        }));
        passo.0.reservar(papel, modelo, true)?;
        Ok(passo)
    }
}

/// Um passo em andamento. Enquanto ele ou um medidor dele existir, vale a reserva do que
/// ainda não foi medido. Solte assim que as chamadas do passo acabarem.
pub struct Passo(Arc<Aberto>);

struct Aberto {
    conta: Arc<Conta>,
    id: i64,
    /// Todo o gasto do passo entra no dia em que ele começou.
    dia: String,
}

impl Passo {
    /// Reserva mais uma chamada no mesmo passo. Sem reserva própria, a chamada se perde se o
    /// app fechar no meio dela.
    ///
    /// O limite do mês não a impede, mas o modelo mais caro pode ser recusado, e aí um mais
    /// barato termina o passo.
    pub fn mais_uma(&self, papel: Papel, modelo: &str) -> Result<(), Erro> {
        self.0.reservar(papel, modelo, false)
    }

    /// Recebe o uso das chamadas deste passo. Entregue a [`modelo::Modelos::ligar`].
    pub fn medidor(&self) -> Medidor {
        let aberto = self.0.clone();
        Arc::new(move |uso| aberto.medir(&uso))
    }
}

impl Aberto {
    fn chamada(&self, papel: Papel, modelo: &str) -> Chamada {
        Chamada {
            passo: self.id,
            dia: self.dia.clone(),
            provedor: self.conta.precos.provedor(modelo).into(),
            modelo: modelo.into(),
            previsto: self.conta.precos.previsto(papel, modelo),
        }
    }

    fn reservar(&self, papel: Papel, modelo: &str, primeira: bool) -> Result<(), Erro> {
        let chamada = self.chamada(papel, modelo);
        // A trava vai da conferência até a reserva, e as reservas entram na conta: passos ao
        // mesmo tempo não passam juntos do limite.
        let mut livro = self.conta.livro();
        let mes = livro.mes(&self.dia)?;
        let limite = mes.resumo.limite.ok_or(Erro::SemLimite)?;
        let gasto = mes.resumo.total.mes.total;
        let antes = gasto + mes.reservado;
        let depois = antes + chamada.previsto;
        let percentual = percentual(gasto, limite);
        let dispensavel = self.conta.precos.dispensavel(papel, modelo);
        // Com o limite esgotado, trocar de modelo não adianta.
        let esgotado = primeira && antes >= limite;
        if dispensavel && !esgotado && chegou(depois, SEM_O_MAIS_CARO, limite) {
            return Err(Erro::ModeloCaro { percentual });
        }
        if primeira && depois > limite {
            return Err(Erro::LimiteAtingido { percentual, limite });
        }
        livro.reservar(&chamada)
    }

    fn medir(&self, uso: &Uso) {
        let (valor, estimado) = self.conta.precos.valor(uso);
        let chamada = self.chamada(uso.papel, &uso.modelo);
        let medida = Pendencia::Medida(chamada, valor, estimado);
        self.conta.livro().gravar(medida);
    }
}

impl Drop for Aberto {
    fn drop(&mut self) {
        let fim = Pendencia::FimDoPasso(self.id);
        self.conta.livro().gravar(fim);
    }
}
