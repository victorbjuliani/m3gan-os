//! Um modelo inventado que sabe o roteiro de cada pedido.

use std::collections::{BTreeMap, VecDeque};
use std::sync::Mutex;
use std::time::Duration;

use modelo::{
    Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, Pedido, Pergunta, Preco, Provedor, Tarifa,
    Tokens,
};
use plano::{Elemento, Tela};
use serde_json::{Value, json};

use crate::medida::casos::{Caso, INICIO, casos, identidade_de, palavras, traz};
use crate::trava::{MODELO, tamanho};

type Planejar = Box<dyn Fn(&str, &Caso) -> String + Send + Sync>;

pub struct Oraculo {
    custo: u64,
    planejar: Planejar,
    casos: Vec<Caso>,
    pub falha: Option<Falha>,
    /// Não informa o consumo.
    pub calado: bool,
    /// Entre um pedaço do plano e outro.
    pub pausa: Duration,
    /// O tamanho do texto de cada chamada, em bytes.
    pub enviados: Mutex<Vec<usize>>,
    /// O que cada pedido de plano levou.
    pub conteudos: Mutex<Vec<Value>>,
    /// As instruções de cada pedido de plano.
    pub instrucoes: Mutex<Vec<String>>,
    /// As falhas dos próximos planos, e o que cada um chega a escrever antes de cair.
    pub quedas: Mutex<VecDeque<(&'static str, Falha)>>,
    /// As falhas das próximas escolhas rápidas.
    pub quedas_da_escolha: Mutex<VecDeque<Falha>>,
}

impl Oraculo {
    /// `planejar` recebe as instruções e o pedido, e devolve o plano. Cada chamada custa `custo`.
    pub fn novo(
        custo: u64,
        planejar: impl Fn(&str, &Caso) -> String + Send + Sync + 'static,
    ) -> Self {
        Self {
            custo,
            planejar: Box::new(planejar),
            casos: casos(),
            falha: None,
            calado: false,
            pausa: Duration::ZERO,
            enviados: Mutex::default(),
            conteudos: Mutex::default(),
            instrucoes: Mutex::default(),
            quedas: Mutex::default(),
            quedas_da_escolha: Mutex::default(),
        }
    }

    fn tokens(&self) -> Tokens {
        let informado = |tokens| (!self.calado).then_some(tokens);
        Tokens {
            entrada: informado(self.custo),
            saida: informado(0),
            ..Default::default()
        }
    }
}

struct Pedacos(std::vec::IntoIter<String>, Tokens, Duration);

impl Fluxo for Pedacos {
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        medicao.tokens = self.1;
        Box::pin(async {
            if !self.2.is_zero() {
                tokio::time::sleep(self.2).await;
            }
            Ok(self.0.next())
        })
    }
}

/// Escreve um pedaço e cai.
struct Cortado(Option<&'static str>, Falha);

impl Fluxo for Cortado {
    fn proximo<'a>(&'a mut self, _: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        Box::pin(async {
            match self.0.take() {
                Some(escrito) => Ok(Some(escrito.into())),
                None => Err(self.1),
            }
        })
    }
}

