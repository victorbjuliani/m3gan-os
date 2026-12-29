//! O que a pessoa vê e manda no registro. Só o [`Registro`] chega aqui: quem recebe os pedidos de
//! outros programas tem o [`RegistroDeFora`](super::RegistroDeFora), que só anota.
//!
//! Nada daqui roda sozinho: cada ordem vem de um botão. Todas esperam o disco fora da thread de
//! quem chama. A ordem que já saiu vale mesmo se quem a deu parar de esperar. Espere uma antes de
//! dar a outra: duas juntas podem trocar de lugar.

use std::sync::Arc;
use std::time::{Duration, SystemTime};

use interacoes::{
    Ajustes, App, Avaliacao, CanalDaPessoa, Dados, Erro, Estrago, Id, Interacao, Origem, Resultado,
    Total,
};

use super::{ErroRegistro, Registro, no_disco};

uniffi::custom_type!(Id, i64, { remote, lower: |id| id.0, try_lift: |id| Ok(Id(id)) });

uniffi::custom_type!(App, String, {
    remote,
    lower: |app| app.identificador().into(),
    try_lift: |texto| App::novo(&texto).ok_or(ErroRegistro::Falhou.into()),
});

#[uniffi::remote(Enum)]
pub enum Origem {
    Voz,
    Texto,
    OutroPrograma,
}

#[uniffi::remote(Enum)]
pub enum Resultado {
    Concluido,
    SemConfirmacao,
    Parado,
    Recusado,
    Travou,
}

#[uniffi::remote(Enum)]
pub enum Avaliacao {
    Boa,
    Ruim,
}

#[uniffi::remote(Record)]
pub struct Dados {
    pub quando: SystemTime,
    pub apps: Vec<App>,
    pub passos: u32,
    pub resultado: Resultado,
    pub duracao: Duration,
    pub custo_em_microdolares: Option<u32>,
    pub leu_de_fora: bool,
}

#[uniffi::remote(Record)]
pub struct Interacao {
    pub id: Id,
    pub origem: Origem,
    pub pedido: String,
    pub dados: Dados,
    pub corrige: Option<Id>,
    pub avaliacao: Option<Avaliacao>,
    pub trabalho: Option<String>,
}

#[uniffi::remote(Record)]
pub struct Total {
    pub mes: String,
    pub origem: Origem,
    pub resultado: Resultado,
    pub quantidade: i64,
    pub passos: i64,
    pub duracao_em_ms: i64,
    pub custo_em_microdolares: Option<i64>,
    pub sem_custo: Option<i64>,
}

#[uniffi::remote(Record)]
pub struct Ajustes {
    pub pausado: bool,
    pub pausa_so_ate_fechar: bool,
    pub prazo_em_dias: u16,
    pub respondeu: bool,
}

#[uniffi::remote(Record)]
pub struct Estrago {
    pub ids: Option<Vec<Id>>,
    pub tem_totais: bool,
    pub pausado: bool,
    pub respondeu: bool,
    pub prazo_em_dias: Option<u16>,
}

/// O registro inteiro, de um momento só.
#[derive(uniffi::Record)]
pub struct Leitura {
    /// Da mais nova para a mais antiga.
    pub interacoes: Vec<Interacao>,
    pub totais: Vec<Total>,
    pub ajustes: Ajustes,
    /// Quando foi achado cada pedido ou total que não deu para ler. Eles não estão acima, e saem
    /// quando passa o prazo desde esse dia, ou com `apagar_tudo`.
    pub ilegiveis: Vec<SystemTime>,
    /// Quantas gravações falharam desde a abertura, contadas depois de ler o resto.
    pub falhas: u64,
}

#[uniffi::export]
impl Registro {
    pub async fn ler(self: Arc<Self>) -> Result<Leitura, ErroRegistro> {
        self.mandar(|canal| {
            let lido = canal.ler()?;
            Ok(Leitura {
                interacoes: lido.interacoes,
                totais: lido.totais,
                ajustes: lido.ajustes,
                ilegiveis: lido.ilegiveis,
                falhas: canal.falhas(),
            })
        })
        .await
    }

