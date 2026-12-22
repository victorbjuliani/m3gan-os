import AppKit
import MedicaoDeVoz
import SwiftUI

/// Segurar a tecla repete o evento e não vale por apertar duas vezes.
func apertouEsc(_ evento: NSEvent) -> Bool { evento.keyCode == 53 && !evento.isARepeat }

struct TelaDaInterrupcao: View {
    let sessao: Sessao
    let medicao: Interrupcao
    @State private var saida = Saida.altoFalante

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(medicao.fase == .digaPara ? "Diga “para”" : "Fala \(medicao.falas) de \(Interrupcao.falasPorRodada)")
                .font(.largeTitle).foregroundStyle(medicao.fase == .digaPara ? .red : .primary)
            Text(orientacao)
            Text(medicao.texto.isEmpty ? " " : "Ouvi: \(medicao.texto)").foregroundStyle(.secondary)
            Picker("Som sai por", selection: $saida) {
                ForEach(Saida.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented).disabled(medicao.ocupada)
            HStack {
                Button("Medir a ordem") { comecar(.ordem) }
                Button("Medir em silêncio") { comecar(.silencio) }
            }
            .disabled(medicao.ocupada || !sessao.podeConversar)
            if !medicao.resultados.isEmpty { resultado }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            let teclas = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { evento in
                if apertouEsc(evento) { medicao.apertarEsc() }
                return evento
            }
            while !Task.isCancelled {
                medicao.tique()
                try? await Task.sleep(for: .milliseconds(20))
            }
            if let teclas { NSEvent.removeMonitor(teclas) }
            medicao.parar()
        }
    }

    private func comecar(_ rodada: Rodada) {
        guard let reconhecedor = sessao.escolhido else { return }
        Task { await medicao.comecar(rodada, saida: saida, reconhecedor: reconhecedor) }
    }

    private var orientacao: String {
        switch medicao.fase {
        case .livre where !sessao.podeConversar: "Termine a preparação na aba Transcrição antes de medir."
        case .livre: "Escolha por onde o som sai e comece uma rodada. Esc duas vezes para a fala."
        case .preparando: "Preparando a voz e a escuta. Esc duas vezes cancela."
        case .intervalo: "A próxima fala já vai começar."
        case .falando: "Fique em silêncio até o aviso. Esc duas vezes para a fala."
        case .digaPara: "Diga a ordem agora, na sua voz normal."
        case .falhou(let falha): falha.mensagem
        }
    }

    @ViewBuilder private var resultado: some View {
        let relatorio = medicao.relatorio(macOS: versaoDoMacOS)
        ScrollView(.horizontal) { Text(relatorio.tabela).monospaced().textSelection(.enabled).fixedSize() }
        HStack {
            Button("Salvar JSON") { Tela.salvar("interrupcao.json") { try relatorio.json() } }
            Button("Salvar tabela") { Tela.salvar("interrupcao.md") { relatorio.tabela } }
        }
    }
}
