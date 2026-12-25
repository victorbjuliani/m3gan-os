/// O resultado de uma medição do desenho. Os tempos são em milissegundos.
public struct Estatistica: Equatable, Sendable {
    public let quadros: Int
    public let mediana: Double, pior: Double
    /// O tempo do quadro de preparo, que fica fora da mediana e do pior.
    public let preparo: Double

    /// Uma linha só com os números, os tempos arredondados na segunda casa.
    public var relatorio: String {
        let casas = { (tempo: Double) in (tempo * 100).rounded() / 100 }
        return "\(quadros) quadros, mediana \(casas(mediana)) ms, pior \(casas(pior)) ms. "
            + "Quadro de preparo, fora da conta: \(casas(preparo)) ms"
    }
}

/// Junta o tempo de cada quadro de uma medição. Não guarda nada além dos tempos.
public struct Medidor: Sendable {
    /// As poses da medição, uma por quadro. A expressão muda a cada quadro, para o rosto ser
    /// desenhado de novo, e o nível de susto muda a cada volta pelas expressões.
    public static let poses: [Pose] = (0..<300).map { quadro in
        let expressoes = Expressao.allCases
        let sustos = Susto.allCases
        return Pose(
            expressoes[quadro % expressoes.count],
            susto: sustos[quadro / expressoes.count % sustos.count])
    }

    private let preparo: Double
    private var tempos: [Double] = []

    /// - Parameter preparo: o tempo do quadro desenhado antes da medição, em milissegundos.
    public init(preparo: Double) { self.preparo = preparo }

    /// Anota o tempo de um quadro, em milissegundos.
    public mutating func anota(_ tempo: Double) { tempos.append(tempo) }

    /// `nil` enquanto nenhum tempo foi anotado.
    public var estatistica: Estatistica? {
        let ordem = tempos.sorted()
        guard let pior = ordem.last else { return nil }
        // Com quantidade ímpar, os dois índices são o do meio, e a média dá o próprio tempo.
        let mediana = (ordem[(ordem.count - 1) / 2] + ordem[ordem.count / 2]) / 2
        return Estatistica(quadros: ordem.count, mediana: mediana, pior: pior, preparo: preparo)
    }
}
