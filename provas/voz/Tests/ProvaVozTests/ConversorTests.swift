import AVFoundation
import MedicaoDeVoz
import Speech
import Testing

@testable import ProvaVoz

/// Usa áudio sintético, sem microfone e sem reconhecedor.
@Suite("Conversor de áudio")
struct ConversorTests {
    private let destino = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    private func tom(
        taxa: Double, canais: AVAudioChannelCount, blocos: Int, quadros: AVAudioFrameCount
    ) -> [AVAudioPCMBuffer] {
        let formato = AVAudioFormat(standardFormatWithSampleRate: taxa, channels: canais)!
        return (0..<blocos).map { _ in
            let bloco = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: quadros)!
            bloco.frameLength = bloco.frameCapacity
            for canal in 0..<Int(canais) {
                for quadro in 0..<Int(bloco.frameLength) {
                    bloco.floatChannelData![canal][quadro] = sin(Float(quadro) * 0.05) * 0.5
                }
            }
            return bloco
        }
    }

    @Test("Entrega tudo no formato do reconhecedor, mesmo com o fone mudando de modo no meio")
    @MainActor
    func mudancaDeModo() async {
        let (audio, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        var avisos = 0
        let conversor = Conversor(destino: destino, entrada: entrada) { _ in avisos += 1 }
        let umSegundo = tom(taxa: 48_000, canais: 2, blocos: 10, quadros: 4_800)
        let outroSegundo = tom(taxa: 24_000, canais: 1, blocos: 10, quadros: 2_400)
        for bloco in umSegundo + outroSegundo { conversor.receber(bloco) }
        entrada.finish()

        var quadros = 0
        var blocosComSom = 0
        for await parte in audio {
            let bloco = parte.buffer
            #expect(bloco.format == destino)
            quadros += Int(bloco.frameLength)
            let amostras = UnsafeBufferPointer(start: bloco.int16ChannelData![0], count: Int(bloco.frameLength))
            if amostras.contains(where: { abs(Int($0)) > 8_000 }) { blocosComSom += 1 }
        }
        #expect(abs(quadros - 32_000) < 200)
        #expect(blocosComSom == 20)
        await Task.yield()
        #expect(avisos == 0)
    }

    @Test("Com os canais a mais do cancelamento de eco, fica só o primeiro")
    func canaisAMais() async {
        let (audio, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let conversor = Conversor(destino: destino, entrada: entrada) { _ in }
        let disposicao = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 5)!
        let formato = AVAudioFormat(standardFormatWithSampleRate: 48_000, channelLayout: disposicao)
        for comSom in [0, 1] {
            let bloco = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: 4_800)!
            bloco.frameLength = 4_800
            for canal in 0..<5 {
                for quadro in 0..<4_800 {
                    bloco.floatChannelData![canal][quadro] = canal == comSom ? sin(Float(quadro) * 0.05) * 0.5 : 0
                }
            }
            conversor.receber(bloco)
        }
        entrada.finish()
        var picos: [Int] = []
        for await parte in audio {
            let bloco = parte.buffer
            let amostras = UnsafeBufferPointer(start: bloco.int16ChannelData![0], count: Int(bloco.frameLength))
            picos.append(amostras.map { abs(Int($0)) }.max() ?? 0)
        }
        #expect(picos.count == 2)
        #expect(picos.first! > 15_000)
        #expect(picos.last! < 1_000)
    }

    @Test("Áudio que não dá para converter vira falha na tela", arguments: [false, true])
    @MainActor
    func semConversao(blocoVazio: Bool) async throws {
        let (audio, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        // O macOS não codifica MP3, então o conversor não chega a existir. O bloco vazio dá erro na conversão.
        let mp3 = AVAudioFormat(settings: [
            AVFormatIDKey: kAudioFormatMPEGLayer3, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
        ])!
        var falha: Falha?
        let conversor = Conversor(destino: blocoVazio ? destino : mp3, entrada: entrada) { aviso in
            if case .falha(let recebida) = aviso { falha = recebida }
        }
        conversor.receber(tom(taxa: 48_000, canais: 1, blocos: 1, quadros: blocoVazio ? 0 : 4_800)[0])
        for _ in 0..<200 where falha == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(falha == .reconhecimento("o áudio do microfone não pôde ser convertido."))
        entrada.finish()
        for await _ in audio { Issue.record("bloco não convertido chegou ao reconhecedor") }
    }

    @Test("Não repete áudio quando o bloco não vira um número inteiro de quadros")
    func contaQuebrada() async {
        let (audio, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let conversor = Conversor(destino: destino, entrada: entrada) { _ in }
        // Cada bloco vale 362,8 quadros. Arredondar todos para 363 passaria do total em 38.
        for bloco in tom(taxa: 44_100, canais: 1, blocos: 200, quadros: 1_000) { conversor.receber(bloco) }
        entrada.finish()
        var quadros = 0
        for await parte in audio { quadros += Int(parte.buffer.frameLength) }
        #expect((72_500...72_563).contains(quadros))
    }
}
