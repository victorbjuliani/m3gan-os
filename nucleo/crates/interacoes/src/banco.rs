//! O arquivo SQLite. Só a thread de gravação chega aqui.

use std::fs;
use std::io::ErrorKind;
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime};

use rusqlite::{Connection, Params, Row, Transaction, params};

use crate::canal::Erro;
use crate::dados::{
    Ajustes, Avaliacao, Dados, Id, Interacao, Marca, Origem, Total, desde_1970, em_ms,
};
use crate::mascara::mascarar;

pub(crate) const ARQUIVO: &str = "interacoes.sqlite3";

/// Um passo por versão do esquema. Passo publicado não muda: a mudança é um passo novo.
const PASSOS: &[&str] = &[
    include_str!("esquema_1.sql"),
    include_str!("esquema_2.sql"),
    include_str!("esquema_3.sql"),
    include_str!("esquema_4.sql"),
];

/// - `secure_delete` zera o que foi apagado, e `TRUNCATE` esvazia o diário, que guarda a
///   página antiga. No modo exclusivo, o diário padrão ficaria na pasta com o conteúdo.
/// - `EXCLUSIVE` impede uma segunda cópia do app de gravar no mesmo arquivo, com a mesma
///   numeração e sem saber da pausa.
const MODO: &str = "PRAGMA secure_delete = ON;
    PRAGMA locking_mode = EXCLUSIVE;
    PRAGMA journal_mode = TRUNCATE;";

/// Sem os ajustes, ou com um prazo impossível, nada mais seria lido. Voltam a ser os do começo: sem
/// resposta, nada é guardado.
const CONSERTO: &str = "INSERT INTO ajustes (pausado, prazo_em_dias, respondeu)
        SELECT 0, 90, 0 WHERE NOT EXISTS (SELECT 1 FROM ajustes);
    UPDATE ajustes SET prazo_em_dias = 90 WHERE prazo_em_dias NOT BETWEEN 0 AND 65535;";

pub(crate) struct Banco {
    pub(crate) conexao: Connection,
    pub(crate) pausado: bool,
    pub(crate) respondeu: bool,
    /// Muda a cada resposta, pausa ou retomada. O pedido com a marca de outra fica de fora.
    pub(crate) fase: Arc<AtomicU64>,
}

/// Nenhuma fase se repete, nem ao reabrir o registro.
fn nova_fase() -> u64 {
    static FASES: AtomicU64 = AtomicU64::new(0);
    FASES.fetch_add(1, Ordering::SeqCst)
}

