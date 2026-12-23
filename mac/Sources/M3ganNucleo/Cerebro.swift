import Ponte

extension Cerebro {
    /// Abre a conexão com os modelos e confere a chave, sem custo.
    ///
    /// Não prende a thread de quem chama. Cancelar a tarefa fecha o pedido, e a resposta ou o
    /// erro que chegar junto com o cancelamento é descartado.
    public func preparar() async throws {
        let cancelamento = try Cancelamento()
        try await ateCancelar({ try? cancelamento.cancelar() }) {
            try await self.prepararAte(cancelamento: cancelamento)
        }
    }
}

/// Com isto, `localizedDescription` é o texto que a pessoa lê, e não o nome do erro.
extension ErroCerebro: CustomStringConvertible {}

extension TarefaEmAndamento {
    /// Diz o próximo passo com a tela que acabou de ser lida.
    ///
    /// Não prende a thread de quem chama. Cancelar a `Task` durante a chamada cancela a tarefa
    /// inteira: fecha o pedido ao modelo, e nenhum passo chega. Depois que o passo chegou, quem
    /// confere a `Task` é `tirar()`. De fora dela, quem para a tarefa é `cancelar()`.
    public func proximo(tela: Tela, resposta: RespostaDaPessoa? = nil) async throws -> Andamento {
        try await ateCancelar({ try? self.cancelar() }) {
            try await self.proximoAte(tela: tela, resposta: resposta)
        }
    }
}

extension PassoLiberado {
    /// Entrega a ação, uma vez. Chame na `Task` que executa, imediatamente antes de executar: se
    /// ela foi cancelada, a ação não sai, e a tarefa inteira é cancelada.
    public func tirar() throws -> Execucao { try tirarSe(cancelada: Task.isCancelled) }
}

/// O UniFFI não leva o cancelamento da `Task` até o Rust. Aqui, `cancelar` faz isso.
func ateCancelar<T: Sendable>(
    _ cancelar: @Sendable () -> Void, _ pedido: () async throws -> T
) async throws -> T {
    // Tudo dentro do escopo que escuta o cancelamento: se ele chega depois da conferência, a
    // resposta sai, mas `cancelar` já valeu.
    try await withTaskCancellationHandler {
        do {
            let resposta = try await pedido()
            if !Task.isCancelled { return resposta }
        } catch {
            if !Task.isCancelled { throw error }
        }
        // Depois do cancelamento, nem a resposta nem o erro do pedido é entregue.
        throw ErroCerebro.Cancelado
    } onCancel: {
        cancelar()
    }
}