    /// O que ainda se sabe do registro, quando `ler` falha por dano no arquivo. Vazio se ele se lê
    /// inteiro. Uma falha do disco é erro.
    pub async fn estrago(self: Arc<Self>) -> Result<Option<Estrago>, ErroRegistro> {
        self.mandar(CanalDaPessoa::estrago).await
    }

    /// Se a pessoa deixa guardar o que ela pede. Antes da primeira resposta, nada entra.
    pub async fn responder(self: Arc<Self>, guardar: bool) -> Result<(), ErroRegistro> {
        self.mandar(move |canal| canal.responder(guardar)).await
    }

    /// Falso se o pedido já não estava lá.
    pub async fn apagar(self: Arc<Self>, id: Id) -> Result<bool, ErroRegistro> {
        self.mandar(move |canal| canal.apagar(id)).await
    }

    /// Leva junto o que não deu para ler. `vistos` são todos os pedidos que a pessoa viu. Se não
    /// forem mais os mesmos, nada é apagado, e o erro é `Mudou`: leia de novo e pergunte com a
    /// conta nova. Com outro erro, algum texto pode ter ficado no arquivo, mesmo que a lista venha
    /// vazia.
    pub async fn apagar_tudo(self: Arc<Self>, vistos: Vec<Id>) -> Result<(), ErroRegistro> {
        self.mandar(move |canal| canal.apagar_tudo(vistos)).await
    }

    /// Como [`Self::apagar_tudo`], para quando a lista não se lê. Se ela se ler, nada é apagado, e
    /// o erro é `Mudou`.
    pub async fn apagar_sem_ver(self: Arc<Self>) -> Result<(), ErroRegistro> {
        self.mandar(CanalDaPessoa::apagar_sem_ver).await
    }

    /// Tudo o que está guardado, em JSON.
    pub async fn exportar(self: Arc<Self>) -> Result<String, ErroRegistro> {
        self.mandar(CanalDaPessoa::exportar).await
    }

    /// Vale quando esta função volta e até [`Self::voltar_a_guardar`], mesmo depois de fechar o app.
    /// Se der erro, a pausa vale só até o app fechar, e a leitura diz isso.
    pub async fn pausar(self: Arc<Self>) -> Result<(), ErroRegistro> {
        self.mandar(CanalDaPessoa::pausar).await
    }

    /// Se der erro, continua pausado.
    pub async fn voltar_a_guardar(self: Arc<Self>) -> Result<(), ErroRegistro> {
        self.mandar(CanalDaPessoa::retomar).await
    }

    /// Os pedidos que vencem com o prazo novo são apagados na hora. `vistos` são eles, como em
    /// [`Self::apagar_tudo`], e `ilegiveis`, quantos dos que não deu para ler saem junto.
    pub async fn mudar_prazo(
        self: Arc<Self>,
        dias: u16,
        vistos: Vec<Id>,
        ilegiveis: u32,
    ) -> Result<(), ErroRegistro> {
        self.mandar(move |canal| canal.definir_prazo(dias, vistos, ilegiveis))
            .await
    }

    /// Espera a gravação do que já acabou, das ordens dadas e das tarefas canceladas. Chame antes de
    /// fechar o app, depois de cada `cancelar` voltar, e não dê outra ordem enquanto espera. Só diz
    /// que cada gravação foi tentada: as que falharam estão em [`Self::falhas`]. O erro é de uma
    /// leitura que vem depois delas.
    pub async fn esvaziar(self: Arc<Self>) -> Result<(), ErroRegistro> {
        let mut em_curso = self.1.0.subscribe();
        let vazio = em_curso.wait_for(|quantas| *quantas == 0).await.map(drop);
        vazio.map_err(|_| ErroRegistro::Falhou)?;
        // A fila é uma só, e a resposta vem depois do que estava nela.
        self.mandar(|canal| canal.ajustes().map(drop)).await
    }
}

impl Registro {
    pub(super) async fn mandar<T: Send + 'static>(
        self: Arc<Self>,
        ordem: impl FnOnce(&CanalDaPessoa) -> Result<T, Erro> + Send + 'static,
    ) -> Result<T, ErroRegistro> {
        let falta = self.1.mais_uma();
        let feita = no_disco(move || {
            let _falta = falta;
            ordem(&self.0)
        });
        feita.await
    }
}
