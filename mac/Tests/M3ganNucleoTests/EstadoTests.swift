import Testing

@testable import M3ganNucleo

private let passo1 = Passo(atual: 1, total: 3)!
private let passo2 = Passo(atual: 2, total: 3)!

private let estados: [Estado] = [
    .esperando, .ouvindo, .pensando, .trabalhando(passo1), .pedindoConfirmacao,
    .conferindoNaTela, .concluido, .semConfirmacao, .travou,
]

private let eventos: [Evento] = [
    .ouvir, .pensar, .trabalhar(passo2), .pedirConfirmacao, .confirmar(passo2), .conferir,
    .terminarConferencia(comProva: true), .terminarConferencia(comProva: false), .travar, .parar,
]

private struct Transicao {
    let de: Estado
    let evento: Evento
    let para: Estado
}

/// Tudo o que é permitido. O que não está aqui precisa dar erro.
private let permitidas: [Transicao] = [
    .init(de: .esperando, evento: .ouvir, para: .ouvindo),

    .init(de: .ouvindo, evento: .pensar, para: .pensando),
    .init(de: .ouvindo, evento: .travar, para: .travou),
    .init(de: .ouvindo, evento: .parar, para: .esperando),

    .init(de: .pensando, evento: .ouvir, para: .ouvindo),
    .init(de: .pensando, evento: .trabalhar(passo2), para: .trabalhando(passo2)),
    .init(de: .pensando, evento: .pedirConfirmacao, para: .pedindoConfirmacao),
    .init(de: .pensando, evento: .travar, para: .travou),
    .init(de: .pensando, evento: .parar, para: .esperando),

    .init(de: .trabalhando(passo1), evento: .trabalhar(passo2), para: .trabalhando(passo2)),
    .init(de: .trabalhando(passo1), evento: .pedirConfirmacao, para: .pedindoConfirmacao),
    .init(de: .trabalhando(passo1), evento: .conferir, para: .conferindoNaTela),
    .init(de: .trabalhando(passo1), evento: .travar, para: .travou),
    .init(de: .trabalhando(passo1), evento: .parar, para: .esperando),

    .init(de: .pedindoConfirmacao, evento: .confirmar(passo2), para: .trabalhando(passo2)),
    .init(de: .pedindoConfirmacao, evento: .travar, para: .travou),
    .init(de: .pedindoConfirmacao, evento: .parar, para: .esperando),

    .init(de: .conferindoNaTela, evento: .terminarConferencia(comProva: true), para: .concluido),
    .init(de: .conferindoNaTela, evento: .terminarConferencia(comProva: false), para: .semConfirmacao),
    .init(de: .conferindoNaTela, evento: .travar, para: .travou),
    .init(de: .conferindoNaTela, evento: .parar, para: .esperando),

    .init(de: .concluido, evento: .ouvir, para: .ouvindo),
    .init(de: .concluido, evento: .parar, para: .esperando),

    .init(de: .semConfirmacao, evento: .ouvir, para: .ouvindo),
    .init(de: .semConfirmacao, evento: .conferir, para: .conferindoNaTela),
    .init(de: .semConfirmacao, evento: .parar, para: .esperando),

    .init(de: .travou, evento: .ouvir, para: .ouvindo),
    .init(de: .travou, evento: .pensar, para: .pensando),
    .init(de: .travou, evento: .parar, para: .esperando),
]

@Suite("Rótulo e cor")
struct AparenciaTests {
    @Test("Cada estado tem o rótulo e a cor aprovados no protótipo", arguments: [
        (Estado.esperando, "Esperando uma tarefa", Cor.osso),
        (.ouvindo, "Ouvindo você", .osso),
        (.pensando, "Pensando", .amarelo),
        (.trabalhando(passo2), "Trabalhando, passo 2 de 3", .amarelo),
        (.pedindoConfirmacao, "Esperando a sua resposta", .vermelho),
        (.conferindoNaTela, "Conferindo na tela", .amarelo),
        (.concluido, "Tarefa concluída", .osso),
        (.semConfirmacao, "Não consegui confirmar", .vermelho),
        (.travou, "Travei, preciso de você", .vermelho),
    ])
    func aparencia(estado: Estado, rotulo: String, cor: Cor) {
        #expect(estado.rotulo == rotulo)
        #expect(estado.cor == cor)
    }

    @Test("Passo aceita só de 1 até o total")
    func passo() {
        #expect(Passo(atual: 1, total: 1) != nil)
        #expect(Passo(atual: 3, total: 3) != nil)
        #expect(Passo(atual: 0, total: 3) == nil)
        #expect(Passo(atual: 4, total: 3) == nil)
        #expect(Passo(atual: 0, total: 0) == nil)
        #expect(Passo(atual: 1, total: -1) == nil)
    }
}

@Suite("Transições")
struct TransicaoTests {
    @Test("Cada par de estado e evento segue a tabela ou dá erro", arguments: estados, eventos)
    func tabela(estado: Estado, evento: Evento) throws {
        if let esperada = permitidas.first(where: { $0.de == estado && $0.evento == evento }) {
            #expect(try estado.depois(de: evento) == esperada.para)
        } else {
            #expect(throws: TransicaoInvalida(estado: estado, evento: evento)) {
                try estado.depois(de: evento)
            }
        }
    }

    @Test("Transição inválida mantém o estado de quem chamou")
    func erroMantemEstado() {
        var estado = Estado.trabalhando(passo1)
        #expect(throws: TransicaoInvalida.self) {
            estado = try estado.depois(de: .terminarConferencia(comProva: true))
        }
        #expect(estado == .trabalhando(passo1))
    }

    @Test("Só se chega a concluído com prova, a partir da conferência", arguments: estados, eventos)
    func concluidoExigeProva(estado: Estado, evento: Evento) {
        guard (try? estado.depois(de: evento)) == .concluido else { return }
        #expect(estado == .conferindoNaTela)
        #expect(evento == .terminarConferencia(comProva: true))
    }

    @Test("Parar vale em todo estado, menos esperando", arguments: estados)
    func parar(estado: Estado) {
        #expect((try? estado.depois(de: .parar)) == (estado == .esperando ? nil : .esperando))
    }
}

@Suite("Aviso falado")
struct AvisoFaladoTests {
    @Test("Fala ao começar, pedir confirmação, terminar e travar", arguments: estados, estados)
    func aviso(de: Estado, para: Estado) {
        let falados: [Estado] = [
            .trabalhando(passo1), .pedindoConfirmacao, .concluido, .semConfirmacao, .travou,
        ]
        #expect(mereceAvisoFalado(de: de, para: para) == (de != para && falados.contains(para)))
    }

    @Test("Mudar de passo não é começar de novo")
    func mudarDePasso() {
        #expect(!mereceAvisoFalado(de: .trabalhando(passo1), para: .trabalhando(passo2)))
    }
}
