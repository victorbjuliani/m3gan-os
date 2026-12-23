import Foundation
import Testing

@testable import M3ganNucleo

private let haiku = "claude-haiku-5-5"
private let chave = "sk-inventada-1234567890"

/// Sem limite para conferir o fim, porque nenhum foi aprovado.
private func configuracao(limites: [String: Double] = [haiku: 0.9]) -> ConfiguracaoDoCerebro {
    ConfiguracaoDoCerebro(
        modeloDoPlano: haiku, modeloDaEscolha: haiku, limites: limites,
        modeloDaConferencia: haiku, limiteDaConferencia: nil)
}

@Suite("Comando simples pela ponte")
struct ComandoTests {
    @Test("A fala vira comando pronto ou o aviso de que precisa do modelo")
    func fala() throws {
        #expect(
            try reconhecerFalaAAssistente(falaFinal: "abre o Chrome", appAtivo: nil)
                == .comando(.abrirApp(nome: "Google Chrome")))
        #expect(
            try reconhecerFalaAAssistente(falaFinal: "nova aba", appAtivo: "Safari")
                == .comando(.apertar(teclas: ["cmd", "t"])))
        #expect(
            try reconhecerFalaAAssistente(falaFinal: "nova aba", appAtivo: nil) == .precisaDoModelo)
    }
}

@Suite("Cérebro pela ponte")
struct CerebroTests {
    @Test("Modelo sem limite é recusado ao ligar")
    func semLimite() async throws {
        let erro = await #expect(throws: ErroCerebro.self) {
            try await Cerebro.ligar(chave: chave, configuracao: configuracao(limites: [:]))
        }
        #expect(erro == .SemLimite(modelo: haiku))
        // O texto que a pessoa lê, e não o nome do erro.
        let texto = "O modelo claude-haiku-5-5 está sem um limite de confiança entre 0 e 1 na configuração."
        #expect(erro?.localizedDescription == texto)
    }

    @Test("A chave não aparece no erro nem na descrição do que foi ligado")
    func chaveEscondida() async throws {
        let cerebro = try await Cerebro.ligar(chave: chave, configuracao: configuracao())
        let erro = await #expect(throws: ErroCerebro.self) {
            try await Cerebro.ligar(chave: chave + " ", configuracao: configuracao(limites: [:]))
        }
        let recusada = await #expect(throws: ErroCerebro.self) {
            try await Cerebro.ligar(chave: chave + " x", configuracao: configuracao())
        }
        for algo in [cerebro, try #require(erro), try #require(recusada)] as [Any] {
            var despejo = String(describing: algo) + String(reflecting: algo)
            dump(algo, to: &despejo)
            #expect(!despejo.contains("inventada"))
        }
    }

    @Test("Preparar responde, e a falha do modelo e o pânico chegam como erro")
    func preparar() async throws {
        let pronto = try ProvedorDeProva(preparo: .responder)
        try await pronto.cerebro(configuracao: configuracao()).preparar()

        let recusa = try ProvedorDeProva(preparo: .recusarChave)
        let texto = "A chave de acesso ao modelo de IA não foi aceita. Confira a chave nas configurações."
        await #expect(throws: ErroCerebro.Modelo(texto: texto)) {
            try await recusa.cerebro(configuracao: configuracao()).preparar()
        }

        let panico = try ProvedorDeProva(preparo: .entrarEmPanico)
        await #expect(throws: ErroCerebro.Interno) {
            try await panico.cerebro(configuracao: configuracao()).preparar()
        }
    }

    @Test("Cancelar a tarefa fecha o pedido, sem prender a thread da tela", .timeLimit(.minutes(1)))
    @MainActor
    func cancelar() async throws {
        let provedor = try ProvedorDeProva(preparo: .prender)
        let cerebro = try provedor.cerebro(configuracao: configuracao())
        let espera = Task { @MainActor in try await cerebro.preparar() }
        while try provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        espera.cancel()
        let limite = ContinuousClock.now + .seconds(5)
        while try provedor.abertos() > 0, ContinuousClock.now < limite {
            try await Task.sleep(for: .milliseconds(1))
        }
        // Se o pedido ficou aberto, a espera abaixo não acabaria.
        try #require(try provedor.abertos() == 0)
        await #expect(throws: ErroCerebro.Cancelado) { try await espera.value }
    }

    @Test("Tarefa já cancelada não recebe a resposta", .timeLimit(.minutes(1)))
    func jaCancelada() async throws {
        let cerebro = try ProvedorDeProva(preparo: .responder).cerebro(configuracao: configuracao())
        for _ in 0..<100 {
            let espera = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await cerebro.preparar()
            }
            await #expect(throws: ErroCerebro.Cancelado) { try await espera.value }
        }
    }

    @Test("Resposta ou erro que chega junto com o cancelamento é descartado", arguments: [true, false])
    func juntos(falha: Bool) async throws {
        let espera = Task {
            try await ateCancelar(Cancelamento()) {
                withUnsafeCurrentTask { $0?.cancel() }
                if falha { throw ErroCerebro.Interno }
                return "resposta"
            }
        }
        await #expect(throws: ErroCerebro.Cancelado) { try await espera.value }
    }

    @Test("Preparar que termina com a thread da tela ocupada não responde depois de cancelado")
    @MainActor
    func prepararPronto() async throws {
        let provedor = try ProvedorDeProva(preparo: .responderDepois)
        let cerebro = try provedor.cerebro(configuracao: configuracao())
        let espera = Task { @MainActor in try await cerebro.preparar() }
        while try provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        try responderComATelaOcupada(provedor)
        espera.cancel()
        await #expect(throws: ErroCerebro.Cancelado) { try await espera.value }
    }
}

/// A resposta sai e volta ao Swift sem que a thread da tela, ocupada aqui, possa lê-la.
@MainActor func responderComATelaOcupada(_ provedor: ProvedorDeProva) throws {
    try provedor.liberar()
    while try provedor.abertos() > 0 { usleep(1_000) }
    usleep(100_000)
}
