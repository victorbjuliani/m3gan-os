#if canImport(AppKit)
    import AppKit
#endif
import Foundation
import M3ganNucleo
import M3ganRegistro
import Testing

@testable import M3ganRegistroNoDisco

@MainActor
@Suite("A janela e o app sobre o registro de verdade")
struct RegistroNoDiscoTests {
    private func naPasta(_ teste: @MainActor (String) async throws -> Void) async throws {
        let pasta = FileManager.default.temporaryDirectory
            .appendingPathComponent("no-disco-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        try await teste(pasta.path)
    }

    private func registro(_ pasta: String) -> RegistroNoDisco {
        RegistroNoDisco(pasta: pasta) { $0 == "com.exemplo.Agenda" ? "Agenda" : nil }
    }

    /// Abre um arquivo que acabou de fechar. Quem o solta é outra thread, um pouco depois.
    private func reabre(_ pasta: String) async -> RegistroNoDisco {
        let registro = registro(pasta)
        for _ in 0..<30 {
            if (try? await registro.ler()) != nil { break }
        }
        return registro
    }

    /// Um comando que a pessoa pediu há tantos dias.
    private func pede(
        _ registro: RegistroNoDisco, _ pedido: String, app: String? = nil, dias: Double = 0,
        meio: Meio = .voz
    ) throws {
        let anotacao = registro.anota(meio, quando: Date(timeIntervalSinceNow: -86400 * dias))
        try #require(anotacao).comando(pedido: pedido, app: app, feito: true)
    }

    @Test("Nenhum pedido é guardado antes do sim, nem depois do não")
    func soComOSim() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            let janela = JanelaDoRegistro(guarda: registro)
            // Sem abrir o arquivo, nada é anotado, e o pedido segue.
            #expect(registro.anota(.voz) == nil)
            await registro.inicia()
            try pede(registro, "antes de abrir a janela")
            await janela.atualiza()
            #expect(janela.pergunta == .primeiraVez && janela.registro.pedidos.isEmpty)
            let pendente = try #require(registro.anota(.texto))
            await janela.desiste()
            #expect(janela.registro.respondeu && janela.registro.pausado)
            try pede(registro, "depois do não")
            await janela.voltaAGuardar()
            // Foi feito antes do sim.
            try pendente.comando(pedido: "antes da resposta", app: nil, feito: true)
            await janela.atualiza()
            #expect(janela.registro.pedidos.isEmpty)
            try pede(registro, "depois do sim")
            await janela.atualiza()
            #expect(janela.registro.pedidos.map(\.texto) == ["depois do sim"])
        }
    }

    @Test("A janela mostra o que está no arquivo, com o nome de cada app")
    func leitura() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            let janela = JanelaDoRegistro(guarda: registro)
            await janela.atualiza()
            await janela.confirma()
            try pede(registro, "abre a agenda", app: "com.exemplo.Agenda")
            try pede(registro, "abre o outro", app: "com.exemplo.Sumido", meio: .texto)
            let antigo = try #require(
                registro.anota(.voz, quando: Date(timeIntervalSinceNow: -86400 * 100)))
            try await Task.sleep(for: .milliseconds(100))
            try antigo.comando(pedido: "um antigo", app: nil, feito: true)
            await janela.atualiza()
            let pedidos = janela.registro.pedidos
            #expect(pedidos.map(\.apps) == [["com.exemplo.Sumido"], ["Agenda"]])
            #expect(pedidos.map(\.texto) == ["abre o outro", "abre a agenda"])
            #expect(pedidos.map(\.origem) == [.texto, .voz])
            #expect(pedidos.allSatisfy { $0.resultado == .semConfirmacao })
            #expect(pedidos.allSatisfy { $0.custo == 0 && $0.passos == 1 && !$0.leuDeFora })
            let total = try #require(janela.registro.totais.first)
            #expect(total.pedidos == 1 && total.custo == 0 && total.semCusto == 0)
            // Em segundos.
            #expect(total.duracao >= 0.1 && total.duracao < 60)
            #expect(janela.registro.prazo == 90 && janela.registro.falhas == 0)
            #expect(janela.registro.ilegiveis.isEmpty && janela.meses.first?.custo == "US$ 0")
        }
    }

    @Test("Cada botão da janela chega ao arquivo")
    func ordens() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            let janela = JanelaDoRegistro(guarda: registro)
            await janela.atualiza()
            await janela.confirma()
            for (pedido, dias) in [("de quarenta dias", 40.0), ("um", 0), ("dois", 0)] {
                try pede(registro, pedido, dias: dias)
            }
            await janela.atualiza()
            let um = try #require(janela.registro.pedidos.first { $0.texto == "um" })
            await janela.pede(.apagar(um.id))
            await janela.confirma()
            #expect(janela.registro.pedidos.map(\.texto) == ["dois", "de quarenta dias"])
            await janela.pede(.prazo(30))
            #expect(janela.pergunta == .prazo(30))
            await janela.confirma()
            #expect(janela.registro.pedidos.map(\.texto) == ["dois"] && janela.registro.prazo == 30)
            await janela.pede(.exportar)
            #expect(await janela.confirma()?.contains("dois") == true)
            await janela.pausa()
            #expect(janela.registro.pausado && !janela.registro.pausaSoAteFechar)
            try pede(registro, "na pausa")
            await janela.pede(.apagarTudo)
            await janela.confirma()
            #expect(janela.registro.pedidos.isEmpty && janela.registro.totais.isEmpty)
            #expect(janela.registro.pausado && janela.registro.prazo == 30)
        }
    }

    @Test("Se os pedidos não são os que a pessoa viu, nada é apagado")
    func mudou() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            try await registro.responder(guardar: true)
            try pede(registro, "um")
            await #expect(throws: Mudou.self) { try await registro.apagarTudo(vistos: []) }
            await #expect(throws: Mudou.self) { try await registro.mudarPrazo(dias: 0, vistos: [], ilegiveis: 0) }
            await #expect(throws: (any Error).self) {
                try await registro.mudarPrazo(dias: 70_000, vistos: [], ilegiveis: 0)
            }
            #expect(try await registro.ler().pedidos.count == 1)
        }
    }

    @Test("O que foi pedido até o app fechar está lá quando ele abre de novo")
    func fechar() async throws {
        try await naPasta { pasta in
            let antes = registro(pasta)
            try await antes.responder(guardar: true)
            for numero in 1...20 { try pede(antes, "pedido \(numero)") }
            antes.limite = .seconds(60)
            await antes.fecha().value
            // Fechado, não anota nem abre de novo.
            #expect(antes.anota(.voz) == nil)
            await #expect(throws: (any Error).self) { try await antes.ler() }

            #expect(try await reabre(pasta).ler().pedidos.count == 20)
        }
    }

    @Test("Fechar de novo espera a mesma gravação")
    func fecharDuasVezes() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            await registro.inicia()
            #expect(registro.fecha() == registro.fecha())
        }
    }

    @Test("Com uma gravação que não acaba, o app sai no limite", .timeLimit(.minutes(2)))
    func limite() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            #expect(registro.limite == .seconds(5))
            await registro.inicia()
            let (nunca, fim) = AsyncStream.makeStream(of: Void.self)
            registro.grava = { _ in for await _ in nunca {} }
            registro.limite = .milliseconds(1)
            await registro.fecha().value
            fim.finish()
        }
    }

    @Test("Com tudo gravado, o app não espera o limite", .timeLimit(.minutes(2)))
    func semEsperar() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            await registro.inicia()
            registro.limite = .seconds(86400)
            await registro.fecha().value
        }
    }

    /// Só sai da memória depois do `sinal`. Quem a solta na thread que daria o sinal espera à toa.
    private final class Sonda: Sendable {
        let sinal = DispatchSemaphore(value: 0)
        let saiu: DispatchSemaphore
        init(_ saiu: DispatchSemaphore) { self.saiu = saiu }
        deinit { if sinal.wait(timeout: .now() + 5) == .success { saiu.signal() } }
    }

    @Test("Soltar o registro não espera o disco na thread da tela")
    func soltaFora() {
        let saiu = DispatchSemaphore(value: 0)
        var um: SoltaFora<Sonda>? = SoltaFora(Sonda(saiu))
        let sinal = um?.usa { $0.sinal }
        um = nil
        sinal?.signal()
        #expect(saiu.wait(timeout: .now() + 30) == .success)
    }

    @Test("O que a ponte lê chega inteiro à janela")
    func conversao() {
        let quando = Date(timeIntervalSince1970: 1_798_113_600)
        func pedido(
            _ id: Int64, _ origem: Ponte.Origem, _ resultado: Ponte.Resultado,
            nota: Avaliacao? = nil
        ) -> Interacao {
            Interacao(
                id: id, origem: origem, pedido: "pedido \(id)",
                dados: Dados(
                    quando: quando, apps: ["com.exemplo.Agenda"], passos: 4, resultado: resultado,
                    duracao: 2.5, custoEmMicrodolares: 70, leuDeFora: id == 1),
                corrige: id == 1 ? 9 : nil, avaliacao: nota, trabalho: id == 1 ? "lista" : nil)
        }
        let lido = M3ganRegistro.Registro(
            Leitura(
                interacoes: [
                    pedido(1, .voz, .concluido, nota: .boa), pedido(2, .texto, .parado, nota: .ruim),
                    pedido(3, .outroPrograma, .recusado), pedido(4, .voz, .travou),
                    pedido(5, .voz, .semConfirmacao),
                ],
                totais: [
                    Ponte.Total(
                        mes: "2026-09", origem: .voz, resultado: .concluido, quantidade: 3, passos: 8,
                        duracaoEmMs: 1500, custoEmMicrodolares: 210, semCusto: 2)
                ],
                ajustes: Ajustes(
                    pausado: true, pausaSoAteFechar: true, prazoEmDias: 30, respondeu: true),
                ilegiveis: [quando], falhas: 6), nomes: ["com.exemplo.Agenda": "Agenda"])
        #expect(
            lido.pedidos.first
                == Pedido(
                    id: 1, quando: quando, origem: .voz, texto: "pedido 1", apps: ["Agenda"],
                    passos: 4, resultado: .concluido, duracao: 2.5, custo: 70, leuDeFora: true,
                    corrige: 9, nota: .boa, trabalho: "lista"))
        #expect(lido.pedidos.map(\.origem) == [.voz, .texto, .outroPrograma, .voz, .voz])
        #expect(
            lido.pedidos.map(\.resultado)
                == [.concluido, .parado, .recusado, .travou, .semConfirmacao])
        #expect(lido.pedidos.map(\.nota) == [.boa, .ruim, nil, nil, nil])
        #expect(lido.pedidos.last?.leuDeFora == false && lido.pedidos.last?.corrige == nil)
        #expect(
            lido.totais == [
                M3ganRegistro.Total(
                    mes: "2026-09", pedidos: 3, passos: 8, duracao: 1.5, custo: 210, semCusto: 2)
            ])
        #expect(lido.pausado && lido.pausaSoAteFechar && lido.respondeu && lido.prazo == 30)
        #expect(lido.falhas == 6 && lido.ilegiveis == [quando])
    }

    @Test("O que se sabe do arquivo danificado chega inteiro à janela")
    func conversaoDoEstrago() {
        #expect(
            Danificado(
                Estrago(
                    ids: [7, 9], temTotais: true, pausado: false, respondeu: true,
                    prazoEmDias: 30))
                == Danificado(
                    pedidos: [7, 9], temTotais: true, pausado: false, respondeu: true,
                    prazo: 30))
        #expect(
            Danificado(
                Estrago(
                    ids: nil, temTotais: false, pausado: true, respondeu: false, prazoEmDias: nil))
                == Danificado(
                    pedidos: nil, temTotais: false, pausado: true, respondeu: false,
                    prazo: nil))
    }

    #if canImport(AppKit)
        /// A fila da thread da tela fica parada, e só o laço de eventos anda, como na saída real.
        private func andaSoOLaco(ate acabou: () -> Bool) {
            let fim = Date(timeIntervalSinceNow: 60)
            while !acabou(), Date() < fim {
                RunLoop.main.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.05))
            }
        }

        /// Lido direto do arquivo, porque abrir o registro esperaria a gravação.
        private func gravou(_ texto: String, em pasta: String) -> Bool {
            let arquivo = URL(fileURLWithPath: pasta).appendingPathComponent("interacoes.sqlite3")
            return (try? Data(contentsOf: arquivo))?.range(of: Data(texto.utf8)) != nil
        }

        @Test("O app só sai depois de gravar, e abre de novo com tudo")
        func saida() async throws {
            try await naPasta { pasta in
                let registro = registro(pasta)
                try await registro.responder(guardar: true)
                for numero in 1...200 { try pede(registro, "pedido \(numero)") }
                // Para o limite não cortar a gravação num Mac lento.
                registro.limite = .seconds(60)
                var respostas: [Bool] = []
                let saida = SaidaDoApp(registro) { respostas.append(gravou("pedido 200", em: pasta)) }
                #expect(saida.applicationShouldTerminate(.shared) == .terminateLater)
                #expect(respostas == [])
                andaSoOLaco { !respostas.isEmpty }
                #expect(respostas == [true])
                #expect(try await reabre(pasta).ler().pedidos.count == 200)
            }
            #expect(SaidaDoApp(nil).applicationShouldTerminate(.shared) == .terminateNow)
        }

        @Test("Se o app sai sem esperar a resposta, o que falta é gravado antes")
        func saidaSemEspera() async throws {
            try await naPasta { pasta in
                let registro = registro(pasta)
                try await registro.responder(guardar: true)
                for numero in 1...200 { try pede(registro, "pedido \(numero)") }
                // Para o limite não cortar a gravação num Mac lento.
                registro.limite = .seconds(60)
                let saida = SaidaDoApp(registro) {}
                #expect(saida.applicationShouldTerminate(.shared) == .terminateLater)
                saida.applicationWillTerminate(
                    Notification(name: NSApplication.willTerminateNotification))
                #expect(gravou("pedido 200", em: pasta))
            }
        }

        @Test("O nome do app é o que o Mac mostra, e quem não está instalado não tem nome")
        func nome() {
            #expect(RegistroNoDisco.nome("com.apple.finder") == "Finder")
            #expect(RegistroNoDisco.nome("com.exemplo.NaoExiste") == nil)
        }
    #endif

    @Test("Fechar enquanto o arquivo ainda abre não o deixa aberto")
    func fecharAbrindo() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            let abertura = Task { await registro.inicia() }
            await Task.yield()
            await registro.fecha().value
            await abertura.value
            #expect(registro.anota(.voz) == nil)
            let lido = try await reabre(pasta).ler()
            #expect(!lido.respondeu)
        }
    }

    @Test("Com o arquivo em uso ou de versão mais nova, a janela diz qual, e tenta de novo depois")
    func semAcesso() async throws {
        try await naPasta { pasta in
            let outra = registro(pasta)
            await outra.inicia()
            let registro = registro(pasta)
            let janela = JanelaDoRegistro(guarda: registro)
            await janela.atualiza()
            #expect(janela.tela == .semAcesso && registro.anota(.voz) == nil)
            await outra.fecha().value
            await janela.atualiza()
            #expect(janela.tela == .aberta)

            // O SQLite guarda a versão do arquivo nestes quatro bytes.
            await registro.fecha().value
            let lugar = URL(fileURLWithPath: pasta).appendingPathComponent("interacoes.sqlite3")
            var arquivo = try Data(contentsOf: lugar)
            arquivo.replaceSubrange(60..<64, with: [0, 0, 3, 231])
            try arquivo.write(to: lugar)
            let nova = JanelaDoRegistro(guarda: self.registro(pasta))
            await nova.atualiza()
            #expect(nova.tela == .versaoMaisNova)
        }
    }

    @Test("O pedido feito enquanto a janela lê também é anotado")
    func pedidoDuranteALeitura() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            try await registro.responder(guardar: true)
            for numero in 1...50 {
                let leitura = Task { try await registro.ler() }
                await Task.yield()
                try pede(registro, "pedido \(numero)")
                _ = try await leitura.value
            }
            #expect(try await registro.ler().pedidos.count == 50)
        }
    }

    @Test("O arquivo que nem abre por dano sai com o sim da pessoa, e o registro pergunta de novo")
    func naoAbre() async throws {
        try await naPasta { pasta in
            let antes = registro(pasta)
            try await antes.responder(guardar: true)
            try pede(antes, "girassol")
            await antes.fecha().value
            let lugar = URL(fileURLWithPath: pasta).appendingPathComponent("interacoes.sqlite3")
            var arquivo = try Data(contentsOf: lugar)
            arquivo.replaceSubrange(0..<100, with: Data(count: 100))
            try arquivo.write(to: lugar)

            let registro = registro(pasta)
            let janela = JanelaDoRegistro(guarda: registro)
            // Quem solta o arquivo de antes é outra thread, um pouco depois.
            for _ in 0..<30 where janela.tela != .danificado { await janela.atualiza() }
            #expect(janela.tela == .danificado && registro.anota(.voz) == nil)
            await janela.pede(.apagarTudo)
            #expect(janela.quadro?.titulo == "Apagar o registro sem ver a lista?")
            #expect(janela.quadro?.pontos.first?.hasPrefix("Falta a sua resposta") == true)
            #expect(
                janela.quadro?.paragrafos.first?.contains("com os totais dos meses antigos") == true)
            await janela.desiste()
            #expect(try Data(contentsOf: lugar) == arquivo)
            await janela.pede(.apagarTudo)
            await janela.confirma()
            #expect(janela.tela == .aberta && janela.vazia && janela.pergunta == .primeiraVez)
            #expect(try Data(contentsOf: lugar).range(of: Data("girassol".utf8)) == nil)
            try pede(registro, "cedo")
            await janela.confirma()
            try pede(registro, "depois")
            #expect(try await registro.ler().pedidos.map(\.texto) == ["depois"])
        }
    }

    @Test("Se a lista não se lê, a janela diz que nada é guardado, e é verdade")
    func listaIlegivel() async throws {
        try await naPasta { pasta in
            let antes = registro(pasta)
            try await antes.responder(guardar: true)
            for numero in 1...4 { try pede(antes, "pedido \(numero)") }
            await antes.fecha().value
            // A tabela dos pedidos está na segunda página. Aqui a página perde a conta das linhas, e um
            // pedido aparece duas vezes. Só a conta teria conserto.
            let lugar = URL(fileURLWithPath: pasta).appendingPathComponent("interacoes.sqlite3")
            var arquivo = try Data(contentsOf: lugar)
            #expect(arquivo[4096 + 4] == 4)
            arquivo[4096 + 4] = 5
            arquivo.replaceSubrange(4096 + 10..<4096 + 12, with: arquivo[4096 + 8..<4096 + 10])
            try arquivo.write(to: lugar)

            let registro = registro(pasta)
            let janela = JanelaDoRegistro(guarda: registro)
            // Quem solta o arquivo de antes é outra thread, um pouco depois.
            for _ in 0..<30 {
                await registro.inicia()
                if registro.anota(.voz) != nil { break }
            }
            #expect(registro.anota(.voz) != nil)
            await janela.atualiza()
            #expect(janela.tela == .danificado)
            #expect(registro.anota(.voz) == nil)
            // A pessoa apaga sem ver a lista, e o registro volta a guardar.
            await janela.pede(.apagarTudo)
            #expect(janela.quadro?.titulo == "Apagar o registro sem ver a lista?")
            await janela.confirma()
            #expect(janela.tela == .aberta && janela.vazia && registro.anota(.voz) != nil)
            await #expect(throws: Mudou.self) { try await registro.apagarSemVer() }
        }
    }

    @Test("Com dois pedidos de número igual no arquivo, o primeiro sim apaga tudo")
    func numeroRepetido() async throws {
        try await naPasta { pasta in
            let antes = registro(pasta)
            try await antes.responder(guardar: true)
            for numero in 1...4 { try pede(antes, "girassol \(numero)") }
            antes.limite = .seconds(60)
            await antes.fecha().value
            // Na segunda página, o último pedido passa a ter o número do anterior, que vem logo depois
            // do tamanho dele.
            let lugar = URL(fileURLWithPath: pasta).appendingPathComponent("interacoes.sqlite3")
            var arquivo = try Data(contentsOf: lugar)
            var onde = 4096 + Int(arquivo[4096 + 14]) << 8 + Int(arquivo[4096 + 15])
            while arquivo[onde] & 0x80 != 0 { onde += 1 }
            try #require(arquivo[onde + 1] == 4)
            arquivo[onde + 1] = 3
            try arquivo.write(to: lugar)

            let janela = JanelaDoRegistro(guarda: await reabre(pasta))
            await janela.atualiza()
            #expect(janela.registro.pedidos.count == 4)
            await janela.pede(.apagarTudo)
            #expect(
                janela.quadro?.paragrafos == ["Saem do arquivo 4 pedidos. Não dá para desfazer."])
            await janela.confirma()
            #expect(janela.vazia && janela.pergunta == nil && janela.aviso?.falhou == false)
            #expect(try Data(contentsOf: lugar).range(of: Data("girassol".utf8)) == nil)
        }
    }

    @Test("O item que não se lê no arquivo só sai com o prazo novo depois do sim")
    func ilegivelNoPrazo() async throws {
        try await naPasta { pasta in
            let antes = registro(pasta)
            try await antes.responder(guardar: true)
            try pede(antes, "girassol")
            antes.limite = .seconds(60)
            await antes.fecha().value
            // Uma origem que não existe.
            let lugar = URL(fileURLWithPath: pasta).appendingPathComponent("interacoes.sqlite3")
            var arquivo = try Data(contentsOf: lugar)
            let origem = try #require(arquivo.range(of: Data("voz".utf8), in: 4096..<8192))
            arquivo.replaceSubrange(origem, with: Data("vox".utf8))
            try arquivo.write(to: lugar)

            let janela = JanelaDoRegistro(guarda: await reabre(pasta))
            await janela.atualiza()
            #expect(janela.registro.pedidos.isEmpty)
            let achado = try #require(janela.registro.ilegiveis.first)
            #expect(abs(achado.timeIntervalSinceNow) < 3600)
            await janela.pede(.prazo(0))
            #expect(janela.quadro?.sim == "Mudar o prazo" && janela.registro.ilegiveis.count == 1)
            await janela.confirma()
            #expect(janela.registro.ilegiveis.isEmpty && janela.registro.prazo == 0)
            #expect(try Data(contentsOf: lugar).range(of: Data("girassol".utf8)) == nil)
        }
    }

    @Test("Duas leituras ao mesmo tempo abrem o arquivo uma vez só")
    func juntas() async throws {
        try await naPasta { pasta in
            let registro = registro(pasta)
            async let uma = registro.ler()
            async let outra = registro.ler()
            let lidos = try await [uma, outra]
            #expect(lidos.allSatisfy { !$0.respondeu })
        }
    }
}
