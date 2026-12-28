import Foundation
import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

private let entrada = [botao("Abrir"), botao("Arquivar")]
private let abrirCorreio = decisao("voltar às mensagens", #"{"abrir": "Correio"}"#)

/// Quantas janelas de cada app foram ao Claude, como a tela do relatório mostra.
@Suite("Envios no relatório", .timeLimit(.minutes(2)))
@MainActor
struct EnviosTests {
    /// Os envios, e se a conta bate com as chamadas do relatório.
    private func envios(_ cena: Cena) -> [Envio] {
        let relatorio = cena.simulador.relatorio
        let envios = cena.simulador.envios(em: relatorio)
        #expect(envios.map(\.vezes).reduce(0, +) == relatorio.chamadas.count)
        return envios
    }

    @Test("Conta cada app, na ordem do primeiro envio, com a conferência do fim")
    func cadaApp() async throws {
        let cena = try Cena([abrirAgenda, abrirCorreio, abrirMensagem, fim], entrada, apps: ["Agenda": agenda, "Correio": correio])
        cena.comecar("abre a Agenda e volta para o Correio")
        #expect(envios(cena).isEmpty)
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(envios(cena) == [Envio(app: correio, vezes: 1)])
        cena.simulador.fiz()
        // A prévia da Agenda ainda não foi.
        _ = try await cena.previa()
        #expect(envios(cena) == [Envio(app: correio, vezes: 1)])
        cena.simulador.aceitarEnvio()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(envios(cena) == [Envio(app: correio, vezes: 1), Envio(app: agenda, vezes: 1)])
        guard case .passo = try await cena.fazer(entrada + [ItemLido.texto("Lida")]) else { throw Inesperado(cena.simulador.estado) }
        #expect(envios(cena) == [Envio(app: correio, vezes: 2), Envio(app: agenda, vezes: 1)])
        // A última decisão e a conferência levam a mesma janela, uma vez cada.
        #expect(try await cena.fazer(entrada + [ItemLido.texto("Fim")]) == .semConfirmacao(motivo: nil))
        #expect(envios(cena) == [Envio(app: correio, vezes: 4), Envio(app: agenda, vezes: 1)])

        // O arquivo salvo não diz de que app foi.
        let json = String(decoding: try cena.simulador.relatorio.json(), as: UTF8.self)
        for texto in ["Correio", "Agenda", "com.exemplo", "vezes", "Entrada", "Abrir"] { #expect(!json.contains(texto), "\(texto)") }

        // Um comando novo começa do zero, também o que nada envia.
        cena.simulador.comecar("desce", em: correio)
        #expect(envios(cena).isEmpty)
        cena.simulador.comecar("cuida da mensagem", em: agenda)
        #expect(envios(cena).isEmpty)
    }

    @Test("O pedido que parou no meio conta")
    func parou() async throws {
        let cena = try Cena([abrirMensagem], entrada, preparo: .prender)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        try await cena.aceitar()
        while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        while cena.simulador.relatorio.chamadas.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        #expect(cena.simulador.relatorio.chamadas.map(\.desfecho) == [.cancelada])
        #expect(envios(cena) == [Envio(app: correio, vezes: 1)])
    }

    @Test("O pedido que falhou conta. A leitura que falhou não, e tentar de novo segue a conta")
    func falhou() async throws {
        // As decisões chegam, e a conferência do fim falha.
        let recusada = try Cena([abrirMensagem, fim], entrada, preparo: .recusarChave)
        recusada.comecar()
        guard case .passo = try await recusada.parada() else { throw Inesperado(recusada.simulador.estado) }
        _ = try await recusada.fazer(entrada + [ItemLido.texto("Lida")])
        #expect(recusada.simulador.relatorio.chamadas.map(\.desfecho) == [.concluida, .concluida, .falhou])
        #expect(envios(recusada) == [Envio(app: correio, vezes: 3)])

        let cena = try Cena([abrirMensagem, arquivar], entrada)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.falhar(true)
        guard case .falhou = try await cena.fazer(entrada + [ItemLido.texto("Lida")]) else { throw Inesperado(cena.simulador.estado) }
        #expect(envios(cena) == [Envio(app: correio, vezes: 1)])
        await cena.mac.falhar(false)
        cena.simulador.tentarDeNovo()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(envios(cena) == [Envio(app: correio, vezes: 2)])
    }

    /// Os envios na primeira vez que ela espera o app, antes de o prazo da espera poder acabar.
    private func enviosNaEspera(_ cena: Cena, _ fazer: () async throws -> Void) async throws -> [Envio] {
        var vistos: [[Envio]] = []
        cena.simulador.aoMudar = { if $0 == .esperandoOApp { vistos.append(envios(cena)) } }
        try await fazer()
        while vistos.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        return vistos[0]
    }

    @Test("Ler a janela enquanto o app reage não conta como envio")
    func esperando() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(try await enviosNaEspera(cena) { cena.simulador.fiz() } == [Envio(app: correio, vezes: 1)])

        // Um app aceito, com a ponte ainda esperando ele aparecer, não entra com zero.
        let outra = try Cena([abrirAgenda], entrada, apps: ["Agenda": agenda])
        outra.comecar("abre a Agenda")
        guard case .passo = try await outra.parada() else { throw Inesperado(outra.simulador.estado) }
        let naAgenda = try await enviosNaEspera(outra) {
            outra.simulador.fiz()
            try await outra.aceitar()
        }
        #expect(naAgenda == [Envio(app: correio, vezes: 1)])
    }

    @Test("Um app é o mesmo se a identidade é. Só com o nome, conta à parte")
    func identidade() async throws {
        let (maiuscula, soNome) = (AppDoMac(nome: "Mail", identidade: "COM.exemplo.correio"), AppDoMac(nome: "Correio", identidade: nil))
        for (outro, esperado) in [
            (maiuscula, [Envio(app: correio, vezes: 2)]), (soNome, [Envio(app: correio, vezes: 1), Envio(app: soNome, vezes: 1)]),
        ] {
            let cena = try Cena([abrirAgenda, abrirMensagem], entrada, apps: ["Agenda": outro])
            cena.comecar("abre a Agenda")
            guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
            await cena.mac.mostrar(entrada + [ItemLido.texto("Outra")])
            cena.simulador.fiz()
            if outro == soNome { try await cena.aceitar() }
            guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
            #expect(envios(cena) == esperado)
        }
    }

    @Test("Com a tarefa só com o nome, cada janela conta para o app de que ela foi")
    func appDaJanela() async throws {
        let falso = AppDoMac(nome: "Correio", identidade: "com.exemplo.falso")
        let cena = try Cena([abrirMensagem, abrirMensagem, abrirMensagem, abrirMensagem], entrada)
        // Os dois já têm o sim, e por isso as próximas janelas deles vão sem prévia.
        for app in [correio, falso] {
            cena.comecar(em: app)
            guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        }
        await cena.mac.trocarAFrente(correio)
        cena.simulador.comecar("cuida da mensagem", em: AppDoMac(nome: "Correio", identidade: nil))
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.trocarAFrente(falso)
        guard case .passo = try await cena.fazer(entrada + [ItemLido.texto("Lida")]) else { throw Inesperado(cena.simulador.estado) }
        #expect(envios(cena) == [Envio(app: correio, vezes: 1), Envio(app: falso, vezes: 1)])
    }

    @Test("A linha da tela, com a identidade se o nome se repete, e a nota só se algo foi")
    func linha() {
        func linha(_ envios: [Envio]) -> String { Relatorio().resumo(envios)[3].valor }
        #expect(Relatorio().resumo([]).map(\.nome) == ["Resultado", "Passos feitos", "Modelo", "Enviado ao Claude", "Memória", "Esperando você"])
        #expect(linha([]) == "Nenhuma janela")
        let outlook = AppDoMac(nome: "Outlook", identidade: "com.exemplo.outlook")
        #expect(linha([Envio(app: outlook, vezes: 3), Envio(app: agenda, vezes: 1)]) == "Outlook, 3 vezes. Agenda, 1 vez.")
        let falso = AppDoMac(nome: "outlook", identidade: "com.exemplo.falso")
        #expect(
            linha([Envio(app: outlook, vezes: 1), Envio(app: agenda, vezes: 2), Envio(app: falso, vezes: 1)])
                == "Outlook (com.exemplo.outlook), 1 vez. Agenda, 2 vezes. outlook (com.exemplo.falso), 1 vez.")
        let custo = "O custo é uma estimativa. Se você não salvar, estes números somem no próximo comando."
        #expect(Relatorio().notas([]) == [custo])
        #expect(
            Relatorio().notas([Envio(app: agenda, vezes: 1)])
                == [custo, "A conta de envios inclui pedidos que pararam ou falharam. O arquivo salvo não traz o nome dos apps."])
    }
}
