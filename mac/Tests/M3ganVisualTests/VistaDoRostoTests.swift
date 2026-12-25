#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal
    import Testing

    @testable import M3ganVisual

    /// Uma janela que diz ter a escala que o teste quer, porque a tela da CI não é Retina.
    final class JanelaComEscala: NSWindow {
        var escala: CGFloat = 1
        override var backingScaleFactor: CGFloat { escala }
    }

    @MainActor
    @Suite(
        "Vista do rosto", .serialized,
        .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
    struct VistaDoRostoTests {
        static func janela(escala: CGFloat = 1) -> JanelaComEscala {
            _ = NSApplication.shared
            let janela = JanelaComEscala(
                contentRect: CGRect(x: 40, y: 40, width: 300, height: 300),
                styleMask: [.borderless], backing: .buffered, defer: false)
            janela.isReleasedWhenClosed = false
            janela.escala = escala
            return janela
        }

        static func vista(_ expressao: Expressao = .esperando) throws -> VistaDoRosto {
            VistaDoRosto(
                frame: CGRect(x: 20, y: 20, width: 250, height: 250), pintor: try Pintor(),
                pose: Pose(expressao, semMovimento: true))
        }

        @Test("A camada é do Metal, com fundo transparente e os pixels da vista")
        func camada() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            // A vista já nasce com a camada do Metal, antes de entrar numa janela.
            #expect(vista.layer is CAMetalLayer)
            janela.contentView?.addSubview(vista)
            let camada = try #require(vista.layer as? CAMetalLayer)
            #expect(!camada.isOpaque)
            #expect(camada.pixelFormat == Pintor.formato)
            #expect(camada.device != nil)
            #expect(camada.contentsScale == 1)
            #expect(camada.drawableSize == CGSize(width: 250, height: 250))
            // O aviso de entrada na janela, sozinho, acerta o tamanho do desenho.
            camada.drawableSize = CGSize(width: 10, height: 10)
            vista.viewDidMoveToWindow()
            #expect(camada.drawableSize == CGSize(width: 250, height: 250))
        }

        @Test("Só desenha de novo quando a pose ou o tamanho muda")
        func soQuandoMuda() throws {
            let janela = Self.janela()
            defer { janela.orderOut(nil) }
            let vista = try Self.vista()
            janela.contentView?.addSubview(vista)
            janela.orderFrontRegardless()
            let pintor = vista.pintor
            #expect(pintor.desenhos == 1)
            // A mesma pose, o aviso de escala sem mudança e o mesmo tamanho não pedem desenho.
            vista.pose = Pose(.esperando, semMovimento: true)
            vista.viewDidChangeBackingProperties()
            vista.setFrameSize(NSSize(width: 250, height: 250))
            #expect(pintor.desenhos == 1)
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(pintor.desenhos == 2)
            vista.setFrameSize(NSSize(width: 200, height: 180))
            #expect(pintor.desenhos == 3)
            #expect(
                (vista.layer as? CAMetalLayer)?.drawableSize == CGSize(width: 200, height: 180))
            // Cinco poses seguidas, sem esperar a tela: cinco desenhos.
            for expressao in [Expressao.pensando, .trabalhando, .concluido, .parei, .surfe] {
                vista.pose = Pose(expressao, semMovimento: true)
            }
            #expect(pintor.desenhos == 8)
            // Todo desenho da vista vai para a tela.
            #expect(pintor.mostrados == 8)
        }

        @Test("Numa tela com o dobro dos pixels, o desenho tem o dobro de lado")
        func retina() throws {
            let janela = Self.janela(escala: 2)
            let vista = try Self.vista()
            janela.contentView?.addSubview(vista)
            let camada = try #require(vista.layer as? CAMetalLayer)
            #expect(camada.contentsScale == 2)
            #expect(camada.drawableSize == CGSize(width: 500, height: 500))
            #expect(vista.pintor.desenhos == 1)
            // A janela vai para uma tela comum: o desenho é refeito com os pixels dela.
            janela.escala = 1
            vista.viewDidChangeBackingProperties()
            #expect(camada.contentsScale == 1)
            #expect(camada.drawableSize == CGSize(width: 250, height: 250))
            #expect(vista.pintor.desenhos == 2)
        }

        @Test("Fora de uma janela, não desenha. Ao entrar, desenha a pose que estiver valendo")
        func foraDaJanela() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            let pintor = vista.pintor
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(pintor.desenhos == 0)
            janela.contentView?.addSubview(vista)
            #expect(pintor.desenhos == 1)
            vista.removeFromSuperview()
            vista.pose = Pose(.pensando, semMovimento: true)
            #expect(pintor.desenhos == 1)
            janela.contentView?.addSubview(vista)
            #expect(pintor.desenhos == 2)
            #expect(pintor.mostrados == 2)
        }
    }
#endif
