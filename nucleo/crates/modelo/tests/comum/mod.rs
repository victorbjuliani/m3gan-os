//! A trava de gasto e a leitura da chave das provas que chamam a API de verdade.

// Cada prova usa uma parte daqui.
#![allow(dead_code)]

use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use modelo::{
    Chave, Configuracao, Escolha, Falha, Medidor, ModeloEscolhido, Modelos, Pergunta, Provedor, Uso,
};
use serde_json::{Value, json};

pub mod telas;

pub const MODELO: &str = "claude-haiku-5-5";
/// O maior preço normal do Haiku por token, com a entrada gravada no cache.
pub const ENTRADA: u64 = 125;
pub const SAIDA: u64 = 500;
/// O teto de tokens que a ligação pede em cada resposta.
pub const SAIDA_MAXIMA: u64 = 16_000;
/// Tokens que não estão no texto daqui: o formato da escolha e o que a API acrescenta.
const FOLGA: u64 = 4_000;
/// De um começo de chamada ao outro, como na issue 22: 150 por minuto.
pub const RITMO: Duration = Duration::from_millis(400);

/// O gasto que uma issue autorizou, em bilionésimos de dólar. O GitHub numera as execuções
/// do workflow, e só as daqui rodam.
#[derive(Clone, Copy)]
pub struct Autorizacao {
    primeira: u64,
    ultima: u64,
    /// O teto de uma execução.
    pub teto: u64,
}

impl Autorizacao {
    /// Não compila se as execuções somadas passarem do total autorizado.
    pub const fn nova(primeira: u64, ultima: u64, teto: u64, total: u64) -> Self {
        assert!((ultima - primeira + 1) * teto <= total);
        Self {
            primeira,
            ultima,
            teto,
        }
    }

    /// Repetir uma execução não muda o número dela, por isso só vale a primeira tentativa.
    pub fn liberar(
        &self,
        execucao: Option<&str>,
        tentativa: Option<&str>,
    ) -> Result<(), &'static str> {
        let execucao = execucao.and_then(|n| n.parse().ok());
        if !execucao.is_some_and(|n: u64| (self.primeira..=self.ultima).contains(&n)) {
            return Err("as execuções autorizadas acabaram, ou esta não é do workflow");
        }
        if tentativa != Some("1") {
            return Err("execução repetida: dispare uma nova");
        }
        Ok(())
    }

    /// Confere a execução antes de pedir a chave. Devolve a chave e a pasta do resultado.
    pub fn autorizar(
        &self,
        ler: impl Fn(&str) -> Option<String>,
    ) -> Result<(Chave, PathBuf), &'static str> {
        let (execucao, tentativa) = (ler("GITHUB_RUN_NUMBER"), ler("GITHUB_RUN_ATTEMPT"));
        self.liberar(execucao.as_deref(), tentativa.as_deref())?;
        let pasta = ler("SAIDA").ok_or("SAIDA ausente")?;
        let chave = Chave::nova(&ler("ANTHROPIC_API_KEY").unwrap_or_default());
        let chave = chave.map_err(|_| "ANTHROPIC_API_KEY ausente ou com formato inválido")?;
        Ok((chave, pasta.into()))
    }
}

/// O gasto desta execução. Só libera a chamada se o pior caso dela couber no teto.
pub struct Conta {
    teto: u64,
    usos: Arc<Mutex<Vec<Uso>>>,
    pub medido: u64,
    /// Pior caso das chamadas que acabaram sem informar o consumo.
    pub sem_medida: u64,
}

#[derive(Debug)]
pub struct TetoAtingido;

impl Conta {
    pub fn nova(autorizacao: &Autorizacao) -> Self {
        Self {
            teto: autorizacao.teto,
            usos: Arc::default(),
            medido: 0,
            sem_medida: 0,
        }
    }

    /// Recebe o uso das chamadas que passam por esta conta.
    pub fn medidor(&self) -> Medidor {
        let usos = self.usos.clone();
        Arc::new(move |uso| usos.lock().unwrap().push(uso))
    }

    /// Devolve o pior caso da chamada, a partir do tamanho do texto dela em bytes. Um token
    /// tem pelo menos um byte, então o tamanho nunca subestima a entrada.
    pub fn reservar(&self, bytes: usize) -> Result<u64, TetoAtingido> {
        let pior = (bytes as u64 + FOLGA) * ENTRADA + SAIDA_MAXIMA * SAIDA;
        if self.medido + self.sem_medida + pior > self.teto {
            return Err(TetoAtingido);
        }
        Ok(pior)
    }

    /// Fecha a chamada que acabou de ser medida.
    pub fn fechar(&mut self, pior: u64) -> Uso {
        let uso = self
            .usos
            .lock()
            .unwrap()
            .pop()
            .expect("toda chamada é medida");
        match uso.custo {
            Some(custo) => self.medido += custo,
            None => self.sem_medida += pior,
        }
        uso
    }

    pub async fn escolher(
        &mut self,
        modelos: &Modelos,
        pergunta: &Pergunta,
    ) -> Result<(Result<Escolha, Falha>, Uso), TetoAtingido> {
        let pior = self.reservar(tamanho(pergunta))?;
        let escolha = modelos.escolher(pergunta).await;
        Ok((escolha, self.fechar(pior)))
    }

    /// O gasto, no formato do resumo de cada prova.
    pub fn resumo(&self) -> Value {
        let dolares = |valor| valor as f64 / 1e9;
        json!({
            "medido": dolares(self.medido),
            "sem_medida": dolares(self.sem_medida),
            "teto": dolares(self.teto),
        })
    }
}

/// O texto da pergunta em bytes. Cada opção leva um código e uma quebra de linha.
pub fn tamanho(pergunta: &Pergunta) -> usize {
    let opcoes: usize = pergunta.opcoes.iter().map(|opcao| opcao.len() + 6).sum();
    pergunta.pedido.instrucoes.len() + pergunta.pedido.conteudo.len() + opcoes
}

/// O modelo é fixo aqui, porque o pior caso da conta usa o preço dele.
pub fn ligar(provedor: impl Provedor + 'static, conta: &Conta) -> Modelos {
    let haiku = ModeloEscolhido {
        provedor: "claude".into(),
        modelo: MODELO.into(),
    };
    let configuracao = Configuracao {
        plano: haiku.clone(),
        escolha: haiku,
    };
    Modelos::ligar(configuracao, &[Arc::new(provedor)], conta.medidor()).unwrap()
}
