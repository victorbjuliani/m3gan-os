//! O arquivo SQLite. Só a thread de gravação chega aqui.

use std::fs;
use std::io::ErrorKind;
use std::path::Path;
use std::time::{Duration, SystemTime};

use rusqlite::{Connection, Row, Transaction, params};

use crate::canal::Erro;
use crate::dados::{Ajustes, Avaliacao, Dados, Id, Interacao, Origem, Total, desde_1970, em_ms};
use crate::mascara::mascarar;

pub(crate) const ARQUIVO: &str = "interacoes.sqlite3";

/// Um passo por versão do esquema. Passo publicado não muda: a mudança é um passo novo.
const PASSOS: &[&str] = &[
    include_str!("esquema_1.sql"),
    include_str!("esquema_2.sql"),
    include_str!("esquema_3.sql"),
];

/// - `secure_delete` zera o que foi apagado, e `TRUNCATE` esvazia o diário, que guarda a
///   página antiga. No modo exclusivo, o diário padrão ficaria na pasta com o conteúdo.
/// - `EXCLUSIVE` impede uma segunda cópia do app de gravar no mesmo arquivo, com a mesma
///   numeração e sem saber da pausa.
const MODO: &str = "PRAGMA secure_delete = ON;
    PRAGMA locking_mode = EXCLUSIVE;
    PRAGMA journal_mode = TRUNCATE;";

pub(crate) struct Banco {
    pub(crate) conexao: Connection,
    pub(crate) pausado: bool,
    /// Pedido feito antes disto pode ter sido feito em pausa.
    retomado_em: SystemTime,
}

impl Banco {
    pub(crate) fn abrir(pasta: &Path) -> Result<Self, Erro> {
        let arquivo = pasta.join(ARQUIVO);
        criar_so_para_o_dono(&arquivo)?;
        let mut conexao = Connection::open(arquivo)?;
        conexao.busy_timeout(Duration::from_secs(1))?;
        conexao.execute_batch(MODO)?;
        migrar(&mut conexao, PASSOS)?;
        let sql = "SELECT pausado, retomado_em FROM ajustes";
        let ler = |linha: &Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        let (pausado, retomado_em): (bool, i64) = conexao.query_row(sql, [], ler)?;
        let retomado_em = Duration::from_millis(retomado_em.unsigned_abs());
        let mut banco = Self {
            conexao,
            pausado,
            // Se o relógio estava adiantado ao retomar, vale a hora desta abertura.
            retomado_em: (SystemTime::UNIX_EPOCH + retomado_em).min(SystemTime::now()),
        };
        banco.vencer()?;
        Ok(banco)
    }

    /// O primeiro número que nunca foi usado, nem por interação já apagada.
    pub(crate) fn proximo_id(&self) -> Result<i64, Erro> {
        let sql = "SELECT coalesce(max(seq), 0) + 1 FROM sqlite_sequence";
        Ok(self.conexao.query_row(sql, [], |linha| linha.get(0))?)
    }

    pub(crate) fn inserir(
        &self,
        id: Id,
        origem: Origem,
        pedido: &str,
        dados: &Dados,
        corrige: Option<Id>,
    ) -> Result<(), Erro> {
        if dados.quando < self.retomado_em {
            return Ok(());
        }
        // A corrigida pode já ter sido apagada: a correção entra sem a ligação.
        let sql = "INSERT INTO interacoes (id, quando, origem, pedido, apps, passos, resultado,
                duracao_em_ms, custo_em_microdolares, leu_de_fora, corrige)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10,
                (SELECT id FROM interacoes WHERE id = ?11))";
        let valores = params![
            id.0,
            desde_1970(dados.quando),
            origem,
            mascarar(pedido),
            serde_json::to_string(&dados.apps)?,
            dados.passos,
            dados.resultado,
            em_ms(dados.duracao),
            dados.custo_em_microdolares,
            dados.leu_de_fora,
            corrige.map(|id| id.0),
        ];
        self.conexao.execute(sql, valores)?;
        Ok(())
    }

    pub(crate) fn avaliar(&self, id: Id, avaliacao: Avaliacao) -> Result<(), Erro> {
        let sql = "UPDATE interacoes SET avaliacao = ?2 WHERE id = ?1";
        self.conexao.execute(sql, params![id.0, avaliacao])?;
        Ok(())
    }

    pub(crate) fn indicar_trabalho(&self, id: Id, trabalho: &str) -> Result<(), Erro> {
        let sql = "UPDATE interacoes SET trabalho = ?2 WHERE id = ?1";
        self.conexao
            .execute(sql, params![id.0, mascarar(trabalho)])?;
        Ok(())
    }

    /// Da mais nova para a mais antiga.
    pub(crate) fn listar(&self) -> Result<Vec<Interacao>, Erro> {
        let mut consulta = self
            .conexao
            .prepare("SELECT * FROM interacoes ORDER BY id DESC")?;
        consulta.query_and_then([], ler_interacao)?.collect()
    }

    pub(crate) fn totais(&self) -> Result<Vec<Total>, Erro> {
        let mut consulta = self
            .conexao
            .prepare("SELECT * FROM totais ORDER BY mes DESC")?;
        consulta.query_and_then([], ler_total)?.collect()
    }

    pub(crate) fn apagar(&self, id: Id) -> Result<bool, Erro> {
        let sql = "DELETE FROM interacoes WHERE id = ?1";
        Ok(self.conexao.execute(sql, [id.0])? > 0)
    }

    pub(crate) fn apagar_tudo(&mut self) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        transacao.execute_batch("DELETE FROM interacoes; DELETE FROM totais;")?;
        Ok(transacao.commit()?)
    }

    pub(crate) fn pausar(&mut self, pausado: bool) -> Result<(), Erro> {
        // Se a gravação falhar, fica valendo a pausa.
        self.pausado = true;
        let agora = SystemTime::now();
        // O milissegundo que começou conta como pausa.
        let sql = "UPDATE ajustes SET pausado = ?1, retomado_em = ?2 + 1";
        self.conexao
            .execute(sql, params![pausado, desde_1970(agora)])?;
        self.pausado = pausado;
        self.retomado_em = agora;
        Ok(())
    }

    /// Grava o prazo e já o aplica. Se um dos dois falhar, nada muda.
    pub(crate) fn definir_prazo(&mut self, dias: u16) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        transacao.execute("UPDATE ajustes SET prazo_em_dias = ?1", [dias])?;
        trocar_por_totais(&transacao)?;
        Ok(transacao.commit()?)
    }

    pub(crate) fn ajustes(&self) -> Result<Ajustes, Erro> {
        let sql = "SELECT prazo_em_dias FROM ajustes";
        Ok(Ajustes {
            pausado: self.pausado,
            prazo_em_dias: self.conexao.query_row(sql, [], |linha| linha.get(0))?,
        })
    }

    pub(crate) fn vencer(&mut self) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        trocar_por_totais(&transacao)?;
        Ok(transacao.commit()?)
    }
}

