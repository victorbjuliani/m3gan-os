#if canImport(AppKit)
    import AppKit

    /// Segura a saída do app até o registro gravar o que falta.
    @MainActor
    public final class SaidaDoApp: NSObject, NSApplicationDelegate {
        private let registro: RegistroNoDisco?
        private let responde: @MainActor () -> Void

        /// `responde` diz ao AppKit que o app já pode sair.
        public init(
            _ registro: RegistroNoDisco?,
            responde: @escaping @MainActor () -> Void = {
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        ) {
            (self.registro, self.responde) = (registro, responde)
        }

        public func applicationShouldTerminate(
            _ app: NSApplication
        ) -> NSApplication.TerminateReply {
            guard let registro else { return .terminateNow }
            let (fim, responde) = (registro.fecha(), responde)
            Task.detached {
                await fim.value
                // Se quem mandou sair foi uma tarefa da thread da tela, a fila dela está parada até o
                // app responder. O laço de eventos continua andando.
                RunLoop.main.perform(inModes: [.modalPanel, .common]) {
                    MainActor.assumeIsolated { responde() }
                }
            }
            return .terminateLater
        }
    }
#endif
