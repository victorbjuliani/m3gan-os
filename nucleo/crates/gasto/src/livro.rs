//! O arquivo SQLite com o gasto de cada dia e as chamadas em andamento.

use std::path::Path;
use std::time::Duration;

use rusqlite::{Connection, TransactionBehavior, params};

use crate::precos::TETO;
use crate::resumo::Resumo;

/// Por que o gasto não foi registrado, com o texto que a pessoa lê.
#[derive(Debug, thiserror::Error)]
pub enum Erro {
    #[error("Não sei o preço de nenhum modelo de IA. Sem isso, não consigo controlar o gasto.")]
    SemPreco,
    #[error("O registro de gasto foi criado por uma versão mais nova do app. Atualize o app.")]
    VersaoMaisNova,
    #[error("Não consegui abrir o registro de gasto: {0}")]
    Arquivo(#[from] std::io::Error),
    #[error("Não consegui ler ou gravar o gasto: {0}")]
    Banco(#[from] rusqlite::Error),
}

pub(crate) const ARQUIVO: &str = "gasto.sqlite3";

/// Um passo por versão do esquema. Passo publicado não muda: a mudança é um passo novo.
pub(crate) const PASSOS: &[&str] = &[include_str!("esquema_1.sql")];

pub(crate) struct Livro {
    pub(crate) conexao: Connection,
}

/// Uma chamada paga que vai começar ou acabou. Nenhum valor passa do [`TETO`].
pub(crate) struct Chamada<'a> {
    pub(crate) passo: i64,
    pub(crate) dia: &'a str,
    pub(crate) provedor: &'a str,
    pub(crate) modelo: &'a str,
    pub(crate) previsto: u64,
}

impl Livro {
    pub(crate) fn abrir(pasta: &Path, passos: &[&str]) -> Result<Self, Erro> {
        let arquivo = pasta.join(ARQUIVO);
        let mut conexao = Connection::open(&arquivo)?;
        #[cfg(unix)]
        std::fs::set_permissions(
            &arquivo,
            std::os::unix::fs::PermissionsExt::from_mode(0o600),
        )?;
        conexao.busy_timeout(Duration::from_secs(1))?;
        // Uma segunda cópia do app não pode dar por perdidas as reservas desta.
        conexao.execute_batch("PRAGMA locking_mode = EXCLUSIVE")?;
        // Gravar não espera o disco, porque acontece no caminho da resposta. Uma queda do app
        // não perde nada. Uma queda de energia pode perder os últimos instantes.
        conexao.execute_batch("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL")?;

        let transacao = conexao.transaction_with_behavior(TransactionBehavior::Exclusive)?;
        let versao: u32 = transacao.pragma_query_value(None, "user_version", |l| l.get(0))?;
        for passo in passos.get(versao as usize..).ok_or(Erro::VersaoMaisNova)? {
            transacao.execute_batch(passo)?;
        }
        transacao.pragma_update(None, "user_version", passos.len() as u32)?;
        // O app fechou no meio destas chamadas, e o provedor pode ter cobrado.
        let sql = "INSERT INTO gastos SELECT dia, provedor, 1, min(sum(valor), ?1) FROM reservas
            WHERE true GROUP BY dia, provedor
            ON CONFLICT DO UPDATE SET valor = min(valor + excluded.valor, ?1)";
        transacao.execute(sql, [TETO as i64])?;
        transacao.execute("DELETE FROM reservas", [])?;
        transacao.commit()?;
        Ok(Self { conexao })
    }

    /// O gasto de hoje e desde `inicio`. Data à frente, de quando o relógio estava adiantado,
    /// também entra no mês.
    pub(crate) fn resumo(&self, hoje: &str, inicio: &str) -> Result<Resumo, Erro> {
        let sql = "SELECT provedor, dia = ?1, estimado, valor FROM gastos WHERE dia >= ?2";
        let mut consulta = self.conexao.prepare(sql)?;
        let mut linhas = consulta.query([hoje, inicio])?;
        let mut resumo = Resumo::default();
        while let Some(linha) = linhas.next()? {
            let valor: i64 = linha.get(3)?;
            resumo.somar(linha.get(0)?, linha.get(1)?, linha.get(2)?, valor as u64);
        }
        Ok(resumo)
    }

    pub(crate) fn reservar(&self, chamada: &Chamada) -> Result<(), Erro> {
        let sql = "INSERT INTO reservas VALUES (?1, ?2, ?3, ?4, ?5)";
        let (dia, provedor, previsto) = (chamada.dia, chamada.provedor, chamada.previsto as i64);
        let valores = params![chamada.passo, dia, provedor, chamada.modelo, previsto];
        self.conexao.execute(sql, valores)?;
        Ok(())
    }

    /// Troca a reserva da chamada pelo valor dela. Sem reserva, só soma o valor.
    pub(crate) fn lancar(
        &mut self,
        chamada: &Chamada,
        valor: u64,
        estimado: bool,
    ) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        let sql = "DELETE FROM reservas WHERE rowid = (SELECT min(rowid) FROM reservas
            WHERE passo = ?1 AND modelo = ?2 AND valor = ?3)";
        let previsto = chamada.previsto as i64;
        transacao.execute(sql, params![chamada.passo, chamada.modelo, previsto])?;
        let sql = "INSERT INTO gastos VALUES (?1, ?2, ?3, ?4)
            ON CONFLICT DO UPDATE SET valor = min(valor + excluded.valor, ?5)";
        let (valor, teto) = (valor as i64, TETO as i64);
        let valores = params![chamada.dia, chamada.provedor, estimado, valor, teto];
        transacao.execute(sql, valores)?;
        Ok(transacao.commit()?)
    }

    /// Desfaz as reservas do passo que não viraram chamada.
    pub(crate) fn soltar(&self, passo: i64) -> Result<(), Erro> {
        let sql = "DELETE FROM reservas WHERE passo = ?1";
        self.conexao.execute(sql, [passo])?;
        Ok(())
    }
}
