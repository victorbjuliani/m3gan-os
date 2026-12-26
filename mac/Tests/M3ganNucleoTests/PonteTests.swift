import Foundation
import Testing

@testable import M3ganNucleo

private let passo1 = Passo(atual: 1, total: 3)

/// Guarda o que recebeu. O Rust chama de qualquer thread.
private final class Anotador: Ouvinte, @unchecked Sendable {
    private let trava = NSLock()
    private var recebidas: [Mudanca] = []

    var estados: [Estado] { trava.withLock { recebidas.map(\.estado) } }
    var todas: [Mudanca] { trava.withLock { recebidas } }

    func mudou(mudanca: Mudanca) {
        trava.withLock { recebidas.append(mudanca) }
    }
}

/// Anota quem foi solto, para o teste ver que a escuta acabou também no Rust.
private final class AssistenteEspiada: Assistente, @unchecked Sendable {
    private let trava = NSLock()
    private var _soltos: [UInt64] = []

    var soltos: [UInt64] { trava.withLock { _soltos } }

    override func pararDeEscutar(id: UInt64) throws {
        try super.pararDeEscutar(id: id)
        trava.withLock { _soltos.append(id) }
    }
}

@Suite("Estado e evento pela ponte")
struct EstadoTests {
    @Test("A mudança chega com rótulo, cor, passo e instante")
    func mudanca() throws {
        let assistente = try Assistente()
        #expect(try assistente.atual().estado == .esperando)
        let antes = Date()
        for evento in [Evento.ouvir, .pensar, .trabalhar(passo1)] {
            try assistente.enviar(evento: evento)
        }
        let atual = try assistente.atual()
        #expect(atual.estado == .trabalhando(passo1))
        #expect(atual.rotulo == "Trabalhando, passo 1 de 3")
        #expect(atual.cor == .amarelo)
        // A data do Swift arredonda abaixo do microssegundo.
        #expect(atual.instante >= antes.addingTimeInterval(-0.001))
        #expect(atual.instante <= Date().addingTimeInterval(0.001))
    }

    @Test("Cada mudança leva o botão e o lembrete de parar que a etiqueta mostra no estado")
    func linhaDeParar() throws {
        let assistente = try Assistente()
        let anotador = Anotador()
        _ = try assistente.escutar(ouvinte: anotador)
        var atuais = [try assistente.atual()]
        // Um estado de cada tipo: nada, botão e lembrete, só lembrete e, na volta, nada.
        for evento in [Evento.ouvir, .pensar, .pedirConfirmacao, .parar] {
            try assistente.enviar(evento: evento)
            atuais.append(try assistente.atual())
        }
        // Vale para o que `atual` devolve e para o que o ouvinte recebe.
        for mudancas in [atuais, anotador.todas] {
            #expect(mudancas.map(\.estado) == [
                .esperando, .ouvindo, .pensando, .pedindoConfirmacao, .esperando,
            ])
            #expect(mudancas.map(\.botaoDeParar) == [nil, "Parar", "Parar", nil, nil])
            #expect(mudancas.map(\.lembreteDeParar) == [
                nil, "ou aperte esc duas vezes", "ou aperte esc duas vezes",
                "esc duas vezes também cancela", nil,
            ])
        }
    }
}

@Suite("Erro pela ponte")
struct ErroTests {
    @Test("Evento que não vale chega como erro e mantém o estado")
    func transicaoInvalida() throws {
        let assistente = try Assistente()
        #expect(throws: ErroPonte.TransicaoInvalida(estado: .esperando, evento: .conferir)) {
            try assistente.enviar(evento: .conferir)
        }
        #expect(try assistente.atual().estado == .esperando)
    }

    @Test("Erro no meio da tarefa mantém o estado de quem chamou")
    func erroMantemEstado() throws {
        let assistente = try Assistente()
        for evento in [Evento.ouvir, .pensar, .trabalhar(passo1)] {
            try assistente.enviar(evento: evento)
        }
        let antes = try assistente.atual()
        let evento = Evento.terminarConferencia(comProva: true)
        #expect(throws: ErroPonte.TransicaoInvalida(estado: .trabalhando(passo1), evento: evento)) {
            try assistente.enviar(evento: evento)
        }
        #expect(try assistente.atual() == antes)
    }

    @Test("Passo que não existe chega como erro", arguments: [(0, 3), (4, 3), (0, 0)])
    func passoInvalido(atual: UInt32, total: UInt32) throws {
        let assistente = try Assistente()
        try assistente.enviar(evento: .ouvir)
        try assistente.enviar(evento: .pensar)
        #expect(throws: ErroPonte.PassoInvalido(atual: atual, total: total)) {
            try assistente.enviar(evento: .trabalhar(Passo(atual: atual, total: total)))
        }
        #expect(try assistente.atual().estado == .pensando)
    }

    @Test("Pânico em Rust chega como erro, e a assistente continua funcionando")
    func panico() throws {
        let assistente = try Assistente()
        #expect(throws: (any Error).self) { try assistente.falharDeProposito() }
        try assistente.enviar(evento: .ouvir)
        #expect(try assistente.atual().estado == .ouvindo)
    }
}

