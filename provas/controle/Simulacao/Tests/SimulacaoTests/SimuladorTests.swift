import Foundation
import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

private let entrada = [botao("Abrir", em: Retangulo(x: 100, y: 200, largura: 40, altura: 20)), botao("Arquivar")]

@Suite("Simulação de ponta a ponta", .timeLimit(.minutes(2)))
@MainActor
struct SimuladorTests {
    @Test("Do aviso ao fim, com os passos feitos e o próximo completo")
    func caminho() async throws {
        let cena = try Cena([abrirMensagem, arquivar, fim], entrada)
        let simulador = cena.simulador
        cena.comecar()
        guard case .passo(let primeiro) = try await cena.parada() else { throw Inesperado(simulador.estado) }
        #expect(simulador.feitos.isEmpty)
        #expect(primeiro.intencao == "abrir a mensagem" && primeiro.acao == .clicar("Abrir"))
        #expect(primeiro.alvo?.nome == "Abrir" && primeiro.alvo?.papel == "botão")
        #expect(primeiro.alvo?.posicao?.monitor == "Tela do Mac")
        #expect(primeiro.alvo?.posicao?.x == 120 && primeiro.alvo?.posicao?.y == 210)
        #expect(primeiro.motivos.isEmpty)

        let lida = entrada + [ItemLido.texto("Lida")]
        guard case .passo(let segundo) = try await cena.fazer(lida) else { throw Inesperado(simulador.estado) }
        #expect(segundo.intencao == "arquivar" && simulador.feitos == ["abrir a mensagem"])

        #expect(try await cena.fazer(lida + [ItemLido.texto("Arquivada")]) == .semConfirmacao(motivo: nil))
        #expect(simulador.feitos == ["abrir a mensagem", "arquivar"])
        #expect(simulador.relatorio.resultado == .semConfirmacao)
        // Os do comando anterior não ficam para o seguinte.
        simulador.comecar("desce", em: correio)
        #expect(simulador.feitos.isEmpty)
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
        let cena = try Cena([abrirMensagem, arquivar, arquivar], entrada)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.incompletar(true)
        // Sem prova, a ponte espera o app, desiste, e a ação seguinte pergunta.
        guard case .confirmar(let pedido) = try await cena.fazer(entrada + [ItemLido.texto("Lida")])
        else { throw Inesperado(cena.simulador.estado) }
        #expect(pedido.motivos.last == "Cliquei em “Abrir” e não vi mudança. Posso arquivar?")
        #expect(cena.simulador.feitos == ["abrir a mensagem, mas não vi o resultado"])
    }

    @Test("O ok de um app não vale para outro de mesmo nome quando falta uma identidade")
    func okPelaIdentidade() async throws {
        let (falso, soNome) = (AppDoMac(nome: "Correio", identidade: "com.falso.correio"), AppDoMac(nome: "Correio", identidade: nil))
        // A pessoa aceitou um, o comando cita só o nome, e quem aparece é outro.
        let cena = try Cena(Array(repeating: abrirMensagem, count: 6), entrada)
        cena.comecar()
        _ = try await cena.parada()
        await cena.mac.trocarAFrente(falso)
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        #expect(try await cena.previa().app == falso)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
        cena.simulador.aceitarEnvio()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        // Enviar de novo o app já aceito, citado só pelo nome, não aceita quem só tem o nome.
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.trocarAFrente(soNome)
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        #expect(try await cena.previa().app == soNome)
        // A pessoa aceitou só o nome, e o comando cita uma identidade.
        let outra = try Cena([abrirMensagem], entrada)
        outra.comecar(em: soNome)
        guard case .passo = try await outra.parada() else { throw Inesperado(outra.simulador.estado) }
        outra.simulador.comecar("cuida da mensagem", em: falso)
        await outra.mac.trocarAFrente(falso)
        #expect(try await outra.previa().app == falso)
    }

    @Test("Com a tarefa só com o nome, a prévia sabe de que app a janela foi")
    func jaFoiPelaJanela() async throws {
        let (falso, soNome) = (AppDoMac(nome: "Correio", identidade: "com.falso.correio"), AppDoMac(nome: "Correio", identidade: nil))
        let cena = try Cena([abrirMensagem, abrirMensagem], entrada)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        // O comando cita só o nome, e a janela que vai é a do app já aceito.
        await cena.mac.trocarAFrente(correio)
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(cena.simulador.relatorio.chamadas.count == 1)
        await cena.mac.trocarAFrente(falso)
        cena.simulador.comecar("cuida da mensagem", em: falso)
        #expect(try await !cena.previa().jaFoi)
    }

