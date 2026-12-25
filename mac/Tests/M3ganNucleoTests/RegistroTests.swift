import Foundation
import Testing

import M3ganNucleo

@Suite("Registro pela ponte")
struct RegistroTests {
    private func naPasta(
        isolation: isolated (any Actor)? = #isolation, _ teste: (String) async throws -> Void
    ) async throws {
        let pasta = FileManager.default.temporaryDirectory
            .appendingPathComponent("registro-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        try await teste(pasta.path)
    }

    @Test("Uma tarefa e um comando são anotados sem esperar o disco")
    func anotar() async throws {
        try await naPasta { pasta in
            let registro = try await Registro.abrir(pasta: pasta)
            let modelo = "claude-haiku-5-5"
            let configuracao = ConfiguracaoDoCerebro(
                modeloDaDecisao: modelo, modeloDaConferencia: modelo, limiteDaConferencia: nil)
            let provedor = try ProvedorDeProva(preparo: .responder, decisoes: [])
            let tarefa = try provedor.cerebro(configuracao: configuracao).novaTarefa(
                pedido: "lê a mensagem", anotacao: registro.anotar(meio: .voz, quando: Date()))
            try tarefa.cancelar()
            try registro.anotar(meio: .texto, quando: Date())
                .comando(pedido: "desce", app: "com.apple.mail", feito: true)
            try registro.deFora().anotar(quando: Date()).comando(pedido: "sobe", app: nil, feito: false)
            #expect(try registro.falhas() == 0)
        }
    }

    @Test("O registro que não abre diz por que, em português")
    func naoAbre() async throws {
        let erro = await #expect(throws: ErroRegistro.self) {
            try await Registro.abrir(pasta: "/nao/existe")
        }
        #expect(erro == .SemAcesso)
        #expect(erro?.localizedDescription.hasPrefix("Não consegui abrir o registro.") == true)
    }

    /// A segunda abertura só dá certo se a thread da tela soltar o primeiro registro enquanto ela
    /// espera o disco. Se abrir prendesse a thread, ele só seria solto depois, e ela falharia sempre.
    @Test("Abrir não prende a thread da tela", .timeLimit(.minutes(1)))
    @MainActor
    func semPrender() async throws {
        try await naPasta { pasta in
            // A espera no disco é de um segundo. Outro teste pode segurar a thread da tela por mais
            // do que isso, e aí a volta não diz nada: vale tentar de novo.
            for _ in 0..<10 {
                var primeiro: Registro? = try await Registro.abrir(pasta: pasta)
                var comecou = false
                let segunda = Task { @MainActor in
                    comecou = true
                    return try await Registro.abrir(pasta: pasta)
                }
                while !comecou { await Task.yield() }
                withExtendedLifetime(primeiro) {}
                primeiro = nil
                if case .success = await segunda.result { return }
            }
            Issue.record("A abertura nunca viu o primeiro registro ser solto.")
        }
    }
}
