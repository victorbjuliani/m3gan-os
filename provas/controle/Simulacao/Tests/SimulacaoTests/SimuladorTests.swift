import Foundation
import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

private let entrada = [botao("Abrir", em: Retangulo(x: 100, y: 200, largura: 40, altura: 20)), botao("Arquivar")]

@Suite("Simulação de ponta a ponta", .timeLimit(.minutes(1)))
@MainActor
struct SimuladorTests {
    @Test("Do aviso ao fim, com o plano inteiro e o passo atual completo")
    func caminho() async throws {
        let cena = try Cena([abrirMensagem, arquivar], entrada)
        let simulador = cena.simulador
        cena.comecar()
        guard case .passo(let primeiro) = try await cena.parada() else { throw Inesperado(simulador.estado) }
        #expect(simulador.plano.map(\.intencao) == ["abrir a mensagem", "arquivar"])
        #expect(simulador.feitos == 0)
        #expect(primeiro.passo == simulador.plano[0])
        #expect(primeiro.passo.efeito == .aparece("Lida"))
        #expect(primeiro.achado?.nome == "Abrir" && primeiro.achado?.papel == "botão")
        #expect(primeiro.achado?.posicao?.monitor == "Tela do Mac")
        #expect(primeiro.achado?.posicao?.x == 120 && primeiro.achado?.posicao?.y == 210)
        #expect(primeiro.motivo == nil)

        let lida = entrada + [ItemLido.texto("Lida")]
        guard case .passo(let segundo) = try await cena.fazer(lida) else { throw Inesperado(simulador.estado) }
        #expect(segundo.passo.intencao == "arquivar" && simulador.feitos == 1)
        #expect(simulador.plano.count == 2)

        #expect(try await cena.fazer(lida + [ItemLido.texto("Arquivada")]) == .semConfirmacao(motivo: nil))
        #expect(simulador.feitos == 2)
        #expect(simulador.relatorio.resultado == .semConfirmacao)
    }

    @Test("Com um campo de senha na janela, o texto não vai, e a pessoa é avisada")
    func avisoDeSenha() async throws {
        let cena = try Cena([abrirMensagem], entrada + [.senha(), ItemLido.texto("margarida")])
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(cena.simulador.aviso == "Esta janela fala de senha ou código, então não li o texto dela.")
        cena.simulador.comecar("desce", em: correio)
        #expect(cena.simulador.aviso == nil)
    }

