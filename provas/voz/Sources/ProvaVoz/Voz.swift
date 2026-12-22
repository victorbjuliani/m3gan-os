import AVFoundation
import MedicaoDeVoz

/// Gera a fala inteira na memória, no formato que o motor de áudio toca.
@MainActor
func gerarFala(_ texto: String) async throws -> AVAudioPCMBuffer {
    guard let voz = AVSpeechSynthesisVoice(language: "pt-BR") else { throw Falha.semVoz }
    let pedido = AVSpeechUtterance(string: texto)
    pedido.voice = voz
    let sintetizador = AVSpeechSynthesizer()
    let (partes, entrada) = AsyncStream.makeStream(of: Parte.self)
    sintetizador.write(pedido) { @Sendable bloco in
        // O bloco vazio é o último.
        guard let bloco = bloco as? AVAudioPCMBuffer, let parte = Parte(bloco) else { return entrada.finish() }
        entrada.yield(parte)
    }
    var todas: [Parte] = []
    for await parte in partes { todas.append(parte) }
    withExtendedLifetime(sintetizador) {}
    return try juntar(todas)
}

@MainActor
func juntar(_ partes: [Parte]) throws -> AVAudioPCMBuffer {
    let amostras = partes.flatMap(\.amostras)
    guard let taxa = partes.first?.taxa, let formato = AVAudioFormat(standardFormatWithSampleRate: taxa, channels: 1),
        let fala = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: .init(amostras.count))
    else { throw Falha.semVoz }
    fala.floatChannelData![0].update(from: amostras, count: amostras.count)
    fala.frameLength = fala.frameCapacity
    return fala
}

/// As vozes do macOS entregam inteiros ou decimais, e o motor só toca decimais. Bloco vazio não vira parte.
struct Parte: Sendable {
    let amostras: [Float]
    let taxa: Double

    init?(_ bloco: AVAudioPCMBuffer) {
        taxa = bloco.format.sampleRate
        guard let formato = AVAudioFormat(standardFormatWithSampleRate: taxa, channels: 1),
            let saida = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: bloco.frameLength),
            (try? AVAudioConverter(from: bloco.format, to: formato)?.convert(to: saida, from: bloco)) != nil
        else { return nil }
        amostras = Array(UnsafeBufferPointer(start: saida.floatChannelData![0], count: Int(saida.frameLength)))
    }
}
