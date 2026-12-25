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

/// Lembra os números do último desenho, para o rosto parado não ser desenhado de novo à toa.
public struct UltimoDesenho: Sendable {
    /// Quantas vezes o rosto parado tenta de novo um desenho que não saiu.
    public static let tentativas = 3

    private var numeros: [Float]?
    private var falhos: [Float]?
    private var falhas = 0

    public init() {}

    /// Sim antes do primeiro desenho e sempre que algum número mudou desde o último. Pedir os
    /// números já desenhados esquece a falha guardada: se o desenho que falhou for pedido de
    /// novo, tem as tentativas dele outra vez.
    public mutating func pede(_ novos: [Float]) -> Bool {
        if novos == numeros { falhos = nil }
        return novos != numeros
    }

    /// Guarda os números do desenho que acabou de ser feito.
    public mutating func desenhou(_ novos: [Float]) { (numeros, falhos) = (novos, nil) }

    /// Conta um desenho destes números que não saiu. Sim enquanto vale tentar de novo: depois
    /// de `tentativas` falhas seguidas com os mesmos números, o rosto espera a próxima mudança.
    public mutating func falhou(_ novos: [Float]) -> Bool {
        if novos != falhos { (falhos, falhas) = (novos, 0) }
        falhas += 1
        return falhas <= Self.tentativas
    }
}
