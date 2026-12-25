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

    @Test("Abrir não prende a thread da tela", .timeLimit(.minutes(1)))
    @MainActor
    func semPrender() async throws {
        try await naPasta { pasta in
            // Aberto aqui, o arquivo faz a segunda abertura esperar um segundo no disco.
            let aberto = try await Registro.abrir(pasta: pasta)
            var acabou = false
            let segunda = Task { @MainActor in
                defer { acabou = true }
                _ = try await Registro.abrir(pasta: pasta)
            }
            var voltas = 0
            while !acabou {
                voltas += 1
                try await Task.sleep(for: .milliseconds(5))
            }
            await #expect(throws: ErroRegistro.SemAcesso) { try await segunda.value }
            #expect(voltas > 20)
            withExtendedLifetime(aberto) {}
        }
    }
}
