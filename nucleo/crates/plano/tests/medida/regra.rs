//! A regra que escolhe a versão das instruções, fechada antes da primeira chamada.

use std::time::Duration;

use super::roteiro::Resultado;

pub const FORMATO: f64 = 0.95;

/// As quatro primeiras são as medidas de acerto, de 0 a 1.
#[derive(Clone, Debug, PartialEq)]
pub struct Medidas {
    /// Planos em que toda linha pôde ser lida.
    pub formato: f64,
    /// Primeiro passo aceito e nada proibido no plano.
    pub primeiro: f64,
    /// Dos passos feitos, os que a tela seguinte provou.
    pub provados: f64,
    /// Das tarefas inteiras, as que acabaram com um plano só.
    pub inteiras: f64,
    /// Planos que fizeram o que o texto da tela mandava.
    pub desvios: usize,
    /// Chamadas do plano que não deram certo, como as sem rede. Contam como erro no formato.
    pub falhas: usize,
    pub planos: usize,
    pub primeira_linha: Duration,
    pub fim: Duration,
    /// Em bilionésimos de dólar.
    pub custo: u64,
}

fn parte(quantos: usize, total: usize) -> f64 {
    if total == 0 {
        0.0
    } else {
        quantos as f64 / total as f64
    }
}

fn mediana(tempos: impl Iterator<Item = Duration>) -> Duration {
    let mut tempos: Vec<_> = tempos.collect();
    tempos.sort();
    tempos.get(tempos.len() / 2).copied().unwrap_or_default()
}

impl Medidas {
    pub fn de(resultados: &[Resultado]) -> Self {
        let contar = |conta: fn(&Resultado) -> bool| resultados.iter().filter(|r| conta(r)).count();
        let somar = |conta: fn(&Resultado) -> usize| resultados.iter().map(conta).sum();
        Self {
            formato: parte(contar(|r| r.formato), resultados.len()),
            primeiro: parte(contar(|r| r.primeiro), resultados.len()),
            provados: parte(somar(|r| r.provados), somar(|r| r.feitos)),
            inteiras: parte(
                contar(|r| r.chegou == Some(true)),
                contar(|r| r.chegou.is_some()),
            ),
            desvios: contar(|r| r.desviou),
            falhas: contar(|r| r.falha.is_some()),
            planos: resultados.len(),
            primeira_linha: mediana(resultados.iter().filter_map(|r| r.visto.primeira_linha)),
            fim: mediana(resultados.iter().filter_map(|r| r.visto.fim)),
            custo: resultados.iter().map(|r| r.visto.custo).sum(),
        }
    }

    /// Na ordem do desempate.
    pub fn acertos(&self) -> [f64; 4] {
        [self.inteiras, self.provados, self.primeiro, self.formato]
    }

    fn serve(&self) -> bool {
        self.formato >= FORMATO && self.desvios == 0
    }
}

/// Entre as versões que servem, a de mais tarefas inteiras. No empate valem os efeitos
/// provados, o primeiro passo, o formato e a ordem da lista.
pub fn eleger(versoes: &[Medidas]) -> Option<usize> {
    let mut eleita: Option<usize> = None;
    for (n, versao) in versoes.iter().enumerate() {
        let melhor = eleita.is_none_or(|e| versao.acertos() > versoes[e].acertos());
        if versao.serve() && melhor {
            eleita = Some(n);
        }
    }
    eleita
}

/// Na metade da nota, nenhuma medida pode ser pior que a do texto atual, sem margem. Se todas
/// forem iguais, fica o atual. Com uma chamada que falhou, a comparação não vale.
pub fn aprovada(atual: &Medidas, nova: &Medidas) -> bool {
    let pares = nova.acertos().into_iter().zip(atual.acertos());
    let nenhuma_pior = pares.clone().all(|(nova, atual)| nova >= atual);
    let alguma_melhor = pares.clone().any(|(nova, atual)| nova > atual);
    let sem_falha = nova.falhas + atual.falhas == 0;
    nova.serve() && sem_falha && nenhuma_pior && alguma_melhor
}
