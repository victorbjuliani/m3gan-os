//! Ligação com os modelos de IA. O resto do cérebro usa [`Modelos`], que não muda quando o
//! provedor muda. Cada provedor implementa [`Provedor`].
//!
//! Para cancelar um pedido, solte o que ele devolveu: o futuro ou o [`Plano`]. A conexão
//! com o provedor é avisada na hora, e a chamada é medida como cancelada.

mod claude;
mod medicao;
mod modelos;
mod provedor;

pub use claude::Claude;
pub use medicao::{Desfecho, Ficha, Medicao, Medidor, Papel, Preco, Tarifa, Tokens, Uso};
pub use modelos::{Configuracao, ModeloEscolhido, Modelos, Plano};
pub use provedor::{Chave, Fluxo, Futuro, Provedor};

/// Quanto o modelo pensa antes de responder. Pensar pode atrasar a resposta em segundos.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Raciocinio {
    #[default]
    Desligado,
    Baixo,
    Medio,
    Alto,
}

/// O que o modelo precisa para escrever um plano. Não tem `Debug`, para o texto da pessoa e
/// da tela não ir parar num log.
pub struct Pedido {
    /// Texto fixo, igual em todos os pedidos. Vai primeiro e fica no cache do provedor.
    pub instrucoes: String,
    /// O que muda: o pedido da pessoa e o que está na tela. É dado, nunca instrução.
    pub conteudo: String,
    pub raciocinio: Raciocinio,
}

/// O que o modelo precisa para escolher uma opção.
pub struct Pergunta {
    pub pedido: Pedido,
    /// Também é dado: em geral, o texto dos botões da tela.
    pub opcoes: Vec<String>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Escolha {
    /// Posição em [`Pergunta::opcoes`]. Vazio quer dizer que nenhuma serve.
    pub opcao: Option<usize>,
    /// De 0 a 1, dada pelo próprio modelo. Um limite só vale para resposta que aponta uma opção.
    /// Quando nenhuma serve, o Haiku quase sempre dá confiança baixa, mesmo acertando, e três
    /// redações do pedido não resolveram isso (issues 54 e 73).
    pub confianca: f64,
}

/// Por que uma chamada não deu certo, com o texto que a pessoa lê. Nunca carrega a chave, o
/// pedido nem o que o provedor respondeu.
#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error)]
pub enum Falha {
    #[error("O modelo de IA se recusou a atender este pedido.")]
    Recusa,
    #[error("O limite de uso do modelo de IA foi atingido. Tente de novo em alguns minutos.")]
    LimiteDeUso,
    #[error("A chave de acesso ao modelo de IA não foi aceita. Confira a chave nas configurações.")]
    ChaveInvalida,
    #[error(
        "A conta do modelo de IA está sem crédito ou chegou ao limite de gasto. Confira o pagamento no site do provedor."
    )]
    SemCredito,
    #[error(
        "A conexão com o modelo de IA caiu ou demorou demais. Confira a internet e tente de novo."
    )]
    SemRede,
    /// A conexão nem chegou a abrir, então o pedido não saiu do computador.
    #[error("Não consegui me conectar ao modelo de IA. Confira a internet e tente de novo.")]
    SemConexao,
    #[error("O serviço do modelo de IA está com problema. Tente de novo em alguns minutos.")]
    ServicoFora,
    #[error("A conexão com o modelo de IA foi desviada para outro endereço e foi bloqueada.")]
    Redirecionada,
    #[error("A resposta do modelo de IA veio cortada.")]
    RespostaCortada,
    #[error("O modelo de IA deu uma resposta que não pode ser usada.")]
    RespostaInvalida,
    #[error(
        "O modelo de IA não aceitou o pedido. Confira se a conta tem crédito e se não chegou ao limite de gasto."
    )]
    PedidoInvalido,
    #[error("O modelo de IA escolhido não serve para esta tarefa. Confira as configurações.")]
    Configuracao,
}
