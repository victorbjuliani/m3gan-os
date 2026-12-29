//! O arquivo SQLite. Só a thread de gravação chega aqui.

use std::fs;
use std::io::{self, ErrorKind};
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime};

use rusqlite::backup::{Backup, StepResult};
use rusqlite::config::DbConfig;
use rusqlite::ffi::{SQLITE_CONSTRAINT_NOTNULL as SEM_VALOR, SQLITE_CONSTRAINT_UNIQUE as REPETIDA};
use rusqlite::types::ValueRef;
use rusqlite::{Connection, ErrorCode, Params, Row, Transaction, ffi, params, params_from_iter};

use crate::canal::Erro;
use crate::dados::{
    Ajustes, Avaliacao, Dados, Estrago, Id, Interacao, Marca, Origem, Total, desde_1970, em_ms,
};
use crate::mascara::mascarar;

pub(crate) const ARQUIVO: &str = "interacoes.sqlite3";

/// Um passo por versão do esquema. Passo publicado não muda: a mudança é um passo novo.
pub(crate) const PASSOS: &[&str] = &[
    include_str!("esquema_1.sql"),
    include_str!("esquema_2.sql"),
    include_str!("esquema_3.sql"),
    include_str!("esquema_4.sql"),
    include_str!("esquema_5.sql"),
];

/// - `secure_delete` zera o que foi apagado, e `TRUNCATE` esvazia o diário, que guarda a
///   página antiga. No modo exclusivo, o diário padrão ficaria na pasta com o conteúdo.
/// - `EXCLUSIVE` impede uma segunda cópia do app de gravar no mesmo arquivo, com a mesma
///   numeração e sem saber da pausa.
/// - `temp_store` deixa na memória o que ele guarda enquanto trabalha. Num arquivo, iriam os pedidos, e
///   uma falha ao ler dele passaria por dano no registro.
const MODO: &str = "PRAGMA secure_delete = ON;
    PRAGMA locking_mode = EXCLUSIVE;
    PRAGMA temp_store = MEMORY;
    PRAGMA journal_mode = TRUNCATE;";

pub(crate) struct Banco {
    pub(crate) conexao: Connection,
    pub(crate) pausado: bool,
    pub(crate) respondeu: bool,
    /// Muda a cada resposta, pausa ou retomada. O pedido com a marca de outra fica de fora.
    pub(crate) fase: Arc<AtomicU64>,
    /// Se falso, o arquivo tem um dano que [`refazer`] não resolveu. O prazo não vale nele: poderia
    /// levar outro pedido, ou deixar no arquivo o texto do que venceu.
    pub(crate) inteiro: bool,
}

/// Nenhuma fase se repete, nem ao reabrir o registro.
fn nova_fase() -> u64 {
    static FASES: AtomicU64 = AtomicU64::new(0);
    FASES.fetch_add(1, Ordering::SeqCst)
}

impl Banco {
    pub(crate) fn abrir(pasta: &Path) -> Result<Self, Erro> {
        Self::abrir_relendo(pasta, &ler_por_fora)
    }

    /// O SQLite diz que está danificado o arquivo que o disco não deixou ler. Por isso, antes de sair um
    /// dano, tudo o que ele lê ao abrir é lido por fora, já solto, e o registro é aberto mais uma vez. São
    /// o banco e o diário, com o que uma queda deixou por desfazer. O resto fica na memória.
    pub(crate) fn abrir_relendo(
        pasta: &Path,
        ler: &dyn Fn(&Path) -> io::Result<()>,
    ) -> Result<Self, Erro> {
        match Self::abrir_uma_vez(pasta) {
            Err(erro) if erro.danificado() => {
                for nome in [ARQUIVO.into(), format!("{ARQUIVO}-journal")] {
                    let arquivo = pasta.join(nome);
                    if arquivo.try_exists()? {
                        ler(&arquivo)?;
                    }
                }
                Self::abrir_uma_vez(pasta)
            }
            aberto => aberto,
        }
    }

    fn abrir_uma_vez(pasta: &Path) -> Result<Self, Erro> {
        let arquivo = pasta.join(ARQUIVO);
        criar_so_para_o_dono(&arquivo)?;
        let mut conexao = Connection::open(arquivo)?;
        conexao.busy_timeout(Duration::from_secs(1))?;
        // Antes de tudo, porque um esquema mais novo pode parecer danificado.
        let versao: u32 = conexao.pragma_query_value(None, "user_version", |l| l.get(0))?;
        if versao as usize > PASSOS.len() {
            return Err(Erro::VersaoMaisNova);
        }
        conexao.execute_batch(MODO)?;
        migrar(&mut conexao, PASSOS)?;
        let inteiro = separar(&mut conexao)?;
        // Achada no futuro, ela nunca sairia com o prazo. Se falhar, ela ainda sai com apagar tudo.
        let sql = "UPDATE estranhas SET achada_em = ?1
            WHERE achada_em > ?1 OR typeof(achada_em) <> 'integer'";
        let _ = conexao.execute(sql, [desde_1970(SystemTime::now())]);
        let sql = "SELECT pausado, respondeu FROM ajustes";
        let ler = |linha: &Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        let (pausado, respondeu) = conexao.query_row(sql, [], ler)?;
        Ok(Self {
            conexao,
            pausado,
            respondeu,
            fase: Arc::new(nova_fase().into()),
            inteiro,
        })
    }