    @Test("Sem a identidade de um dos dois, a prévia não diz que nada foi, qualquer que seja o nome")
    func jaFoiSemIdentidade() async throws {
        let (soNome, outroNome) = (AppDoMac(nome: "Correio", identidade: nil), AppDoMac(nome: "Mail", identidade: nil))
        for (enviado, visto, jaFoi) in [
            (correio, soNome, true), (correio, outroNome, true), (soNome, correio, true), (outroNome, correio, true),
            (correio, agenda, false), (correio, AppDoMac(nome: "Correio", identidade: "com.falso.correio"), false),
        ] {
            let cena = try Cena([abrirMensagem], entrada)
            cena.comecar(em: enviado)
            guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
            cena.simulador.comecar("cuida da mensagem", em: visto)
            #expect(try await cena.previa().jaFoi == jaFoi, "\(enviado) \(visto)")
        }
    }

    @Test("Basta um dos apps enviados não ter identidade para a prévia não dizer que nada foi")
    func jaFoiComDoisEnviados() async throws {
        let cena = try Cena([abrirMensagem, abrirMensagem], entrada)
        for app in [AppDoMac(nome: "Fotos", identidade: nil), correio] {
            cena.comecar(em: app)
            guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        }
        cena.simulador.comecar("cuida da mensagem", em: agenda)
        #expect(try await cena.previa().jaFoi)
    }

    @Test("Aberto por um passo com o nome do arquivo, o app já enviado não perde o que foi")
    func jaFoiComNomeDoArquivo() async throws {
        let arquivo = AppDoMac(nome: "Calendar", identidade: agenda.identidade)
        let cena = try Cena([abrirAgenda, abrirMensagem], entrada, apps: ["Agenda": arquivo])
        cena.comecar("abre a Agenda")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.trocarAFrente(agenda)
        cena.simulador.fiz()
        #expect(try await cena.previa().app == agenda)
        cena.simulador.aceitarEnvio()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        let soNome = AppDoMac(nome: "Calendar", identidade: nil)
        await cena.mac.trocarAFrente(soNome)
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        #expect(try await cena.previa().jaFoi)
    }

    @Test("Outro simulador lembra o que já saiu, e pede o sim de novo")
    func lembrar() async throws {
        let antes = try Cena([abrirMensagem], entrada)
        antes.comecar()
        guard case .passo = try await antes.parada() else { throw Inesperado(antes.simulador.estado) }
        #expect(antes.simulador.sairam == [correio])
        let depois = try Cena([abrirMensagem], entrada)
        depois.simulador.lembrar(antes.simulador.sairam)
        depois.simulador.comecar("cuida da mensagem", em: agenda)
        #expect(try await !depois.previa().jaFoi)
        depois.simulador.parar()
        #expect(depois.simulador.estado == .naoEnviou(agenda, jaFoi: true))
        depois.simulador.comecar("cuida da mensagem", em: correio)
        #expect(try await depois.previa().jaFoi && depois.simulador.relatorio.chamadas.isEmpty)
        // Lembra todos, também o que só tem o nome, e não apaga o que este já tinha.
        let fotos = AppDoMac(nome: "Fotos", identidade: nil)
        depois.simulador.lembrar([agenda, fotos])
        #expect(depois.simulador.sairam == [correio, agenda, fotos])
    }

    @Test("Mesmo com um limite para a conferência, nunca diz que terminou")
    func nuncaConclui() async throws {
        let cena = try Cena([abrirMensagem, fim], entrada, limite: 0.8)
        cena.comecar()
        _ = try await cena.parada()
        #expect(try await cena.fazer(entrada + [ItemLido.texto("Lida")]) == .semConfirmacao(motivo: nil))
        #expect(cena.simulador.relatorio.resultado == .semConfirmacao)
    }

    @Test("Um erro do macOS durante a leitura aparece em português")
    func erroDoMac() async throws {
        let estragado = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The data is not valid."))
        for (erro, comeco) in [(estragado as any Error, "O arquivo em que anoto"), (CocoaError(.fileWriteOutOfSpace), "Não consegui usar")] {
            let cena = try Cena([abrirMensagem], [botao("Mensagem")])
            await cena.mac.falhar(true, com: erro)
            cena.comecar()
            guard case .falhou(let motivo) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
            #expect(motivo.hasPrefix(comeco), "\(motivo)")
        }
    }

    @Test("Se o passo que teve o sim não muda a janela, o fim diz que quem fez foi a pessoa")
    func semResposta() async throws {
        let cena = try Cena([enviar, fim], [botao("Enviar")])
        cena.comecar()
        guard case .confirmar = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        cena.simulador.dizerSim()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        cena.simulador.fiz()
        let quadro = Quadro(try await cena.parada(), app: correio)
        #expect(quadro?.titulo == "Não vi o resultado do passo", "\(cena.simulador.estado)")
    }

