#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import SwiftUI
    import UniformTypeIdentifiers

    /// O que o app muda no painel do macOS. O de verdade só funciona num app aberto, e o teste usa outro.
    @MainActor
    protocol PainelDeSalvar: AnyObject {
        var nameFieldStringValue: String { get set }
        var allowedContentTypes: [UTType] { get set }
    }

    extension NSSavePanel: PainelDeSalvar {}

    /// Abre a janela do registro, uma só, e lê o arquivo cada vez que a pessoa volta para ela. Quem
    /// chama guarda este objeto: a janela não o segura.
    @MainActor
    public final class AbreRegistro: NSObject, NSWindowDelegate {
        private let registro: JanelaDoRegistro
        private(set) var janela: NSWindow?
        /// O painel é de outro processo do macOS. Se ele não responde, `savePanel` volta vazio, o que
        /// `NSSavePanel()` não deixa ver, e usar o painel derrubaria o app.
        var criaPainel: @MainActor () -> NSSavePanel? = {
            let painel = NSSavePanel.perform(NSSelectorFromString("savePanel"))
            return painel?.takeUnretainedValue() as? NSSavePanel
        }

        public init(guarda: any GuardaDoRegistro) {
            registro = JanelaDoRegistro(guarda: guarda)
        }

        public func mostra() {
            if janela == nil {
                let vista = NSHostingController(
                    rootView: VistaDoRegistro(registro) { [weak self] copia in
                        await self?.salva(copia) ?? .falhou
                    }
                    // O tamanho mínimo da janela vem daqui: ela refaz o dela a cada desenho.
                    .frame(minWidth: 560, minHeight: 420))
                let nova = NSWindow(contentViewController: vista)
                nova.title = "Registro"
                nova.styleMask = [.titled, .closable, .miniaturizable, .resizable]
                nova.isReleasedWhenClosed = false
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
        func salva(_ copia: String) async -> VistaDoRegistro.Salvou {
            guard let janela, let painel = criaPainel() else { return .falhou }
            Self.prepara(painel, em: Date())
            let resposta = await painel.beginSheetModal(for: janela)
            let lugar = painel.url
            // Um pendrive lento não prende a thread da tela.
            return await Task.detached { Self.grava(copia, em: lugar, resposta: resposta) }.value
        }

        static func prepara(_ painel: any PainelDeSalvar, em dia: Date) {
            painel.nameFieldStringValue = Copia.nome(em: dia)
            painel.allowedContentTypes = [.json]
        }

        /// O painel tem um lugar mesmo quando a pessoa desiste dele.
        nonisolated static func grava(
            _ copia: String, em lugar: URL?, resposta: NSApplication.ModalResponse
        ) -> VistaDoRegistro.Salvou {
            guard resposta == .OK, let lugar else { return .desistiu }
            do { try Copia.grava(copia, em: lugar) } catch { return .falhou }
            return .em(lugar.lastPathComponent)
        }
    }
#endif
