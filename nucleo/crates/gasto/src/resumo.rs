//! O gasto somado, para mostrar à pessoa.

use std::collections::BTreeMap;

/// Uma soma em bilionésimos de dólar.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Parcela {
    pub total: u64,
    /// A parte do total que é estimativa.
    pub estimado: u64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Periodos {
    pub hoje: Parcela,
    pub mes: Parcela,
}

/// O que já foi gasto. Chamadas em andamento ainda não entram.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Resumo {
    pub total: Periodos,
    pub provedores: BTreeMap<String, Periodos>,
    /// O limite do mês, para a soma dos provedores. Vazio até a pessoa escolher.
    pub limite: Option<u64>,
}

impl Resumo {
    pub(crate) fn somar(&mut self, provedor: String, hoje: bool, estimado: bool, valor: u64) {
        let do_provedor = self.provedores.entry(provedor).or_default();
        for periodos in [&mut self.total, do_provedor] {
            periodos.mes.somar(valor, estimado);
            if hoje {
                periodos.hoje.somar(valor, estimado);
            }
        }
    }
}

impl Parcela {
    fn somar(&mut self, valor: u64, estimado: bool) {
        self.total += valor;
        if estimado {
            self.estimado += valor;
        }
    }
}
