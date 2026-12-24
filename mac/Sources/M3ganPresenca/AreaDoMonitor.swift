import Foundation

// No Mac, as contas do retângulo vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// O que a conta do lugar recebe de um monitor. As medidas saem em pontos, com a origem no canto
/// de cima do monitor principal e o y crescendo para baixo, como o macOS dá o lugar das janelas.
public struct AreaDoMonitor: Equatable, Sendable {
    /// O monitor sem a barra de menus e, com o Dock numa lateral, sem a faixa dele.
    public var area: CGRect
    /// A faixa do Dock, quando ele fica embaixo e à vista. Tem a largura do monitor.
    public var doca: CGRect?

    /// Com o Dock escondido, o macOS ainda reserva uns poucos pontos na borda dele. Uma faixa
    /// mais fina do que esta não conta como Dock.
    public static let docaMinima: CGFloat = 12

    /// - Parameters:
    ///   - tela: o monitor inteiro, como o macOS o informa, com a origem embaixo.
    ///   - visivel: o monitor sem a barra de menus e sem o Dock, nas mesmas medidas.
    ///   - principal: a altura do monitor principal, que é onde fica a origem.
    public init(tela: CGRect, visivel: CGRect, principal: CGFloat) {
        let conta = { (faixa: CGFloat) in faixa >= Self.docaMinima }
        let esquerda = conta(visivel.minX - tela.minX) ? visivel.minX : tela.minX
        let direita = conta(tela.maxX - visivel.maxX) ? visivel.maxX : tela.maxX
        // No macOS o y cresce para cima. Aqui, o alto de cada retângulo é onde ele começa.
        let cima = principal - visivel.maxY
        let baixo = principal - tela.minY
        area = CGRect(x: esquerda, y: cima, width: direita - esquerda, height: baixo - cima)
        let embaixo = visivel.minY - tela.minY
        doca =
            conta(embaixo)
            ? CGRect(x: tela.minX, y: baixo - embaixo, width: tela.width, height: embaixo) : nil
    }
}
