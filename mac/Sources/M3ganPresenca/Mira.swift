import Foundation
import M3ganNucleo

// No Mac, as contas do retângulo vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// O verbo que aparece em cima da marca do alvo. O texto na tela é o próprio nome. São os quatro
/// do protótipo aprovado. O `lendo` ainda não tem ação no plano: quem lê a tela o passa direto.
public enum Verbo: String, Sendable, CaseIterable {
    case abrindo, lendo, escrevendo, clicando
}

extension Verbo {
    /// O verbo da ação de um passo. Só o tipo da ação conta: o texto que ela carrega veio da
    /// tela ou do pedido e não escolhe o verbo. `nil` para a ação que ainda não tem verbo
    /// aprovado.
    public init?(_ acao: Acao) {
        switch acao {
        case .abrir: self = .abrindo
        case .clicar: self = .clicando
        case .escrever: self = .escrevendo
        case .apertar, .rolar: return nil
        }
    }
}

/// A marca do alvo de um passo: quatro colchetes em volta dele e, quando há, o verbo. As medidas
/// são as do protótipo aprovado, em pontos, com a origem no canto de cima, à esquerda, e o y
/// crescendo para baixo, como em `AreaDoMonitor`.
public struct Mira: Equatable, Sendable {
    /// O retângulo que leva um colchete em cada canto. O traço fica todo por dentro dele.
    public var colchetes: CGRect
    /// O comprimento dos braços de cada colchete, na horizontal e na vertical.
    public var braco: CGSize
    /// `nil` quando a ação não tem verbo ou quando ele não cabe na área.
    public var verbo: Verbo?
    /// Onde o verbo é escrito. Existe sempre que há verbo.
    public var etiqueta: CGRect?

    /// A distância entre o alvo e os colchetes.
    public static let folga: CGFloat = 5
    /// A espessura do traço dos colchetes.
    public static let espessura: CGFloat = 2
}

extension Mira {
    /// - Parameters:
    ///   - alvo: o alvo do passo.
    ///   - area: o monitor em que o alvo está. Nada da marca sai dela.
    ///   - verbo: o verbo e o tamanho que ele ocupa escrito, que vem de quem o desenha.
    ///
    /// `nil` se o alvo não tem tamanho, tem número que não é finito ou está fora da área.
    public init?(alvo: CGRect, em area: CGRect, verbo: (Verbo, CGSize)? = nil) {
        let numeros = [alvo.origin.x, alvo.origin.y, alvo.size.width, alvo.size.height]
        guard numeros.allSatisfy(\.isFinite), alvo.size.width > 0, alvo.size.height > 0 else {
            return nil
        }
        // O que do alvo está à vista na área.
        let (x0, y0) = (max(area.minX, alvo.minX), max(area.minY, alvo.minY))
        let (x1, y1) = (min(area.maxX, alvo.maxX), min(area.maxY, alvo.maxY))
        guard x1 > x0, y1 > y0 else { return nil }
        // Os colchetes ficam a 5 pt disso, sem sair da área.
        let (esquerda, cima) = (max(area.minX, x0 - Self.folga), max(area.minY, y0 - Self.folga))
        let (direita, baixo) = (min(area.maxX, x1 + Self.folga), min(area.maxY, y1 + Self.folga))
        colchetes = CGRect(x: esquerda, y: cima, width: direita - esquerda, height: baixo - cima)
        // O braço de 15 pt não passa do lado de uma marca pequena.
        braco = CGSize(width: min(15, colchetes.width), height: min(15, colchetes.height))
        guard let (verbo, tamanho) = verbo, tamanho.width <= area.width,
            tamanho.height <= area.height
        else { return }
        // O verbo fica 3 pt acima dos colchetes, alinhado à esquerda deles. Sem lugar em cima,
        // vai para baixo.
        var canto = CGPoint(x: colchetes.minX, y: colchetes.minY - 3 - tamanho.height)
        if canto.y < area.minY { canto.y = colchetes.maxY + 3 }
        if canto.y + tamanho.height > area.maxY {
            // Sem lugar embaixo também, vai para dentro do alvo, no canto de cima, à esquerda.
            canto = CGPoint(
                x: colchetes.minX + Self.folga,
                y: min(colchetes.minY + Self.folga, area.maxY - tamanho.height))
        }
        canto.x = min(canto.x, area.maxX - tamanho.width)
        self.verbo = verbo
        etiqueta = CGRect(origin: canto, size: tamanho)
    }
}
