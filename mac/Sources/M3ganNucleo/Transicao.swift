/// O que pode acontecer com a assistente.
public enum Evento: Hashable, Sendable {
    case ouvir
    case pensar
    /// Começa a trabalhar ou passa para outro passo.
    case trabalhar(Passo)
    case pedirConfirmacao
    /// A pessoa disse sim, e o trabalho segue neste passo.
    case confirmar(Passo)
    case conferir
    case terminarConferencia(comProva: Bool)
    case travar
    /// Volta a esperar. Vale para a interrupção, para o "não" a um pedido de
    /// confirmação e para o descanso depois que a tarefa termina.
    case parar
}

public struct TransicaoInvalida: Error, Hashable {
    public let estado: Estado
    public let evento: Evento
}

extension Estado {
    /// Única fonte das transições válidas. O que não está aqui é erro.
    public func depois(de evento: Evento) throws(TransicaoInvalida) -> Estado {
        switch (self, evento) {
        case (.esperando, .parar):
            throw TransicaoInvalida(estado: self, evento: evento)
        case (_, .parar):
            return .esperando

        case (.esperando, .ouvir), (.pensando, .ouvir),
            (.concluido, .ouvir), (.semConfirmacao, .ouvir), (.travou, .ouvir):
            return .ouvindo

        case (.ouvindo, .pensar), (.travou, .pensar):
            return .pensando

        case (.pensando, .trabalhar(let passo)), (.trabalhando, .trabalhar(let passo)),
            (.pedindoConfirmacao, .confirmar(let passo)):
            return .trabalhando(passo)

        case (.pensando, .pedirConfirmacao), (.trabalhando, .pedirConfirmacao):
            return .pedindoConfirmacao

        case (.trabalhando, .conferir), (.semConfirmacao, .conferir):
            return .conferindoNaTela

        case (.conferindoNaTela, .terminarConferencia(let comProva)):
            return comProva ? .concluido : .semConfirmacao

        case (.ouvindo, .travar), (.pensando, .travar), (.trabalhando, .travar),
            (.pedindoConfirmacao, .travar), (.conferindoNaTela, .travar):
            return .travou

        default:
            throw TransicaoInvalida(estado: self, evento: evento)
        }
    }
}

/// Diz se a mudança merece aviso em voz alta. As outras ficam só na etiqueta.
public func mereceAvisoFalado(de anterior: Estado, para atual: Estado) -> Bool {
    switch (anterior, atual) {
    // Outro passo da mesma tarefa, ou nenhuma mudança.
    case (.trabalhando, .trabalhando): false
    case _ where anterior == atual: false
    case (_, .trabalhando), (_, .pedindoConfirmacao), (_, .concluido),
        (_, .semConfirmacao), (_, .travou): true
    case (_, .esperando), (_, .ouvindo), (_, .pensando), (_, .conferindoNaTela): false
    }
}
