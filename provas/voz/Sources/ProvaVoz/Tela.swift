import AppKit
import MedicaoDeVoz
import SwiftUI

@main
struct ProvaDeVoz: App {
    @State private var sessao = Sessao(ouvinte: OuvinteDoMac())
    @State private var interrupcao = Interrupcao(interlocutor: OuvinteDoMac())

    var body: some Scene {
        Window("Prova de voz", id: "prova") {
            TabView {
                Tab("Transcrição", systemImage: "mic") {
                    Tela(sessao: sessao).frame(maxWidth: .infinity, alignment: .leading).padding(24)
                }
                Tab("Interrupção", systemImage: "stop.circle") {
                    TelaDaInterrupcao(sessao: sessao, medicao: interrupcao).padding(24)
                }
            }
            .frame(width: 640).task { await sessao.abrir() }
        }
        .windowResizability(.contentSize)
    }
}

struct Tela: View {
    let sessao: Sessao

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading) {
                ForEach(sessao.consultas, id: \.reconhecedor) { Text($0.descricao) }
                if let escolhido = sessao.escolhido { Text("Esta prova usa o \(escolhido.rawValue).") }
            }
            .font(.callout).foregroundStyle(.secondary)
            if sessao.fase == .terminada { resultado } else { frase }
        }
    }

    @ViewBuilder private var frase: some View {
        Text("Frase \(sessao.indice + 1) de \(roteiro.count)").font(.headline)
        Text(sessao.frase).font(.largeTitle)
        Text(orientacao)
        Text(sessao.texto.isEmpty ? " " : "Ouvi: \(sessao.texto)").foregroundStyle(.secondary)
        HStack {
            if sessao.fase == .faltaModelo {
                Button("Instalar o português") { Task { await sessao.instalar() } }
            } else {
                Button("Segure para falar") {}
                    .buttonStyle(Segurar { $0 ? sessao.apertar() : soltar() })
                    .disabled(!sessao.podeFalar)
            }
            Button("Repetir") { Task { await sessao.abrir() } }.disabled(!sessao.podeRepetir)
            Button("Próxima") { Task { await sessao.avancar() } }.disabled(!sessao.podeAvancar)
        }
    }

    private func soltar() { Task { await sessao.soltar() } }

    private var orientacao: String {
        switch sessao.fase {
        case .verificando: "Verificando o reconhecedor e o microfone."
        case .faltaModelo: "Falta instalar o português neste Mac. O macOS baixa o idioma da Apple."
        case .instalando: "Instalando o português. Pode levar alguns minutos."
        case .preparando: "Preparando a escuta."
        case .pronta: "Segure o botão, leia a frase em voz alta e solte no fim."
        case .gravando: "Gravando. Solte quando terminar a frase."
        case .transcrevendo: "Terminando a transcrição."
        case .medida, .terminada: "Frase medida. Vá para a próxima ou repita."
        case .falhou(let falha): falha.mensagem
        }
    }

    @ViewBuilder private var resultado: some View {
        let relatorio = sessao.relatorio(macOS: versaoDoMacOS, picoDeMemoriaMB: picoDeMemoriaMB())
        ScrollView(.horizontal) { Text(relatorio.tabela).monospaced().textSelection(.enabled) }
        HStack {
            Button("Salvar JSON") { Self.salvar("prova-de-voz.json") { try relatorio.json() } }
            Button("Salvar tabela") { Self.salvar("prova-de-voz.md") { relatorio.tabela } }
        }
    }

    static func salvar(_ nome: String, conteudo: () throws -> String) {
        let painel = NSSavePanel()
        painel.nameFieldStringValue = nome
        guard painel.runModal() == .OK, let destino = painel.url else { return }
        do { try conteudo().write(to: destino, atomically: true, encoding: .utf8) } catch {
            NSAlert(error: error).runModal()
        }
    }
}

private struct Segurar: ButtonStyle {
    let mudou: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 20).padding(.vertical, 10)
            .background(configuration.isPressed ? Color.red : Color.accentColor, in: .capsule)
            .foregroundStyle(.white)
            .onChange(of: configuration.isPressed) { mudou($1) }
    }
}

var versaoDoMacOS: String {
    let versao = ProcessInfo.processInfo.operatingSystemVersion
    return "\(versao.majorVersion).\(versao.minorVersion).\(versao.patchVersion)"
}

/// O mesmo número que o Monitor de Atividade mostra, no ponto mais alto. Não inclui os serviços do macOS.
private func picoDeMemoriaMB() -> Int {
    var dados = task_vm_info_data_t()
    var tamanho = mach_msg_type_number_t(MemoryLayout.size(ofValue: dados) / MemoryLayout<integer_t>.size)
    _ = withUnsafeMutablePointer(to: &dados) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(tamanho)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &tamanho)
        }
    }
    return Int(dados.ledger_phys_footprint_peak / 1_048_576)
}