    /// Esvazia o arquivo danificado que nem abre. O próximo sim da pessoa vale como o primeiro. Se
    /// ele abrir, ou se a falha for outra, nada muda.
    pub(crate) fn recomecar_fechado(
        pasta: &Path,
        ler: &dyn Fn(&Path) -> io::Result<()>,
    ) -> Result<(), Erro> {
        match Self::abrir_relendo(pasta, ler) {
            Ok(_) => return Err(Erro::Mudou),
            Err(erro) if erro.danificado() => {}
            Err(erro) => return Err(erro),
        }
        let mut banco = Self {
            conexao: Connection::open(pasta.join(ARQUIVO))?,
            pausado: true,
            respondeu: false,
            fase: Arc::new(nova_fase().into()),
            inteiro: false,
        };
        let fica = OQueFica {
            pausado: false,
            respondeu: false,
            prazo_em_dias: PRAZO,
            ultimo_id: 0,
        };
        banco.recomecar(PASSOS, fica)
    }

    /// O primeiro número que nunca foi usado, nem por interação já apagada.
    pub(crate) fn proximo_id(&self) -> Result<i64, Erro> {
        Ok(ultimo_id(&self.conexao)? + 1)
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

    /// Da mais nova para a mais antiga.
    pub(crate) fn listar(&self) -> Result<Vec<Interacao>, Erro> {
        let mut consulta = self
            .conexao
            .prepare("SELECT * FROM interacoes ORDER BY id DESC")?;
        let ler = |linha: &Row<'_>| ler_interacao(linha, i64::MAX);
        consulta.query_and_then([], ler)?.collect()
    }

    pub(crate) fn totais(&self) -> Result<Vec<Total>, Erro> {
        let mut consulta = self
            .conexao
            .prepare("SELECT * FROM totais ORDER BY mes DESC")?;
        let ler = |linha: &Row<'_>| ler_total(linha, i64::MAX);
        consulta.query_and_then([], ler)?.collect()
    }

    /// Quando cada linha que não se lê foi achada. Se nem as datas se leem, vale quantas são.
    pub(crate) fn ilegiveis(&self) -> Result<Vec<SystemTime>, Erro> {
        let agora = SystemTime::now();
        let datas = || -> rusqlite::Result<Vec<SystemTime>> {
            let sql = format!("SELECT {ACHADA} FROM estranhas");
            let ler = |linha: &Row<'_>| {
                let achada: i64 = linha.get(0)?;
                Ok(SystemTime::UNIX_EPOCH + Duration::from_millis(achada.unsigned_abs()))
            };
            let mut consulta = self.conexao.prepare(&sql)?;
            consulta.query_map([desde_1970(agora)], ler)?.collect()
        };
        match datas() {
            Err(erro) if do_arquivo(&erro) => {
                let sql = "SELECT count(*) FROM estranhas";
                let quantas: u32 = self.conexao.query_row(sql, [], |linha| linha.get(0))?;
                Ok(vec![agora; quantas as usize])
            }
            datas => Ok(datas?),
        }
    }

    pub(crate) fn apagar(&self, id: Id) -> Result<bool, Erro> {
        let sql = "DELETE FROM interacoes WHERE id = ?1";
        Ok(self.conexao.execute(sql, [id.0])? > 0)
    }

    pub(crate) fn guarda(&self) -> bool {
        self.respondeu && !self.pausado
    }

