import Foundation
import Testing

import M3ganNucleo

private let abrir = #"{"intencao": "abrir a mensagem", "acao": {"clicar": "Abrir"}, "efeito": {"aparece": "Lida"}}"#
private let enviar = #"{"intencao": "enviar", "acao": {"clicar": "Enviar"}, "efeito": {"aparece": "Enviada"}}"#

private func tela(_ botoes: [String], texto: String = "") -> Tela {
    let elementos = botoes.enumerated().map { posicao, nome in
        Elemento(numero: UInt32(posicao + 1), papel: "botão", nome: nome, detalhe: nil)
    }
    return Tela(
        app: "Mail", identidade: nil, janela: "Entrada", elementos: elementos, texto: texto)
}

private func provedor(_ preparo: Preparo = .responder, _ plano: String...) throws -> ProvedorDeProva {
    try ProvedorDeProva(preparo: preparo, plano: plano)
}

private func tarefa(_ provedor: ProvedorDeProva) throws -> TarefaEmAndamento {
    let modelo = "claude-haiku-5-5"
    let configuracao = ConfiguracaoDoCerebro(
        modeloDoPlano: modelo, modeloDaEscolha: modelo, limites: [modelo: 0.9],
        modeloDaConferencia: modelo, limiteDaConferencia: 0.9)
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
    @Test("O plano chega antes, e o passo liberado vale uma vez até o fim conferido")
    func caminho() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir))
        let entrada = tela(["Abrir"])
        let plano = try await tarefa.proximo(tela: entrada)
        guard case .olharDeNovo = plano.agora else { throw Inesperado() }
        #expect(plano.faltam.map(\.intencao) == ["abrir a mensagem"])
        #expect(plano.faltam[0].acao == .clicar("Abrir"))

        guard case .agir(let liberado, let passo) = try await tarefa.proximo(tela: entrada).agora
        else { throw Inesperado() }
        #expect(passo.intencao == "abrir a mensagem")
        let execucao = try liberado.tirar()
        #expect(execucao.acao == .clicar("Abrir"))
        #expect(execucao.alvo?.numero == 1)
        #expect(throws: ErroCerebro.PassoVencido) { try liberado.tirar() }

        try tarefa.identificar(citado: "Mail", identidade: nil)
        let lida = tela(["Abrir"], texto: "Lida")
        guard case .concluido = try await assentar(tarefa, lida) else { throw Inesperado() }
    }

    @Test("Falha na conferência chega como sem confirmação, com o motivo")
    func falhaNoFim() async throws {
        let tarefa = try tarefa(provedor(.recusarChave, abrir))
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
        guard case .confirmar(let velha, _, _, _) = try await tarefa.proximo(tela: entrada).agora,
            case .confirmar(let pergunta, let passo, let alvo, let motivo) =
                try await tarefa.proximo(tela: entrada).agora
        else { throw Inesperado() }
        #expect(velha != pergunta)
        #expect(passo.acao == .clicar("Enviar"))
        #expect(alvo?.nome == "Enviar")
        #expect(!motivo.isEmpty)

        let sim = RespostaDaPessoa(pergunta: velha, escolha: .sim)
        guard case .confirmar(let atual, _, _, _) =
            try await tarefa.proximo(tela: entrada, resposta: sim).agora
        else { throw Inesperado() }
        let certo = RespostaDaPessoa(pergunta: atual, escolha: .sim)
        guard case .agir = try await tarefa.proximo(tela: entrada, resposta: certo).agora
        else { throw Inesperado() }
    }

    @Test("Cancelar no meio do plano fecha o pedido, sem prender a thread da tela", .timeLimit(.minutes(1)))
    @MainActor
    func cancelar() async throws {
        let provedor = try provedor(.prender, abrir)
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
        let tarefa = try tarefa(provedor(.responder, abrir))
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        guard case .agir(let liberado, _) = try await tarefa.proximo(tela: tela(["Abrir"])).agora
        else { throw Inesperado() }
        try tarefa.cancelar()
        #expect(throws: ErroCerebro.Cancelado) { try liberado.tirar() }
    }

    @Test("Passo que chegou antes do cancelamento da Task não é entregue depois dele")
    func passoNaTaskCancelada() async throws {
        let tarefa = try tarefa(provedor(.responder, abrir))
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
        let provedor = try provedor(.responderDepois, abrir)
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
        let tarefa = try tarefa(provedor(.responder, abrir))
        #expect(try tarefa.usos().isEmpty)
        _ = try await tarefa.proximo(tela: tela(["Abrir"]))
        let usos = try tarefa.usos()
        #expect(usos.map(\.papel) == [.plano])
        #expect(usos.map(\.desfecho) == [.concluida])
        #expect(usos[0].modelo == "claude-haiku-5-5")
        #expect(usos[0].total > 0)
    }

    @Test("O nome com segredo volta escondido, e mexer nele pede o sim")
    func mascara() async throws {
        let plano = #"{"intencao": "abrir a conta", "acao": {"clicar": "Conta [oculto 1]"}, "efeito": {"aparece": "Lida"}}"#
        let tarefa = try tarefa(provedor(.responder, plano))
        let contas = tela(["Conta 48291377", "Sair"])
        let andamento = try await tarefa.proximo(tela: contas)
        #expect(andamento.faltam.map(\.acao) == [.clicar("Conta [oculto 1]")])
        // Mexer no que foi escondido pede o sim da pessoa.
        guard case .confirmar(let pergunta, _, let alvo, _) = try await tarefa.proximo(tela: contas).agora
        else { throw Inesperado() }
        #expect(alvo?.numero == 1)
        let sim = RespostaDaPessoa(pergunta: pergunta, escolha: .sim)
        guard case .agir(let liberado, _) = try await tarefa.proximo(tela: contas, resposta: sim).agora
        else { throw Inesperado() }
        #expect(try liberado.tirar().alvo?.numero == 1)
    }
}

private struct Inesperado: Error {}
