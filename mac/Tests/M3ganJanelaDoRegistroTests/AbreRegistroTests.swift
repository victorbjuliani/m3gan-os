#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import Testing

    @testable import M3ganJanelaDoRegistro

    @MainActor
    @Suite("Abrir a janela do registro", .serialized)
    struct AbreRegistroTests {
        @Test("Há uma janela só, com título, e ela volta depois de fechada")
        func umaSo() throws {
            _ = NSApplication.shared
            let abre = AbreRegistro(guarda: GuardaDaVista(GuardaDaVista.cheio()))
            #expect(abre.janela == nil)
            abre.mostra()
            let janela = try #require(abre.janela)
            #expect(janela.title == "Registro" && janela.isVisible)
            #expect(janela.delegate === abre && !janela.isReleasedWhenClosed)
            #expect(janela.contentLayoutRect.size == NSSize(width: 860, height: 640))
            #expect(janela.contentMinSize == NSSize(width: 560, height: 420))
            // O Tab precisa passar pelos pedidos, que chegam depois de a janela abrir.
            #expect(janela.autorecalculatesKeyViewLoop)
            abre.mostra()
            #expect(abre.janela === janela)
            janela.close()
            #expect(!janela.isVisible)
            abre.mostra()
            #expect(abre.janela === janela && janela.isVisible)
            janela.close()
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
            #expect(AbreRegistro.grava("{}", em: nil) == .desistiu)
            let lugar = pasta.appendingPathComponent("registro-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: lugar) }
            #expect(AbreRegistro.grava("{}", em: lugar) == .em(lugar.lastPathComponent))
            let nenhum = pasta.appendingPathComponent("nao-existe-\(UUID().uuidString)/x.json")
            #expect(AbreRegistro.grava("{}", em: nenhum) == .falhou)
        }
    }
#endif