/// Troca as interações vencidas pelos totais do mês.
fn trocar_por_totais(transacao: &Transaction<'_>) -> Result<(), Erro> {
    let vencidas = "quando <= ?1 - 86400000 * (SELECT prazo_em_dias FROM ajustes)";
    let agora = [desde_1970(SystemTime::now())];
    // Cada duração entra com até 2^32 ms, cerca de 49 dias: um tempo absurdo estouraria a
    // soma, e nada mais venceria. Custo desconhecido fica vazio, e não zero.
    let somar = format!(
        "INSERT INTO totais
         SELECT strftime('%Y-%m', quando / 1000, 'unixepoch', 'localtime'), origem, resultado,
            count(*), sum(passos), sum(min(duracao_em_ms, 1 << 32)),
            sum(custo_em_microdolares), sum(custo_em_microdolares IS NULL)
         FROM interacoes WHERE {vencidas} GROUP BY 1, 2, 3
         ON CONFLICT DO UPDATE SET
            quantidade = quantidade + excluded.quantidade,
            passos = passos + excluded.passos,
            duracao_em_ms = duracao_em_ms + excluded.duracao_em_ms,
            custo_em_microdolares = coalesce(
                custo_em_microdolares + excluded.custo_em_microdolares,
                custo_em_microdolares, excluded.custo_em_microdolares),
            sem_custo = sem_custo + excluded.sem_custo"
    );
    transacao.execute(&somar, agora)?;
    transacao.execute(&format!("DELETE FROM interacoes WHERE {vencidas}"), agora)?;
    Ok(())
}

/// O arquivo nasce fechado para os outros usuários, antes de o SQLite escrever nele. O
/// diário copia a permissão.
fn criar_so_para_o_dono(arquivo: &Path) -> Result<(), Erro> {
    let mut opcoes = fs::OpenOptions::new();
    opcoes.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut opcoes, 0o600);
    if let Err(erro) = opcoes.open(arquivo) {
        if erro.kind() != ErrorKind::AlreadyExists {
            return Err(erro.into());
        }
        // Reabrir o arquivo aqui soltaria a trava do SQLite. A troca é pelo caminho.
        #[cfg(unix)]
        fs::set_permissions(arquivo, std::os::unix::fs::PermissionsExt::from_mode(0o600))?;
    }
    Ok(())
}

/// Aplica, numa transação só, os passos que faltam. Se um falhar, nada muda.
pub(crate) fn migrar(conexao: &mut Connection, passos: &[&str]) -> Result<(), Erro> {
    let transacao = conexao.transaction()?;
    let versao: u32 = transacao.pragma_query_value(None, "user_version", |l| l.get(0))?;
    let faltam = passos.get(versao as usize..).ok_or(Erro::VersaoMaisNova)?;
    for passo in faltam {
        transacao.execute_batch(passo)?;
    }
    transacao.pragma_update(None, "user_version", passos.len() as u32)?;
    Ok(transacao.commit()?)
}

fn ler_interacao(linha: &Row<'_>) -> Result<Interacao, Erro> {
    let ms = |coluna| {
        linha
            .get(coluna)
            .map(|ms: i64| Duration::from_millis(ms.unsigned_abs()))
    };
    Ok(Interacao {
        id: Id(linha.get("id")?),
        origem: linha.get("origem")?,
        pedido: linha.get("pedido")?,
        dados: Dados {
            quando: SystemTime::UNIX_EPOCH + ms("quando")?,
            apps: serde_json::from_str(&linha.get::<_, String>("apps")?)?,
            passos: linha.get("passos")?,
            resultado: linha.get("resultado")?,
            duracao: ms("duracao_em_ms")?,
            custo_em_microdolares: linha.get("custo_em_microdolares")?,
            leu_de_fora: linha.get("leu_de_fora")?,
        },
        corrige: linha.get::<_, Option<i64>>("corrige")?.map(Id),
        avaliacao: linha.get("avaliacao")?,
        trabalho: linha.get("trabalho")?,
    })
}

fn ler_total(linha: &Row<'_>) -> Result<Total, Erro> {
    Ok(Total {
        mes: linha.get("mes")?,
        origem: linha.get("origem")?,
        resultado: linha.get("resultado")?,
        quantidade: linha.get("quantidade")?,
        passos: linha.get("passos")?,
        duracao_em_ms: linha.get("duracao_em_ms")?,
        custo_em_microdolares: linha.get("custo_em_microdolares")?,
        sem_custo: linha.get("sem_custo")?,
    })
}
