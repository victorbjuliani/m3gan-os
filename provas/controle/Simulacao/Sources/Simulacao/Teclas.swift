/// O teclado em uso.
public protocol Teclado: Sendable {
    var nome: String { get }
    /// Como sair com este caractere. `nil` se o teclado não o tem.
    func combinacao(para caractere: String) -> Combinacao?
}

public struct Combinacao: Hashable, Sendable {
    /// O que está escrito na tecla.
    public var tecla: String
    public var shift, option: Bool

    public init(tecla: String, shift: Bool = false, option: Bool = false) {
        (self.tecla, self.shift, self.option) = (tecla, shift, option)
    }
}

/// As teclas que seriam apertadas juntas. Aqui elas só aparecem na tela.
public struct TeclasMostradas: Hashable, Sendable {
    public let teclado: String
    public let teclas: [String]
    /// O atalho como foi pedido, sem o que este teclado acrescenta.
    public let pedido: String
    /// As que o teclado em uso acrescentou ao atalho.
    public let acrescentadas: [String]

    private static let comNome = [
        "control": "Control", "option": "Option", "shift": "Shift", "cmd": "Command", "tab": "Tab",
        "enter": "Return", "esc": "Esc", "space": "Espaço", "delete": "Delete",
    ]
    private static let ordem = ["Control", "Option", "Shift", "Command"]

    /// `nil` se falta alguma tecla neste teclado.
    init?(_ atalho: [String], em teclado: any Teclado) {
        var (modificadoras, outras, acrescentadas) = (Set<String>(), [String](), [String]())
        for tecla in atalho {
            if let nome = Self.comNome[tecla] {
                if Self.ordem.contains(nome) { modificadoras.insert(nome) } else { outras.append(nome) }
                continue
            }
            guard let combinacao = teclado.combinacao(para: tecla) else { return nil }
            outras.append(combinacao.tecla)
            if combinacao.shift { acrescentadas.append("Shift") }
            if combinacao.option { acrescentadas.append("Option") }
        }
        acrescentadas.removeAll { modificadoras.contains($0) }
        modificadoras.formUnion(acrescentadas)
        self.teclado = teclado.nome
        self.pedido = atalho.map { Self.comNome[$0] ?? $0.uppercased() }.joined(separator: " + ")
        self.teclas = Self.ordem.filter(modificadoras.contains) + outras
        self.acrescentadas = acrescentadas
    }
}
