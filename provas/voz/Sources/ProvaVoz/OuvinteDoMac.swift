import AVFoundation
import MedicaoDeVoz
import Speech

/// Os dois reconhecedores funcionam igual, mas são tipos diferentes.
private enum Transcritor {
    case fala(SpeechTranscriber)
    case ditado(DictationTranscriber)

    init?(_ reconhecedor: Reconhecedor, ditado: DictationTranscriber.Preset = .progressiveShortDictation) async {
        let portugues = Locale(identifier: "pt-BR")
        switch reconhecedor {
        case .speechTranscriber:
            guard let idioma = soDoBrasil(await SpeechTranscriber.supportedLocale(equivalentTo: portugues))
            else { return nil }
            self = .fala(SpeechTranscriber(locale: idioma, preset: .progressiveTranscription))
        case .dictationTranscriber:
            guard let idioma = soDoBrasil(await DictationTranscriber.supportedLocale(equivalentTo: portugues))
            else { return nil }
            self = .ditado(DictationTranscriber(locale: idioma, preset: ditado))
        }
    }

    var modulo: any SpeechModule {
        switch self {
        case .fala(let modulo): modulo
        case .ditado(let modulo): modulo
        }
    }

    @MainActor
    func acompanhar(_ avisar: @MainActor (Aviso) -> Void) async throws {
        switch self {
        case .fala(let modulo):
            for try await parte in modulo.results {
                avisar(.trecho(String(parte.text.characters), final: parte.isFinal))
            }
        case .ditado(let modulo):
            for try await parte in modulo.results {
                avisar(.trecho(String(parte.text.characters), final: parte.isFinal))
            }
        }
    }
}

extension Consulta.Portugues {
    init(_ status: AssetInventory.Status) {
        self =
            switch status {
            case .installed: .instalado
            case .unsupported: .naoAceito
            default: .faltaInstalar
            }
    }
}

final class OuvinteDoMac: Ouvinte, Interlocutor {
    func consultar(_ reconhecedor: Reconhecedor) async -> Consulta {
        let disponivel = reconhecedor.funciona(comFala: SpeechTranscriber.isAvailable)
        var portugues = Consulta.Portugues.naoAceito
        if let transcritor = await Transcritor(reconhecedor) {
            portugues = .init(await AssetInventory.status(forModules: [transcritor.modulo]))
        }
        return Consulta(reconhecedor, disponivel: disponivel, portugues: portugues)
    }

    func instalar(_ reconhecedor: Reconhecedor) async throws {
        guard let transcritor = await Transcritor(reconhecedor) else { throw Falha.semPortugues }
        try await AssetInventory.assetInstallationRequest(supporting: [transcritor.modulo])?.downloadAndInstall()
    }

    func pedirMicrofone() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    func preparar(_ reconhecedor: Reconhecedor, avisar: @escaping @MainActor (Aviso) -> Void) async throws
        -> any Gravacao
    {
        try await gravar(await Transcritor(reconhecedor), avisar: avisar)
    }

    func conversar(_ reconhecedor: Reconhecedor, avisar: @escaping @MainActor (Aviso) -> Void) async throws
        -> any Conversa
    {
        let fala = try await gerarFala(falaDaMedicao)
        let transcritor = await Transcritor(reconhecedor, ditado: .progressiveLongDictation)
        return try await gravar(transcritor, fala: fala, avisar: avisar)
    }

    private func gravar(
        _ transcritor: Transcritor?, fala: AVAudioPCMBuffer? = nil, avisar: @escaping @MainActor (Aviso) -> Void
    ) async throws -> GravacaoDoMac {
        guard let transcritor else { throw Falha.semPortugues }
        guard let formato = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcritor.modulo])
        else { throw Falha.reconhecimento("o macOS não informou o formato de áudio.") }
        let analisador = SpeechAnalyzer(modules: [transcritor.modulo])
        try await analisador.prepareToAnalyze(in: formato)
        let (audio, entrada) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await analisador.start(inputSequence: audio)
        let leitura = Task {
            do { try await transcritor.acompanhar(avisar) } catch {
                avisar(.falha(.reconhecimento(error.localizedDescription)))
            }
        }
        return GravacaoDoMac(
            analisador: analisador, conversor: Conversor(destino: formato, entrada: entrada, avisar: avisar),
            leitura: leitura, fala: fala, avisar: avisar)
    }
}

/// Com uma fala, toca pelo mesmo motor que escuta, para o macOS tirar o eco dela do microfone.
final class GravacaoDoMac: Conversa {
    private let motor = AVAudioEngine()
    private let voz = AVAudioPlayerNode()
    private let fala: AVAudioPCMBuffer?
    private var tocando = false
    private let analisador: SpeechAnalyzer
    private let conversor: Conversor
    private let leitura: Task<Void, Never>
    private let avisar: @MainActor (Aviso) -> Void
    private var aparelho = ""
    private var observador: (any NSObjectProtocol)?

    init(
        analisador: SpeechAnalyzer, conversor: Conversor, leitura: Task<Void, Never>,
        fala: AVAudioPCMBuffer? = nil, avisar: @escaping @MainActor (Aviso) -> Void
    ) {
        (self.analisador, self.conversor, self.leitura, self.avisar) = (analisador, conversor, leitura, avisar)
        self.fala = fala
    }