@Suite("Escuta pela ponte")
struct EscutaTests {
    @Test("Entrega o estado atual e cada mudança, em ordem", .timeLimit(.minutes(1)))
    func ordem() async throws {
        let assistente = try Assistente()
        let mudancas = try assistente.mudancas()
        var esperadas = [try assistente.atual()]
        for evento in [Evento.ouvir, .pensar, .travar] {
            // Sem a espera, dois instantes seguidos poderiam sair iguais.
            try await Task.sleep(for: .milliseconds(2))
            try assistente.enviar(evento: evento)
            esperadas.append(try assistente.atual())
        }
        esperadas[3].avisoFalado = true

        var recebidas: [Mudanca] = []
        for await mudanca in mudancas {
            recebidas.append(mudanca)
            if mudanca.estado == .travou { break }
        }
        #expect(recebidas.map(\.estado) == [.esperando, .ouvindo, .pensando, .travou])
        #expect(recebidas.map(\.rotulo) == [
            "Esperando uma tarefa", "Ouvindo você", "Pensando", "Travei, preciso de você",
        ])
        #expect(recebidas.map(\.cor) == [.osso, .osso, .amarelo, .vermelho])
        // Todos os campos, com o instante em que cada mudança aconteceu.
        #expect(recebidas == esperadas)
    }

    @Test("Quem começa a escutar depois recebe o instante da última mudança")
    func atrasado() async throws {
        let assistente = try Assistente()
        try assistente.enviar(evento: .ouvir)
        try await Task.sleep(for: .milliseconds(2))
        var leitor = try assistente.mudancas().makeAsyncIterator()
        #expect(await leitor.next() == (try assistente.atual()))
    }

    @Test("Cancelar a tarefa que lê solta a escuta", .timeLimit(.minutes(1)))
    func cancelamento() async throws {
        let assistente = try AssistenteEspiada()
        let mudancas = try assistente.mudancas()
        let leitura = Task { for await _ in mudancas {} }
        leitura.cancel()
        await leitura.value
        #expect(assistente.soltos == [0])
        try assistente.enviar(evento: .ouvir)
    }

    @Test("Largar a sequência sem ler solta a escuta")
    func largar() throws {
        let assistente = try AssistenteEspiada()
        _ = try assistente.mudancas()
        #expect(assistente.soltos == [0])
    }

    @Test("Soltar a assistente termina a sequência", .timeLimit(.minutes(1)))
    func fim() async throws {
        var assistente: Assistente? = try Assistente()
        weak var solta = assistente
        let mudancas = try #require(try assistente?.mudancas())
        assistente = nil
        #expect(solta == nil)
        var recebidas = 0
        for await _ in mudancas { recebidas += 1 }
        #expect(recebidas == 1)
    }
}

@Suite("Memória dos dois lados")
struct MemoriaTests {
    @Test("Parar de escutar solta o ouvinte")
    func ouvinte() throws {
        let assistente = try Assistente()
        var anotador: Anotador? = Anotador()
        weak var solto = anotador
        let id = try assistente.escutar(ouvinte: #require(anotador))
        anotador = nil
        #expect(solto?.estados == [.esperando])
        try assistente.pararDeEscutar(id: id)
        #expect(solto == nil)
    }

    @Test("Soltar a assistente no Swift solta a do Rust, com os ouvintes dela")
    func assistente() throws {
        var assistente: Assistente? = try Assistente()
        var anotador: Anotador? = Anotador()
        weak var solto = anotador
        _ = try assistente?.escutar(ouvinte: #require(anotador))
        anotador = nil
        #expect(solto != nil)
        assistente = nil
        #expect(solto == nil)
    }
}

@Suite("Rapidez")
struct RapidezTests {
    @Test("Uma chamada leva menos de 0,1 milissegundo na mediana")
    func mediana() throws {
        let assistente = try Assistente()
        _ = try assistente.escutar(ouvinte: Anotador())
        let relogio = ContinuousClock()
        let limite = relogio.now + .seconds(10)
        var mediana = Duration.seconds(1)
        // Insiste por até 10 segundos, para a máquina ocupada não reprovar.
        repeat {
            var tempos: [Duration] = []
            for _ in 0..<1000 {
                for evento in [Evento.ouvir, .parar] {
                    tempos.append(try relogio.measure { try assistente.enviar(evento: evento) })
                }
                tempos.append(try relogio.measure { _ = try assistente.atual() })
            }
            mediana = min(mediana, tempos.sorted()[tempos.count / 2])
            print("Mediana de uma chamada da ponte: \(mediana)")
        } while mediana >= .microseconds(100) && relogio.now < limite
        #expect(mediana < .microseconds(100))
    }
}
