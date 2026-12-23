import M3ganNucleo

/// As cores do protótipo aprovado, em vermelho, verde e azul, de 0 a 1.
public enum Paleta {
    public static let osso = hex(0xECE8D8)
    public static let preto = hex(0x0D0F0D)
    public static let amarelo = hex(0xFFC726)
    public static let vermelho = hex(0xE0261A)

    /// A cor da etiqueta e do aviso da barra de menus.
    public static func etiqueta(_ cor: Cor) -> SIMD3<Float> {
        switch cor {
        case .osso: osso
        case .amarelo: amarelo
        case .vermelho: vermelho
        }
    }

    /// A luz dos olhos. O protótipo usa valores próprios, diferentes dos da etiqueta.
    public static func luzDosOlhos(_ cor: Cor) -> SIMD3<Float> {
        switch cor {
        case .osso: [0.80, 0.92, 0.86]
        case .amarelo: [1, 0.76, 0.14]
        case .vermelho: [1, 0.15, 0.08]
        }
    }

    private static func hex(_ valor: UInt32) -> SIMD3<Float> {
        SIMD3(Float(valor >> 16 & 0xFF), Float(valor >> 8 & 0xFF), Float(valor & 0xFF)) / 255
    }
}