    @Test("Sem o sim à prévia, nada é enviado, seja qual for o caminho")
    func semSim() async throws {
        let cena = try Cena([abrirMensagem, abrirAgenda, fim], [botao("Mensagem")], apps: ["Agenda": agenda])
        for app in [correio, AppDoMac(nome: "Correio", identidade: nil), correio] {
            cena.simulador.comecar("cuida da mensagem", em: app)
            // Enquanto a prévia não aparece, o sim não tem a que responder.
            cena.simulador.aceitarEnvio()
            let vista = try await cena.previa()
            for _ in 0..<2 {
                cena.simulador.fiz()
                cena.simulador.dizerSim()
                cena.simulador.tentarDeNovo()
            }
            try await Task.sleep(for: .milliseconds(60))
            #expect(cena.simulador.estado == .previa(vista) && vista.app == app)
        }
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
        // Um comando simples não envia nada, e não precisa de prévia.
        cena.simulador.comecar("volta", em: AppDoMac(nome: "Safari", identidade: "com.apple.Safari"))
        guard case .atalho = cena.simulador.estado else { throw Inesperado(cena.simulador.estado) }
    }

    @Test("Nada é enviado antes do sim à prévia, que vale por app")
    func aviso() async throws {
        let cena = try Cena([abrirMensagem, abrirMensagem], entrada)
        let simulador = cena.simulador
        simulador.comecar("cuida da mensagem", em: correio)
        let vista = try await cena.previa()
        #expect(vista.app == correio && vista.anterior == nil && vista.feitos.isEmpty)
        #expect(vista.conteudo.pedido == "cuida da mensagem" && vista.conteudo.janela == "Entrada")
        #expect(vista.conteudo.elementos.map(\.nome) == ["Abrir", "Arquivar"])
        // Nenhum outro botão passa por cima da prévia.
        simulador.fiz()
        simulador.dizerSim()
        simulador.tentarDeNovo()
        try await Task.sleep(for: .milliseconds(50))
        #expect(simulador.estado == .previa(vista))
        #expect(await cena.mac.lidos == [correio] && simulador.relatorio.chamadas.isEmpty)

        simulador.aceitarEnvio()
        guard case .passo = try await cena.parada() else { throw Inesperado(simulador.estado) }
        #expect(await cena.mac.lidos.allSatisfy { $0 == correio } && simulador.relatorio.chamadas.count == 1)
        // O mesmo app não pergunta de novo, e outro pergunta.
        simulador.comecar("cuida da mensagem", em: correio)
        guard case .passo = try await cena.parada() else { throw Inesperado(simulador.estado) }
        simulador.comecar("cuida da mensagem", em: agenda)
        #expect(try await cena.previa().app == agenda)
        #expect(simulador.relatorio.chamadas.isEmpty)
    }

    @Test("A leitura que confere a prévia é a que vai, sem outra no meio")
    func semOutraNoMeio() async throws {
        let cena = try Cena([abrirMensagem, abrirMensagem], [botao("Pausar")])
        await cena.mac.mostrar(antes: [entrada, entrada])
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
        cena.simulador.aceitarEnvio()
        guard case .passo(let passo) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        // O modelo decidiu pela janela aceita, e decidiu de novo quando a viu diferente.
        #expect(passo.alvo?.nome == "Pausar" && cena.simulador.relatorio.chamadas.count == 2)
    }

    @Test("Só diz que enviou depois do sim conferido")
    func estados() async throws {
        let cena = try Cena([abrirMensagem, abrirMensagem], entrada)
        var vistos: [Momento] = []
        cena.simulador.aoMudar = { if vistos.last != $0 { vistos.append($0) } }
        cena.simulador.comecar("cuida da mensagem", em: correio)
        let vista = try await cena.previa()
        #expect(vistos == [.lendo, .previa(vista)])
        cena.simulador.aceitarEnvio()
        _ = try await cena.parada()
        #expect(vistos.dropFirst(2).prefix(2) == [.lendo, .enviou(correio)])
        cena.simulador.comecar("cuida da mensagem", em: correio)
        #expect(cena.simulador.estado == .pensando)
    }

    @Test("Uma janela que vai sem prévia não aparece como não enviada")
    func semPrevia() async throws {
        let cena = try Cena([abrirMensagem, abrirMensagem], entrada)
        cena.comecar()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        // O comando cita só o nome, e a leitura acha o app que já teve o sim.
        await cena.mac.trocarAFrente(correio)
        var vistos: [Momento] = []
        cena.simulador.aoMudar = { vistos.append($0) }
        cena.simulador.comecar("cuida da mensagem", em: AppDoMac(nome: "Correio", identidade: nil))
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(vistos.prefix(2) == [.lendo, .pensando], "\(vistos)")
    }

