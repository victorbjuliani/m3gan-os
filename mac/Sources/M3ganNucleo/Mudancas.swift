@_exported import Ponte

extension Assistente {
    /// O estado atual e, dali em diante, cada mudança, em ordem.
    ///
    /// Cancelar a tarefa que lê, ou largar a sequência, solta a escuta no Rust. Se a
    /// assistente for solta antes, a sequência termina.
    public func mudancas() throws -> AsyncStream<Mudanca> {
        let (sequencia, continuacao) = AsyncStream.makeStream(of: Mudanca.self)
        let id = try escutar(ouvinte: Repassador(continuacao))
        continuacao.onTermination = { [weak self] _ in
            try? self?.pararDeEscutar(id: id)
        }
        return sequencia
    }
}

private final class Repassador: Ouvinte {
    private let continuacao: AsyncStream<Mudanca>.Continuation

    init(_ continuacao: AsyncStream<Mudanca>.Continuation) {
        self.continuacao = continuacao
    }

    deinit {
        continuacao.finish()
    }

    func mudou(mudanca: Mudanca) {
        continuacao.yield(mudanca)
    }
}