    /// Só dá certo se nada sobra nos bytes do arquivo. Apagar as linhas não basta: num arquivo
    /// danificado, uma delas pode ficar fora do alcance do SQLite, com o texto lá dentro.
    pub(crate) fn apagar_tudo(&mut self, vistas: Vec<Id>) -> Result<(), Erro> {
        let fica = self.o_que_fica()?;
        let transacao = self.conexao.transaction()?;
        // O `+` ordena de fato. Num arquivo danificado, a tabela pode vir fora de ordem.
        let somem = "SELECT id FROM interacoes NOT INDEXED ORDER BY +id";
        conferir(&transacao, somem, [], vistas)?;
        let apagar = "DELETE FROM interacoes; DELETE FROM totais; DELETE FROM estranhas;";
        let apagou = transacao
            .execute_batch(apagar)
            .and_then(|()| fica.gravar(&transacao))
            .and_then(|()| transacao.commit());
        use ErrorCode::{DatabaseCorrupt, Unknown};
        match apagou.as_ref().map_err(rusqlite::Error::sqlite_error_code) {
            // `Unknown` é um erro de SQL, como o da tabela que falta.
            Err(Some(DatabaseCorrupt | Unknown)) => return self.recomecar(PASSOS, fica),
            _ => apagou?,
        }
        // O `VACUUM` escreve o arquivo de novo, só com as linhas e as tabelas que ele ainda vê. Por
        // isso, a conferência vem antes: com uma tabela a menos, o registro não abriria mais.
        let refez = self.esta_limpo().and_then(|limpo| {
            if limpo {
                self.conexao.execute_batch("VACUUM")?;
            }
            Ok(limpo)
        });
        match refez {
            Ok(true) => {
                self.inteiro = true;
                Ok(())
            }
            Err(Erro::Banco(erro)) if !do_arquivo(&erro) => Err(erro.into()),
            _ => self.recomecar(PASSOS, fica),
        }
    }

    /// Sem a lista, não há o que conferir nem por que aproveitar o arquivo.
    pub(crate) fn apagar_sem_ver(&mut self) -> Result<(), Erro> {
        if lido(self.listar())?.is_some() {
            return Err(Erro::Mudou);
        }
        self.recomecar(PASSOS, self.o_que_fica()?)
    }

    pub(crate) fn estrago(&self) -> Result<Option<Estrago>, Erro> {
        let (lista, totais) = (lido(self.listar())?, lido(self.totais())?);
        let (ajustes, ilegiveis) = (lido(self.ajustes())?, lido(self.ilegiveis())?);
        if lista.is_some() && totais.is_some() && ajustes.is_some() && ilegiveis.is_some() {
            return Ok(None);
        }
        Ok(Some(Estrago {
            ids: lista.map(|lista| lista.iter().map(|uma| uma.id).collect()),
            tem_totais: totais.is_none_or(|totais| !totais.is_empty()),
            pausado: self.pausado,
            respondeu: self.respondeu,
            prazo_em_dias: ajustes.map(|ajustes| ajustes.prazo_em_dias),
        }))
    }

    pub(crate) fn o_que_fica(&self) -> Result<OQueFica, Erro> {
        Ok(OQueFica {
            pausado: self.pausado,
            respondeu: self.respondeu,
            prazo_em_dias: lido(self.ajustes())?.map_or(PRAZO, |ajustes| ajustes.prazo_em_dias),
            ultimo_id: ultimo_id(&self.conexao)?,
        })
    }

    /// Se o arquivo ficou com o esquema de um novo e só com a linha dos ajustes. Com a tabela fora de
    /// ordem, o SQLite pode pular pedidos ao apagar um por um.
    fn esta_limpo(&self) -> Result<bool, Erro> {
        let sql = "SELECT (SELECT count(*) FROM interacoes NOT INDEXED) = 0
            AND (SELECT count(*) FROM totais NOT INDEXED) = 0
            AND (SELECT count(*) FROM estranhas) = 0
            AND (SELECT count(*) FROM ajustes) = 1";
        Ok(com_o_esquema_de_um_novo(&self.conexao)?
            && self.conexao.query_row(sql, [], |linha| linha.get(0))?)
    }

