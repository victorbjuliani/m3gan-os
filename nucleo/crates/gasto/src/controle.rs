//! O caminho de cada chamada paga: reserva antes, valor depois.

use std::path::Path;
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use modelo::{Medidor, Papel, Uso};
use rusqlite::Connection;

use crate::livro::{Chamada, Erro, Livro, PASSOS, Pendencia};
use crate::precos::{ModeloConhecido, Precos};
use crate::resumo::Resumo;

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

    /// O gasto de hoje e o do mês, que por enquanto começa no dia 1.
    pub fn resumo(&self) -> Result<Resumo, Erro> {
        let mut livro = self.0.livro();
        let hoje = (self.0.hoje)(&livro.conexao)?;
        let inicio = format!("{}-01", &hoje[..7]);
        livro.resumo(&hoje, &inicio)
    }

    /// Começa um passo da tarefa e reserva o valor previsto da primeira chamada dele. Antes de
    /// cada uma das outras, chame [`Passo::mais_uma`].
    pub fn comecar_passo(&self, papel: Papel, modelo: &str) -> Result<Passo, Erro> {
        let dia = (self.0.hoje)(&self.0.livro().conexao)?;
        let passo = Passo(Arc::new(Aberto {
            conta: self.0.clone(),
            id: self.0.proximo_passo.fetch_add(1, Ordering::Relaxed),
            dia,
        }));
        passo.mais_uma(papel, modelo)?;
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
    pub fn mais_uma(&self, papel: Papel, modelo: &str) -> Result<(), Erro> {
        let chamada = self.0.chamada(papel, modelo);
        self.0.conta.livro().reservar(&chamada)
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