    @Test("Se a janela muda depois do sim, a pessoa vê a nova antes de ela ir")
    func mudou() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        var vista = try await cena.previa()
        for nome in ["Pausar", "Abrir"] {
            await cena.mac.mostrar([botao(nome)])
            cena.simulador.aceitarEnvio()
            let nova = try await cena.previa()
            #expect(nova.anterior == vista.conteudo && nova.conteudo.elementos.map(\.nome) == [nome])
            vista = nova
        }
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
        // Um sim não basta para a que veio depois.
        cena.simulador.aceitarEnvio()
        guard case .passo(let passo) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(passo.alvo?.nome == "Abrir" && cena.simulador.relatorio.chamadas.count == 1)
    }

    @Test("Uma janela que muda a cada sim para na terceira vez, sem perguntar para sempre")
    func naoParaDeMudar() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        for vez in 1...2 {
            _ = try await cena.previa()
            await cena.mac.mostrar([ItemLido.texto("Relógio \(vez)")])
            cena.simulador.aceitarEnvio()
        }
        _ = try await cena.previa()
        await cena.mac.mostrar([ItemLido.texto("Relógio 3")])
        cena.simulador.aceitarEnvio()
        #expect(try await cena.parada() == .parou(motivo: "Parei porque a tela não para de mudar. Espere ela parar e peça outra vez."))
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("A conta das mudanças recomeça num comando novo e depois de um envio")
    func contaDasMudancas() async throws {
        let cena = try Cena([abrirMensagem, abrirAgenda, fim], entrada, apps: ["Agenda": agenda])
        /// Muda a janela depois de cada sim, e a prévia volta em cada vez.
        func mudar(_ vezes: Int, _ nome: String) async throws {
            for vez in 1...vezes {
                await cena.mac.mostrar([ItemLido.texto("\(nome) \(vez)")] + entrada)
                cena.simulador.aceitarEnvio()
                #expect(try await cena.previa().anterior != nil, "\(nome) \(vez)")
            }
        }
        cena.simulador.comecar("abre a Agenda", em: correio)
        _ = try await cena.previa()
        try await mudar(2, "Primeiro")
        cena.simulador.comecar("abre a Agenda", em: correio)
        _ = try await cena.previa()
        try await mudar(2, "Segundo")
        cena.simulador.aceitarEnvio()
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        guard case .passo = try await cena.fazer(entrada + [ItemLido.texto("Lida")]) else { throw Inesperado(cena.simulador.estado) }
        cena.simulador.fiz()
        _ = try await cena.previa()
        try await mudar(2, "Terceiro")
    }

    @Test("Um comando novo logo depois do sim mostra a prévia dele, sem usar o sim do outro")
    func simDeOutroComando() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
        cena.simulador.aceitarEnvio()
        cena.simulador.comecar("cuida da mensagem", em: correio)
        #expect(try await cena.previa().anterior == nil)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("Se a leitura falha depois do sim, tentar de novo mostra a prévia outra vez")
    func falhaDepoisDoSim() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
        await cena.mac.falhar(true)
        cena.simulador.aceitarEnvio()
        guard case .falhou = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        await cena.mac.falhar(false)
        cena.simulador.tentarDeNovo()
        #expect(try await cena.previa().anterior == nil)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("O sim dado a um app não serve para o que veio para a frente com o mesmo nome")
    func outroNaFrente() async throws {
        let (falso, soNome) = (AppDoMac(nome: "Correio", identidade: "com.falso.correio"), AppDoMac(nome: "Correio", identidade: nil))
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: soNome)
        #expect(try await cena.previa().app == soNome)
        await cena.mac.trocarAFrente(falso)
        cena.simulador.aceitarEnvio()
        // A janela é igual, e quem a mostra não. A prévia dele começa do zero.
        let vista = try await cena.previa()
        #expect(vista.app == falso && vista.anterior == nil && cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("Não enviar fecha a prévia, e tentar de novo mostra outra")
    func naoEnviar() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
        try await Task.sleep(for: .milliseconds(200))
        cena.simulador.parar()
        #expect(cena.simulador.estado == .naoEnviou(correio, jaFoi: false) && cena.simulador.relatorio.resultado == .parou)
        // O tempo de ler a prévia é da pessoa.
        #expect(cena.simulador.relatorio.segundosEsperandoAPessoa >= 0.2)
        cena.simulador.parar()
        cena.simulador.aceitarEnvio()
        #expect(cena.simulador.estado == .naoEnviou(correio, jaFoi: false))
        for _ in 0..<200 where await cena.mac.solturas == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await cena.mac.solturas > 0 && cena.simulador.relatorio.chamadas.isEmpty)

        try await Task.sleep(for: .milliseconds(200))
        cena.simulador.tentarDeNovo()
        #expect(try await cena.previa().anterior == nil)
        #expect(cena.simulador.relatorio.segundosEsperandoAPessoa >= 0.4 && cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("Se nada da janela pode ir, diz por quê e não oferece enviar")
    func nadaVai() async throws {
        let cena = try Cena([abrirMensagem], [ItemLido.texto("Frase de recuperação")])
        cena.simulador.comecar("cuida da mensagem", em: correio)
        guard case .nadaVai(let motivo, jaFoi: false) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(motivo.contains("frase de recuperação"))
        // O app é solto uma vez no começo, porque é outro, e uma no fim.
        for _ in 0..<200 where await cena.mac.solturas < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await cena.mac.solturas == 2 && cena.simulador.relatorio.resultado == .parou)
        cena.simulador.aceitarEnvio()
        cena.simulador.tentarDeNovo()
        cena.simulador.parar()
        #expect(cena.simulador.estado == .nadaVai(motivo: motivo, jaFoi: false) && cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("Se o pedido parou no meio, a prévia seguinte não diz que nada saiu")
    func jaPodeTerSaido() async throws {
        let cena = try Cena([abrirMensagem], entrada, preparo: .prender)
        let simulador = cena.simulador
        simulador.comecar("cuida da mensagem", em: correio)
        #expect(try await !cena.previa().jaFoi)
        simulador.aceitarEnvio()
        while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        simulador.parar()
        simulador.comecar("cuida da mensagem", em: correio)
        #expect(try await cena.previa().jaFoi)
        simulador.parar()
        #expect(simulador.estado == .naoEnviou(correio, jaFoi: true))
    }

    @Test("Se nada da janela do segundo app pode ir, não diz que nada foi enviado")
    func nadaVaiNoSegundoApp() async throws {
        let cena = try Cena([abrirAgenda], entrada, apps: ["Agenda": agenda])
        cena.comecar("abre a Agenda")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        guard case .nadaVai(_, jaFoi: true) = try await cena.fazer([ItemLido.texto("Frase de recuperação")])
        else { throw Inesperado(cena.simulador.estado) }
    }

    /// O app começa só com o nome, e a identidade aparece depois de algumas leituras.
    private actor IdentidadeTardia: LeitorDaSimulacao {
        private var leituras = 0
        func janela(de app: AppDoMac) async throws -> JanelaLida {
            leituras += 1
            let app = leituras > 2 ? correio : AppDoMac(nome: correio.nome, identidade: nil)
            return JanelaLida(app: app, titulo: "Entrada", itens: entrada, monitores: [principal], incompleta: false)
        }
        func quemAbre(_ citado: String) async -> (app: AppDoMac, nomes: [String])? { nil }
        func soltar() async -> Bool { true }
    }

    @Test("Com a decisão já tomada, o segundo sim não diz que enviou. Num comando novo, diz", arguments: [false, true])
    func decisaoTomada(comandoNovo: Bool) async throws {
        let cerebro = try ProvedorDeProva(preparo: .responder, decisoes: [abrirMensagem, abrirMensagem]).cerebro(configuracao: .deTeste())
        let simulador = Simulador(
            cerebro: cerebro, leitor: IdentidadeTardia(), teclado: TecladoDeMentira(),
            intervalo: .milliseconds(20), memoriaMB: { 1 })
        func parada() async throws -> Momento {
            while [.lendo, .pensando, .enviou(correio), .enviou(AppDoMac(nome: correio.nome, identidade: nil))].contains(simulador.estado) {
                try await Task.sleep(for: .milliseconds(5))
            }
            return simulador.estado
        }
        simulador.comecar("cuida da mensagem", em: AppDoMac(nome: correio.nome, identidade: nil))
        guard case .previa = try await parada() else { throw Inesperado(simulador.estado) }
        simulador.aceitarEnvio()
        guard case .previa(let vista) = try await parada() else { throw Inesperado(simulador.estado) }
        #expect(vista.app == correio && vista.jaFoi)
        if comandoNovo {
            simulador.comecar("cuida da mensagem", em: correio)
            guard case .previa = try await parada() else { throw Inesperado(simulador.estado) }
        }
        var vistos: [Momento] = []
        simulador.aoMudar = { vistos.append($0) }
        simulador.aceitarEnvio()
        guard case .passo = try await parada() else { throw Inesperado(simulador.estado) }
        #expect(simulador.relatorio.chamadas.count == 1)
        #expect(vistos.dropLast() == [.lendo, comandoNovo ? .enviou(correio) : .pensando], "\(vistos)")
    }

    @Test("Parar enquanto a prévia é montada não a deixa aparecer")
    func pararMontando() async throws {
        // Montar uma janela deste tamanho leva alguns milissegundos.
        let cena = try Cena([], [ItemLido.texto(String(repeating: "palavra ", count: 7_500))])
        for espera in 0..<20 {
            let lidos = await cena.mac.lidos.count
            cena.simulador.comecar("cuida da mensagem", em: correio)
            while await cena.mac.lidos.count == lidos { await Task.yield() }
            try await Task.sleep(for: .microseconds(espera * 500))
            cena.simulador.parar()
            let parada = cena.simulador.estado
            #expect(parada == .parou(motivo: nil) || parada == .naoEnviou(correio, jaFoi: false))
            try await Task.sleep(for: .milliseconds(60))
            #expect(cena.simulador.estado == parada, "\(espera)")
        }
    }

    @Test("Parar enquanto a janela que mudou é conferida não mostra a nova")
    func pararRemontando() async throws {
        func grande(_ fim: String) -> [ItemLido] { [ItemLido.texto(String(repeating: "palavra ", count: 7_500) + fim)] }
        let cena = try Cena([], grande("antes"))
        for espera in 0..<8 {
            await cena.mac.mostrar(grande("antes"))
            cena.simulador.comecar("cuida da mensagem", em: correio)
            _ = try await cena.previa()
            let lidos = await cena.mac.lidos.count
            await cena.mac.mostrar(grande("depois"))
            cena.simulador.aceitarEnvio()
            while await cena.mac.lidos.count == lidos { await Task.yield() }
            try await Task.sleep(for: .milliseconds(espera))
            cena.simulador.parar()
            let parada = cena.simulador.estado
            // Numa máquina lenta, a nova pode já estar à vista na hora de parar.
            #expect(parada == .parou(motivo: nil) || parada == .naoEnviou(correio, jaFoi: false))
            try await Task.sleep(for: .milliseconds(100))
            #expect(cena.simulador.estado == parada && cena.simulador.relatorio.chamadas.isEmpty, "\(espera)")
        }
    }

    @Test("O sim que parou antes da resposta não vale para o comando seguinte")
    func simPelaMetade() async throws {
        let cena = try Cena([abrirMensagem], entrada, preparo: .prender)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        try await cena.aceitar()
        while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
    }

    @Test("Parar enquanto confere a prévia não envia")
    func pararConferindo() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
        await cena.mac.prender(true, surdo: true)
        cena.simulador.aceitarEnvio()
        while await cena.mac.lidos.count < 2 { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        await cena.mac.prender(false)
        try await Task.sleep(for: .milliseconds(100))
        #expect(cena.simulador.estado == .parou(motivo: nil) && cena.simulador.relatorio.chamadas.isEmpty)
        // O sim que não chegou a enviar não ficou valendo.
        cena.simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
    }

    @Test("O passo que pediria confirmação mostra o motivo, e o sim só segue a simulação")
    func confirmacao() async throws {
        let cena = try Cena([enviar], [botao("Enviar")])
        cena.comecar()
        guard case .confirmar(let pedido) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(pedido.alvo?.nome == "Enviar")
        #expect(pedido.motivos.count == 1 && pedido.motivos[0].contains("Enviar"))
        // Fazer o passo sem responder não segue.
        cena.simulador.fiz()
        #expect(cena.simulador.estado == .confirmar(pedido))
        cena.simulador.dizerSim()
        guard case .passo(let depois) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(depois.intencao == "enviar" && depois.motivos.isEmpty)
    }

    @Test("Uma ação já feita e uma sem efeito voltam como pergunta, com os textos aprovados")
    func perguntas() async throws {
        let itens = [botao("Enviar"), botao("Pausar")]
        let cena = try Cena([enviar, enviar], itens)
        cena.comecar()
        guard case .confirmar = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        cena.simulador.dizerSim()
        guard case .passo = try await cena.parada(),
            case .confirmar(let pedido) = try await cena.fazer(itens + [ItemLido.texto("Sem conexão")])
        else { throw Inesperado(cena.simulador.estado) }
        #expect(pedido.motivos.last == "Já fiz isto uma vez: enviar. Depois, a tela mostrou “Sem conexão”. Faço de novo?")

        let pausar = decisao("pausar", #"{"clicar": 2}"#)
        let outra = try Cena([pausar, decisao("apertar espaço", #"{"apertar": ["space"]}"#)], itens)
        outra.comecar()
        guard case .passo = try await outra.parada(), case .confirmar(let espaco) = try await outra.fazer(itens)
        else { throw Inesperado(outra.simulador.estado) }
        #expect(espaco.motivos.last == "Cliquei em “Pausar” e não vi mudança. Posso apertar espaço?")
        #expect(espaco.alvo == nil && outra.simulador.feitos == ["pausar, mas não vi o resultado"])
    }

    @Test("A recusa por risco e a falta de avanço, como a ponte as manda, têm texto próprio")
    func paradas() async throws {
        let apagar = decisao("apagar a pasta de testes", #"{"escrever": {"item": 1, "texto": "rm -rf ~/testes"}}"#)
        let risco = try Cena([apagar, apagar], [.controle("campo", "", detalhe: "Comando")])
        risco.comecar("escreve o comando que apaga a pasta de testes")
        let recusa = Quadro(try await risco.parada(), app: correio)
        #expect(recusa?.titulo == "Parei por causa do risco")
        #expect(
            recusa?.textos == [
                "Parei porque não posso fazer isto: o texto a escrever parece um comando perigoso.",
                "Este passo não é liberado nem com o seu sim. Se o pedido estiver certo, escreva de outro jeito e tente de novo.",
            ])
        // A pessoa viu o passo uma vez só: o texto não pode falar de dois jeitos.
        let repetida = try Cena([abrirMensagem, abrirMensagem, abrirMensagem], entrada)
        repetida.comecar()
        _ = try await repetida.parada()
        let parada = Quadro(try await repetida.fazer(entrada), app: correio)
        #expect(parada?.textos.first == "A tarefa não avançou. Parei neste passo: abrir a mensagem.")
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
        #expect(!vistos.drop { $0 != .esperandoOApp }.contains(.pensando), "A tela piscou entre uma leitura e outra")
        #expect(cena.simulador.relatorio.segundosEsperandoOApp > 0)
    }

    @Test("A ponte sabe os nomes do app que o Mac abriria, e o que a pessoa disse em outro idioma não pergunta")
    func nomes() async throws {
        let ical = AppDoMac(nome: "Calendário", identidade: "com.apple.iCal")
        let cena = try Cena([decisao("ver os compromissos", #"{"abrir": "Calendar"}"#)], entrada, apps: ["Calendar": ical])
        cena.comecar("abre o calendário")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
    }

    @Test("Depois de abrir outro app, a janela lida é a dele, com um ok próprio")
    func outroApp() async throws {
        let cena = try Cena([abrirAgenda, fim], entrada, apps: ["Agenda": agenda])
        cena.comecar("abre a Agenda")
        guard case .passo(let mostrado) = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(mostrado.alvo == nil)
        #expect(await Set(cena.mac.perguntados) == ["Agenda"])
        cena.simulador.fiz()
        // O passo dado no primeiro app vai junto com a janela do segundo.
        let vista = try await cena.previa()
        #expect(vista.app == agenda && vista.feitos == ["ver os compromissos"])
        #expect(cena.simulador.relatorio.chamadas.count == 1)
        // O sim só vai depois que a ponte vê este app reagir, e até lá a tela não diz que enviou.
        // Recusar agora não apaga que a primeira janela já foi.
        cena.simulador.parar()
        #expect(cena.simulador.estado == .naoEnviou(agenda, jaFoi: true))
        cena.simulador.tentarDeNovo()
        #expect(try await cena.previa().feitos == ["ver os compromissos"])
        var vistos: [Momento] = []
        cena.simulador.aoMudar = { vistos.append($0) }
        cena.simulador.aceitarEnvio()
        #expect(try await cena.parada() == .semConfirmacao(motivo: nil))
        #expect(await cena.mac.lidos.contains(agenda))
        #expect(vistos.prefix(2) == [.lendo, .pensando] && !vistos.contains(.enviou(agenda)))
    }

    @Test("A prévia conta cada passo uma vez, também o que o app ainda não mostrou")
    func feitosNaPrevia() async throws {
        let soNome = AppDoMac(nome: "Correio", identidade: nil)
        // A identidade só chega durante a espera, e isso pede outra prévia. A ponte ainda não contou o passo.
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar(em: soNome)
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        cena.simulador.fiz()
        while cena.simulador.estado != .esperandoOApp { await Task.yield() }
        await cena.mac.trocarAFrente(correio)
        #expect(try await cena.previa().feitos == ["abrir a mensagem"])
        // Um comando novo não herda o passo do anterior.
        await cena.mac.trocarAFrente(agenda)
        cena.simulador.comecar("cuida da mensagem", em: agenda)
        #expect(try await cena.previa().feitos.isEmpty)

        // A identidade some depois que a ponte contou o passo, e a pergunta espera a prévia.
        let outra = try Cena([abrirMensagem, enviar], entrada)
        outra.comecar()
        guard case .passo = try await outra.parada() else { throw Inesperado(outra.simulador.estado) }
        guard case .confirmar = try await outra.fazer(entrada + [ItemLido.texto("Lida")]) else { throw Inesperado(outra.simulador.estado) }
        await outra.mac.trocarAFrente(soNome)
        outra.simulador.dizerSim()
        #expect(try await outra.previa().feitos == ["abrir a mensagem"])
    }

    @Test("No segundo app, a janela que muda antes de ir mostra outra prévia, e o sim parado não vale")
    func segundoAppCarregando() async throws {
        let cena = try Cena([abrirAgenda, fim, fim], entrada, apps: ["Agenda": agenda])
        cena.comecar("abre a Agenda")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        cena.simulador.fiz()
        let vazia = try await cena.previa()
        // A leitura que confere o sim ainda é a que a pessoa viu, e a seguinte já traz o conteúdo.
        await cena.mac.mostrar(antes: [entrada])
        await cena.mac.mostrar([ItemLido.texto("Consulta às 15h")])
        cena.simulador.aceitarEnvio()
        let cheia = try await cena.previa()
        #expect(cheia.anterior == vazia.conteudo && cheia.feitos == vazia.feitos && cheia.conteudo.texto == "Consulta às 15h")
        #expect(cena.simulador.relatorio.chamadas.count == 1)
        // Parar enquanto a ponte espera o app não deixa o sim valendo.
        cena.simulador.aceitarEnvio()
        while cena.simulador.estado != .esperandoOApp { await Task.yield() }
        cena.simulador.parar()
        cena.simulador.comecar("cuida da mensagem", em: agenda)
        #expect(try await cena.previa().anterior == nil)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("O tempo no aviso e em cada passo é espera da pessoa, e não passa para o comando seguinte")
    func esperaDaPessoa() async throws {
        let cena = try Cena(Array(repeating: abrirMensagem, count: 3), entrada)
        let simulador = cena.simulador
        simulador.comecar("cuida da mensagem", em: correio)
        _ = try await cena.previa()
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
        let cena = try Cena([abrirAgenda, abrirAgenda, abrirAgenda], entrada, apps: ["Agenda": agenda])
        cena.comecar("abre a Agenda")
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

        let recusada = try Cena([abrirMensagem, fim], entrada, preparo: .recusarChave)
        recusada.comecar()
        _ = try await recusada.parada()
        guard case .semConfirmacao(let motivo) = try await recusada.fazer([ItemLido.texto("Lida"), botao("Abrir")])
        else { throw Inesperado(recusada.simulador.estado) }
        #expect(motivo?.contains("chave") == true)
    }

    @Test("No teto de passos, pergunta se continua")
    func teto() async throws {
        let cena = try Cena(Array(repeating: abrirMensagem, count: 60), entrada)
        cena.comecar()
        var agora = try await cena.parada()
        while case .passo = agora {
            // Cada clique mostra algo novo, e a tarefa segue até o teto.
            agora = try await cena.fazer(entrada + [ItemLido.texto("Mensagem \(cena.simulador.feitos.count)")])
        }
        #expect(agora == .limite && !cena.simulador.feitos.isEmpty)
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
        let provedor = try ProvedorDeProva(preparo: .responder, decisoes: [])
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

@Suite("Parar", .timeLimit(.minutes(2)))
@MainActor
struct PararTests {
    @Test("Na parada, na falha e no fim, solta o app, e só depois lê de novo")
    func solta() async throws {
        let cena = try Cena([abrirMensagem, abrirMensagem, abrirMensagem, fim, abrirMensagem, abrirMensagem], entrada)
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
        #expect(try await cena.previa().app == outro)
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

    @Test("Um comando em outro app, antes de a leitura do anterior começar, não lê o anterior")
    func trocaAntesDeLer() async throws {
        let cofre = AppDoMac(nome: "Cofre", identidade: "com.bitwarden.desktop")
        for app in [agenda, cofre] {
            let cena = try Cena([abrirMensagem], entrada)
            cena.comecar()
            cena.simulador.comecar("cuida da mensagem", em: app)
            try await assentar()
            if app == cofre { #expect(cena.simulador.estado == .appBloqueado(cofre)) } else { #expect(try await cena.previa().app == agenda) }
            #expect(await cena.mac.lidos == (app == cofre ? [] : [agenda]))
        }
    }

    @Test("Logo depois do ok, e com a espera pelo app já vencida")
    func semLerDepois() async throws {
        let cena = try Cena([abrirMensagem], entrada)
        cena.comecar()
        try await cena.aceitar()
        cena.simulador.parar()
        try await nadaMais(cena, depois: 1)

        cena.comecar()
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
        let cena = try Cena([abrirAgenda, abrirAgenda, abrirAgenda], entrada, apps: ["Agenda": agenda])
        cena.simulador.aoMudar = { if [.pensando, .lendo].contains($0) { cena.simulador.parar() } }
        cena.comecar("abre a Agenda")
        try await nadaMais(cena, depois: 0)

        cena.simulador.aoMudar = nil
        cena.simulador.comecar("abre a Agenda", em: correio)
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        let (lidos, perguntados) = await (cena.mac.lidos.count, cena.mac.perguntados)
        cena.simulador.aoMudar = { if [.pensando, .lendo].contains($0) { cena.simulador.parar() } }
        cena.simulador.fiz()
        try await nadaMais(cena, depois: lidos)
        #expect(await cena.mac.perguntados == perguntados)
    }

    @Test("Enquanto o Mac diz de quem é o app")
    func naPergunta() async throws {
        let cena = try Cena([abrirAgenda, abrirAgenda, abrirAgenda], entrada, apps: ["Agenda": agenda])
        // Antes de mostrar o passo, e depois de a pessoa fazer.
        for feito in [false, true] {
            await cena.mac.prenderPergunta(!feito)
            cena.comecar("abre a Agenda")
            if !feito { try await cena.aceitar() }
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
        let cena = try Cena([abrirMensagem, fim], entrada)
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
        try await cena.aceitar()
        while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        cena.simulador.parar()
        while try cena.provedor.abertos() > 0 { try await Task.sleep(for: .milliseconds(1)) }
        try await nadaMais(cena, depois: 2)
        // O pedido cancelado também gastou, e entra no relatório.
        #expect(cena.simulador.relatorio.chamadas.map(\.desfecho) == [.cancelada])
    }

    @Test("Um comando novo larga o anterior")
    func comandoNovo() async throws {
        let cena = try Cena([abrirMensagem], entrada, preparo: .prender)
        cena.comecar()
        try await cena.aceitar()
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
        let outraJanela = "O app da frente agora é Agenda (com.exemplo.agenda). Volte para Correio (com.exemplo.correio) e tente de novo."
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
        let abrir = decisao("ver o cofre", #"{"abrir": "Bitwarden"}"#)
        let cena = try Cena([abrir], entrada, apps: ["Bitwarden": cofre])
        cena.comecar("abre o Bitwarden")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(try await cena.fazer(entrada) == .appBloqueado(cofre))
        #expect(await !cena.mac.lidos.contains(cofre))
    }
}

struct Inesperado: Error {
    let estado: Momento
    init(_ estado: Momento) { self.estado = estado }
}