    /// Esvazia o arquivo inteiro, mesmo danificado, e o começa de novo com o que fica. Se parar no
    /// meio, ele fica sem resposta, e nada entra.
    pub(crate) fn recomecar(&mut self, passos: &[&str], fica: OQueFica) -> Result<(), Erro> {
        let zerar = DbConfig::SQLITE_DBCONFIG_RESET_DATABASE;
        self.conexao.set_db_config(zerar, true)?;
        let zerou = self.conexao.execute_batch("VACUUM");
        self.conexao.set_db_config(zerar, false)?;
        zerou?;
        (self.pausado, self.respondeu) = (true, false);
        migrar(&mut self.conexao, passos)?;
        let transacao = self.conexao.transaction()?;
        fica.gravar(&transacao)?;
        transacao.commit()?;
        (self.pausado, self.respondeu) = (fica.pausado, fica.respondeu);
        self.inteiro = true;
        Ok(())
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
    pub(crate) fn definir_prazo(
        &mut self,
        dias: u16,
        vistas: Vec<Id>,
        ilegiveis: u32,
    ) -> Result<(), Erro> {
        if !self.inteiro {
            return Err(do_sqlite(ffi::SQLITE_CORRUPT));
        }
        let transacao = self.conexao.transaction()?;
        transacao.execute("UPDATE ajustes SET prazo_em_dias = ?1", [dias])?;
        let agora = SystemTime::now();
        // Como em `apagar_tudo`, o `+` ordena de fato.
        let vencidas = format!("SELECT id FROM interacoes WHERE {VENCIDAS} ORDER BY +id");
        conferir(&transacao, &vencidas, [desde_1970(agora)], vistas)?;
        let ilegiveis_vencidas = VENCIDAS.replace("quando", ACHADA);
        let contar = format!("SELECT count(*) = ?2 FROM estranhas WHERE {ilegiveis_vencidas}");
        let valores = params![desde_1970(agora), ilegiveis];
        if !transacao.query_row(&contar, valores, |linha| linha.get(0))? {
            return Err(Erro::Mudou);
        }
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

    /// Até a pessoa responder, nada vence sozinho. Só o que ela mandar some. No arquivo que não está
    /// inteiro, a falha já foi contada ao abrir.
    pub(crate) fn vencer(&mut self) -> Result<(), Erro> {
        if !self.respondeu || !self.inteiro {
            return Ok(());
        }
        let feito = self.trocar_vencidas();
        // A mesma falha não se conta a cada ordem.
        self.inteiro = !matches!(&feito, Err(Erro::Banco(erro)) if do_arquivo(erro));
        feito
    }

    fn trocar_vencidas(&mut self) -> Result<(), Erro> {
        let transacao = self.conexao.transaction()?;
        trocar_por_totais(&transacao, SystemTime::now())?;
        Ok(transacao.commit()?)
    }
}

/// O que apagar tudo mantém: a escolha da pessoa e o último número usado.
#[derive(Clone, Copy)]
pub(crate) struct OQueFica {
    pausado: bool,
    respondeu: bool,
    prazo_em_dias: u16,
    ultimo_id: i64,
}

impl OQueFica {
    /// Grava do zero, porque a página de uma destas tabelas também pode ter ficado com o texto de um
    /// pedido.
    fn gravar(self, transacao: &Transaction<'_>) -> Result<(), rusqlite::Error> {
        transacao.execute_batch("DELETE FROM ajustes; DELETE FROM sqlite_sequence;")?;
        let sql = "INSERT INTO ajustes (pausado, prazo_em_dias, respondeu) VALUES (?1, ?2, ?3)";
        let valores = params![self.pausado, self.prazo_em_dias, self.respondeu];
        transacao.execute(sql, valores)?;
        let sql = "INSERT INTO sqlite_sequence VALUES ('interacoes', ?1)";
        transacao.execute(sql, [self.ultimo_id])?;
        Ok(())
    }
}

/// O que o SQLite não diz: se foi o disco que não deixou ler.
pub(crate) fn ler_por_fora(arquivo: &Path) -> io::Result<()> {
    fs::read(arquivo).map(drop)
}

/// O de quem nunca escolheu, como em `esquema_2.sql`.
const PRAZO: u16 = 90;

/// O maior número já usado. Bem abaixo do `TETO`, para um absurdo não puxar os seguintes para fora
/// dele.
fn ultimo_id(conexao: &Connection) -> rusqlite::Result<i64> {
    let sql = "SELECT CAST(max(
        coalesce((SELECT max(id) FROM interacoes WHERE id < 1 << 52), 0),
        coalesce((SELECT max(seq) FROM sqlite_sequence WHERE seq < 1 << 52), 0)) AS INTEGER)";
    conexao.query_row(sql, [], |linha| linha.get(0))
}

/// Vazio se o arquivo não deixa ler. Uma falha do disco continua sendo erro.
pub(crate) fn lido<T>(leitura: Result<T, Erro>) -> Result<Option<T>, Erro> {
    match leitura {
        Ok(lido) => Ok(Some(lido)),
        Err(Erro::Json(_)) => Ok(None),
        Err(Erro::Banco(erro)) if do_arquivo(&erro) => Ok(None),
        Err(erro) => Err(erro),
    }
}

/// Se a falha vem do que está escrito no arquivo, e não do disco: ele está corrompido, falta uma
/// tabela, uma linha não cabe na dela ou, sem código, um valor não se lê.
pub(crate) fn do_arquivo(erro: &rusqlite::Error) -> bool {
    use ErrorCode::{ConstraintViolation, DatabaseCorrupt, Unknown};
    let codigo = erro.sqlite_error_code();
    matches!(
        codigo,
        None | Some(ConstraintViolation | DatabaseCorrupt | Unknown)
    )
}

/// As que já passaram do prazo na hora dada.
const VENCIDAS: &str = "quando <= ?1 - 86400000 * (SELECT prazo_em_dias FROM ajustes)";

/// Quando a linha que não se lê foi achada, dada a hora em `?1`. Sem uma data que se leia, vale agora:
/// ela não sai antes do prazo nem esconde os pedidos.
const ACHADA: &str = "iif(typeof(achada_em) = 'integer', max(achada_em, 0), ?1)";