    @Test("Uma leitura incompleta avisa a pessoa, e o aviso não passa para a leitura seguinte")
    func avisoDeIncompleta() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        await cena.mac.incompletar(true)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(cena.simulador.aviso == "Não consegui ler esta janela até o fim, então não enviei o texto dela.")
        await cena.mac.falhar(true)
        cena.simulador.fiz()
        guard case .falhou = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(cena.simulador.aviso == nil)
    }

    @Test("O que faltou numa leitura cortada não conta como feito")
    func passoNaLeituraCortada() async throws {
        let entrar = passo("abrir", #"{"clicar": "Abrir"}"#, #"{"aparece": "Senha"}"#)
        let sair = passo("arquivar", #"{"clicar": "Arquivar"}"#, #"{"some": "Senha"}"#)
        let cena = try Cena([entrar, sair], entrada)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.incompletar(true)
        let antes = await cena.mac.lidos.count
        cena.simulador.fiz()
        // A prova pode vir só depois da primeira resposta da ponte.
        while await cena.mac.lidos.count < antes + 6, cena.simulador.feitos == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(cena.simulador.feitos == 0)
        await cena.mac.incompletar(false)
        _ = try await cena.fazer(entrada + [ItemLido.texto("Senha")])
        #expect(cena.simulador.feitos == 1)
    }

    @Test("O ok de um app não vale para outro de mesmo nome quando falta uma identidade")
    func okPelaIdentidade() async throws {
        let (falso, soNome) = (AppDoMac(nome: "Correio", identidade: "com.falso.correio"), AppDoMac(nome: "Correio", identidade: nil))
        // A pessoa aceitou um, o comando cita só o nome, e quem aparece é outro.
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        _ = try await cena.parada()
        await cena.mac.trocarAFrente(falso)
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        #expect(cena.simulador.estado == .avisoDeEnvio(soNome))
        cena.simulador.aceitarEnvio()
        #expect(try await cena.parada() == .avisoDeEnvio(falso))
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
        cena.simulador.aceitarEnvio()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        // A pessoa aceitou só o nome, e o comando cita uma identidade.
        let outra = try Cena([abrirMensagem], entrada)
        outra.comecar(em: soNome)
        guard case .passo = try await outra.parada() else { throw Inesperado(outra.simulador.estado) }
        outra.simulador.comecar("cuida da mensagem", em: falso)
        #expect(outra.simulador.estado == .avisoDeEnvio(falso))
    }

    @Test("Mesmo com um limite para a conferência, nunca diz que terminou")
    func nuncaConclui() async throws {
        let cena = try Cena([abrirMensagem], entrada, limite: 0.8)
        cena.comecar()
        _ = try await cena.parada()
        #expect(try await cena.fazer(entrada + [ItemLido.texto("Lida")]) == .semConfirmacao(motivo: nil))
        #expect(cena.simulador.relatorio.resultado == .semConfirmacao)
    }

    @Test("Nada é lido nem enviado antes do ok, que vale por app")
    func aviso() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        let simulador = cena.simulador
        simulador.comecar("cuida da mensagem", em: correio)
        #expect(simulador.estado == .avisoDeEnvio(correio))
        // Nenhum outro botão passa por cima do aviso.
        simulador.fiz()
        simulador.dizerSim()
        simulador.escolher(0)
        simulador.tentarDeNovo()
        try await Task.sleep(for: .milliseconds(50))
        #expect(simulador.estado == .avisoDeEnvio(correio))
        #expect(await cena.mac.lidos.isEmpty)
        #expect(simulador.relatorio.chamadas.isEmpty)

        simulador.aceitarEnvio()
        _ = try await cena.parada()
        #expect(await cena.mac.lidos.allSatisfy { $0 == correio })
        // O mesmo app não pergunta de novo, e outro pergunta.
        simulador.comecar("cuida da mensagem", em: correio)
        #expect(simulador.estado == .pensando)
        simulador.comecar("cuida da mensagem", em: agenda)
        #expect(simulador.estado == .avisoDeEnvio(agenda))
        #expect(await !cena.mac.lidos.contains(agenda))
    }

    @Test("O passo que pediria confirmação mostra o motivo, e o sim só segue a simulação")
    func confirmacao() async throws {
        let cena = try Cena([enviar], [botao("Enviar")])
        cena.comecar()
        guard case .confirmar(let pedido) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(pedido.achado?.nome == "Enviar")
        #expect(pedido.motivo?.contains("Enviar") == true)
        // Fazer o passo sem responder não segue.
        cena.simulador.fiz()
        #expect(cena.simulador.estado == .confirmar(pedido))
        cena.simulador.dizerSim()
        guard case .passo(let depois) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(depois.passo.intencao == "enviar" && depois.motivo == nil)
    }

    @Test("Dois itens de mesmo nome: a pessoa escolhe")
    func escolha() async throws {
        // Iguais também no detalhe, nem o modelo sabe separar.
        let iguais = [botao("Abrir"), botao("Abrir", em: Retangulo(x: 0, y: 0, largura: 10, altura: 10))]
        let cena = try Cena([abrirMensagem], iguais)
        cena.comecar()
        guard case .escolher(let opcoes) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(opcoes.map(\.nome) == ["Abrir", "Abrir"])
        cena.simulador.escolher(2)
        #expect(cena.simulador.estado == .escolher(opcoes))
        cena.simulador.escolher(1)
        guard case .passo(let mostrado) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(mostrado.achado == opcoes[1] && mostrado.achado?.posicao != nil)
    }

    @Test("Enquanto o app não reage, relê a janela e diz que está esperando")
    func espera() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        var vistos: [Momento] = []
        cena.simulador.aoMudar = { vistos.append($0) }
        cena.comecar()
        _ = try await cena.parada()
        let antes = await cena.mac.lidos.count
        cena.simulador.fiz()
        // Num Mac lento, a parte comum já pode ter desistido da espera, de 1,5 segundo, e mostrado o passo de novo.
        while await cena.mac.lidos.count < antes + 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(vistos.contains(.esperandoOApp))
        #expect(cena.simulador.relatorio.segundosEsperandoOApp > 0)
    }

    @Test("Depois de abrir outro app, a janela lida é a dele, com um ok próprio")
    func outroApp() async throws {
        let abrir = passo("abrir a agenda", #"{"abrir": "Agenda"}"#, #"{"janela": "Compromissos"}"#)
        let cena = try Cena([abrir], entrada, apps: ["Agenda": agenda, "Compromissos": agenda])
        cena.comecar()
        guard case .passo(let mostrado) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(mostrado.achado == nil)
        #expect(await cena.mac.perguntados == ["Agenda", "Compromissos"])
        #expect(try await cena.fazer(entrada) == .avisoDeEnvio(agenda))
        #expect(await !cena.mac.lidos.contains(agenda))
        cena.simulador.aceitarEnvio()
        // Só a identidade diz que "Compromissos" é este app.
        #expect(try await cena.parada() == .semConfirmacao(motivo: nil))
        #expect(await cena.mac.lidos.contains(agenda))
    }

    @Test("O tempo no aviso e em cada passo é espera da pessoa, e não passa para o comando seguinte")
    func esperaDaPessoa() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        let simulador = cena.simulador
        simulador.comecar("cuida da mensagem", em: correio)
        try await Task.sleep(for: .milliseconds(200))
        simulador.aceitarEnvio()
        let noAviso = simulador.relatorio.segundosEsperandoAPessoa
        #expect(noAviso >= 0.2)
        _ = try await cena.parada()
        try await Task.sleep(for: .milliseconds(200))
        simulador.parar()
        #expect(simulador.relatorio.segundosEsperandoAPessoa >= noAviso + 0.2)

        simulador.comecar("cuida da mensagem", em: correio)
        guard case .passo = try await cena.parada() else { throw Inesperado(simulador.estado) }
        try await Task.sleep(for: .milliseconds(200))
        simulador.comecar("desce", em: correio)
        #expect(simulador.relatorio.segundosEsperandoAPessoa == 0)

        // Depois de ela fazer o passo, o tempo já não é dela, mesmo que a leitura nunca termine.
        cena.comecar()
        _ = try await cena.parada()
        await cena.mac.prender(true)
        simulador.fiz()
        let ateFazer = simulador.relatorio.segundosEsperandoAPessoa
        try await Task.sleep(for: .milliseconds(50))
        simulador.parar()
        #expect(simulador.relatorio.segundosEsperandoAPessoa == ateFazer)
    }

    @Test("Enquanto o Mac diz de quem é o app que ela abriu, o tempo não é da pessoa")
    func esperaDoMac() async throws {
        let abrir = passo("abrir a agenda", #"{"abrir": "Agenda"}"#, #"{"janela": "Compromissos"}"#)
        let cena = try Cena([abrir], entrada, apps: ["Agenda": agenda])
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.prenderPergunta(true)
        cena.simulador.fiz()
        let ateFazer = cena.simulador.relatorio.segundosEsperandoAPessoa
        try await Task.sleep(for: .milliseconds(50))
        cena.simulador.parar()
        await cena.mac.prenderPergunta(false)
        #expect(ateFazer > 0 && cena.simulador.relatorio.segundosEsperandoAPessoa == ateFazer)
    }

    @Test("Com uma falha na tela, o tempo também é da pessoa, e só até ela tentar de novo")
    func esperaNaFalha() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        await cena.mac.falhar(true)
        cena.comecar()
        guard case .falhou = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        try await Task.sleep(for: .milliseconds(200))
        await cena.mac.prender(true)
        cena.simulador.tentarDeNovo()
        let atePedir = cena.simulador.relatorio.segundosEsperandoAPessoa
        #expect(atePedir >= 0.2)
        try await Task.sleep(for: .milliseconds(200))
        cena.simulador.parar()
        #expect(cena.simulador.relatorio.segundosEsperandoAPessoa == atePedir)
    }

    @Test("Falha de leitura e do modelo dizem o que houve e deixam tentar de novo")
    func falhas() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        await cena.mac.falhar(true)
        cena.comecar()
        #expect(try await cena.parada() == .falhou(motivo: "Não achei a janela do app."))
        await cena.mac.falhar(false)
        cena.simulador.tentarDeNovo()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }

        let recusada = try Cena([abrirMensagem], entrada, preparo: .recusarChave)
        recusada.comecar()
        _ = try await recusada.parada()
        guard case .semConfirmacao(let motivo) = try await recusada.fazer([ItemLido.texto("Lida"), botao("Abrir")])
        else { throw Inesperado(recusada.simulador.estado) }
        #expect(motivo?.contains("chave") == true)
    }

    @Test("No teto de tentativas, pergunta se continua")
    func teto() async throws {
        let falta = passo("achar", #"{"clicar": "Falta"}"#, #"{"aparece": "Outra coisa"}"#)
        let cena = try Cena([abrirMensagem, falta], entrada)
        cena.comecar()
        // O primeiro passo dá certo, e o segundo falha do mesmo jeito três vezes.
        for _ in 0..<3 {
            guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
            let lida = entrada + [ItemLido.texto("Lida")]
            await cena.mac.mostrar(antes: [lida, lida])
            cena.simulador.fiz()
        }
        #expect(try await cena.parada() == .limite)
        #expect(cena.simulador.feitos == 3)
        #expect(cena.simulador.plano.map(\.intencao) == Array(repeating: "abrir a mensagem", count: 3) + ["achar"])
        cena.simulador.dizerSim()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
    }

    @Test("Se a pessoa troca de teclado, o atalho seguinte mostra as teclas do novo")
    func trocaDeTeclado() throws {
        struct Outro: Teclado {
            let nome = "Outro"
            func combinacao(para caractere: String) -> Combinacao? { Combinacao(tecla: caractere) }
        }
        var emUso: any Teclado = TecladoDeMentira()
        let provedor = try ProvedorDeProva(preparo: .responder, plano: [])
        let simulador = Simulador(
            cerebro: try provedor.cerebro(configuracao: .deTeste()), leitor: MacDeMentira([]), teclado: emUso, memoriaMB: { 42 })
        for nome in ["Inventado", "Outro"] {
            simulador.comecar("volta", em: AppDoMac(nome: "Safari", identidade: "com.apple.Safari"))
            guard case .atalho(let teclas?) = simulador.estado else { throw Inesperado(simulador.estado) }
            #expect(teclas.teclado == nome)
            emUso = Outro()
        }
    }

    @Test("Sem conseguir planejar, para e diz por quê")
    func semPlano() async throws {
        let cena = try Cena(["isto não é um passo"], entrada)
        cena.comecar()
        #expect(try await cena.parada() == .parou(motivo: "Parei porque não consegui planejar esta tarefa."))
    }

    @Test("Atalho resolvido no Mac mostra as teclas deste teclado, sem ler nem enviar")
    func atalho() async throws {
        let cena = try Cena([], entrada)
        let safari = AppDoMac(nome: "Safari", identidade: "com.apple.Safari")
        cena.simulador.comecar("volta", em: safari)
        guard case .atalho(let teclas?) = cena.simulador.estado else { throw Inesperado(cena.simulador.estado) }
        #expect(teclas.teclas == ["Option", "Command", "5"])
        #expect(teclas.acrescentadas == ["Option"] && teclas.teclado == "Inventado")
        cena.simulador.comecar("desce", em: safari)
        #expect(cena.simulador.estado == .comandoSimples(.rolarLinhas(linhas: 9)))
        #expect(cena.simulador.relatorio.resultado == .comandoSimples)
        #expect(await cena.mac.lidos.isEmpty)
    }
}