    /// A saída só importa quando há fala.
    private var aparelhoAtual: String? {
        guard let microfone = AVCaptureDevice.default(for: .audio)?.uniqueID else { return nil }
        return fala == nil ? microfone : "\(microfone) \(saidaDeSomAtual())"
    }

    func abrirMicrofone() throws {
        guard let atual = aparelhoAtual else { throw Falha.semMicrofone }
        aparelho = atual
        if let fala {
            try motor.inputNode.setVoiceProcessingEnabled(true)
            motor.attach(voz)
            motor.connect(voz, to: motor.mainMixerNode, format: fala.format)
        }
        observador = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: motor, queue: nil
        ) { [weak self] _ in
            // Só depois que o aviso retorna: a Apple proíbe liberar o motor dentro dele.
            Task { @MainActor in self?.mudouOAudio() }
        }
        try ligar()
    }

    private func ligar() throws {
        let microfone = motor.inputNode
        microfone.removeTap(onBus: 0)
        guard microfone.outputFormat(forBus: 0).sampleRate > 0 else { throw Falha.semMicrofone }
        conversor.instalar(em: microfone)
        try motor.start()
    }

    /// O motor para sozinho quando o áudio muda. Com o mesmo aparelho, a gravação continua.
    func mudouOAudio() {
        guard observador != nil else { return }
        if trocouDeMicrofone(antes: aparelho, agora: aparelhoAtual) {
            return avisar(.falha(fala == nil ? .trocaDeMicrofone : .trocaDeAparelho))
        }
        do { try ligar() } catch { return avisar(.falha(.reconhecimento(error.localizedDescription))) }
        if tocando { tocar() }
    }

    /// Repete a fala até alguém calar. Com o motor parado por uma mudança de áudio, começa quando ele religa.
    func tocar() {
        tocando = true
        guard motor.isRunning, let fala else { return }
        voz.stop()
        voz.scheduleBuffer(fala, at: nil, options: .loops)
        voz.play()
    }

    func calar() {
        tocando = false
        voz.stop()
    }

    func fecharMicrofone() async throws {
        // O macOS entrega o áudio em blocos de cerca de 0,1 s. Sem a espera, o fim da frase se perde.
        try await Task.sleep(for: .milliseconds(100))
        desligar()
        try await analisador.finalizeAndFinishThroughEndOfInput()
        await leitura.value
    }

    func descartar() {
        desligar()
        leitura.cancel()
        Task { [analisador] in await analisador.cancelAndFinishNow() }
    }

    private func desligar() {
        if let observador { NotificationCenter.default.removeObserver(observador) }
        observador = nil
        motor.stop()
        conversor.entrada.finish()
    }
}

/// Converte cada bloco para o formato do reconhecedor. Roda na fila de áudio, fora do `MainActor`.
final class Conversor: @unchecked Sendable {
    let entrada: AsyncStream<AnalyzerInput>.Continuation
    private let destino: AVAudioFormat
    private let avisar: @MainActor (Aviso) -> Void
    private var conversor: AVAudioConverter?

    init(
        destino: AVAudioFormat, entrada: AsyncStream<AnalyzerInput>.Continuation,
        avisar: @escaping @MainActor (Aviso) -> Void
    ) {
        (self.destino, self.entrada, self.avisar) = (destino, entrada, avisar)
    }

    func instalar(em microfone: AVAudioInputNode) {
        microfone.installTap(onBus: 0, bufferSize: 4096, format: nil) { @Sendable [self] bloco, _ in
            receber(bloco)
        }
    }

    func receber(_ bloco: AVAudioPCMBuffer) {
        if let convertido = converter(bloco) {
            entrada.yield(AnalyzerInput(buffer: convertido))
        } else {
            Task { await avisar(.falha(.reconhecimento("o áudio do microfone não pôde ser convertido."))) }
        }
    }

    private func converter(_ bloco: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if conversor?.inputFormat != bloco.format {
            conversor = AVAudioConverter(from: bloco.format, to: destino)
            conversor?.primeMethod = .none
            // Com o cancelamento de eco, o microfone ganha canais, e a voz limpa vem no primeiro.
            conversor?.channelMap = [0]
        }
        let quadros = (Double(bloco.frameLength) * destino.sampleRate / bloco.format.sampleRate).rounded(.up)
        guard let conversor, let saida = AVAudioPCMBuffer(pcmFormat: destino, frameCapacity: .init(quadros))
        else { return nil }
        nonisolated(unsafe) var pendente: AVAudioPCMBuffer? = bloco
        let resultado = conversor.convert(to: saida, error: nil) { _, estado in
            defer { pendente = nil }
            estado.pointee = pendente == nil ? .noDataNow : .haveData
            return pendente
        }
        return resultado == .error ? nil : saida
    }
}

private func saidaDeSomAtual() -> AudioObjectID {
    var endereco = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var (saida, tamanho) = (AudioObjectID(), UInt32(MemoryLayout<AudioObjectID>.size))
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &endereco, 0, nil, &tamanho, &saida)
    return saida
}
