import Foundation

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

    public func json() throws -> String {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try codificador.encode(self), as: UTF8.self)
    }

    public var tabela: String {
        func porCento(_ taxa: Double) -> String { "\(Int((taxa * 100).rounded()))%" }
        func segundos(_ valor: Double) -> String {
            String(format: "%.2f s", valor).replacing(".", with: ",")
        }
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
