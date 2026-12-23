import Ponte

extension Cerebro {
    /// Abre a conexão com os modelos e confere a chave, sem custo.
    ///
    /// Não prende a thread de quem chama. Cancelar a tarefa fecha o pedido, e a resposta que
    /// chegar junto com o cancelamento é descartada.
    public func preparar() async throws {
        try await ateCancelar { try await self.prepararAte(cancelamento: $0) }
    }
}

/// Com isto, `localizedDescription` é o texto que a pessoa lê, e não o nome do erro.
extension ErroCerebro: CustomStringConvertible {}

/// O UniFFI não leva o cancelamento da `Task` até o Rust. Aqui ele vira um `Cancelamento`.
func ateCancelar<T: Sendable>(_ pedido: (Cancelamento) async throws -> T) async throws -> T {
    let cancelamento = try Cancelamento()
    do {
        let resposta = try await withTaskCancellationHandler {
            try await pedido(cancelamento)
        } onCancel: {
            try? cancelamento.cancelar()
        }
        if !Task.isCancelled { return resposta }
    } catch {
        if !Task.isCancelled { throw error }
    }
    // Depois do cancelamento, nem a resposta nem o erro do pedido é entregue.
    throw ErroCerebro.Cancelado
}
