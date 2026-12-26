import AppKit
import SwiftUI

@main
struct SimulacaoApp: App {
    @NSApplicationDelegateAdaptor private var ajudante: Ajudante
    @State private var modelo = Modelo()

    var body: some Scene {
        // Por cima das outras, para a pessoa ver o passo enquanto o faz no outro app.
        Window("M3gan OS Simulação", id: "principal") {
            Janela(modelo: modelo).onAppear { ajudante.modelo = modelo }
        }
        .windowLevel(.floating)
        .defaultSize(width: 860, height: 640)
    }
}

/// Fechar a janela fecha o app, e o ajuste nos outros apps é desfeito antes.
@MainActor
final class Ajudante: NSObject, NSApplicationDelegate {
    weak var modelo: Modelo?
    /// Trocado nos testes, para ver quando o app responde.
    var responder: @MainActor (NSApplication) -> Void = { $0.reply(toApplicationShouldTerminate: true) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let modelo else { return .terminateNow }
        Task {
            await modelo.encerrar()
            responder(sender)
        }
        return .terminateLater
    }
}
