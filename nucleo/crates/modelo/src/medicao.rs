//! A medição de cada chamada, com os mesmos campos para qualquer provedor.

use std::sync::Arc;
use std::time::{Duration, Instant};

use crate::{Falha, Raciocinio};

/// Recebe a medição de cada chamada, uma vez, quando ela acaba. Roda no caminho da
/// resposta: precisa ser rápido e não pode entrar em pânico.
pub type Medidor = Arc<dyn Fn(Uso) + Send + Sync>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Papel {
    Plano,
    Escolha,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Desfecho {
    Concluida,
    Falhou(Falha),
    Cancelada,
}

/// O que o provedor não informou fica vazio.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Tokens {
    /// Entrada fora do cache.
    pub entrada: Option<u64>,
    pub cache_gravado: Option<u64>,
    pub cache_lido: Option<u64>,
    pub saida: Option<u64>,
}

/// Uma chamada medida. Não tem campo para texto do pedido, da tela ou da resposta.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Uso {
    pub modelo: String,
    pub papel: Papel,
    pub raciocinio: Raciocinio,
    pub desfecho: Desfecho,
    pub tokens: Tokens,
    pub ate_primeiro_token: Option<Duration>,
    /// Vai do pedido até quem lê receber o fim, falhar ou cancelar.
    pub total: Duration,
    /// Estimativa em bilionésimos de dólar. Vazia sem o preço ou sem os tokens de entrada
    /// e de saída. Se o provedor não informa o cache, a estimativa não inclui essa parte.
    /// Zero, sem nenhum token informado, quer dizer que a chamada com certeza não foi cobrada.
    pub custo: Option<u64>,
}

/// O que se sabe de um modelo.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Ficha {
    /// Só um modelo que responde sem raciocinar serve para a escolha rápida.
    pub desliga_raciocinio: bool,
    pub preco: Preco,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Preco {
    pub normal: Tarifa,
    /// Tokens de entrada, com os de cache, acima dos quais a chamada toda usa outra tarifa.
    pub longo: Option<(u64, Tarifa)>,
}

/// Preço por token, em bilionésimos de dólar. US$ 1 por milhão de tokens é 1.000.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Tarifa {
    pub entrada: u64,
    pub cache_gravado: u64,
    pub cache_lido: u64,
    pub saida: u64,
}

impl Preco {
    fn custo(&self, tokens: Tokens) -> Option<u64> {
        let (entrada, saida) = (tokens.entrada?, tokens.saida?);
        let gravado = tokens.cache_gravado.unwrap_or(0);
        let lido = tokens.cache_lido.unwrap_or(0);
        let pedido = entrada.saturating_add(gravado).saturating_add(lido);
        let tarifa = match self.longo {
            Some((limite, tarifa)) if pedido > limite => tarifa,
            _ => self.normal,
        };
        // Os números vêm de fora. Um absurdo vira o maior custo, e não um pânico.
        let partes = [
            (entrada, tarifa.entrada),
            (gravado, tarifa.cache_gravado),
            (lido, tarifa.cache_lido),
            (saida, tarifa.saida),
        ];
        Some(partes.iter().fold(0, |soma: u64, (quantos, preco)| {
            soma.saturating_add(quantos.saturating_mul(*preco))
        }))
    }
}

/// Uma chamada em andamento. Quando é solta, entrega o [`Uso`]. Sem outro desfecho, a
/// chamada conta como cancelada.
pub struct Medicao {
    /// O provedor preenche com o que o serviço informar.
    pub tokens: Tokens,
    uso: Uso,
    inicio: Instant,
    preco: Option<Preco>,
    nao_cobrada: bool,
    medidor: Medidor,
}

impl Medicao {
    pub(crate) fn nova(
        modelo: &str,
        papel: Papel,
        raciocinio: Raciocinio,
        preco: Option<Preco>,
        medidor: Medidor,
    ) -> Self {
        Self {
            tokens: Tokens::default(),
            uso: Uso {
                modelo: modelo.into(),
                papel,
                raciocinio,
                desfecho: Desfecho::Cancelada,
                tokens: Tokens::default(),
                ate_primeiro_token: None,
                total: Duration::ZERO,
                custo: None,
            },
            inicio: Instant::now(),
            preco,
            nao_cobrada: false,
            medidor,
        }
    }

    /// Marca a chegada do primeiro pedaço de texto. No plano, isso já é feito por quem junta
    /// as linhas. Na escolha, o provedor avisa a cada pedaço, e só o primeiro conta.
    pub fn chegou_texto(&mut self) {
        let agora = self.inicio.elapsed();
        self.uso.ate_primeiro_token.get_or_insert(agora);
    }

    /// O provedor avisa que, se a chamada falhar sem uso informado, ela não será cobrada. Só
    /// vale quando o pedido não saiu daqui ou quando a documentação do serviço garante isso,
    /// com o link ao lado. Na dúvida, não chame.
    pub fn nao_cobrada(&mut self) {
        self.nao_cobrada = true;
    }

    pub(crate) fn terminar(mut self, desfecho: Desfecho) {
        self.uso.desfecho = desfecho;
    }
}

impl Drop for Medicao {
    fn drop(&mut self) {
        self.uso.tokens = self.tokens;
        self.uso.total = self.inicio.elapsed();
        let de_graca = match self.uso.desfecho {
            Desfecho::Falhou(Falha::SemConexao) => true,
            Desfecho::Falhou(_) => self.nao_cobrada,
            _ => false,
        };
        self.uso.custo = if de_graca && self.tokens == Tokens::default() {
            Some(0)
        } else {
            self.preco.and_then(|preco| preco.custo(self.tokens))
        };
        (self.medidor)(self.uso.clone());
    }
}
