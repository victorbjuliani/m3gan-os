#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import SwiftUI
    import UniformTypeIdentifiers

    /// Abre a janela do registro, uma só, e lê o arquivo cada vez que a pessoa volta para ela.
    @MainActor
    public final class AbreRegistro: NSObject, NSWindowDelegate {
        private let registro: JanelaDoRegistro
        private(set) var janela: NSWindow?

        public init(guarda: any GuardaDoRegistro) {
            registro = JanelaDoRegistro(guarda: guarda)
        }

        public func mostra() {
            if janela == nil {
                let vista = NSHostingController(rootView: VistaDoRegistro(registro, salva: Self.salva))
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
        }

        public func windowDidBecomeKey(_ aviso: Notification) {
            Task { await registro.atualiza() }
        }

        private static func salva(_ copia: String) -> VistaDoRegistro.Salvou {
            let painel = NSSavePanel()
            painel.nameFieldStringValue = Copia.nome(em: Date())
            painel.allowedContentTypes = [.json]
            return grava(copia, em: painel.runModal() == .OK ? painel.url : nil)
        }

        /// Sem lugar, a pessoa desistiu do painel.
        static func grava(_ copia: String, em lugar: URL?) -> VistaDoRegistro.Salvou {
            guard let lugar else { return .desistiu }
            do { try Copia.grava(copia, em: lugar) } catch { return .falhou }
            return .em(lugar.lastPathComponent)
        }
    }
#endif
