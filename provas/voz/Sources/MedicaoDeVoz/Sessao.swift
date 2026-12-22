import Foundation
import Observation

public enum Aviso: Sendable {
    /// Trecho reconhecido. O provisório é trocado pelo seguinte, e o final não muda mais.
    case trecho(String, final: Bool)
    case falha(Falha)
}

/// O que a sessão precisa do macOS.
@MainActor
public protocol Ouvinte: AnyObject {
    func consultar(_ reconhecedor: Reconhecedor) async -> Consulta
    func instalar(_ reconhecedor: Reconhecedor) async throws
    func pedirMicrofone() async -> Bool
    /// Deixa uma transcrição pronta, com o microfone ainda fechado.
    func preparar(_ reconhecedor: Reconhecedor, avisar: @escaping @MainActor (Aviso) -> Void) async throws
        -> any Gravacao
}

/// Uma tentativa de uma frase. O áudio passa pela memória e nunca é gravado.
@MainActor
public protocol Gravacao: AnyObject {
    func abrirMicrofone() throws
    /// Volta quando o último trecho final já foi avisado.
    func fecharMicrofone() async throws
    func descartar()
}

/// Conduz as dez frases e guarda só os números de cada uma.
@MainActor
@Observable
public final class Sessao {
    public enum Fase: Hashable, Sendable {
        case verificando, faltaModelo, instalando, preparando, pronta, gravando, transcrevendo, medida
        case terminada
        case falhou(Falha)
    }

    public private(set) var fase = Fase.verificando
    public private(set) var consultas: [Consulta] = []
    public private(set) var indice = 0
    public private(set) var medidas: [Int: Medida] = [:]
    public var escolhido: Reconhecedor? { consultas.first(where: \.serve)?.reconhecedor }
    public var frase: String { roteiro[indice] }
    public var texto: String {
        (finais + " " + provisorio).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    public var podeFalar: Bool { fase == .pronta || fase == .gravando }

    /// Com o idioma instalado, o microfone liberado e nenhuma frase no meio.
    public var podeConversar: Bool { [.pronta, .medida, .terminada].contains(fase) }

    private(set) var tentativas: [Int: Int] = [:]
    private var (finais, provisorio) = ("", "")
    private var (inicio, primeiraPalavra): (ContinuousClock.Instant?, ContinuousClock.Instant?)
    private var gravacao: (any Gravacao)?
    /// Muda quando uma tentativa acaba. O que chega de uma tentativa antiga é ignorado.
    private var vez = 0
    private let ouvinte: any Ouvinte
    private let agora: () -> ContinuousClock.Instant

    public init(ouvinte: any Ouvinte, agora: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.ouvinte = ouvinte
        self.agora = agora
    }

    /// Verifica o Mac e prepara a frase atual. Serve também para repetir a frase.
    public func abrir() async {
        let vez = encerrar()
        fase = .verificando
        var respostas: [Consulta] = []
        for reconhecedor in Reconhecedor.allCases { respostas.append(await ouvinte.consultar(reconhecedor)) }
        let consulta = respostas.first(where: \.serve)
        let liberado = consulta == nil ? false : await ouvinte.pedirMicrofone()
        guard vez == self.vez else { return }
        consultas = respostas
        guard let consulta else { return fase = .falhou(.semPortugues) }
        guard liberado else { return fase = .falhou(.semPermissao) }
        guard consulta.portugues == .instalado else { return fase = .faltaModelo }
        await preparar(consulta.reconhecedor)
    }

    public func instalar() async {
        guard fase == .faltaModelo, let escolhido else { return }
        let vez = vez
        fase = .instalando
        do {
            try await ouvinte.instalar(escolhido)
            if vez == self.vez { await abrir() }
        } catch { if vez == self.vez { falhar(Falha.instalacao(error.localizedDescription)) } }
    }

    public func apertar() {
        guard fase == .pronta, let gravacao else { return }
        tentativas[indice, default: 0] += 1
        inicio = agora()
        fase = .gravando
        do { try gravacao.abrirMicrofone() } catch { falhar(error) }
    }

    public func soltar() async {
        guard fase == .gravando, let gravacao, let inicio, let escolhido else { return }
        let (fimDaFala, vez) = (agora(), vez)
        fase = .transcrevendo
        do { try await gravacao.fecharMicrofone() } catch {
            if vez == self.vez { falhar(error) }
            return
        }
        guard vez == self.vez else { return }
        guard let primeiraPalavra, !palavras(de: finais).isEmpty else { return falhar(Falha.nadaOuvido) }
        let comparacao = Comparacao(roteiro: frase, ouvido: finais)
        medidas[indice] = Medida(
            reconhecedor: escolhido, palavras: comparacao.palavras, erros: comparacao.erros,
            erroPorPalavra: comparacao.erroPorPalavra, palavrasErradas: comparacao.palavrasErradas,
            mudaOComando: comparacao.mudaOComando,
            segundosAtePrimeiraPalavra: (primeiraPalavra - inicio) / .seconds(1),
            segundosAteTextoFinal: (agora() - fimDaFala) / .seconds(1))
        encerrar()
        fase = .medida
    }

    public var podeRepetir: Bool {
        switch fase {
        case .transcrevendo, .medida, .falhou: true
        default: false
        }
    }

    /// Uma frase que falhou pode ficar sem medida, para não prender a prova.
    public var podeAvancar: Bool {
        switch fase {
        case .falhou(.semPortugues), .falhou(.semPermissao), .falhou(.instalacao): false
        case .medida, .falhou: true
        default: false
        }
    }

    public func avancar() async {
        guard podeAvancar, let escolhido else { return }
        guard indice + 1 < roteiro.count else { return fase = .terminada }
        indice += 1
        await preparar(escolhido)
    }

    public func relatorio(macOS: String, picoDeMemoriaMB: Int) -> Relatorio {
        let palavras = medidas.values.reduce(0) { $0 + $1.palavras }
        let erros = medidas.values.reduce(0) { $0 + $1.erros }
        return Relatorio(
            macOS: macOS, picoDeMemoriaMB: picoDeMemoriaMB,
            erroPorPalavra: palavras == 0 ? nil : Double(erros) / Double(palavras),
            frases: roteiro.enumerated().map {
                .init(frase: $1, tentativas: tentativas[$0, default: 0], medida: medidas[$0])
            })
    }

    private func preparar(_ reconhecedor: Reconhecedor) async {
        let vez = encerrar()
        (finais, provisorio, inicio, primeiraPalavra) = ("", "", nil, nil)
        fase = .preparando
        do {
            let nova = try await ouvinte.preparar(reconhecedor) { [weak self] aviso in
                guard let self, vez == self.vez else { return }
                receber(aviso)
            }
            guard vez == self.vez else { return nova.descartar() }
            gravacao = nova
            fase = .pronta
        } catch { if vez == self.vez { falhar(error) } }
    }

    private func receber(_ aviso: Aviso) {
        switch aviso {
        case .falha(let falha): falhar(falha)
        case .trecho(let trecho, let final):
            provisorio = final ? "" : trecho
            if final { finais += " " + trecho }
            if primeiraPalavra == nil, !palavras(de: trecho).isEmpty { primeiraPalavra = agora() }
        }
    }

    private func falhar(_ erro: any Error) {
        encerrar()
        fase = .falhou(erro as? Falha ?? .reconhecimento(erro.localizedDescription))
    }

    @discardableResult
    private func encerrar() -> Int {
        gravacao?.descartar()
        gravacao = nil
        vez += 1
        return vez
    }
}
