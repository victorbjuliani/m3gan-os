#if canImport(AppKit)
    import AppKit

    /// Segura a saída do app até o registro gravar o que falta.
    @MainActor
    public final class SaidaDoApp: NSObject, NSApplicationDelegate {
        private let registro: RegistroNoDisco?

        public init(_ registro: RegistroNoDisco?) { self.registro = registro }

        public func applicationShouldTerminate(
            _ app: NSApplication
        ) -> NSApplication.TerminateReply {
            guard let registro else { return .terminateNow }
            let fim = registro.fecha()
            Task.detached {
                await fim.value
                // Se quem mandou sair foi uma tarefa da thread da tela, a fila dela está parada até o
                // app responder. O laço de eventos continua andando.
                RunLoop.main.perform(inModes: [.modalPanel, .common]) {
                    MainActor.assumeIsolated { NSApp.reply(toApplicationShouldTerminate: true) }
                }
            }
            return .terminateLater
        }
    }
#endif
