import Foundation

/// Quando a etiqueta se recolhe na espera. Recolhida, ficam o alto da cabeça no canto e o aviso
/// na barra de menus. A regra não lê o relógio: quem chama passa a hora, em segundos, de um
/// relógio que só anda para a frente.
public struct EtiquetaNaEspera: Equatable, Sendable {
    /// Quanto tempo a etiqueta fica aberta depois de a assistente entrar na espera.
    public static let prazo: TimeInterval = 6
    /// Quanto tempo a regra espera para tentar de novo, enquanto a pessoa segura a etiqueta.
    public static let novaTentativa: TimeInterval = 2.5

    public private(set) var recolhida = false
    /// A hora de chamar `conferir`. `nil` fora da espera e com a etiqueta já recolhida.
    public private(set) var proxima: TimeInterval?
    private var naEspera = false

    public init() {}

    /// A cada troca de expressão, também quando ela volta para a espera. A etiqueta abre e a
    /// contagem recomeça ou acaba.
    public mutating func mudou(para expressao: Expressao, agora: TimeInterval) {
        naEspera = expressao == .esperando
        recolhida = false
        proxima = naEspera ? agora + Self.prazo : nil
    }

    /// Quando o ponteiro chega ao aviso da barra de menus ou o teclado dá foco nele. A etiqueta
    /// volta e a contagem recomeça.
    public mutating func mostrar(agora: TimeInterval) {
        guard naEspera else { return }
        recolhida = false
        proxima = agora + Self.prazo
    }

    /// Na hora marcada em `proxima`.
    /// - Parameter segura: o ponteiro está em cima da etiqueta ou do aviso, ou o foco do teclado
    ///   está na etiqueta.
    public mutating func conferir(agora: TimeInterval, segura: Bool) {
        guard let hora = proxima, agora >= hora else { return }
        recolhida = !segura
        proxima = segura ? agora + Self.novaTentativa : nil
    }
}

/// Quando o rosto se abaixa na espera, para sair de baixo do ponteiro. A regra não lê o
/// ponteiro: quem chama passa a posição dele, nas mesmas medidas do rosto.
public struct RostoNaEspera: Equatable, Sendable {
    /// O ponteiro mais perto do que isto faz o rosto se abaixar. É uma fração do tamanho dele.
    public static let perto: CGFloat = 0.8
    /// O ponteiro a esta distância ou mais faz o rosto voltar. A diferença para `perto` evita que
    /// ele trema com o ponteiro parado na borda.
    public static let longe: CGFloat = 1.05
    /// Quanto o rosto desce, em fração do tamanho dele.
    public static let descida: CGFloat = 0.27
    /// A distância é medida até um ponto acima do centro do rosto, a esta fração do tamanho.
    public static let acimaDoCentro: CGFloat = 0.18

    public private(set) var abaixado = false
    private var naEspera = false

    public init() {}

    /// A cada troca de expressão. O rosto volta para cima.
    public mutating func mudou(para expressao: Expressao) {
        naEspera = expressao == .esperando
        abaixado = false
    }

    /// A cada movimento do ponteiro. As posições têm a origem no canto de cima, à esquerda, com o
    /// y crescendo para baixo. No macOS, o y do ponteiro cresce para cima: quem chama o converte.
    /// - Parameters:
    ///   - ponteiro: `nil` quando ele sai do monitor dela.
    ///   - rosto: o centro do rosto no lugar de cima, sem o abaixar, para a conta não mudar
    ///     quando ele desce.
    ///   - tamanho: o lado do quadrado em que o rosto é desenhado.
    public mutating func moveu(ponteiro: CGPoint?, rosto: CGPoint, tamanho: CGFloat) {
        guard naEspera, let ponteiro else {
            abaixado = false
            return
        }
        let dx = ponteiro.x - rosto.x
        let dy = ponteiro.y - (rosto.y - Self.acimaDoCentro * tamanho)
        let limite = tamanho * (abaixado ? Self.longe : Self.perto)
        abaixado = (dx * dx + dy * dy).squareRoot() < limite
    }

    /// Quanto somar ao y do centro do rosto, que cresce para baixo.
    public func desce(_ tamanho: CGFloat) -> CGFloat {
        abaixado ? Self.descida * tamanho : 0
    }
}