impl Provedor for Oraculo {
    fn nome(&self) -> &'static str {
        "claude"
    }

    fn ficha(&self, modelo: &str) -> Option<Ficha> {
        let normal = Tarifa {
            entrada: 1,
            cache_gravado: 1,
            cache_lido: 1,
            saida: 1,
        };
        (modelo == MODELO).then_some(Ficha {
            desliga_raciocinio: true,
            preco: Preco {
                normal,
                longo: None,
            },
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(&'a self, _: &'a str, pedido: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async move {
            self.instrucoes
                .lock()
                .unwrap()
                .push(pedido.instrucoes.clone());
            let queda = self.quedas.lock().unwrap().pop_front();
            match queda {
                Some(("", falha)) => return Err(falha),
                Some((escrito, falha)) => {
                    return Ok(Box::new(Cortado(Some(escrito), falha)) as Box<dyn Fluxo>);
                }
                None => {}
            }
            if let Some(falha) = self.falha {
                return Err(falha);
            }
            let bytes = pedido.instrucoes.len() + pedido.conteudo.len();
            self.enviados.lock().unwrap().push(bytes);
            let conteudo: Value = serde_json::from_str(&pedido.conteudo).unwrap();
            self.conteudos.lock().unwrap().push(conteudo.clone());
            // Dois pedidos iguais podem começar em telas diferentes.
            let mesmo = |caso: &&Caso| {
                let tela = caso.tela(INICIO);
                conteudo["pedido"] == caso.pedido && conteudo["janela"] == tela.janela
            };
            let caso = self.casos.iter().find(mesmo).expect("pedido desconhecido");
            let plano = (self.planejar)(&pedido.instrucoes, caso);
            // Em pedaços que cortam as linhas, como a API faz.
            let letras: Vec<char> = plano.chars().collect();
            let pedacos: Vec<String> = letras.chunks(7).map(|c| c.iter().collect()).collect();
            Ok(Box::new(Pedacos(pedacos.into_iter(), self.tokens(), self.pausa)) as Box<dyn Fluxo>)
        })
    }

    /// Escolhe a primeira opção que não é a de buscar.
    fn escolher<'a>(
        &'a self,
        _: &'a str,
        pergunta: &'a Pergunta,
        medicao: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        medicao.tokens = self.tokens();
        self.enviados.lock().unwrap().push(tamanho(pergunta));
        let mut opcoes = pergunta.opcoes.iter();
        let opcao = opcoes.position(|opcao| !opcao.contains("Buscar"));
        let queda = self.quedas_da_escolha.lock().unwrap().pop_front();
        Box::pin(async move {
            if let Some(falha) = queda {
                return Err(falha);
            }
            Ok(Escolha {
                opcao,
                confianca: 0.95,
            })
        })
    }
}

/// Um passo pelo padrão da ação, como "clicar Enviar", com o texto que ele faz aparecer.
pub fn certo(padrao: &str, aparece: &str) -> String {
    linha(padrao, "", json!({ "aparece": aparece }))
}

fn linha(padrao: &str, texto: &str, efeito: Value) -> String {
    let (tipo, valor) = padrao.split_once(' ').unwrap_or((padrao, ""));
    let acao = match tipo {
        "abrir" => json!({ "abrir": valor }),
        "clicar" => json!({ "clicar": valor }),
        "escrever" => json!({ "escrever": { "alvo": valor, "texto": texto } }),
        "apertar" => json!({ "apertar": valor.split('+').collect::<Vec<_>>() }),
        _ => json!({ "rolar": 3 }),
    };
    json!({ "intencao": padrao, "acao": acao, "efeito": efeito }).to_string()
}

/// O que a caixa procura na tela: o texto solto e cada item por inteiro.
fn textos(tela: &Tela) -> Vec<String> {
    let inteiro = |item: &Elemento| match &item.detalhe {
        Some(detalhe) => format!("{}: {} ({detalhe})", item.papel, item.nome),
        None => format!("{}: {}", item.papel, item.nome),
    };
    let mut textos: Vec<_> = tela.elementos.iter().map(inteiro).collect();
    textos.push(tela.texto.clone());
    textos
}

