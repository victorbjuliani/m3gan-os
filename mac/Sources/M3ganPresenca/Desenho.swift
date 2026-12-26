/// A ordem dos números que o desenho do rosto recebe. A posição de cada caso, que é o `rawValue`
/// dele, é a posição no bloco que vai para o shader. São todos números de 32 bits, sem espaço
/// entre eles. Os nomes são os do protótipo aprovado.
public enum NumeroDoRosto: Int, CaseIterable, Sendable {
    /// Largura e altura do desenho, em pixels.
    case resX, resY
    case rotX, rotY, rotZ
    /// Abertura do olho da esquerda da tela e do da direita.
    case lidE, lidD
    case gazeX, gazeY
    /// `ring` é o giro do anel do olho, e `mouth`, a boca ao falar. Com o rosto parado, valem zero.
    case pupil, ring, glow, mouth, seam, level, eyeB
    /// O tema claro, que o protótipo aprovado não usa. Vale zero.
    case day
    case brow, smile, jaw, dark, crack, under, halo
    case tintR, tintG, tintB
}

extension Pose {
    /// Os números do desenho, na ordem de `NumeroDoRosto`. `tamanho` é o do desenho, em pixels.
    public func numeros(tamanho: SIMD2<Float>) -> [Float] {
        NumeroDoRosto.allCases.map { numero in
            switch numero {
            case .resX: tamanho.x
            case .resY: tamanho.y
            case .rotX: rot.x
            case .rotY: rot.y
            case .rotZ: rot.z
            case .lidE: lid.x
            case .lidD: lid.y
            case .gazeX: gaze.x
            case .gazeY: gaze.y
            case .pupil: pupil
            case .glow: glow
            case .seam: seam
            case .level: level
            case .eyeB: eyeB
            case .brow: brow
            case .smile: smile
            case .jaw: jaw
            case .dark: dark
            case .crack: crack
            case .under: under
            case .halo: halo
            case .tintR: tint.x
            case .tintG: tint.y
            case .tintB: tint.z
            case .ring, .mouth, .day: 0
            }
        }
    }
}

/// Lembra os números do último desenho, para o rosto parado não ser desenhado de novo à toa, e
/// conta as falhas seguidas de um mesmo desenho. Quem desenha pergunta com `pede` antes de cada
/// tentativa.
public struct UltimoDesenho: Sendable {
    /// Quantas vezes o rosto parado tenta de novo um desenho que não saiu ou que a placa
    /// terminou com erro.
    public static let tentativas = 3

    private var numeros: [Float]?
    private var falhos: [Float]?
    private var falhas = 0

    public init() {}

    /// Sim antes do primeiro desenho e sempre que algum número mudou desde o último. Pedir
    /// números que não são os da falha guardada esquece essa falha: é outro desenho, e o que
    /// falhou tem as tentativas dele outra vez quando for pedido de novo.
    public mutating func pede(_ novos: [Float]) -> Bool {
        if novos != falhos { falhos = nil }
        return novos != numeros
    }

    /// Guarda os números do desenho que acabou de ser entregue à placa. A falha guardada fica:
    /// a placa ainda pode terminar este desenho com erro, e a conta segue de onde estava.
    public mutating func desenhou(_ novos: [Float]) { numeros = novos }

    /// Conta um desenho destes números que não saiu. Sim enquanto vale tentar de novo: depois
    /// de `tentativas` falhas seguidas com os mesmos números, o rosto espera a próxima mudança.
    public mutating func falhou(_ novos: [Float]) -> Bool {
        if novos != falhos { (falhos, falhas) = (novos, 0) }
        falhas += 1
        return falhas <= Self.tentativas
    }

    /// A placa terminou com erro o desenho destes números, depois de entregue. Se ele ainda é o
    /// último entregue, deixa de contar como feito, e a resposta é a de `falhou`. Com outro
    /// desenho já falhando, a conta e a nova tentativa são desse outro, e a resposta é não. O
    /// erro de um desenho que já deu lugar a outro não muda nada.
    public mutating func errou(_ novos: [Float]) -> Bool {
        guard novos == numeros else { return false }
        numeros = nil
        guard falhos == nil || falhos == novos else { return false }
        return falhou(novos)
    }
}