@Suite("Parar", .timeLimit(.minutes(1)))
@MainActor
struct PararTests {
    @Test("Na parada, na falha e no fim, solta o app, e só depois lê de novo")
    func solta() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        func soltas(_ vezes: Int) async throws {
            for _ in 0..<400 where await cena.mac.solturas < vezes { try await Task.sleep(for: .milliseconds(5)) }
            #expect(await cena.mac.solturas == vezes)
        }
        cena.comecar()
        _ = try await cena.parada()
        // Na vez da pessoa e num comando novo para o mesmo app, a janela continua podendo ser lida.
        cena.comecar()
        _ = try await cena.parada()
        try await soltas(1)
        // O nome é o mesmo, e o app não.
        let outro = AppDoMac(nome: correio.nome, identidade: "com.exemplo.outro")
        cena.simulador.comecar("cuida da mensagem", em: outro)
        #expect(cena.simulador.estado == .avisoDeEnvio(outro))
        try await soltas(2)
        cena.simulador.parar()
        try await soltas(3)
        await cena.mac.falhar(true)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.parada()
        try await soltas(5)
        await cena.mac.falhar(false)
        cena.simulador.tentarDeNovo()
        _ = try await cena.parada()
        #expect(try await cena.fazer([ItemLido.texto("Lida"), botao("Abrir")]) == .semConfirmacao(motivo: nil))
        try await soltas(6)

