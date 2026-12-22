//! Quanto custa cada chamada, também quando falta o preço ou o uso.

use modelo::{Desfecho, Papel, Preco, Tokens, Uso};

/// O maior valor de uma linha do arquivo, um milhão de dólares. Mantém as somas longe do
/// limite do SQLite, mesmo que o provedor informe um uso absurdo.
pub(crate) const TETO: u64 = 1_000_000_000_000_000;

/// Um modelo que a assistente pode usar.
#[derive(Clone, Debug)]
pub struct ModeloConhecido {
    pub provedor: String,
    /// Não pode se repetir na lista, nem em provedores diferentes: o uso medido só traz o nome.
    pub nome: String,
    /// O que ele faz na assistente.
    pub papeis: Vec<Papel>,
    /// Sem preço, ele custa como o mais caro da lista.
    pub preco: Option<Preco>,
}

pub(crate) struct Precos(Vec<ModeloConhecido>);

/// O tamanho suposto de uma chamada, para reservar antes e para completar o que o provedor
/// não informou. O plano vem da estimativa da issue 18: 80 dólares por mês com 600 comandos
/// por dia no Haiku. A escolha é a maior medida na issue 22, com folga. São
/// tamanhos comuns: uma resposta longa interrompida pode ter custado mais.
fn previsao(papel: Papel) -> Tokens {
    let (entrada, saida) = match papel {
        Papel::Plano => (20_000, 4_000),
        Papel::Escolha => (2_000, 100),
    };
    Tokens {
        entrada: Some(entrada),
        saida: Some(saida),
        ..Tokens::default()
    }
}

fn custo(preco: Preco, tokens: Tokens) -> u64 {
    let entradas = [tokens.entrada, tokens.cache_gravado, tokens.cache_lido];
    let pedido = entradas
        .iter()
        .flatten()
        .fold(0, |soma: u64, n| soma.saturating_add(*n));
    let tarifa = match preco.longo {
        Some((limite, tarifa)) if pedido > limite => tarifa,
        _ => preco.normal,
    };
    let vezes = |quantos: Option<u64>, preco| quantos.unwrap_or(0).saturating_mul(preco);
    vezes(tokens.entrada, tarifa.entrada)
        .saturating_add(vezes(tokens.cache_gravado, tarifa.cache_gravado))
        .saturating_add(vezes(tokens.cache_lido, tarifa.cache_lido))
        .saturating_add(vezes(tokens.saida, tarifa.saida))
        .min(TETO)
}

impl Precos {
    /// Vazio quando nenhum modelo tem preço: não haveria valor para o desconhecido.
    pub(crate) fn novos(modelos: Vec<ModeloConhecido>) -> Option<Self> {
        let precos = Self(modelos);
        (precos.mais_caro(previsao(Papel::Escolha)) > 0).then_some(precos)
    }

    fn mais_caro(&self, tokens: Tokens) -> u64 {
        let precos = self.0.iter().filter_map(|modelo| modelo.preco);
        precos.map(|preco| custo(preco, tokens)).max().unwrap_or(0)
    }

    fn achar(&self, nome: &str) -> Option<&ModeloConhecido> {
        self.0.iter().find(|modelo| modelo.nome == nome)
    }

    pub(crate) fn provedor(&self, nome: &str) -> &str {
        self.achar(nome)
            .map_or("desconhecido", |modelo| &modelo.provedor)
    }

    fn custo(&self, nome: &str, tokens: Tokens) -> u64 {
        match self.achar(nome).and_then(|modelo| modelo.preco) {
            Some(preco) => custo(preco, tokens),
            None => self.mais_caro(tokens),
        }
    }

    pub(crate) fn previsto(&self, papel: Papel, nome: &str) -> u64 {
        self.custo(nome, previsao(papel))
    }

    /// Se é o mais caro do papel e há outro mais barato. Sem substituto, tirar o mais caro
    /// pararia a assistente antes do limite.
    pub(crate) fn dispensavel(&self, papel: Papel, nome: &str) -> bool {
        let este = self.previsto(papel, nome);
        let do_papel = self
            .0
            .iter()
            .filter(|modelo| modelo.papeis.contains(&papel));
        let mut custos = do_papel.map(|modelo| self.previsto(papel, &modelo.nome));
        custos.clone().all(|custo| custo <= este) && custos.any(|custo| custo < este)
    }

    /// O valor da chamada e se ele é uma estimativa.
    pub(crate) fn valor(&self, uso: &Uso) -> (u64, bool) {
        let concluida = uso.desfecho == Desfecho::Concluida;
        // Custo sem uso informado só vem, como zero, de quem com certeza não cobrou.
        let nao_cobrada = uso.tokens == Tokens::default();
        if let Some(custo) = uso.custo
            && (concluida || nao_cobrada)
        {
            return (custo.min(TETO), false);
        }
        let (lidos, previstos) = (uso.tokens, previsao(uso.papel));
        let tokens = Tokens {
            entrada: lidos.entrada.or(previstos.entrada),
            // Numa chamada interrompida, o provedor pode cobrar mais do que chegou a contar.
            saida: if concluida {
                lidos.saida.or(previstos.saida)
            } else {
                lidos.saida.max(previstos.saida)
            },
            ..lidos
        };
        (self.custo(&uso.modelo, tokens), true)
    }
}
