//! A interface que o resto do cérebro usa.

use std::sync::Arc;

use serde::Deserialize;

use crate::{
    Desfecho, Escolha, Falha, Ficha, Fluxo, Medicao, Medidor, Papel, Pedido, Pergunta, Provedor,
    Raciocinio,
};

/// Qual modelo faz cada papel.
#[derive(Clone, Debug, Default, PartialEq, Eq, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Configuracao {
    pub plano: ModeloEscolhido,
    pub escolha: ModeloEscolhido,
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ModeloEscolhido {
    pub provedor: String,
    pub modelo: String,
}

impl Default for ModeloEscolhido {
    fn default() -> Self {
        Self {
            provedor: "claude".into(),
            modelo: "claude-haiku-5-5".into(),
        }
    }
}

/// Os modelos prontos para uso, com um provedor por papel.
pub struct Modelos {
    plano: Ligado,
    escolha: Ligado,
    medidor: Medidor,
}

struct Ligado {
    provedor: Arc<dyn Provedor>,
    modelo: String,
    ficha: Option<Ficha>,
}

impl Modelos {
    pub fn ligar(
        configuracao: Configuracao,
        provedores: &[Arc<dyn Provedor>],
        medidor: Medidor,
    ) -> Result<Self, Falha> {
        let ligar = |ModeloEscolhido { provedor, modelo }| {
            let achado = provedores.iter().find(|outro| outro.nome() == provedor);
            let provedor = achado.ok_or(Falha::Configuracao)?.clone();
            let ficha = provedor.ficha(&modelo);
            Ok(Ligado {
                provedor,
                modelo,
                ficha,
            })
        };
        let plano = ligar(configuracao.plano)?;
        let escolha = ligar(configuracao.escolha)?;
        // A escolha acontece a cada clique e não pode esperar um modelo que sempre raciocina.
        if !escolha.ficha.is_some_and(|ficha| ficha.desliga_raciocinio) {
            return Err(Falha::Configuracao);
        }
        Ok(Self {
            plano,
            escolha,
            medidor,
        })
    }

    /// Abre a conexão. Chame quando a pessoa começar a falar, para a resposta não esperar
    /// por isso. Também avisa cedo se a chave ou a rede têm problema.
    pub async fn preparar(&self) -> Result<(), Falha> {
        self.plano.provedor.preparar().await?;
        if !Arc::ptr_eq(&self.plano.provedor, &self.escolha.provedor) {
            self.escolha.provedor.preparar().await?;
        }
        Ok(())
    }

    /// Pede um plano, que chega aos poucos.
    pub async fn planejar(&self, pedido: &Pedido) -> Result<Plano, Falha> {
        let Ligado {
            provedor,
            modelo,
            ficha,
        } = &self.plano;
        if pedido.raciocinio == Raciocinio::Desligado
            && ficha.is_some_and(|ficha| !ficha.desliga_raciocinio)
        {
            return Err(Falha::Configuracao);
        }
        let medicao = self.medir(&self.plano, Papel::Plano, pedido);
        match provedor.planejar(modelo, pedido).await {
            Ok(fluxo) => Ok(Plano {
                aberto: Some((fluxo, medicao)),
                texto: String::new(),
            }),
            Err(falha) => {
                medicao.terminar(Desfecho::Falhou(falha));
                Err(falha)
            }
        }
    }

    /// Pede a escolha de uma opção. Resposta fora do combinado é erro, nunca palpite.
    pub async fn escolher(&self, pergunta: &Pergunta) -> Result<Escolha, Falha> {
        let Ligado {
            provedor, modelo, ..
        } = &self.escolha;
        let mut medicao = self.medir(&self.escolha, Papel::Escolha, &pergunta.pedido);
        let resposta = provedor.escolher(modelo, pergunta, &mut medicao).await;
        let escolha = resposta.and_then(|escolha| {
            let existe = escolha.opcao.is_none_or(|n| n < pergunta.opcoes.len());
            if existe && (0.0..=1.0).contains(&escolha.confianca) {
                Ok(escolha)
            } else {
                Err(Falha::RespostaInvalida)
            }
        });
        medicao.terminar(match escolha {
            Ok(_) => Desfecho::Concluida,
            Err(falha) => Desfecho::Falhou(falha),
        });
        escolha
    }

    fn medir(&self, ligado: &Ligado, papel: Papel, pedido: &Pedido) -> Medicao {
        let preco = ligado.ficha.map(|ficha| ficha.preco);
        Medicao::nova(
            &ligado.modelo,
            papel,
            pedido.raciocinio,
            preco,
            self.medidor.clone(),
        )
    }
}

/// Um plano que está chegando. Soltar cancela o pedido.
pub struct Plano {
    aberto: Option<(Box<dyn Fluxo>, Medicao)>,
    texto: String,
}

impl Plano {
    /// A próxima linha inteira, assim que chega, ou `None` no fim. Depois de um erro não vem
    /// mais nada, e a linha que ficou pela metade é descartada.
    ///
    /// Leia as linhas sem esperar a execução de cada uma, porque essa demora entraria na
    /// medição. Soltar só este futuro mantém o pedido aberto: para cancelar, solte o plano.
    pub async fn proxima_linha(&mut self) -> Option<Result<String, Falha>> {
        loop {
            if let Some((linha, resto)) = self.texto.split_once('\n') {
                let linha = linha.to_owned();
                self.texto = resto.to_owned();
                return Some(Ok(linha));
            }
            let (fluxo, medicao) = self.aberto.as_mut()?;
            match fluxo.proximo(medicao).await {
                Ok(Some(pedaco)) => {
                    if !pedaco.is_empty() {
                        medicao.chegou_texto();
                    }
                    self.texto.push_str(&pedaco);
                }
                Ok(None) => {
                    self.encerrar(Desfecho::Concluida);
                    let ultima = std::mem::take(&mut self.texto);
                    return (!ultima.is_empty()).then_some(Ok(ultima));
                }
                Err(falha) => {
                    self.encerrar(Desfecho::Falhou(falha));
                    return Some(Err(falha));
                }
            }
        }
    }

    fn encerrar(&mut self, desfecho: Desfecho) {
        if let Some((_, medicao)) = self.aberto.take() {
            medicao.terminar(desfecho);
        }
    }
}
