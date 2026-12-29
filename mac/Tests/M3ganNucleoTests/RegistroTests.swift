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

    @Test("A leitura e as ordens da pessoa chegam ao Swift com os valores certos")
    @MainActor
    func lerEMandar() async throws {
        try await naPasta { pasta in
            let registro = try await Registro.abrir(pasta: pasta)
            #expect(try await registro.ler().ajustes.respondeu == false)
            try await registro.responder(guardar: true)
            let quando = Date(timeIntervalSinceNow: -3600)
            try registro.anotar(meio: .texto, quando: quando)
                .comando(pedido: "desce", app: "com.exemplo.Agenda", feito: true)
            // Venceu há dez dias.
            try registro.anotar(meio: .voz, quando: Date(timeIntervalSinceNow: -100 * 86400))
                .comando(pedido: "sobe", app: nil, feito: false)

            let lido = try await registro.ler()
            let um = try #require(lido.interacoes.first)
            #expect(lido.interacoes.count == 1 && um.id == 1 && um.pedido == "desce")
            #expect(um.origem == .texto && um.dados.resultado == .semConfirmacao)
            #expect(um.dados.apps == ["com.exemplo.Agenda"] && um.dados.passos == 1)
            #expect(abs(um.dados.quando.timeIntervalSince(quando)) < 0.01)
            #expect(um.dados.custoEmMicrodolares == 0 && !um.dados.leuDeFora)
            #expect(um.dados.duracao >= 0 && um.dados.duracao < 60)
            #expect(um.corrige == nil && um.avaliacao == nil && um.trabalho == nil)
            let total = try #require(lido.totais.first)
            #expect(total.origem == .voz && total.resultado == .travou && total.mes.count == 7)
            #expect(total.quantidade == 1 && total.passos == 0 && total.semCusto == 0)
            #expect(total.custoEmMicrodolares == 0 && (0..<60_000).contains(total.duracaoEmMs))
            #expect(!lido.ajustes.pausaSoAteFechar)
            #expect(lido.ajustes.prazoEmDias == 90 && !lido.ajustes.pausado && lido.falhas == 0)
            #expect(lido.ilegiveis.isEmpty)

            await #expect(throws: ErroRegistro.Mudou) { try await registro.apagarTudo(vistos: []) }
            #expect(try await registro.exportar().contains("com.exemplo.Agenda"))
            try await registro.mudarPrazo(dias: 365, vistos: [], ilegiveis: 0)
            try await registro.pausar()
            #expect(try await registro.ler().ajustes.prazoEmDias == 365)
            #expect(try await registro.ler().ajustes.pausado)
            try await registro.voltarAGuardar()
            #expect(try await registro.apagar(id: um.id))
            try await registro.apagarTudo(vistos: [])
            try await registro.esvaziar()
            #expect(try await registro.ler().totais.isEmpty)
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

    /// Abre a outra ponta do cano se alguém já espera nele.
    private nonisolated static func atende(_ cano: String) -> Int32? {
        let ponta = open(cano, O_WRONLY | O_NONBLOCK)
        return ponta < 0 ? nil : ponta
    }

    /// Um cano no lugar do diário do SQLite faz a abertura esperar no disco até alguém abrir a outra
    /// ponta. Quem abre é a thread da tela, e o sistema só deixa enquanto a espera está acontecendo.
    @Test("Abrir não prende a thread da tela", .timeLimit(.minutes(2)))
    @MainActor
    func semPrender() async throws {
        try await naPasta { pasta in
            _ = try await Registro.abrir(pasta: pasta)
            let cano = pasta + "/interacoes.sqlite3-journal"
            // O diário vazio que a primeira abertura deixa.
            try FileManager.default.removeItem(atPath: cano)
            #expect(mkfifo(cano, 0o600) == 0)
            // Se a abertura prender a thread da tela, a espera não acaba. Depois de 50 segundos,
            // outra thread a solta, só para o teste reprovar em vez de travar.
            let atendida = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                guard atendida.wait(timeout: .now() + 50) == .timedOut else { return }
                while Self.atende(cano) == nil { usleep(1000) }
            }
            var acabou = false
            let abertura = Task { @MainActor in
                defer { acabou = true }
                _ = try await Registro.abrir(pasta: pasta)
            }
            var ponta: Int32?
            while ponta == nil, !acabou {
                await Task.yield()
                ponta = Self.atende(cano)
            }
            atendida.signal()
            #expect(ponta != nil, "a abertura acabou sem a thread da tela atender")
            _ = await abertura.result
            ponta.map { _ = close($0) }
        }
    }
}
