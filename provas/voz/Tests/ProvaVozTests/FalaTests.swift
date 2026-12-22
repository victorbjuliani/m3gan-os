import AVFoundation
import AppKit
import MedicaoDeVoz
import Speech
import Testing

@testable import ProvaVoz

/// Gera e converte áudio sem tocar nada.
@MainActor
@Suite("Fala da medição")
struct FalaTests {
    @Test("Só o Esc apertado de novo conta, sem a repetição da tecla segurada", arguments: [
        (53, false, true), (53, true, false), (36, false, false),
    ] as [(UInt16, Bool, Bool)])
    func esc(tecla: UInt16, repetida: Bool, vale: Bool) throws {
        let evento = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: repetida, keyCode: tecla))
        #expect(apertouEsc(evento) == vale)
    }

    @Test("Bloco em inteiros vira decimais, e o vazio encerra")
    func parte() throws {
        let inteiros = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 22_050, channels: 1, interleaved: true)!
        let bloco = AVAudioPCMBuffer(pcmFormat: inteiros, frameCapacity: 100)!
        #expect(Parte(bloco) == nil)
        bloco.frameLength = 100
        for quadro in 0..<100 { bloco.int16ChannelData![0][quadro] = 16_384 }
        let parte = try #require(Parte(bloco))
        #expect(parte.taxa == 22_050)
        #expect(parte.amostras.count == 100)
        #expect(parte.amostras.allSatisfy { abs($0 - 0.5) < 0.01 })
    }

    @Test("A voz do macOS gera a fala da medição na memória, com pelo menos 20 segundos", .timeLimit(.minutes(1)))
    func fala() async throws {
        let fala = try await gerarFala(falaDaMedicao)
        let segundos = Double(fala.frameLength) / fala.format.sampleRate
        #expect((20...60).contains(segundos), "\(segundos) s, \(fala.format)")
        let amostras = UnsafeBufferPointer(start: fala.floatChannelData![0], count: Int(fala.frameLength))
        #expect(amostras.contains { abs($0) > 0.05 })
    }

    @Test("Voz que não entrega som é falha, em vez de uma fala muda")
    func semSom() { #expect(throws: Falha.semVoz) { _ = try juntar([]) } }

    @Test("Tocar com o motor parado espera ele ligar, sem derrubar o app")
    func motorParado() {
        let (_, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let formato = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1)!
        let fala = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: 10)!
        let gravacao = GravacaoDoMac(
            analisador: SpeechAnalyzer(modules: []),
            conversor: Conversor(destino: formato, entrada: entrada) { _ in }, leitura: Task {}, fala: fala
        ) { _ in }
        gravacao.tocar()
        gravacao.calar()
        gravacao.descartar()
    }
}
