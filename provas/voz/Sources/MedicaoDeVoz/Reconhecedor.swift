import Foundation

/// Na ordem de preferência. A Apple indica o segundo para o Mac em que o primeiro não funciona.
public enum Reconhecedor: String, CaseIterable, Codable, Sendable {
    case speechTranscriber = "SpeechTranscriber"
    case dictationTranscriber = "DictationTranscriber"

    /// A Apple só limita o primeiro por aparelho.
    public func funciona(comFala falaDisponivel: Bool) -> Bool { self != .speechTranscriber || falaDisponivel }
}

public struct Consulta: Sendable {
    public enum Portugues: Sendable { case naoAceito, faltaInstalar, instalado }

    public let reconhecedor: Reconhecedor
    public let disponivel: Bool
    public let portugues: Portugues

    public init(_ reconhecedor: Reconhecedor, disponivel: Bool, portugues: Portugues) {
        self.reconhecedor = reconhecedor
        self.disponivel = disponivel
        self.portugues = portugues
    }

    var serve: Bool { disponivel && portugues != .naoAceito }

    public var descricao: String {
        let situacao =
            switch (disponivel, portugues) {
            case (false, _): "não funciona neste Mac"
            case (_, .naoAceito): "não aceita português do Brasil"
            case (_, .faltaInstalar): "aceita português do Brasil, falta instalar o idioma"
            case (_, .instalado): "aceita português do Brasil, idioma instalado"
            }
        return "\(reconhecedor.rawValue): \(situacao)"
    }
}

public enum Falha: Error, Hashable, Sendable {
    case semPermissao, semPortugues, semMicrofone, trocaDeMicrofone, nadaOuvido, trocaDeAparelho, semVoz
    case instalacao(String), reconhecimento(String)

    public var mensagem: String {
        switch self {
        case .semPermissao:
            "O app não tem permissão para usar o microfone. Libere em Ajustes do Sistema, Privacidade e Segurança, Microfone. Depois, abra o app de novo."
        case .semPortugues:
            "Nenhum reconhecedor deste Mac aceita português do Brasil. Atualize o macOS e tente de novo."
        case .semMicrofone:
            "Nenhum microfone encontrado. Conecte um e tente de novo."
        case .trocaDeMicrofone:
            "O microfone mudou durante a gravação, e esta tentativa foi descartada. Diga a frase de novo."
        case .nadaOuvido:
            "Nenhuma palavra foi reconhecida. Confira o microfone escolhido em Ajustes do Sistema, Som, e diga a frase de novo."
        case .trocaDeAparelho:
            "O microfone ou a saída de som mudou, e esta rodada foi descartada. Comece a rodada de novo."
        case .semVoz:
            "Este Mac não tem voz em português do Brasil. Baixe uma em Ajustes do Sistema, Acessibilidade, e comece a rodada de novo."
        case .instalacao(let motivo):
            "Não foi possível instalar o idioma. Confira a internet e o espaço em disco e tente de novo. Detalhe técnico: \(motivo)"
        case .reconhecimento(let motivo):
            "A transcrição parou por um erro do macOS. Tente de novo. Detalhe técnico: \(motivo)"
        }
    }
}

/// O macOS avisa mudança de áudio também quando o fone só muda de modo, sem trocar de aparelho.
public func trocouDeMicrofone(antes: String, agora: String?) -> Bool { antes != agora }

/// A Apple devolve um idioma equivalente, que pode ser o português de outro país.
public func soDoBrasil(_ idioma: Locale?) -> Locale? { idioma?.region?.identifier == "BR" ? idioma : nil }
