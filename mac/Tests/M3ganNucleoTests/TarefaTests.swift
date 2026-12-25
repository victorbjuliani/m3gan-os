import Foundation
import Testing

import M3ganNucleo

private let abrir = #"{"intencao": "abrir a mensagem", "acao": {"clicar": 1}}"#
private let enviar = #"{"intencao": "enviar", "acao": {"clicar": 1}}"#
private let fim = #"{"fim": "lida"}"#

private func tela(_ botoes: [String], texto: String = "") -> Tela {
    let elementos = botoes.enumerated().map { posicao, nome in
        Elemento(numero: UInt32(posicao + 1), papel: "botão", nome: nome, detalhe: nil)
    }
    return Tela(
        app: "Mail", identidade: "com.apple.mail", janela: "Entrada", elementos: elementos, texto: texto)
}

private func provedor(_ preparo: Preparo = .responder, _ decisoes: String...) throws -> ProvedorDeProva {
    try ProvedorDeProva(preparo: preparo, decisoes: decisoes)
}

/// O limite da conferência é valor de teste. Nenhum foi aprovado.
private func tarefa(
    _ provedor: ProvedorDeProva, limiteDaConferencia: Double? = 0.9
) throws -> TarefaEmAndamento {
    let modelo = "claude-haiku-5-5"
    let configuracao = ConfiguracaoDoCerebro(
        modeloDaDecisao: modelo, modeloDaConferencia: modelo, limiteDaConferencia: limiteDaConferencia)
    return try provedor.cerebro(configuracao: configuracao).novaTarefa(pedido: "manda a mensagem")
}

/// Lê a mesma tela enquanto a ponte pedir para esperar.
private func assentar(_ tarefa: TarefaEmAndamento, _ tela: Tela) async throws -> Agora {
    while true {
        let agora = try await tarefa.proximo(tela: tela).agora
        guard case .esperar = agora else { return agora }
        try await Task.sleep(for: .milliseconds(50))
    }
}

