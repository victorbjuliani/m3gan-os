import Foundation

private func emJSON(_ relatorio: some Encodable) throws -> String {
    let codificador = JSONEncoder()
    codificador.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try codificador.encode(relatorio), as: UTF8.self)
}

private func segundos(_ valor: Double) -> String {
    String(format: "%.2f s", valor).replacing(".", with: ",")
}

public struct Medida: Codable, Sendable {
    public let reconhecedor: Reconhecedor
    public let palavras: Int
    public let erros: Int
    public let erroPorPalavra: Double
    public let palavrasErradas: [String]
    public let mudaOComando: Bool
    public let segundosAtePrimeiraPalavra: Double
    public let segundosAteTextoFinal: Double
}

/// Só leva frases e palavras do roteiro. O texto ouvido aparece na tela e não entra aqui.
public struct Relatorio: Codable, Sendable {
    public struct Linha: Codable, Sendable {
        public let frase: String
        public let tentativas: Int
        public let medida: Medida?
    }

    public let macOS: String
    public let picoDeMemoriaMB: Int
    public let erroPorPalavra: Double?
    public let frases: [Linha]

    public func json() throws -> String { try emJSON(self) }

    public var tabela: String {
        func porCento(_ taxa: Double) -> String { "\(Int((taxa * 100).rounded()))%" }
        let linhas = frases.map { linha in
            let inicio = "| \(linha.frase) | \(linha.tentativas) |"
            guard let medida = linha.medida else { return "\(inicio) não medida | | | | |" }
            return "\(inicio) \(porCento(medida.erroPorPalavra)) | \(medida.mudaOComando ? "sim" : "não") "
                + "| \(segundos(medida.segundosAtePrimeiraPalavra)) | \(segundos(medida.segundosAteTextoFinal)) "
                + "| \(medida.reconhecedor.rawValue) |"
        }
        return """
            macOS \(macOS), pico de memória do app de \(picoDeMemoriaMB) MB.
            \(erroPorPalavra.map { "Erro por palavra no total: \(porCento($0))." } ?? "Nenhuma frase medida.")

            | Frase | Tentativas | Erro por palavra | Muda o comando | Até a primeira palavra | Até o texto final | Reconhecedor |
            |---|---|---|---|---|---|---|
            \(linhas.joined(separator: "\n"))

            """
    }
}

public enum Rodada: String, Codable, Sendable {
    case ordem = "com a ordem"
    case silencio = "em silêncio"
}

/// Quem mede escolhe. O nome do aparelho fica fora do relatório porque pode ter o nome da pessoa.
public enum Saida: String, Codable, CaseIterable, Sendable {
    case altoFalante = "alto-falante do Mac"
    case fone = "fone de ouvido"
}

public struct ResultadoDaRodada: Codable, Sendable {
    public let saida: Saida
    public let rodada: Rodada
    public let reconhecedor: Reconhecedor
    public let falas: Int
    /// Falas que pararam sem ninguém ter dado a ordem.
    public let paradasSozinha: Int
    /// Um número por ordem ouvida, do aviso na tela até a fala parar.
    public let segundosAteParar: [Double]

    fileprivate var linha: String {
        let ordens = rodada == .ordem ? "\(segundosAteParar.count) de \(falas - paradasSozinha)" : "não se aplica"
        var tempo = "| |"
        if let pior = segundosAteParar.max() {
            let (ordenados, total) = (segundosAteParar.sorted(), segundosAteParar.count)
            tempo = "| \(segundos((ordenados[(total - 1) / 2] + ordenados[total / 2]) / 2)) | \(segundos(pior))"
        }
        return "| \(saida.rawValue) | \(rodada.rawValue) | \(ordens) | \(paradasSozinha) de \(falas) \(tempo) "
            + "| \(reconhecedor.rawValue) |"
    }
}

/// Só números. Nada do que foi ouvido entra aqui.
public struct RelatorioDaInterrupcao: Codable, Sendable {
    public let macOS: String
    public let rodadas: [ResultadoDaRodada]

    public func json() throws -> String { try emJSON(self) }

    public var tabela: String {
        """
        macOS \(macOS), falas de 20 segundos.

        | Saída de som | Rodada | Ordens ouvidas | Parou sozinha | Tempo até parar, mediana | Tempo até parar, pior | Reconhecedor |
        |---|---|---|---|---|---|---|
        \(rodadas.map(\.linha).joined(separator: "\n"))

        """
    }
}
