//! O que cada provedor de IA precisa oferecer.

use std::pin::Pin;

use reqwest::header::HeaderValue;

use crate::{Escolha, Falha, Ficha, Medicao, Pedido, Pergunta};

pub type Futuro<'a, T> = Pin<Box<dyn Future<Output = Result<T, Falha>> + Send + 'a>>;

/// Um serviço de IA. Quem chama já mede a chamada, junta as linhas e confere a escolha.
/// Aqui fica só o que é próprio do serviço. Soltar o futuro precisa fechar o pedido.
pub trait Provedor: Send + Sync {
    /// O nome usado na configuração.
    fn nome(&self) -> &'static str;

    /// O que se sabe do modelo. Vazio se ele é desconhecido.
    fn ficha(&self, modelo: &str) -> Option<Ficha>;

    /// Deixa a conexão aberta e confere a chave, sem custo.
    fn preparar(&self) -> Futuro<'_, ()>;

    fn planejar<'a>(&'a self, modelo: &'a str, pedido: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>>;

    fn escolher<'a>(
        &'a self,
        modelo: &'a str,
        pergunta: &'a Pergunta,
        medicao: &'a mut Medicao,
    ) -> Futuro<'a, Escolha>;
}

/// Uma resposta que ainda está chegando. Soltar fecha o pedido.
pub trait Fluxo: Send {
    /// O próximo pedaço de texto, ou vazio quando a resposta terminou inteira.
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>>;
}

/// Chave de API. Fica só na memória e não aparece no `Debug`.
#[derive(Clone, Debug)]
pub struct Chave(HeaderValue);

impl Chave {
    pub fn nova(texto: &str) -> Result<Self, Falha> {
        let texto = texto.trim();
        if texto.is_empty() || !texto.bytes().all(|letra| letra.is_ascii_graphic()) {
            return Err(Falha::ChaveInvalida);
        }
        let mut valor = HeaderValue::from_str(texto).map_err(|_| Falha::ChaveInvalida)?;
        valor.set_sensitive(true);
        Ok(Self(valor))
    }

    /// O valor pronto para o cabeçalho, marcado para não aparecer em log.
    pub fn cabecalho(&self) -> HeaderValue {
        self.0.clone()
    }
}