@Suite("Tarefa pela ponte")
struct TarefaTests {
    @Test("A ação chega com o alvo, e o passo liberado vale uma vez até o fim conferido")
    func caminho() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir, fim))
        let entrada = tela(["Abrir"])
        let decidido = try await tarefa.proximo(tela: entrada)
        guard case .olharDeNovo = decidido.agora else { throw Inesperado() }
        #expect(decidido.feitos.isEmpty && decidido.citado == nil)

        guard case .agir(let liberado, let passo) = try await tarefa.proximo(tela: entrada).agora
        else { throw Inesperado() }
        #expect(passo.intencao == "abrir a mensagem" && passo.alvo?.numero == 1)
        let execucao = try liberado.tirar()
        #expect(execucao.acao == .clicar("Abrir") && execucao.alvo?.numero == 1)
        #expect(throws: ErroCerebro.PassoVencido) { try liberado.tirar() }

        let lida = tela(["Abrir"], texto: "Lida")
        guard case .concluido = try await assentar(tarefa, lida) else { throw Inesperado() }
        #expect(try await tarefa.proximo(tela: lida).feitos == ["abrir a mensagem"])
    }

    @Test("O app que a ação abre é identificado pelo Mac, com os nomes dele")
    func identificar() async throws {
        let agenda = #"{"intencao": "ver a mensagem", "acao": {"abrir": "Calendar"}}"#
        let app = AppAberto(identidade: "com.apple.iCal", nomes: ["Mensagem"])
        for (quem, esperado) in [(app, true), (nil, false)] {
            let tarefa = try tarefa(provedor(.responder, agenda))
            #expect(try await tarefa.proximo(tela: tela(["Abrir"])).citado == "Calendar")
            try tarefa.identificar(citado: "Calendar", app: quem)
            let agora = try await tarefa.proximo(tela: tela(["Abrir"])).agora
            if case .agir = agora { #expect(esperado) } else { #expect(!esperado) }
        }
    }

    @Test("Sem limite para conferir o fim, a tarefa roda e nunca chega como concluída")
    func semLimite() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir, fim), limiteDaConferencia: nil)
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        guard case .agir(let liberado, _) = try await tarefa.proximo(tela: tela(["Abrir"])).agora
        else { throw Inesperado() }
        _ = try liberado.tirar()
        let fim = try await assentar(tarefa, tela(["Abrir"], texto: "Lida"))
        guard case .semConfirmacao(motivo: nil) = fim else { throw Inesperado() }
    }

    @Test("Falha na conferência chega como sem confirmação, com o motivo")
    func falhaNoFim() async throws {
        let tarefa = try tarefa(provedor(.recusarChave, abrir, fim))
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        guard case .agir(let liberado, _) = try await tarefa.proximo(tela: tela(["Abrir"])).agora
        else { throw Inesperado() }
        _ = try liberado.tirar()
        guard case .semConfirmacao(let motivo) =
            try await assentar(tarefa, tela(["Abrir"], texto: "Lida"))
        else { throw Inesperado() }
        #expect(motivo?.hasPrefix("A chave de acesso ao modelo de IA não foi aceita.") == true)
    }

    @Test("O sim da pessoa leva o número da pergunta")
    func confirmar() async throws {
        let tarefa = try tarefa(provedor(.responder, enviar))
        let entrada = tela(["Enviar"])
        _ = try await tarefa.proximo(tela: entrada)
        guard case .confirmar(let velha, _, _) = try await tarefa.proximo(tela: entrada).agora,
            case .confirmar(let atual, let passo, let motivos) =
                try await tarefa.proximo(tela: entrada, sim: velha + 1000).agora
        else { throw Inesperado() }
        #expect(velha != atual)
        #expect(passo.acao == .clicar("Enviar") && passo.alvo?.nome == "Enviar")
        #expect(motivos.count == 1 && motivos[0].hasPrefix("Clicar em"))

        guard case .confirmar(let certa, _, _) =
            try await tarefa.proximo(tela: entrada, sim: velha).agora
        else { throw Inesperado() }
        guard case .agir = try await tarefa.proximo(tela: entrada, sim: certa).agora
        else { throw Inesperado() }
    }

    @Test("Cancelar no meio da decisão fecha o pedido, sem prender a thread da tela", .timeLimit(.minutes(1)))
    @MainActor
    func cancelar() async throws {
        let provedor = try provedor(.prender, abrir, fim)
        let tarefa = try tarefa(provedor)
        let espera = Task { @MainActor in try await tarefa.proximo(tela: tela(["Abrir"])) }
        while try provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        espera.cancel()
        let limite = ContinuousClock.now + .seconds(5)
        while try provedor.abertos() > 0, ContinuousClock.now < limite {
            try await Task.sleep(for: .milliseconds(1))
        }
        // Se o pedido ficou aberto, a espera abaixo não acabaria.
        try #require(try provedor.abertos() == 0)
        await #expect(throws: ErroCerebro.Cancelado) { try await espera.value }
        await #expect(throws: ErroCerebro.Cancelado) {
            try await tarefa.proximo(tela: tela(["Abrir"]))
        }
    }

    @Test("Passo entregue e não executado deixa de valer com o cancelamento")
    func passoCancelado() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir, fim))
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        guard case .agir(let liberado, _) = try await tarefa.proximo(tela: tela(["Abrir"])).agora
        else { throw Inesperado() }
        try tarefa.cancelar()
        #expect(throws: ErroCerebro.Cancelado) { try liberado.tirar() }
    }

    @Test("Passo que chegou antes do cancelamento da Task não é entregue depois dele")
    func passoNaTaskCancelada() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir, fim))
        let execucao = Task {
            _ = try await tarefa.proximo(tela: tela(["Abrir"]))
            guard case .agir(let liberado, _) = try await tarefa.proximo(tela: tela(["Abrir"])).agora
            else { throw Inesperado() }
            withUnsafeCurrentTask { $0?.cancel() }
            return try liberado.tirar()
        }
        await #expect(throws: ErroCerebro.Cancelado) { try await execucao.value }
        // E a tarefa inteira parou, também para quem a chamar de outra Task.
        await #expect(throws: ErroCerebro.Cancelado) {
            try await tarefa.proximo(tela: tela(["Abrir"]))
        }
    }

    @Test("Cancelar com a resposta pronta e a thread da tela ocupada não entrega concluído", arguments: [true, false])
    @MainActor
    func respostaPronta(pelaTask: Bool) async throws {
        let provedor = try provedor(.responderDepois, abrir, fim)
        let tarefa = try tarefa(provedor)
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        guard case .agir(let liberado, _) = try await tarefa.proximo(tela: tela(["Abrir"])).agora
        else { throw Inesperado() }
        _ = try liberado.tirar()
        let lida = tela(["Abrir"], texto: "Lida")
        guard case .esperar = try await tarefa.proximo(tela: lida).agora else { throw Inesperado() }

        let espera = Task { @MainActor in try await tarefa.proximo(tela: lida) }
        while try provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        // A conferência diz que terminou enquanto a thread da tela está ocupada.
        try responderComATelaOcupada(provedor)
        if pelaTask { espera.cancel() } else { try tarefa.cancelar() }
        await #expect(throws: ErroCerebro.Cancelado) { try await espera.value }
        await #expect(throws: ErroCerebro.Cancelado) { try await tarefa.proximo(tela: lida) }
    }

    @Test("O uso de cada chamada chega ao Swift")
    func uso() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir, fim))
        #expect(try tarefa.usos().isEmpty)
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        let usos = try tarefa.usos()
        #expect(usos.map(\.papel) == [.decisao])
        #expect(usos.map(\.desfecho) == [.concluida])
        #expect(usos[0].modelo == "claude-haiku-5-5")
        #expect(usos[0].total > 0)
    }

    @Test("Numa janela que fala de senha, só os nomes vão, e a prévia mostra isso sem chamar o modelo")
    func senhaNaTela() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir, fim))
        var lida = tela(["Abrir"], texto: "margarida")
        lida.elementos.append(Elemento(numero: 2, papel: "campo", nome: "margarida", detalhe: "Senha"))
        let aviso = "Esta janela fala de senha ou código, então não li o texto dela."
        let previa = try await tarefa.previa(tela: lida)
        #expect(previa.elementos.map(\.nome) == ["Abrir", "[oculto1]"] && previa.aviso == aviso)
        #expect(!"\(previa)".contains("margarida"))
        #expect(try tarefa.usos().isEmpty)
        #expect(try await tarefa.proximo(tela: lida).aviso == aviso)

        // No correio, some só a mensagem que fala disso.
        let mensagens = [Mensagem(elementos: [2], texto: "margarida"), Mensagem(elementos: [], texto: "Oi")]
        let correio = Tela(
            app: "Mail", identidade: "com.apple.mail", janela: "Entrada", elementos: lida.elementos, texto: "",
            mensagens: mensagens)
        #expect(try await tarefa.previa(tela: correio).texto == "[oculto1]\nOi")
    }
}

private struct Inesperado: Error {}
