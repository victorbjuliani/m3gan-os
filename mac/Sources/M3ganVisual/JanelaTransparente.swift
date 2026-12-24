#if canImport(AppKit)
    import AppKit
    import M3ganPresenca

    /// A janela que cobre um monitor, por cima dos outros apps. Não tem borda nem fundo, nunca
    /// vira a janela da frente e deixa o mouse passar, até `Janelas` ligar o mouse dela.
    ///
    /// A configuração e o descarte da entrada marcada partem do `OverlayPanel` do Freefall, em
    /// `vendor/freefall/app/Sources/FreefallClient/UI/Overlay.swift`, e a leitura da marca, de
    /// `InjectedInput.isOurs`. Copyright (c) 2026 Freefall contributors, licença MIT, com o
    /// aviso inteiro em `vendor/freefall/LICENSE`. Aqui a janela nunca vira a da frente, o que
    /// aparece no compartilhamento de tela fica no padrão do macOS e a marca vale para qualquer
    /// tipo de evento.
    class JanelaTransparente: NSPanel {
        init(quadro: CGRect) {
            super.init(
                contentRect: quadro, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            level = .screenSaver
            isOpaque = false
            backgroundColor = .clear
            hasShadow = false
            ignoresMouseEvents = true
            isReleasedWhenClosed = false
            hidesOnDeactivate = false
            collectionBehavior = [
                .canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle,
            ]
            setFrame(quadro, display: false)
        }

        // O app da pessoa continua na frente e com o teclado.
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }

        /// Descarta o clique e a tecla do próprio app que chegam por aqui, para a assistente não
        /// responder ao próprio pedido. A trava cobre só este caminho. Fica fora o que chega por
        /// outro, como o evento que um controle apertado lê sozinho e a ação de Acessibilidade.
        /// O botão de confirmação tem de cobrir isso.
        override func sendEvent(_ evento: NSEvent) {
            if Self.doProprioApp(evento.cgEvent) { return }
            entrega(evento)
        }

        /// O caminho normal do AppKit. Fica à parte para o teste ver o que passou.
        func entrega(_ evento: NSEvent) {
            super.sendEvent(evento)
        }

        nonisolated static func doProprioApp(_ evento: CGEvent?) -> Bool {
            EntradaNaJanela.doProprioApp(
                marca: evento?.getIntegerValueField(.eventSourceUserData) ?? 0)
        }
    }
#endif
