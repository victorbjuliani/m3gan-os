/// Em que parte da tarefa a assistente está. Só existe com `1 <= atual <= total`.
public struct Passo: Hashable, Sendable {
    public let atual: Int
    public let total: Int

    public init?(atual: Int, total: Int) {
        guard atual >= 1, atual <= total else { return nil }
        self.atual = atual
        self.total = total
    }
}

/// Cor única dos olhos e da etiqueta.
public enum Cor: Hashable, Sendable {
    /// À disposição da pessoa.
    case osso
    /// Trabalhando.
    case amarelo
    /// Precisa da pessoa.
    case vermelho
}

public enum Estado: Hashable, Sendable {
    case esperando
    case ouvindo
    case pensando
    case trabalhando(Passo)
    case pedindoConfirmacao
    case conferindoNaTela
    case concluido
    case semConfirmacao
    case travou

    /// Texto da etiqueta e da barra de menus.
    public var rotulo: String {
        switch self {
        case .esperando: "Esperando uma tarefa"
        case .ouvindo: "Ouvindo você"
        case .pensando: "Pensando"
        case .trabalhando(let passo): "Trabalhando, passo \(passo.atual) de \(passo.total)"
        case .pedindoConfirmacao: "Esperando a sua resposta"
        case .conferindoNaTela: "Conferindo na tela"
        case .concluido: "Tarefa concluída"
        case .semConfirmacao: "Não consegui confirmar"
        case .travou: "Travei, preciso de você"
        }
    }

    public var cor: Cor {
        switch self {
        case .esperando, .ouvindo, .concluido: .osso
        case .pensando, .trabalhando, .conferindoNaTela: .amarelo
        case .pedindoConfirmacao, .semConfirmacao, .travou: .vermelho
        }
    }
}
