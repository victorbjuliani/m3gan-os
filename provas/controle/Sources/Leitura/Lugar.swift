/// Em pontos, como o macOS mede as janelas. A origem é o canto de cima, à esquerda, do monitor
/// principal, e um monitor à esquerda ou acima dele tem valores negativos.
public struct Retangulo: Hashable, Sendable {
    public var x, y, largura, altura: Double

    public init(x: Double, y: Double, largura: Double, altura: Double) {
        (self.x, self.y, self.largura, self.altura) = (x, y, largura, altura)
    }

    func contem(x: Double, y: Double) -> Bool {
        x >= self.x && x < self.x + largura && y >= self.y && y < self.y + altura
    }
}

public struct Monitor: Hashable, Sendable {
    /// Sem repetir numa mesma leitura: é por ele que a posição diz qual é o monitor.
    public var nome: String
    public var lugar: Retangulo

    public init(nome: String, lugar: Retangulo) {
        self.nome = nome
        self.lugar = lugar
    }
}

/// O centro de um item, em pontos inteiros contados do canto do monitor em que ele está. A escala do monitor não
/// entra: o macOS já dá o lugar das janelas em pontos.
public struct Posicao: Hashable, Sendable {
    public let monitor: String
    public let x, y: Int

    /// `nil` se o item não tem lugar ou se o centro dele está fora de todos os monitores.
    public init?(de item: Retangulo?, em monitores: [Monitor]) {
        guard let item else { return nil }
        let (x, y) = (item.x + item.largura / 2, item.y + item.altura / 2)
        guard let monitor = monitores.first(where: { $0.lugar.contem(x: x, y: y) }) else { return nil }
        self.monitor = monitor.nome
        self.x = Int((x - monitor.lugar.x).rounded(.down))
        self.y = Int((y - monitor.lugar.y).rounded(.down))
    }
}
