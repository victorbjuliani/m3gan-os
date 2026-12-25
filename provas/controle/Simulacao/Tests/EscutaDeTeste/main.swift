import AppKit
import Leitura
import SimulacaoNoMac

// Abre uma simulação com uma chave inventada e a deixa parada no aviso de envio, em que nada é lido
// nem enviado. Diz quando o Esc a faz parar.

func dizer(_ texto: String) { FileHandle.standardOutput.write(Data((texto + "\n").utf8)) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("escuta-\(UUID().uuidString)")
let simulacao = Task { @MainActor in
    do {
        let sessao = try await Sessao.abrir(chave: "sk-inventada", bloqueio: .init(), pasta: pasta)
        sessao.simulador.aoMudar = { momento in
            switch momento {
            case .avisoDeEnvio: dizer("pronta")
            case .parou: dizer("parou")
            default: dizer("\(momento)")
            }
        }
        sessao.simulador.comecar("cuida desta janela", em: AppDoMac(nome: "Inventado", identidade: "com.exemplo.inventado"))
        try await Task.sleep(for: .seconds(60))
    } catch { dizer("\(error)") }
}
app.run()