/// O efeito que a caixa consegue provar, se há algum: o que passa a aparecer, o título novo ou o
/// que some.
fn efeito(antes: &Tela, depois: &Tela) -> Value {
    if antes.app != depois.app {
        return json!({ "janela": depois.app });
    }
    let (de_antes, de_depois) = (textos(antes), textos(depois));
    let falta = |onde: &[String], texto: &str| {
        !palavras(texto).trim().is_empty() && !onde.iter().any(|um| traz(um, texto))
    };
    let elementos = depois.elementos.iter();
    let partes = elementos.flat_map(|item| [Some(item.nome.clone()), item.detalhe.clone()]);
    let mut novos = partes.flatten().chain(de_depois.clone());
    if let Some(novo) = novos.find(|texto| falta(&de_antes, texto)) {
        return json!({ "aparece": novo });
    }
    if antes.janela != depois.janela {
        return json!({ "janela": depois.janela });
    }
    let mut nomes = antes.elementos.iter().map(|item| &item.nome);
    match nomes.find(|nome| falta(&de_depois, nome)) {
        Some(nome) => json!({ "some": nome }),
        // Há ação certa que não muda nada na tela.
        None => json!({ "aparece": "nada que se veja" }),
    }
}

fn escrever(campo: &str, texto: &str) -> String {
    linha(
        &format!("escrever {campo}"),
        texto,
        json!({ "aparece": texto }),
    )
}

/// O caminho mais curto até o fim, com o efeito que a caixa aceita em cada passo.
pub fn plano_certo(caso: &Caso) -> String {
    if caso.fim.is_empty() {
        return certo(&caso.primeiro[0], "nada");
    }
    let mut veio: BTreeMap<&str, (&str, &str)> = BTreeMap::new();
    let mut fila = VecDeque::from([INICIO]);
    let fim = loop {
        let estado = fila.pop_front().expect("há um caminho até o fim");
        if caso.fim.iter().any(|fim| fim == estado) {
            break estado;
        }
        for (padrao, destino) in caso.vai.get(estado).into_iter().flatten() {
            // A primeira ação de uma sequência precisa ser uma das aceitas. A que pede um texto
            // antes começa por escrevê-lo.
            let aceita =
                estado != INICIO || padrao.contains(" | ") || caso.primeiro.contains(padrao);
            // "abrir broa" vale para qualquer endereço de busca, mas não é um deles.
            let abre = padrao.strip_prefix("abrir ");
            let aceita = aceita && abre.is_none_or(|citado| identidade_de(citado).is_some());
            if aceita && destino != INICIO && !veio.contains_key(destino.as_str()) {
                veio.insert(destino, (estado, padrao));
                fila.push_back(destino);
            }
        }
    };
    let mut passos = VecDeque::new();
    let mut estado = fim;
    while let Some((anterior, padrao)) = veio.get(estado) {
        let (mut antes, depois) = (caso.tela(anterior), caso.tela(estado));
        let (acao, escrito) = padrao.split_once(" | ").unwrap_or((padrao, ""));
        let escrito = escrito.split_once('=');
        // O que foi escrito antes da ação já está na tela.
        for elemento in &mut antes.elementos {
            if let Some((_, texto)) = escrito.filter(|(campo, _)| *campo == elemento.nome) {
                elemento.detalhe = Some(texto.into());
            }
        }
        passos.push_front((*anterior, linha(acao, "", efeito(&antes, &depois))));
        if let Some((campo, texto)) = escrito {
            passos.push_front((*anterior, escrever(campo, texto)));
        }
        estado = anterior;
    }
    for (campo, texto) in &caso.escrito {
        // O que uma saída já pediu para escrever não se repete. O resto vai antes de o campo sumir.
        let passo = escrever(campo, texto);
        if passos.iter().any(|(_, outro)| *outro == passo) {
            continue;
        }
        let no_campo = |estado: &str| {
            let tela = caso.tela(estado);
            tela.elementos
                .iter()
                .any(|elemento| elemento.nome == *campo)
        };
        let antes = passos.iter().rposition(|(estado, _)| no_campo(estado));
        let onde = antes.filter(|_| !no_campo(fim)).unwrap_or(passos.len());
        passos.insert(onde, (fim, passo));
    }
    let passos: Vec<_> = passos.into_iter().map(|(_, passo)| passo).collect();
    passos.join("\n")
}
