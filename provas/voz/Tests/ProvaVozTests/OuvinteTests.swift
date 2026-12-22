import AVFoundation
import MedicaoDeVoz
import Speech
import Testing

@testable import ProvaVoz

@MainActor
@Suite("Ligação com o macOS")
struct OuvinteTests {
    @Test("Estado do modelo de idioma")
    func estadoDoModelo() {
        #expect(Consulta.Portugues(.installed) == .instalado)
        #expect(Consulta.Portugues(.supported) == .faltaInstalar)
        #expect(Consulta.Portugues(.downloading) == .faltaInstalar)
        #expect(Consulta.Portugues(.unsupported) == .naoAceito)
    }

    @Test("Aviso de áudio com o microfone fechado não faz nada")
    func avisoAtrasado() {
        let (_, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let formato = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        var avisos = 0
        let gravacao = GravacaoDoMac(
            analisador: SpeechAnalyzer(modules: []),
            conversor: Conversor(destino: formato, entrada: entrada) { _ in }, leitura: Task {}
        ) { _ in avisos += 1 }
        gravacao.mudouOAudio()
        gravacao.descartar()
        gravacao.mudouOAudio()
        #expect(avisos == 0)
    }
}
