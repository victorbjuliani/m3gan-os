#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import SwiftUI
    import UniformTypeIdentifiers

    /// Abre a janela do registro, uma só, e lê o arquivo cada vez que a pessoa volta para ela. Quem
    /// chama guarda este objeto: a janela não o segura.
    @MainActor
    public final class AbreRegistro: NSObject, NSWindowDelegate {
        private let registro: JanelaDoRegistro
        private(set) var janela: NSWindow?

        public init(guarda: any GuardaDoRegistro) {
            registro = JanelaDoRegistro(guarda: guarda)
        }

        public func mostra() {
            if janela == nil {
                let vista = NSHostingController(
                    rootView: VistaDoRegistro(registro) { [weak self] copia in
                        await self?.salva(copia) ?? .desistiu
                    })
                // O tamanho mínimo é o da janela, e não o do que está desenhado nela.
                vista.sizingOptions = []
                let nova = NSWindow(contentViewController: vista)
                nova.title = "Registro"
                nova.styleMask = [.titled, .closable, .miniaturizable, .resizable]
                nova.isReleasedWhenClosed = false
                nova.contentMinSize = NSSize(width: 560, height: 420)
                nova.setContentSize(NSSize(width: 860, height: 640))
                nova.center()
                nova.delegate = self
                janela = nova
            }
            NSApplication.shared.activate(ignoringOtherApps: true)
            janela?.makeKeyAndOrderFront(nil)
            // O Mac pode não dar o teclado à janela, e ela abre lendo mesmo assim.
            Task { await registro.atualiza() }
        }

        public func windowDidBecomeKey(_ aviso: Notification) {
            Task { await registro.atualiza() }
        }

        /// O painel prende só esta janela, e o resto do app continua respondendo.
        private func salva(_ copia: String) async -> VistaDoRegistro.Salvou {
            guard let janela else { return .desistiu }
            let painel = Self.painel()
            let resposta = await painel.beginSheetModal(for: janela)
            return Self.grava(copia, em: painel.url, resposta: resposta)
        }

        static func painel(em dia: Date = Date()) -> NSSavePanel {
            let painel = NSSavePanel()
            painel.nameFieldStringValue = Copia.nome(em: dia)
            painel.allowedContentTypes = [.json]
            return painel
        }

        /// O painel tem um lugar mesmo quando a pessoa desiste dele.
        static func grava(
            _ copia: String, em lugar: URL?, resposta: NSApplication.ModalResponse
        ) -> VistaDoRegistro.Salvou {
            guard resposta == .OK, let lugar else { return .desistiu }
            do { try Copia.grava(copia, em: lugar) } catch { return .falhou }
            return .em(lugar.lastPathComponent)
        }
    }
#endif
