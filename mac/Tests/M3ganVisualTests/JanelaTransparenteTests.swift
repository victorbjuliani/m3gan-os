#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Testing

    @testable import M3ganVisual

    /// Guarda o que passou pela janela, no lugar de entregar ao AppKit.
    final class JanelaQueAnota: JanelaTransparente {
        var entregues: [NSEvent.EventType] = []

        override func entrega(_ evento: NSEvent) {
            entregues.append(evento.type)
        }
    }

    /// Conta os cliques que chegam a ela, como um controle que aceita o primeiro clique.
    final class VistaQueConta: NSView {
        var cliques = 0

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) { cliques += 1 }
    }

    @MainActor
    @Suite("Janela transparente")
    struct JanelaTransparenteTests {
        static let quadro = CGRect(x: 40, y: 60, width: 400, height: 300)

        /// Uma tecla e um clique como os que o macOS entrega, sem enviar nada a nenhum app.
        static func eventos() throws -> [CGEvent] {
            let tecla = try #require(
                CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true))
            let clique = try #require(
                CGEvent(
                    mouseEventSource: nil, mouseType: .leftMouseDown,
                    mouseCursorPosition: CGPoint(x: 10, y: 10), mouseButton: .left))
            return [tecla, clique]
        }

        @Test("Não tem borda nem fundo, fica por cima em todos os Spaces e deixa o mouse passar")
        func configuracao() {
            _ = NSApplication.shared
            let janela = JanelaTransparente(quadro: Self.quadro)
            #expect(janela.styleMask.contains(.nonactivatingPanel))
            #expect(
                janela.styleMask.isDisjoint(with: [.titled, .closable, .miniaturizable, .resizable])
            )
            #expect(janela.level == .screenSaver)
            #expect(!janela.isOpaque)
            #expect(janela.backgroundColor == NSColor.clear)
            #expect(!janela.hasShadow)
            #expect(janela.ignoresMouseEvents)
            #expect(!janela.hidesOnDeactivate)
            #expect(
                janela.collectionBehavior.isSuperset(
                    of: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]))
            #expect(janela.frame == Self.quadro)
        }

        @Test("Nunca vira a janela da frente, para o teclado ficar com o app da pessoa")
        func semFoco() {
            _ = NSApplication.shared
            let janela = JanelaTransparente(quadro: Self.quadro)
            #expect(!janela.canBecomeKey)
            #expect(!janela.canBecomeMain)
        }

        @Test("Tecla e clique da pessoa não levam a marca, e os do próprio app levam")
        func marca() throws {
            for evento in try Self.eventos() {
                #expect(!JanelaTransparente.doProprioApp(evento))
                evento.setIntegerValueField(.eventSourceUserData, value: EntradaNaJanela.marca)
                #expect(JanelaTransparente.doProprioApp(evento))
            }
            // O macOS só guarda a primeira marca posta num evento. A de outro programa vai num
            // evento novo.
            for evento in try Self.eventos() {
                evento.setIntegerValueField(.eventSourceUserData, value: EntradaNaJanela.marca + 1)
                #expect(!JanelaTransparente.doProprioApp(evento))
            }
            #expect(!JanelaTransparente.doProprioApp(nil))
        }

        @Test("A janela entrega a tecla e o clique da pessoa e descarta os do próprio app")
        func entrega() throws {
            _ = NSApplication.shared
            let janela = JanelaQueAnota(quadro: Self.quadro)
            for evento in try Self.eventos() {
                let daPessoa = try #require(NSEvent(cgEvent: evento))
                janela.sendEvent(daPessoa)
                #expect(janela.entregues == [daPessoa.type])
                evento.setIntegerValueField(.eventSourceUserData, value: EntradaNaJanela.marca)
                janela.sendEvent(try #require(NSEvent(cgEvent: evento)))
                #expect(janela.entregues == [daPessoa.type])
                janela.entregues = []
            }
            // O que chega com a marca de outro programa passa, como o que a pessoa faz.
            for evento in try Self.eventos() {
                evento.setIntegerValueField(.eventSourceUserData, value: EntradaNaJanela.marca + 1)
                let deOutro = try #require(NSEvent(cgEvent: evento))
                janela.sendEvent(deOutro)
                #expect(janela.entregues == [deOutro.type])
                janela.entregues = []
            }
        }

        @Test("O clique da pessoa chega à vista da janela de verdade, e o do próprio app não")
        func chegaNaVista() throws {
            _ = NSApplication.shared
            let quadro = CGRect(x: 0, y: 0, width: 600, height: 400)
            let janela = JanelaTransparente(quadro: quadro)
            let vista = VistaQueConta(frame: quadro)
            janela.contentView = vista
            // Como fica com o ponteiro em cima de um controle.
            janela.ignoresMouseEvents = false
            janela.orderFrontRegardless()
            defer { janela.orderOut(nil) }
            // O macOS mede o lugar do clique de cima para baixo, e a janela, de baixo para cima.
            let alto = try #require(NSScreen.screens.first).frame.height
            let doApp = try #require(
                CGEvent(
                    mouseEventSource: nil, mouseType: .leftMouseDown,
                    mouseCursorPosition: CGPoint(x: 50, y: alto - 50), mouseButton: .left))
            doApp.setIntegerValueField(.eventSourceUserData, value: EntradaNaJanela.marca)
            let marcado = try #require(NSEvent(cgEvent: doApp))
            janela.sendEvent(marcado)
            #expect(vista.cliques == 0)
            // Entregue direto ao AppKit, o mesmo evento chega à vista. Quem o segura é a trava.
            janela.entrega(marcado)
            #expect(vista.cliques == 1)
            let daPessoa = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: CGPoint(x: 50, y: 50), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: janela.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 1))
            janela.sendEvent(daPessoa)
            #expect(vista.cliques == 2)
        }
    }
#endif