        let lidos = await cena.mac.lidos.count
        await cena.mac.prenderSoltura(true)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        cena.simulador.parar()
        cena.simulador.comecar("cuida da mensagem", em: correio)
        try await assentar()
        #expect(await cena.mac.lidos.count == lidos, "Leu antes de soltar")
        await cena.mac.prenderSoltura(false)
        _ = try await cena.parada()
        #expect(await cena.mac.lidos.count > lidos)
    }

    /// Deixa a `Task` que foi largada rodar até o fim.
    private func assentar() async throws { try await Task.sleep(for: .milliseconds(100)) }

    private func ocupar(por segundos: Double) { Thread.sleep(forTimeInterval: segundos) }

    @Test("Um comando em outro app, antes de a leitura do anterior começar, não lê nenhum dos dois")
    func trocaAntesDeLer() async throws {
        let cofre = AppDoMac(nome: "Cofre", identidade: "com.bitwarden.desktop")
        for (app, estado) in [(agenda, Momento.avisoDeEnvio(agenda)), (cofre, .appBloqueado(cofre))] {
            let cena = try Cena([abrirMensagem], entrada)
            cena.comecar()
            cena.simulador.comecar("cuida da mensagem", em: app)
            try await assentar()
            #expect(cena.simulador.estado == estado)
            #expect(await cena.mac.lidos == [])
        }
    }

    @Test("Logo depois do ok, e com a espera pelo app já vencida")
    func semLerDepois() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        cena.simulador.parar()
        try await nadaMais(cena, depois: 0)

        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.parada()
        cena.simulador.fiz()
        while cena.simulador.estado != .esperandoOApp { await Task.yield() }
        // A thread da tela fica ocupada até a espera de 20 ms vencer.
        ocupar(por: 0.06)
        cena.simulador.parar()
        try await nadaMais(cena, depois: await cena.mac.lidos.count)
    }

    @Test("De dentro do aviso de mudança, em cada estado em que ela trabalha")
    func dentroDoAviso() async throws {
        let abrir = passo("abrir a agenda", #"{"abrir": "Agenda"}"#, #"{"janela": "Compromissos"}"#)
        let cena = try Cena([abrir], entrada, apps: ["Agenda": agenda])
        cena.simulador.aoMudar = { if $0 == .pensando { cena.simulador.parar() } }
        cena.comecar()
        try await nadaMais(cena, depois: 0)

        cena.simulador.aoMudar = nil
        cena.simulador.comecar("cuida da agenda", em: correio)
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        let (lidos, perguntados) = await (cena.mac.lidos.count, cena.mac.perguntados)
        cena.simulador.aoMudar = { if $0 == .pensando { cena.simulador.parar() } }
        cena.simulador.fiz()
        try await nadaMais(cena, depois: lidos)
        #expect(await cena.mac.perguntados == perguntados)
    }

    @Test("Enquanto o Mac diz de quem é o app")
    func naPergunta() async throws {
        let abrir = passo("abrir a agenda", #"{"abrir": "Agenda"}"#, #"{"janela": "Compromissos"}"#)
        let cena = try Cena([abrir], entrada, apps: ["Agenda": agenda])
        // Antes de mostrar o passo, e depois de a pessoa fazer.
        for feito in [false, true] {
            await cena.mac.prenderPergunta(!feito)
            cena.comecar()
            if feito {
                guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
                await cena.mac.prenderPergunta(true)
            }
            let antes = await cena.mac.perguntados.count
            if feito { cena.simulador.fiz() }
            while await cena.mac.perguntados.count == (feito ? antes : 0) { await Task.yield() }
            cena.simulador.parar()
            let lidos = await cena.mac.lidos.count
            await cena.mac.prenderPergunta(false)
            try await nadaMais(cena, depois: lidos)
        }
    }

    @Test("A espera pelo app de um comando não entra no seguinte")
    func esperaDoAnterior() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        _ = try await cena.parada()
        cena.simulador.fiz()
        while cena.simulador.estado != .esperandoOApp { await Task.yield() }
        ocupar(por: 0.06)
        cena.simulador.comecar("desce", em: correio)
        try await assentar()
        #expect(cena.simulador.relatorio.segundosEsperandoOApp == 0)
    }

    @Test("Se a tarefa parou sozinha, parar não apaga o motivo nem muda os números")
    func parouSozinha() async throws {
        let cena = try Cena(["isto não é um passo"], entrada)
        cena.comecar()
        let fim = try await cena.parada()
        let relatorio = cena.simulador.relatorio
        try await assentar()
        cena.simulador.parar()
        #expect(cena.simulador.estado == fim && cena.simulador.relatorio == relatorio)
        guard case .parou(.some) = fim else { throw Inesperado(fim) }
    }

    @Test("Depois do fim, fechar a janela do app não troca o resultado")
    func depoisDoFim() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        _ = try await cena.parada()
        let fim = try await cena.fazer(entrada + [ItemLido.texto("Lida")])
        cena.simulador.parar()
        #expect(cena.simulador.estado == fim && cena.simulador.relatorio.resultado == .semConfirmacao)
        cena.simulador.comecar("desce", em: correio)
        cena.simulador.parar()
        #expect(cena.simulador.relatorio.resultado == .comandoSimples)
        cena.simulador.comecar("volta", em: AppDoMac(nome: "Safari", identidade: "com.apple.Safari"))
        cena.simulador.parar()
        #expect(cena.simulador.relatorio.resultado == .comandoSimples)
        let cofre = AppDoMac(nome: "Cofre", identidade: "com.bitwarden.desktop")
        cena.simulador.comecar("cuida da mensagem", em: cofre)
        cena.simulador.parar()
        #expect(cena.simulador.estado == .appBloqueado(cofre) && cena.simulador.relatorio.resultado == .falhou)
    }

    /// Espera um pouco e confere que nada mais aconteceu.
    private func nadaMais(_ cena: Cena, depois lidos: Int) async throws {
        #expect(cena.simulador.estado == .parou(motivo: nil))
        try await Task.sleep(for: .milliseconds(150))
        #expect(cena.simulador.estado == .parou(motivo: nil))
        #expect(await cena.mac.lidos.count == lidos)
        #expect(try cena.provedor.abertos() == 0)
        #expect(cena.simulador.relatorio.resultado == .parou)
    }

    @Test("Com um pedido ao modelo em andamento")
    func noModelo() async throws {
        let cena = try Cena([abrirMensagem], entrada, preparo: .prender)
        cena.comecar()
        while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        while try cena.provedor.abertos() > 0 { try await Task.sleep(for: .milliseconds(1)) }
        try await nadaMais(cena, depois: 1)
        // O pedido cancelado também gastou, e entra no relatório.
        #expect(cena.simulador.relatorio.chamadas.map(\.desfecho) == [.cancelada])
    }

    @Test("Um comando novo larga o anterior")
    func comandoNovo() async throws {
        let cena = try Cena([abrirMensagem], entrada, preparo: .prender)
        cena.comecar()
        while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.comecar("desce", em: correio)
        while try cena.provedor.abertos() > 0 { try await Task.sleep(for: .milliseconds(1)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(cena.simulador.estado == .comandoSimples(.rolarLinhas(linhas: 9)))
        #expect(cena.simulador.relatorio.resultado == .comandoSimples)
    }

    @Test("Com a leitura em andamento")
    func naLeitura() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        await cena.mac.prender(true)
        cena.comecar()
        while await cena.mac.lidos.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        await cena.mac.prender(false)
        try await nadaMais(cena, depois: 1)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("Uma leitura que termina depois da parada não muda nada")
    func leituraAtrasada() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        await cena.mac.prender(true, surdo: true)
        await cena.mac.trocarAFrente(agenda)
        cena.comecar()
        while await cena.mac.lidos.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        await cena.mac.prender(false)
        try await nadaMais(cena, depois: 1)
    }

    @Test("Durante a espera pelo app, e na vez da pessoa")
    func naEspera() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        _ = try await cena.parada()
        cena.simulador.fiz()
        while cena.simulador.estado != .esperandoOApp { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        try await nadaMais(cena, depois: await cena.mac.lidos.count)
        // Nenhum botão ressuscita a tarefa.
        cena.simulador.fiz()
        cena.simulador.dizerSim()
        cena.simulador.tentarDeNovo()
        cena.simulador.aceitarEnvio()
        #expect(cena.simulador.estado == .parou(motivo: nil))
    }
}

