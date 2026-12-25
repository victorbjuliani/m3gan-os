import Ponte

extension Cerebro {
    /// Abre a conexão com os modelos e confere a chave, sem custo.
    ///
    /// Não prende a thread de quem chama. Cancelar a tarefa fecha o pedido, e a resposta ou o
    /// erro que chegar junto com o cancelamento é descartado.
    public func preparar(isolation: isolated (any Actor)? = #isolation) async throws {
        let cancelamento = try Cancelamento()
        try await ateCancelar(cancelamento) {
            try await self.prepararAte(cancelamento: cancelamento)
        }
    }
}

/// Com isto, `localizedDescription` é o texto que a pessoa lê, e não o nome do erro.
extension ErroCerebro: CustomStringConvertible {}
extension ErroRegistro: CustomStringConvertible {}

extension TarefaEmAndamento {
    /// Diz o próximo passo com a tela que acabou de ser lida. `sim` é o número da pergunta que a
    /// pessoa aprovou.
    ///
    /// Não prende a thread de quem chama. Cancelar a `Task` durante a chamada cancela a tarefa
    /// inteira: fecha o pedido ao modelo, e nenhum passo chega. Depois que o passo chegou, quem
    /// confere a `Task` é `tirar()`. De fora dela, quem para a tarefa é `cancelar()`.
    public func proximo(
        tela: Tela, sim: UInt64? = nil,
        isolation: isolated (any Actor)? = #isolation
    ) async throws -> Andamento {
        try await ateCancelar(cancelamento()) {
            try await self.proximoAte(tela: tela, sim: sim)
        }
    }
}

extension PassoLiberado {
    /// Entrega a ação, uma vez. Chame na `Task` que executa, imediatamente antes de executar: se
    /// ela foi cancelada, a ação não sai, e a tarefa inteira é cancelada.
    public func tirar() throws -> Execucao { try tirarSe(cancelada: Task.isCancelled) }
}

/// O UniFFI não leva o cancelamento da `Task` até o Rust. Aqui, `cancelamento` faz isso.
///
/// Roda no ator de quem chama. A resposta pode ficar pronta com a thread da tela ocupada, e o
/// cancelamento chegar antes de ela ser lida. Por isso ele é conferido já de volta ao ator, sem
/// outra espera até devolver.
func ateCancelar<T: Sendable>(
    _ cancelamento: Cancelamento, isolation: isolated (any Actor)? = #isolation,
    _ pedido: () async throws -> T
) async throws -> T {
    let fim: Result<T, any Error>
    do {
        fim = .success(
            try await withTaskCancellationHandler(operation: pedido) {
                try? cancelamento.cancelar()
            })
    } catch {
        fim = .failure(error)
    }
    // Depois do cancelamento, nem a resposta nem o erro do pedido é entregue.
    if try cancelamento.cancelado() { throw ErroCerebro.Cancelado }
    return try fim.get()
}
