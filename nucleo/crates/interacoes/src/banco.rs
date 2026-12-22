//! O arquivo SQLite. Só a thread de gravação chega aqui.

use std::fs;
use std::io::ErrorKind;
use std::path::Path;
use std::time::{Duration, SystemTime};

use rusqlite::{Connection, Row, TransactionBehavior, params};

use crate::canal::Erro;
use crate::dados::{Avaliacao, Dados, Id, Interacao, Origem, desde_1970, em_ms};
use crate::mascara::mascarar;

pub(crate) const ARQUIVO: &str = "interacoes.sqlite3";

/// Um passo por versão do esquema. Passo publicado não muda: a mudança é um passo novo.
const PASSOS: &[&str] = &[include_str!("esquema_1.sql")];

/// - `secure_delete` zera o que foi apagado, e `TRUNCATE` esvazia o diário, que guarda a
///   página antiga. No modo exclusivo, o diário padrão ficaria na pasta com o conteúdo.
/// - `EXCLUSIVE` impede uma segunda cópia do app de gravar no mesmo arquivo, com a mesma
///   numeração.
const MODO: &str = "PRAGMA secure_delete = ON;
    PRAGMA locking_mode = EXCLUSIVE;
    PRAGMA journal_mode = TRUNCATE;";

pub(crate) struct Banco {
    pub(crate) conexao: Connection,
}

impl Banco {
    pub(crate) fn abrir(pasta: &Path) -> Result<Self, Erro> {
        let arquivo = pasta.join(ARQUIVO);
        criar_so_para_o_dono(&arquivo)?;
        let mut conexao = Connection::open(arquivo)?;
        conexao.busy_timeout(Duration::from_secs(1))?;
        conexao.execute_batch(MODO)?;
        migrar(&mut conexao, PASSOS)?;
        Ok(Self { conexao })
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

    pub(crate) fn apagar(&self, id: Id) -> Result<bool, Erro> {
        let sql = "DELETE FROM interacoes WHERE id = ?1";
        Ok(self.conexao.execute(sql, [id.0])? > 0)
    }

    pub(crate) fn apagar_tudo(&self) -> Result<(), Erro> {
        self.conexao.execute("DELETE FROM interacoes", [])?;
        Ok(())
    }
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
    let transacao = conexao.transaction_with_behavior(TransactionBehavior::Exclusive)?;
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
