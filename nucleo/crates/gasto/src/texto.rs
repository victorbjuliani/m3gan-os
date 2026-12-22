//! O que a pessoa lê sobre o gasto, em dinheiro e porcentagem.

use crate::{Erro, Resumo};

impl Erro {
    /// O texto de uma tarefa que parou antes do fim. `faltam` são os passos por fazer.
    pub fn com_o_que_falta(&self, faltam: &[&str]) -> String {
        if faltam.is_empty() {
            return self.to_string();
        }
        format!("{self} Ficou por fazer: {}.", faltam.join("; "))
    }
}

impl Resumo {
    pub fn texto(&self) -> String {
        let (hoje, mes) = (self.total.hoje, self.total.mes);
        let mut texto = format!("Gasto de hoje: {}. ", dinheiro(hoje.total));
        texto += &format!("Gasto do mês: {}", dinheiro(mes.total));
        if let Some(limite) = self.limite {
            let percentual = percentual(mes.total, limite);
            texto += &format!(", {percentual}% do limite de {}", dinheiro(limite));
        }
        texto += ".";
        if mes.estimado > 0 {
            let estimado = dinheiro(mes.estimado);
            texto += &format!(" Do gasto do mês, {estimado} é estimativa.");
        }
        texto
    }
}

pub(crate) fn aviso(gasto: u64, limite: u64) -> String {
    let percentual = percentual(gasto, limite);
    let resto = match percentual {
        100.. => {
            "Até o mês virar, só faço o que não precisa da IA, como abrir um app. Para continuar agora, aumente o limite nas configurações de gasto."
        }
        90.. => {
            "Daqui até 100%, uso só os modelos de IA mais baratos, se houver. Depois, só faço o que não precisa da IA."
        }
        _ => {
            "Em 90%, troco o modelo de IA mais caro por um mais barato, se houver. Em 100%, só faço o que não precisa da IA."
        }
    };
    let limite = dinheiro(limite);
    format!("Você já usou {percentual}% do limite de {limite} deste mês. {resto}")
}

/// Arredonda para baixo: 100% só aparece quando o gasto chegou mesmo ao limite.
pub(crate) fn percentual(valor: u64, limite: u64) -> u64 {
    (u128::from(valor) * 100 / u128::from(limite)) as u64
}

pub(crate) fn dinheiro(valor: u64) -> String {
    const CENTAVO: u64 = 10_000_000;
    if (1..CENTAVO).contains(&valor) {
        return "menos de US$ 0,01".into();
    }
    let centavos = (valor + CENTAVO / 2) / CENTAVO;
    format!("US$ {},{:02}", centavos / 100, centavos % 100)
}