/// Falha se o que vai sumir, na ordem dos números, não é o que a pessoa viu.
fn conferir(
    transacao: &Transaction<'_>,
    sql: &str,
    valores: impl Params,
    mut vistas: Vec<Id>,
) -> Result<(), Erro> {
    let mut consulta = transacao.prepare(sql)?;
    let ids = consulta.query_map(valores, |linha| linha.get(0).map(Id))?;
    let somem = ids.collect::<Result<Vec<_>, _>>()?;
    vistas.sort_unstable();
    (somem == vistas).then_some(()).ok_or(Erro::Mudou)
}

/// Troca as interações vencidas pelos totais do mês.
fn trocar_por_totais(transacao: &Transaction<'_>, agora: SystemTime) -> Result<(), Erro> {
    let agora = [desde_1970(agora)];
    let ilegiveis_vencidas = VENCIDAS.replace("quando", ACHADA);
    let algo = format!(
        "SELECT EXISTS (SELECT 1 FROM interacoes WHERE {VENCIDAS})
            OR EXISTS (SELECT 1 FROM estranhas WHERE {ilegiveis_vencidas})"
    );
    if !transacao.query_row(&algo, agora, |linha| linha.get(0))? {
        return Ok(());
    }
    // Num arquivo danificado, o `DELETE` pode levar outra linha junto, ou no lugar da que venceu, e
    // regravar a que a corrige. Só vale se ficou exatamente o que não venceu, e a hora distingue as
    // duas mesmo com o número igual. Não é `Mudou`: perguntar de novo daria no mesmo.
    let linhas = |de: &str| -> rusqlite::Result<Vec<(i64, i64)>> {
        let mut consulta = transacao.prepare(&format!("SELECT {de}"))?;
        let ler = |linha: &Row<'_>| Ok((linha.get(0)?, linha.get(1)?));
        consulta.query_map(agora, ler)?.collect()
    };
    let quando = "quando, id FROM interacoes WHERE ?1 = ?1";
    let achada = format!("{ACHADA}, 0 FROM estranhas WHERE ?1 = ?1");
    let ficam = (
        linhas(&format!("{quando} AND NOT ({VENCIDAS})"))?,
        linhas(&format!("{achada} AND NOT ({ilegiveis_vencidas})"))?,
    );
    // Cada duração entra com até 2^32 ms, cerca de 49 dias: um tempo absurdo estouraria a
    // soma, e nada mais venceria. Custo desconhecido fica vazio, e não zero.
    let somar = format!(
        "INSERT INTO totais
         SELECT strftime('%Y-%m', quando / 1000, 'unixepoch', 'localtime'), origem, resultado,
            count(*), sum(passos), sum(min(duracao_em_ms, 1 << 32)),
            sum(custo_em_microdolares), sum(custo_em_microdolares IS NULL)
         FROM interacoes WHERE {VENCIDAS} GROUP BY 1, 2, 3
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
    transacao.execute(&format!("DELETE FROM interacoes WHERE {VENCIDAS}"), agora)?;
    let apagar = format!("DELETE FROM estranhas WHERE {ilegiveis_vencidas}");
    transacao.execute(&apagar, agora)?;
    if (linhas(quando)?, linhas(&achada)?) != ficam {
        return Err(rusqlite::Error::StatementChangedRows(ficam.0.len()).into());
    }
    Ok(())
}

/// Os maiores números que `separar` deixa ficar. Longe do limite, para a numeração e as somas terem
/// para onde crescer.
const TETO: i64 = 1 << 53;

/// Tira das tabelas o que não dá para ler, para uma linha estragada não esconder as outras nem
/// travar uma ordem. Basta ao abrir: com o app aberto, ninguém mais mexe no arquivo.
///
/// Ajustes estragados não valem como resposta. Voltam aos do começo, e nada entra nem vence até a
/// pessoa responder de novo.
///
/// Devolve se o arquivo está inteiro. O danificado é escrito de novo, só com o que ainda se lê. Se não
/// der, ele fica como está, menos o que não se lê.
pub(crate) fn separar(conexao: &mut Connection) -> Result<bool, Erro> {
    let exame = examinar(conexao);
    if exame.as_ref().is_ok_and(Exame::bom) {
        return Ok(true);
    }
    let ajustes_bons = exame.as_ref().is_ok_and(|exame| exame.ajustes_bons);
    let Err(refeito) = refazer(conexao, ajustes_bons) else {
        return Ok(true);
    };
    match separar_no_lugar(conexao, exame) {
        // Com o disco cheio ou o arquivo preso, ele ainda pode ter conserto. Não é dano.
        Err(_) if !refeito.danificado() => Err(refeito),
        feito => feito.map(|()| false),
    }
}

fn separar_no_lugar(conexao: &mut Connection, exame: Result<Exame, Erro>) -> Result<(), Erro> {
    let exame = exame?;
    // Apagar um pedido regrava as correções dele, e uma correção com o tipo errado recusaria.
    conexao.pragma_update(None, "foreign_keys", false)?;
    let feito = consertar(conexao, &exame);
    conexao.pragma_update(None, "foreign_keys", true)?;
    // Se tudo dá para ler, o registro abre mesmo sem o conserto.
    if !exame.legivel() {
        feito?;
    }
    // Sem a numeração, ele não abre.
    ultimo_id(conexao)?;
    Ok(())
}

struct Exame {
    ajustes_bons: bool,
    /// As linhas que não se leem, em cada tabela.
    estragadas: [(&'static str, Vec<i64>); 2],
    inteiro: bool,
}

impl Exame {
    fn legivel(&self) -> bool {
        self.ajustes_bons && self.estragadas.iter().all(|(_, linhas)| linhas.is_empty())
    }

    fn bom(&self) -> bool {
        self.inteiro && self.legivel()
    }
}

fn examinar(conexao: &Connection) -> Result<Exame, Erro> {
    let ajustes = "SELECT count(*) = 1 AND min(
            typeof(pausado) = 'integer' AND pausado IN (0, 1)
            AND typeof(respondeu) = 'integer' AND respondeu IN (0, 1)
            AND typeof(prazo_em_dias) = 'integer' AND prazo_em_dias BETWEEN 0 AND 65535)
        FROM ajustes";
    let ajustes_bons: bool = conexao.query_row(ajustes, [], |linha| linha.get(0))?;
    let interacao = |linha: &Row<'_>| ler_interacao(linha, TETO).map(drop);
    let total = |linha: &Row<'_>| ler_total(linha, TETO).map(drop);
    let estragadas = [
        ("interacoes", estragadas(conexao, "interacoes", interacao)?),
        ("totais", estragadas(conexao, "totais", total)?),
    ];
    // Um índice estragado esconde uma linha boa, e às vezes a própria conferência falha nele. Uma
    // correção pode citar um pedido que não existe. E ela não olha as páginas livres nem o que há na
    // tabela da numeração: uma cópia da página dos pedidos pode estar ali.
    let inteiro = "SELECT integrity_check = 'ok' AND NOT EXISTS (
            SELECT 1 FROM interacoes WHERE corrige NOT IN (SELECT id FROM interacoes))
            AND NOT EXISTS (SELECT 1 FROM sqlite_sequence WHERE name IS NOT 'interacoes')
            AND (SELECT freelist_count FROM pragma_freelist_count) = 0
            AND ?1 IN (0, (SELECT page_count * page_size FROM pragma_page_count, pragma_page_size))
        FROM pragma_integrity_check(1)";
    // Uma queda antes de cortar o arquivo deixa páginas velhas depois do fim. O novo fica na memória.
    let arquivo = conexao.path().and_then(|onde| fs::metadata(onde).ok());
    let tamanho = arquivo.map_or(0, |arquivo| arquivo.len() as i64);
    let inteiro = conexao.query_row(inteiro, [tamanho], |linha| linha.get(0));
    Ok(Exame {
        ajustes_bons,
        estragadas,
        inteiro: inteiro.unwrap_or(false) && com_o_esquema_de_um_novo(conexao).unwrap_or(false),
    })
}

/// Passa o que se lê para um arquivo novo, na memória, e o grava por cima do danificado de uma vez: se
/// parar no meio, nada muda. O texto fora do alcance da lista fica para trás.
pub(crate) fn refazer(velho: &mut Connection, ajustes_bons: bool) -> Result<(), Erro> {
    let mut novo = Connection::open_in_memory()?;
    migrar(&mut novo, PASSOS)?;
    // Sem o `secure_delete`, a página que se divide guarda restos dos pedidos que saíram dela.
    novo.execute_batch(
        "PRAGMA temp_store = MEMORY; PRAGMA secure_delete = ON; PRAGMA foreign_keys = OFF; BEGIN;",
    )?;
    for tabela in ["interacoes", "totais", "estranhas"] {
        copiar(velho, &novo, tabela)?;
    }
    if ajustes_bons {
        novo.execute("DELETE FROM ajustes", [])?;
        copiar(velho, &novo, "ajustes")?;
    }
    novo.execute("DELETE FROM sqlite_sequence", [])?;
    let sql = "INSERT INTO sqlite_sequence VALUES ('interacoes', ?1)";
    // Sem a numeração, vale o maior número que ainda está na lista.
    let ultimo = ultimo_id(velho).or_else(|_| ultimo_id(&novo))?;
    novo.execute(sql, [ultimo])?;
    novo.execute_batch("COMMIT")?;
    let exame = examinar(&novo)?;
    consertar(&mut novo, &exame)?;
    // Uma página livre faria o arquivo ser refeito a cada abertura.
    novo.execute_batch("VACUUM")?;
    debug_assert!(examinar(&novo).is_ok_and(|exame| exame.bom()));
    match Backup::new(&novo, velho)?.step(-1)? {
        StepResult::Done => Ok(()),
        // Outra conexão o prende.
        _ => Err(do_sqlite(ffi::SQLITE_BUSY)),
    }
}

/// Copia as linhas na ordem das colunas. A que não cabe na tabela nova vai para `estranhas`. Falha se
/// dois pedidos têm o mesmo número, porque não dá para saber de qual ele é.
fn copiar(velho: &Connection, novo: &Connection, tabela: &str) -> Result<(), Erro> {
    let mut tipos = novo.prepare("SELECT type FROM pragma_table_info(?1)")?;
    let tipos = tipos.query_map([tabela], |linha| linha.get(0))?;
    let tipos = tipos.collect::<Result<Vec<String>, _>>()?;
    let mut consulta = velho.prepare(&format!("SELECT * FROM {tabela} NOT INDEXED"))?;
    let colunas = 0..consulta.column_count();
    let lugares: Vec<_> = colunas.clone().map(|n| format!("?{}", n + 1)).collect();
    let (soltos, citados) = (lugares.join(", "), lugares.join(") || ',' || quote("));
    let mut inserir = novo.prepare(&format!("INSERT INTO {tabela} VALUES ({soltos})"))?;
    let agora = desde_1970(SystemTime::now());
    let guardar = format!("INSERT INTO estranhas SELECT {agora}, quote({citados})");
    let mut linhas = consulta.query([])?;
    while let Some(linha) = linhas.next()? {
        let valores = colunas.clone().map(|n| linha.get_ref(n));
        let valores = valores.collect::<Result<Vec<_>, _>>()?;
        // O SQLite aceitaria um número no lugar de um texto, e a pessoa veria um pedido que não fez.
        let do_tipo = |(um, tipo): (&ValueRef<'_>, &String)| {
            *um == ValueRef::Null || um.data_type().to_string().eq_ignore_ascii_case(tipo)
        };
        if valores.iter().zip(&tipos).all(do_tipo) {
            match inserir.execute(params_from_iter(&valores)) {
                Err(rusqlite::Error::SqliteFailure(erro, _))
                    if matches!(erro.extended_code.get(), SEM_VALOR | REPETIDA) => {}
                feito => {
                    feito?;
                    continue;
                }
            }
        }
        // Uma contagem estragada na página inventa linhas sem nada dentro.
        let vazio = |um: &ValueRef<'_>| matches!(um, ValueRef::Null | ValueRef::Integer(0));
        if !valores.iter().all(vazio) {
            novo.execute(&guardar, params_from_iter(&valores))?;
        }
    }
    Ok(())
}

pub(crate) fn do_sqlite(codigo: i32) -> Erro {
    rusqlite::Error::SqliteFailure(ffi::Error::new(codigo), None).into()
}

/// Com o esquema danificado, duas tabelas podem dividir a mesma página, e uma mostra as linhas da outra.
fn com_o_esquema_de_um_novo(conexao: &Connection) -> Result<bool, Erro> {
    let mut novo = Connection::open_in_memory()?;
    migrar(&mut novo, PASSOS)?;
    let esquema = |conexao: &Connection| {
        let sql = "SELECT group_concat(quote(type) || quote(name) || quote(sql) ORDER BY name)
            FROM sqlite_schema";
        conexao.query_row(sql, [], |linha| linha.get::<_, String>(0))
    };
    Ok(esquema(conexao)? == esquema(&novo)?)
}

fn consertar(conexao: &mut Connection, exame: &Exame) -> Result<(), Erro> {
    let transacao = conexao.transaction()?;
    if !exame.ajustes_bons {
        transacao.execute_batch(
            "DELETE FROM ajustes;
             INSERT INTO ajustes (pausado, prazo_em_dias, respondeu) VALUES (0, 90, 0);",
        )?;
    }
    transacao.execute_batch(
        "DROP INDEX IF EXISTS interacoes_corrige; DROP INDEX IF EXISTS totais_chave;",
    )?;
    for (tabela, linhas) in &exame.estragadas {
        let linhas = serde_json::to_string(linhas)?;
        mover(
            &transacao,
            tabela,
            "SELECT value FROM json_each(?1)",
            &linhas,
        )?;
    }
    // Uma letra estragada pode deixar dois totais com a mesma chave. Fica o primeiro.
    let repetidos = "SELECT rowid FROM totais WHERE ?1 = ?1 AND rowid NOT IN (
        SELECT min(rowid) FROM totais GROUP BY mes, origem, resultado)";
    mover(&transacao, "totais", repetidos, "")?;
    transacao.execute_batch(
        "UPDATE interacoes SET corrige = NULL WHERE corrige NOT IN (SELECT id FROM interacoes);
         CREATE INDEX interacoes_corrige ON interacoes (corrige);
         CREATE UNIQUE INDEX totais_chave ON totais (mes, origem, resultado);",
    )?;
    Ok(transacao.commit()?)
}

