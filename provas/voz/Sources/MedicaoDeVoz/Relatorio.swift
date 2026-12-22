import Foundation

public struct Medida: Codable, Sendable {
    public let palavras: Int
    public let erros: Int
    public let erroPorPalavra: Double
    public let palavrasErradas: [String]
    public let mudaOComando: Bool
    public let segundosAtePrimeiraPalavra: Double
    public let segundosAteTextoFinal: Double
    public let tentativas: Int
}

/// Só leva frases e palavras do roteiro. O texto ouvido aparece na tela e não entra aqui.
public struct Relatorio: Codable, Sendable {
    public struct Linha: Codable, Sendable {
        public let frase: String
        public let medida: Medida?
    }

    public let reconhecedor: Reconhecedor?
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
            guard let medida = linha.medida else { return "| \(linha.frase) | não medida | | | | |" }
            return "| \(linha.frase) | \(porCento(medida.erroPorPalavra)) | \(medida.mudaOComando ? "sim" : "não") "
                + "| \(segundos(medida.segundosAtePrimeiraPalavra)) | \(segundos(medida.segundosAteTextoFinal)) "
                + "| \(medida.tentativas) |"
        }
        return """
            \(reconhecedor?.rawValue ?? "Sem reconhecedor"), macOS \(macOS), pico de memória do app de \(picoDeMemoriaMB) MB.
            \(erroPorPalavra.map { "Erro por palavra no total: \(porCento($0))." } ?? "Nenhuma frase medida.")

            | Frase | Erro por palavra | Muda o comando | Até a primeira palavra | Até o texto final | Tentativas |
            |---|---|---|---|---|---|
            \(linhas.joined(separator: "\n"))

            """
    }
}