@Suite("Apps que não são lidos", .timeLimit(.minutes(1)))
@MainActor
struct BloqueioTests {
    @Test(
        "Gerenciador de senha, app bloqueado pela pessoa e o próprio M3gan OS",
        arguments: [
            AppDoMac(nome: "Cofre", identidade: "com.1password.1password"),
            AppDoMac(nome: "Cofre", identidade: "COM.AgileBits.onepassword7"),
            AppDoMac(nome: "Cofre", identidade: "com.bitwarden.desktop"),
            AppDoMac(nome: "Cofre", identidade: "com.lastpass.lastpassmacdesktop"),
            AppDoMac(nome: "Cofre", identidade: "com.dashlane.dashlanephonefinal"),
            AppDoMac(nome: "Cofre", identidade: "org.keepassxc.keepassxc"),
            AppDoMac(nome: "Cofre", identidade: "org.keepassx.keepassxc"),
            AppDoMac(nome: "Cofre", identidade: "in.sinew.Enpass-Desktop"),
            AppDoMac(nome: "Cofre", identidade: "com.nordsec.nordpass"),
            AppDoMac(nome: "Cofre", identidade: "me.proton.pass.electron"),
            AppDoMac(nome: "Cofre", identidade: "com.keepersecurity.passwordmanager"),
            AppDoMac(nome: "Cofre", identidade: "com.SiberSystems.RoboForm"),
            AppDoMac(nome: "Cofre", identidade: "com.hicknhacksoftware.MacPass"),
            AppDoMac(nome: "Cofre", identidade: "com.apple.Passwords"),
            AppDoMac(nome: "Cofre", identidade: "com.apple.keychainaccess"),
            // Sem a identidade, vale o nome. Com uma trocada, também.
            AppDoMac(nome: "1Password 8", identidade: nil),
            AppDoMac(nome: "Senhas", identidade: nil), AppDoMac(nome: "Passwords", identidade: nil),
            AppDoMac(nome: "LastPass", identidade: nil), AppDoMac(nome: "Dashlane", identidade: nil),
            AppDoMac(nome: "KeePassXC", identidade: nil), AppDoMac(nome: "MacPass", identidade: nil),
            AppDoMac(nome: "Enpass", identidade: nil), AppDoMac(nome: "NordPass", identidade: nil),
            AppDoMac(nome: "Proton Pass", identidade: nil), AppDoMac(nome: "RoboForm", identidade: nil),
            AppDoMac(nome: "Keeper Password Manager", identidade: nil),
            AppDoMac(nome: "Acesso às Chaves", identidade: nil), AppDoMac(nome: "Keychain Access", identidade: nil),
            AppDoMac(nome: "Bitwarden", identidade: "com.exemplo.outro"),
            AppDoMac(nome: "M3gan OS Simulação", identidade: nil),
            AppDoMac(nome: "Outro", identidade: "com.exemplo.m3gan-os"),
            // Da pessoa, pela identidade ou pelo nome.
            AppDoMac(nome: "Banco com outro nome", identidade: "COM.exemplo.banco"),
            AppDoMac(nome: "banco", identidade: nil),
        ])
    func bloqueados(app: AppDoMac) async throws {
        let banco = AppDoMac(nome: "Banco", identidade: "com.exemplo.banco")
        let cena = try Cena([abrirMensagem], entrada, bloqueio: Bloqueio(daPessoa: [banco]))
        cena.comecar(em: app)
        #expect(cena.simulador.estado == .appBloqueado(app))
        cena.simulador.tentarDeNovo()
        try await Task.sleep(for: .milliseconds(30))
        #expect(cena.simulador.estado == .appBloqueado(app))
        #expect(await cena.mac.lidos.isEmpty)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("App comum passa, mesmo com nome parecido")
    func comuns() {
        for app in [correio, agenda, AppDoMac(nome: "Editor de senhas do time", identidade: nil), AppDoMac(nome: "Ágil", identidade: "com.agil.app")] {
            #expect(!Bloqueio().impede(app), "\(app)")
        }
    }

    @Test("Se o leitor devolve a janela de outro app, ela não vai para o modelo")
    func outraFrente() async throws {
        let cofre = AppDoMac(nome: "Cofre", identidade: "com.bitwarden.desktop")
        let outraJanela = "O app da frente agora é Agenda. Volte para Correio e tente de novo."
        for (outro, estado) in [(cofre, Momento.appBloqueado(cofre)), (agenda, .falhou(motivo: outraJanela))] {
            let cena = try Cena([abrirMensagem], entrada)
            await cena.mac.trocarAFrente(outro)
            cena.comecar()
            #expect(try await cena.parada() == estado)
            #expect(cena.simulador.relatorio.chamadas.isEmpty)
            await cena.mac.trocarAFrente(correio)
            cena.simulador.tentarDeNovo()
            if case .passo = try await cena.parada() { #expect(outro == agenda) } else { #expect(outro == cofre) }
        }
    }

    @Test("Abrir um cofre não faz a simulação ler o cofre")
    func abreCofre() async throws {
        let cofre = AppDoMac(nome: "Bitwarden", identidade: "com.bitwarden.desktop")
        let abrir = passo("abrir o cofre", #"{"abrir": "Bitwarden"}"#, #"{"aparece": "Cofre"}"#)
        let cena = try Cena([abrir], entrada, apps: ["Bitwarden": cofre])
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(try await cena.fazer(entrada) == .appBloqueado(cofre))
        #expect(await !cena.mac.lidos.contains(cofre))
    }
}

struct Inesperado: Error {
    let estado: Momento
    init(_ estado: Momento) { self.estado = estado }
}