/// Guarda em `estranhas` as linhas que `quais` devolve e as tira da tabela.
fn mover(transacao: &Transaction<'_>, tabela: &str, quais: &str, valor: &str) -> Result<(), Erro> {
    let sql = "SELECT group_concat('quote(' || name || ')', ' || '','' || ')
        FROM pragma_table_info(?1)";
    let colunas: String = transacao.query_row(sql, [tabela], |linha| linha.get(0))?;
    let onde = format!("FROM {tabela} WHERE rowid IN ({quais})");
    let agora = desde_1970(SystemTime::now());
    let copiar = format!("INSERT INTO estranhas SELECT ?2, {colunas} {onde}");
    transacao.execute(&copiar, params![valor, agora])?;
    transacao.execute(&format!("DELETE {onde}"), [valor])?;
    Ok(())
}

/// Onde estão as linhas que não dá para ler. Percorre a tabela, sem passar por um índice.
fn estragadas(
    conexao: &Connection,
    tabela: &str,
    ler: impl Fn(&Row<'_>) -> Result<(), Erro>,
) -> Result<Vec<i64>, Erro> {
    let sql = format!("SELECT rowid AS linha, * FROM {tabela} NOT INDEXED");
    let mut consulta = conexao.prepare(&sql)?;
    let mut linhas = consulta.query([])?;
    let mut estragadas = Vec::new();
    while let Some(linha) = linhas.next()? {
        if ler(linha).is_err() {
            estragadas.push(linha.get("linha")?);
        }
    }
    Ok(estragadas)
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

/// O último instante do ano 9999, em milissegundos desde 1970.
const FIM: i64 = 253_402_300_799_999;

/// Falha se o número não está na faixa. O app nunca grava um assim.
fn na_faixa(numero: i64, minimo: i64, maximo: i64) -> Result<i64, Erro> {
    let dentro = (minimo..=maximo).contains(&numero);
    let fora = rusqlite::Error::IntegralValueOutOfRange(0, numero);
    dentro.then_some(numero).ok_or(Erro::Banco(fora))
}

/// Apertar uma regra daqui manda pedidos bons para `estranhas` na próxima abertura, sem volta.
fn ler_interacao(linha: &Row<'_>, teto: i64) -> Result<Interacao, Erro> {
    let ms = |coluna, maximo| {
        let ms = na_faixa(linha.get(coluna)?, 0, maximo)?;
        Ok::<_, Erro>(Duration::from_millis(ms.unsigned_abs()))
    };
    Ok(Interacao {
        id: Id(na_faixa(linha.get("id")?, 1, teto)?),
        origem: linha.get("origem")?,
        pedido: linha.get("pedido")?,
        dados: Dados {
            quando: SystemTime::UNIX_EPOCH + ms("quando", FIM)?,
            apps: serde_json::from_str(&linha.get::<_, String>("apps")?)?,
            passos: linha.get("passos")?,
            resultado: linha.get("resultado")?,
            duracao: ms("duracao_em_ms", i64::MAX)?,
            custo_em_microdolares: linha.get("custo_em_microdolares")?,
            leu_de_fora: na_faixa(linha.get("leu_de_fora")?, 0, 1)? == 1,
        },
        corrige: linha.get::<_, Option<i64>>("corrige")?.map(Id),
        avaliacao: linha.get("avaliacao")?,
        trabalho: linha.get("trabalho")?,
    })
}

fn ler_total(linha: &Row<'_>, teto: i64) -> Result<Total, Erro> {
    let mes: String = linha.get("mes")?;
    let formato = |(lugar, letra): (usize, u8)| match lugar {
        4 => letra == b'-',
        _ => letra.is_ascii_digit(),
    };
    let datado = mes.len() == 7 && mes.bytes().enumerate().all(formato);
    if !datado || !("01"..="12").contains(&&mes[5..]) {
        return Err(rusqlite::Error::InvalidQuery.into());
    }
    let soma = |coluna, minimo| na_faixa(linha.get(coluna)?, minimo, teto);
    let talvez = |coluna| {
        let numero: Option<i64> = linha.get(coluna)?;
        numero.map(|numero| na_faixa(numero, 0, teto)).transpose()
    };
    Ok(Total {
        origem: linha.get("origem")?,
        resultado: linha.get("resultado")?,
        quantidade: soma("quantidade", 1)?,
        passos: soma("passos", 0)?,
        duracao_em_ms: soma("duracao_em_ms", 0)?,
        custo_em_microdolares: talvez("custo_em_microdolares")?,
        sem_custo: talvez("sem_custo")?,
        mes,
    })
}
