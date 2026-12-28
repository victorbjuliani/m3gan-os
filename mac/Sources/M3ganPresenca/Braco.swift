import Foundation

// No Mac, as contas do ponto vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// O braço dela, parado: do ombro, escondido atrás do pescoço, à ponta do dedo. As medidas são
/// as do protótipo aprovado, em pontos, com o y crescendo para baixo, como em `Lugar`. A escala
/// do protótipo vale sempre 1.
public struct Braco: Equatable, Sendable {
    /// O que o dedo faz no ponto apontado.
    public enum Gesto: Equatable, Sendable {
        /// Trabalhando: a ponta do dedo fica no alvo do passo.
        case noAlvo
        /// No pedido de confirmação: a ponta do dedo fica parada no ar, a 12 pt do centro do
        /// botão, sem tocar nele. Fica acima dele, com o cotovelo para cima. Quando ela está
        /// abaixo do botão, o braço chega por baixo, e o dedo fica abaixo do centro.
        case noAr(porBaixo: Bool)
    }

    public var ombro: CGPoint
    public var cotovelo: CGPoint
    public var punho: CGPoint
    public var dedo: CGPoint
    /// Para onde a mão aponta, do cotovelo para a ponta do dedo, com comprimento 1.
    public var direcao: CGPoint
    /// A mão é desenhada com o dedo para a direita e o polegar em cima. Com o dedo à esquerda
    /// do cotovelo, quem desenha espelha a mão antes de girar, e o polegar continua em cima.
    public var virada: Bool

    /// O comprimento da mão, do punho à ponta do dedo.
    public static let mao: CGFloat = 96
    /// A distância da ponta do dedo ao centro do botão, no pedido de confirmação.
    public static let noAr: CGFloat = 12
    /// O ombro fica esta parte do lado do rosto à esquerda do centro dele.
    static let ombroAoLado: CGFloat = 0.05
    /// O ombro fica esta parte do lado do rosto abaixo do centro dele.
    static let ombroAbaixo: CGFloat = 0.33
    /// A distância, na horizontal, do cotovelo ao meio do caminho entre o ombro e o dedo.
    static let cotoveloAoLado: CGFloat = 30
    /// Por cima, o cotovelo fica acima do mais alto entre o ombro e o dedo: esta medida mais
    /// uma parte da distância entre os dois.
    static let subida: (fixa: CGFloat, daDistancia: CGFloat) = (40, 0.24)
    /// Por baixo, o cotovelo fica abaixo do dedo: o maior entre esta medida e uma parte da
    /// distância do ombro ao dedo.
    static let descida: (minima: CGFloat, daDistancia: CGFloat) = (70, 0.3)
    /// Por baixo, o cotovelo não desce além desta distância acima do ombro.
    static let acimaDoOmbro: CGFloat = 20
}

extension Braco {
    /// - Parameters:
    ///   - rosto: o centro do rosto, como em `Lugar`.
    ///   - tamanho: o lado do quadrado em que o rosto é desenhado.
    ///   - ponto: o que o dedo aponta: o alvo do passo ou o centro do botão.
    ///   - gesto: o que o dedo faz ali.
    ///
    /// `nil` quando não há braço: com número que não é finito, com o rosto sem tamanho, quando
    /// a mão não cabe entre o cotovelo e o dedo e quando, por baixo, o cotovelo não ficaria
    /// abaixo do dedo.
    public init?(rosto: CGPoint, tamanho: CGFloat, ponto: CGPoint, gesto: Gesto) {
        guard tamanho > 0 else { return nil }
        let ombro = CGPoint(
            x: rosto.x - Self.ombroAoLado * tamanho, y: rosto.y + Self.ombroAbaixo * tamanho)
        var dedo = ponto
        var porBaixo = false
        if case .noAr(let baixo) = gesto {
            porBaixo = baixo
            dedo.y += baixo ? Self.noAr : -Self.noAr
        }
        let distancia = comprimento(ombro.x - dedo.x, ombro.y - dedo.y)
        var cotovelo = CGPoint(x: (ombro.x + dedo.x) / 2, y: 0)
        if porBaixo {
            // O cotovelo vai para o lado em que o dedo está.
            cotovelo.x += dedo.x < ombro.x ? -Self.cotoveloAoLado : Self.cotoveloAoLado
            cotovelo.y = min(
                ombro.y - Self.acimaDoOmbro,
                dedo.y + max(Self.descida.minima, Self.descida.daDistancia * distancia))
            guard cotovelo.y > dedo.y else { return nil }
        } else {
            cotovelo.x += Self.cotoveloAoLado
            cotovelo.y =
                min(ombro.y, dedo.y) - (Self.subida.fixa + Self.subida.daDistancia * distancia)
        }
        let (dx, dy) = (dedo.x - cotovelo.x, dedo.y - cotovelo.y)
        let ate = comprimento(dx, dy)
        // Nenhum braço sai com número que não é finito: se a entrada traz um, ou se a conta
        // estoura e algum ponto deixa de ser finito, a distância também deixa. A outra metade é
        // uma regra provisória, para o alvo perto demais dela, que o protótipo não mostra: sem
        // lugar para a mão entre o cotovelo e o dedo, não há braço.
        guard ate.isFinite, ate >= Self.mao else { return nil }
        let direcao = CGPoint(x: dx / ate, y: dy / ate)
        self.ombro = ombro
        self.cotovelo = cotovelo
        self.dedo = dedo
        self.direcao = direcao
        punho = CGPoint(x: dedo.x - Self.mao * direcao.x, y: dedo.y - Self.mao * direcao.y)
        virada = dx < 0
    }
}

/// O comprimento de um vetor. Só usa soma, produto e raiz quadrada, que dão o mesmo resultado
/// no Mac e no Linux.
private func comprimento(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
    (x * x + y * y).squareRoot()
}