impl Banco {
    pub(crate) fn abrir(pasta: &Path) -> Result<Self, Erro> {
        let arquivo = pasta.join(ARQUIVO);
        criar_so_para_o_dono(&arquivo)?;
        let mut conexao = Connection::open(arquivo)?;
        conexao.busy_timeout(Duration::from_secs(1))?;
        conexao.execute_batch(MODO)?;
        migrar(&mut conexao, PASSOS)?;
        conexao.execute_batch(CONSERTO)?;
        let sql = "SELECT pausado, respondeu FROM ajustes";
        let ler = |linha: &Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        let (pausado, respondeu) = conexao.query_row(sql, [], ler)?;
        let mut banco = Self {
            conexao,
            pausado,
            respondeu,
            fase: Arc::new(nova_fase().into()),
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
        marca: Marca,
        id: Id,
        origem: Origem,
        pedido: &str,
        dados: &Dados,
        corrige: Option<Id>,
    ) -> Result<(), Erro> {
        if marca.0 != self.fase.load(Ordering::SeqCst) {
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

    /// Da mais nova para a mais antiga, e quantas não dá para ler.
    pub(crate) fn listar(&self) -> Result<(Vec<Interacao>, u64), Erro> {
        let sql = "SELECT * FROM interacoes ORDER BY id DESC";
        ler_linhas(&self.conexao, sql, [], ler_interacao)
    }

    /// Com quantos não dá para ler.
    pub(crate) fn totais(&self) -> Result<(Vec<Total>, u64), Erro> {
        let sql = "SELECT * FROM totais ORDER BY mes DESC";
        ler_linhas(&self.conexao, sql, [], ler_total)
    }

    pub(crate) fn apagar(&self, id: Id) -> Result<bool, Erro> {
        let sql = "DELETE FROM interacoes WHERE id = ?1";
        Ok(self.conexao.execute(sql, [id.0])? > 0)
    }

    pub(crate) fn guarda(&self) -> bool {
        self.respondeu && !self.pausado
    }

    pub(crate) fn apagar_tudo(&mut self, vistas: Vec<Id>) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        conferir(&transacao, "true", [], vistas)?;
        transacao.execute_batch("DELETE FROM interacoes; DELETE FROM totais;")?;
        Ok(transacao.commit()?)
    }

    /// Uma gravação só: ou a pessoa respondeu e a resposta vale, ou nada mudou.
    pub(crate) fn responder(&mut self, guardar: bool) -> Result<(), Erro> {
        self.mudar_a_pausa(!guardar, true)
    }

    pub(crate) fn pausar(&mut self, pausado: bool) -> Result<(), Erro> {
        self.mudar_a_pausa(pausado, self.respondeu)
    }

    fn mudar_a_pausa(&mut self, pausado: bool, respondeu: bool) -> Result<(), Erro> {
        // Se a gravação falhar, fica valendo a pausa.
        self.pausado = true;
        self.fase.store(nova_fase(), Ordering::SeqCst);
        let sql = "UPDATE ajustes SET pausado = ?1, respondeu = ?2";
        self.conexao.execute(sql, params![pausado, respondeu])?;
        self.pausado = pausado;
        self.respondeu = respondeu;
        Ok(())
    }

    /// Grava o prazo e já o aplica. Se um dos dois falhar, nada muda.
    pub(crate) fn definir_prazo(&mut self, dias: u16, vistas: Vec<Id>) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        transacao.execute("UPDATE ajustes SET prazo_em_dias = ?1", [dias])?;
        let agora = SystemTime::now();
        conferir(&transacao, VENCIDAS, [desde_1970(agora)], vistas)?;
        trocar_por_totais(&transacao, agora)?;
        Ok(transacao.commit()?)
    }

    pub(crate) fn ajustes(&self) -> Result<Ajustes, Erro> {
        let sql = "SELECT prazo_em_dias, pausado FROM ajustes";
        let ler = |linha: &Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        let (prazo_em_dias, pausa_gravada): (u16, bool) = self.conexao.query_row(sql, [], ler)?;
        Ok(Ajustes {
            pausado: self.pausado,
            pausa_so_ate_fechar: self.respondeu && self.pausado && !pausa_gravada,
            respondeu: self.respondeu,
            prazo_em_dias,
        })
    }

    /// Até a pessoa responder, nada vence sozinho. Só o que ela mandar some.
    pub(crate) fn vencer(&mut self) -> Result<(), Erro> {
        if !self.respondeu {
            return Ok(());
        }
        let transacao = self.conexao.transaction()?;
        trocar_por_totais(&transacao, SystemTime::now())?;
        Ok(transacao.commit()?)
    }
}

/// As que já passaram do prazo na hora dada.
const VENCIDAS: &str = "quando <= ?1 - 86400000 * (SELECT prazo_em_dias FROM ajustes)";

/// O que dá para ler e quantas linhas não dão. Uma linha estranha não esconde as outras.
fn ler_linhas<T>(
    conexao: &Connection,
    sql: &str,
    valores: impl Params,
    ler: impl Fn(&Row<'_>) -> Result<T, Erro>,
) -> Result<(Vec<T>, u64), Erro> {
    let mut consulta = conexao.prepare(sql)?;
    let mut linhas = consulta.query(valores)?;
    let (mut lidas, mut ilegiveis) = (Vec::new(), 0);
    while let Some(linha) = linhas.next()? {
        match ler(linha) {
            Ok(lida) => lidas.push(lida),
            Err(_) => ilegiveis += 1,
        }
    }
    Ok((lidas, ilegiveis))
}

/// O número das interações que dá para ler, em ordem.
fn numeros(conexao: &Connection, onde: &str, valores: impl Params) -> Result<Vec<Id>, Erro> {
    let sql = format!("SELECT * FROM interacoes WHERE {onde} ORDER BY id");
    let (lidas, _) = ler_linhas(conexao, &sql, valores, ler_interacao)?;
    Ok(lidas.into_iter().map(|uma| uma.id).collect())
}

/// Falha se o que vai sumir não é o que a pessoa viu. O que não dá para ler ela não vê, e some junto.
fn conferir(
    transacao: &Transaction<'_>,
    onde: &str,
    valores: impl Params,
    mut vistas: Vec<Id>,
) -> Result<(), Erro> {
    let somem = numeros(transacao, onde, valores)?;
    vistas.sort_unstable();
    (somem == vistas).then_some(()).ok_or(Erro::Mudou)
}

/// Troca as interações vencidas pelos totais do mês. A que não dá para ler some sem entrar na soma.
fn trocar_por_totais(transacao: &Transaction<'_>, agora: SystemTime) -> Result<(), Erro> {
    let agora = [desde_1970(agora)];
    let somadas = serde_json::to_string(&numeros(transacao, VENCIDAS, agora)?)?;
    // Cada duração entra com até 2^32 ms, cerca de 49 dias: um tempo absurdo estouraria a
    // soma, e nada mais venceria. O total que já existe tem um limite pelo mesmo motivo. Custo
    // desconhecido fica vazio, e não zero.
    let somar = "INSERT INTO totais
         SELECT strftime('%Y-%m', quando / 1000, 'unixepoch', 'localtime'), origem, resultado,
            count(*), sum(passos), sum(min(duracao_em_ms, 1 << 32)),
            sum(custo_em_microdolares), sum(custo_em_microdolares IS NULL)
         FROM interacoes WHERE id IN (SELECT value FROM json_each(?1)) GROUP BY 1, 2, 3
         ON CONFLICT DO UPDATE SET
            quantidade = min(quantidade, 1 << 62) + excluded.quantidade,
            passos = min(passos, 1 << 62) + excluded.passos,
            duracao_em_ms = min(duracao_em_ms, 1 << 62) + excluded.duracao_em_ms,
            custo_em_microdolares = coalesce(
                min(custo_em_microdolares, 1 << 62) + excluded.custo_em_microdolares,
                custo_em_microdolares, excluded.custo_em_microdolares),
            sem_custo = min(sem_custo, 1 << 62) + excluded.sem_custo";
    transacao.execute(somar, [somadas])?;
    transacao.execute(&format!("DELETE FROM interacoes WHERE {VENCIDAS}"), agora)?;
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
    let ms = |coluna| Ok::<_, Erro>(Duration::from_millis(sem_sinal(linha.get(coluna)?)?));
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

fn sem_sinal(numero: i64) -> Result<u64, Erro> {
    let fora_da_faixa = |_| rusqlite::Error::IntegralValueOutOfRange(0, numero);
    Ok(numero.try_into().map_err(fora_da_faixa)?)
}

fn ler_total(linha: &Row<'_>) -> Result<Total, Erro> {
    for coluna in [
        "quantidade",
        "passos",
        "duracao_em_ms",
        "custo_em_microdolares",
        "sem_custo",
    ] {
        sem_sinal(linha.get::<_, Option<_>>(coluna)?.unwrap_or(0))?;
    }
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
