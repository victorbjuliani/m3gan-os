import Foundation

// No Mac, as contas do retângulo vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// A moldura do trabalho: uma linha fina em volta do monitor, abaixo da barra de menus, com fita
/// zebrada só nos quatro cantos. As medidas são as do protótipo aprovado, em pontos, com a origem
/// no canto de cima, à esquerda, e o y crescendo para baixo, como em `AreaDoMonitor`.
public struct Moldura: Equatable, Sendable {
    /// Um canto da fita. O meio dela vai de `inicio` até `quina` e de lá até `fim`, com as pontas
    /// retas e a quina em esquadro.
    public struct Canto: Equatable, Sendable {
        public var inicio: CGPoint
        public var quina: CGPoint
        public var fim: CGPoint
    }

    /// Por onde passa o meio da linha amarela. A sombra escura segue o mesmo caminho, por baixo.
    public var fio: CGRect
    /// Os quatro cantos, a partir do de cima, à esquerda, no sentido do relógio.
    public var cantos: [Canto]

    public static let espessuraDoFio: CGFloat = 2
    public static let espessuraDaSombra: CGFloat = 4
    public static let larguraDaFita: CGFloat = 10
    /// A largura de cada listra da fita, amarela ou preta. As listras correm a 45 graus, descendo
    /// para a direita. Pela borda de cima da área, a partir da origem dela, a primeira é a amarela.
    public static let listra: CGFloat = 16
}

extension Moldura {
    /// - Parameter area: o monitor, sem a barra de menus.
    ///
    /// `nil` numa área com 92 pt ou menos de lado, em que os braços de dois cantos se encontram.
    public init?(em area: CGRect) {
        // O meio da fita fica a 6 pt da borda, e cada braço vai até 46 pt dela.
        let (perto, longe): (CGFloat, CGFloat) = (6, 46)
        guard area.width > 2 * longe, area.height > 2 * longe else { return nil }
        // A linha fica toda dentro da área: o meio dela passa a meia espessura da borda.
        let meia = Self.espessuraDoFio / 2
        fio = CGRect(
            x: area.minX + meia, y: area.minY + meia, width: area.width - 2 * meia,
            height: area.height - 2 * meia)
        let (esquerda, direita) = (area.minX + perto, area.maxX - perto)
        let (cima, baixo) = (area.minY + perto, area.maxY - perto)
        func ponto(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        cantos = [
            Canto(
                inicio: ponto(esquerda, area.minY + longe), quina: ponto(esquerda, cima),
                fim: ponto(area.minX + longe, cima)),
            Canto(
                inicio: ponto(area.maxX - longe, cima), quina: ponto(direita, cima),
                fim: ponto(direita, area.minY + longe)),
            Canto(
                inicio: ponto(direita, area.maxY - longe), quina: ponto(direita, baixo),
                fim: ponto(area.maxX - longe, baixo)),
            Canto(
                inicio: ponto(area.minX + longe, baixo), quina: ponto(esquerda, baixo),
                fim: ponto(esquerda, area.maxY - longe)),
        ]
    }
}
