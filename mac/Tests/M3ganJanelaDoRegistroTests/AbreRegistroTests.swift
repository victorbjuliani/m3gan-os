#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import Testing
    import UniformTypeIdentifiers

    @testable import M3ganJanelaDoRegistro

    @MainActor
    private final class Painel: PainelDeSalvar {
        var nameFieldStringValue = ""
        var allowedContentTypes: [UTType] = []
    }

    @MainActor
    @Suite("Abrir a janela do registro", .serialized)
    struct AbreRegistroTests {
        @Test("Há uma janela só, com título, e ela volta depois de fechada")
        func umaSo() async throws {
            _ = NSApplication.shared
            let abre = AbreRegistro(guarda: GuardaDaVista(GuardaDaVista.cheio()))
            #expect(abre.janela == nil)
            abre.mostra()
            let janela = try #require(abre.janela)
            #expect(janela.title == "Registro" && janela.isVisible)
            #expect(janela.delegate === abre && !janela.isReleasedWhenClosed)
            #expect(janela.contentLayoutRect.size == NSSize(width: 860, height: 640))
            // O Tab precisa passar pelos pedidos, que chegam depois de a janela abrir.
            #expect(janela.autorecalculatesKeyViewLoop)
            abre.mostra()
            #expect(abre.janela === janela)
            // Depois de desenhada, ela não encolhe até sumir.
            try await Task.sleep(for: .seconds(1))
            #expect(janela.contentMinSize == NSSize(width: 560, height: 420))
            #expect(janela.contentLayoutRect.size == NSSize(width: 860, height: 640))
            janela.close()
            #expect(!janela.isVisible)
            abre.mostra()
            #expect(abre.janela === janela && janela.isVisible)
            janela.close()
        }

        @Test("Abrir lê o arquivo, mesmo se o Mac não der o teclado à janela")
        func leAoAbrir() async throws {
            _ = NSApplication.shared
            let guarda = GuardaDaVista(GuardaDaVista.cheio())
            let abre = AbreRegistro(guarda: guarda)
            for _ in 1...2 {
                let antes = await guarda.leituras
                abre.mostra()
                let janela = try #require(abre.janela)
                // Sem o aviso do teclado, só a própria abertura pode ler.
                janela.delegate = nil
                for _ in 0..<1000 where await guarda.leituras == antes {
                    try await Task.sleep(for: .milliseconds(5))
                }
                #expect(await guarda.leituras > antes)
                janela.close()
            }
        }

        @Test("Se o macOS não der o painel, a janela diz que não salvou, e o app continua")
        func semPainel() async throws {
            _ = NSApplication.shared
            let abre = AbreRegistro(guarda: GuardaDaVista(GuardaDaVista.cheio()))
            abre.criaPainel = { nil }
            #expect(await abre.salva("{}") == .falhou)
            abre.mostra()
            #expect(await abre.salva("{}") == .falhou)
            abre.janela?.close()
        }

        @Test("O painel sugere o nome com o dia, e só grava se a pessoa mandar")
        func painel() throws {
            let painel = Painel()
            AbreRegistro.prepara(painel, em: GuardaDaVista.agora)
            #expect(painel.nameFieldStringValue.hasPrefix("registro-2026-12-2"))
            #expect(painel.allowedContentTypes == [.json])
            let lugar = FileManager.default.temporaryDirectory
                .appendingPathComponent("registro-\(UUID().uuidString).json")
            #expect(AbreRegistro.grava("{}", em: lugar, resposta: .cancel) == .desistiu)
            #expect(!FileManager.default.fileExists(atPath: lugar.path))
        }

        @Test("Cada vez que a pessoa volta para a janela, o arquivo é lido de novo")
        func leDeNovo() async throws {
            let guarda = GuardaDaVista(GuardaDaVista.cheio())
            let abre = AbreRegistro(guarda: guarda)
            for vez in 1...2 {
                abre.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
                for _ in 0..<200 where await guarda.leituras < vez {
                    try await Task.sleep(for: .milliseconds(5))
                }
                #expect(await guarda.leituras == vez)
            }
        }

        @Test("Desistir do painel não é falha, e gravar diz o nome do arquivo")
        func grava() throws {
            let pasta = FileManager.default.temporaryDirectory
            #expect(AbreRegistro.grava("{}", em: nil, resposta: .OK) == .desistiu)
            let lugar = pasta.appendingPathComponent("registro-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: lugar) }
            #expect(AbreRegistro.grava("{}", em: lugar, resposta: .OK) == .em(lugar.lastPathComponent))
            let nenhum = pasta.appendingPathComponent("nao-existe-\(UUID().uuidString)/x.json")
            #expect(AbreRegistro.grava("{}", em: nenhum, resposta: .OK) == .falhou)
        }
    }
#endif
