import AppKit
import Leitura
import SimulacaoNoMac

// Abre uma simulação com uma chave inventada e a deixa parada numa falha, sem ler nem enviar
// nada. Diz quando o Esc a faz parar.

func dizer(_ texto: String) { FileHandle.standardOutput.write(Data((texto + "\n").utf8)) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("escuta-\(UUID().uuidString)")
let simulacao = Task { @MainActor in
    do {
        let sessao = try await Sessao.abrir(chave: "sk-inventada", bloqueio: .init(), pasta: pasta)
        sessao.simulador.aoMudar = { momento in
            switch momento {
            // O app inventado não está aberto, e a simulação para de ler.
            case .falhou: dizer("pronta")
            case .lendo: break
            // O texto da janela não vai para a saída.
            case .previa: dizer("prévia")
            case .parou: dizer("parou")
            // Só o nome: o resto pode trazer o que está na janela.
            default: dizer(String("\(momento)".prefix { $0 != "(" }))
            }
        }
        sessao.simulador.comecar("cuida desta janela", em: AppDoMac(nome: "Inventado", identidade: "com.exemplo.inventado"))
        try await Task.sleep(for: .seconds(60))
    } catch { dizer("\(error)") }
}
app.run()
