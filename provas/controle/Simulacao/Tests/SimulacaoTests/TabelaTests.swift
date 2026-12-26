import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

private let soNome = AppDoMac(nome: "Correio", identidade: nil)
private let itens = [botao("Abrir"), ItemLido.texto("Bom dia")]
private let mudou = itens + [ItemLido.texto("Mais uma")]
private let naoParaDeMudar = Momento.parou(motivo: "Parei porque a tela não para de mudar. Espere ela parar e peça outra vez.")

/// Cada estado contra cada coisa que pode acontecer nele. A tabela está na PR 276.
@Suite("Cada estado e cada evento", .timeLimit(.minutes(2)))
@MainActor
struct TabelaTests {
    enum Lugar: String, CaseIterable {
        case pronto, travado, lendoAPrevia, previa, previaQueMudou, conferindo, noModelo, esperandoOApp, esperandoOSegundoApp
        case passo, confirmar, limite, limiteSemEnvio, atalho, comandoSimples, fim, parou, appBloqueado, falhou, naoEnviou, nadaVai
    }

    /// Leva uma simulação até o lugar, e devolve o app em que ela está.
    private func chegar(_ lugar: Lugar) async throws -> (Cena, AppDoMac) {
        let decisoes: [String] =
            switch lugar {
            case .confirmar: [enviar, enviar, enviar]
            case .esperandoOSegundoApp: [abrirAgenda, fim, fim]
            case .limiteSemEnvio: Array(repeating: abrirMensagem, count: 39) + [abrirAgenda, fim, fim]
            case .fim: [fim]
            default: Array(repeating: abrirMensagem, count: 60)
            }
        let tela = lugar == .confirmar ? [botao("Enviar")] : lugar == .nadaVai ? [ItemLido.texto("Frase de recuperação")] : itens
        let cena = try Cena(
            decisoes, tela, preparo: lugar == .noModelo ? .prender : .responder, envioLiberado: lugar != .travado, apps: ["Agenda": agenda])
        let simulador = cena.simulador
        func comecar(_ comando: String = "cuida da mensagem") { simulador.comecar(comando, em: correio) }
        func aceitar() async throws { try await cena.aceitar() }
        switch lugar {
        case .pronto: break
        case .travado, .fim: comecar()
        case .atalho: simulador.comecar("volta", em: AppDoMac(nome: "Safari", identidade: "com.apple.Safari"))
        case .comandoSimples: comecar("desce")
        case .appBloqueado: simulador.comecar("cuida da mensagem", em: AppDoMac(nome: "Cofre", identidade: "com.bitwarden.desktop"))
        case .lendoAPrevia, .parou:
            await cena.mac.prender(true)
            comecar()
            if lugar == .parou { simulador.parar() }
        case .falhou:
            await cena.mac.falhar(true)
            comecar()
            _ = try await cena.parada()
            await cena.mac.falhar(false)
        case .previa, .naoEnviou, .nadaVai:
            comecar()
            _ = try await cena.parada()
            if lugar == .naoEnviou { simulador.parar() }
        case .previaQueMudou:
            comecar()
            _ = try await cena.previa()
            await cena.mac.mostrar(antes: [mudou])
            simulador.aceitarEnvio()
            _ = try await cena.previa()
        case .conferindo:
            comecar()
            _ = try await cena.previa()
            await cena.mac.prender(true)
            simulador.aceitarEnvio()
        case .noModelo:
            comecar()
            try await aceitar()
            while try cena.provedor.abertos() == 0 { try await Task.sleep(for: .milliseconds(1)) }
        case .passo, .confirmar, .esperandoOApp, .limite:
            comecar()
            try await aceitar()
            _ = try await cena.parada()
            if lugar == .limite {
                while case .passo = simulador.estado { _ = try await cena.fazer(itens + [ItemLido.texto("Mensagem \(simulador.feitos.count)")]) }
            }
            if lugar == .esperandoOApp { simulador.fiz() }
        case .esperandoOSegundoApp, .limiteSemEnvio:
            comecar("abre a Agenda")
            try await aceitar()
            _ = try await cena.parada()
            while case .passo(let passo) = simulador.estado, passo.acao != .abrir("Agenda") {
                _ = try await cena.fazer(itens + [ItemLido.texto("Mensagem \(simulador.feitos.count)")])
            }
            await cena.mac.mostrar(itens)
            simulador.fiz()
            try await aceitar()
            if lugar == .limiteSemEnvio { _ = try await cena.parada() }
        }
        if lugar == .fim {
            try await aceitar()
            _ = try await cena.parada()
        }
        if [.esperandoOApp, .esperandoOSegundoApp].contains(lugar) {
            while simulador.estado != .esperandoOApp { await Task.yield() }
            // A leitura seguinte espera, para o lugar não mudar sozinho.
            await cena.mac.prender(true)
        }
        return (cena, [.esperandoOSegundoApp, .limiteSemEnvio].contains(lugar) ? agenda : simulador.app)
    }

    @Test("O lugar de cada um é o que o nome diz", arguments: Lugar.allCases)
    func lugares(_ lugar: Lugar) async throws {
        let estado = try await chegar(lugar).0.simulador.estado
        let certo =
            switch (lugar, estado) {
            case (.pronto, .pronto), (.travado, .envioTravado), (.passo, .passo), (.confirmar, .confirmar), (.atalho, .atalho): true
            case (.lendoAPrevia, .lendo), (.conferindo, .lendo), (.noModelo, .enviou): true
            case (.previa, .previa(let vista)): vista.anterior == nil
            case (.previaQueMudou, .previa(let vista)): vista.anterior != nil
            case (.esperandoOApp, .esperandoOApp), (.esperandoOSegundoApp, .esperandoOApp): true
            case (.limite, .limite), (.limiteSemEnvio, .limite), (.comandoSimples, .comandoSimples), (.fim, .semConfirmacao): true
            case (.parou, .parou), (.appBloqueado, .appBloqueado), (.falhou, .falhou), (.naoEnviou, .naoEnviou), (.nadaVai, .nadaVai): true
            default: false
            }
        #expect(certo, "\(estado)")
    }

    @Test("Um botão fora do lugar dele não faz nada", arguments: Lugar.allCases)
    func botoes(_ lugar: Lugar) async throws {
        let (cena, _) = try await chegar(lugar)
        let simulador = cena.simulador
        let botoes: [(() -> Void, valemEm: [Lugar])] = [
            (simulador.aceitarEnvio, [.previa, .previaQueMudou]), (simulador.fiz, [.passo]),
            (simulador.dizerSim, [.confirmar, .limite, .limiteSemEnvio]), (simulador.tentarDeNovo, [.falhou, .naoEnviou]),
        ]
        for (apertar, valemEm) in botoes where !valemEm.contains(lugar) {
            let antes = simulador.estado
            // Começar outra leitura avisa a tela, mesmo quando o estado fica igual.
            var avisos = 0
            simulador.aoMudar = { _ in avisos += 1 }
            apertar()
            simulador.aoMudar = nil
            #expect(simulador.estado == antes && avisos == 0)
        }
    }

    @Test("Parar vale em todo lugar, e não troca um fim que já houve", arguments: Lugar.allCases)
    func parar(_ lugar: Lugar) async throws {
        let (cena, _) = try await chegar(lugar)
        let antes = cena.simulador.estado
        cena.simulador.parar()
        let depois = cena.simulador.estado
        switch lugar {
        case .atalho, .comandoSimples, .fim, .parou, .appBloqueado, .naoEnviou, .nadaVai: #expect(depois == antes)
        case .previa, .previaQueMudou: #expect(depois == .naoEnviou(correio, jaFoi: false))
        default: #expect(depois == .parou(motivo: nil))
        }
        // O que estava no meio não volta sozinho.
        await cena.mac.prender(false)
        try await Task.sleep(for: .milliseconds(60))
        #expect(cena.simulador.estado == depois)
        while try cena.provedor.abertos() > 0 { try await Task.sleep(for: .milliseconds(1)) }
    }

    /// O que a pessoa pode fazer quando já deu um sim que ainda não enviou.
    enum Saida: String, CaseIterable { case pararEComecar, comecar, pararETentar, falharETentar }

    @Test(
        "Nenhuma saída leva o sim adiante: a mesma janela, já aceita, volta a pedir a prévia",
        arguments: [Lugar.previaQueMudou, .conferindo, .noModelo, .esperandoOSegundoApp, .limiteSemEnvio], Saida.allCases)
    func oSimNaoFica(_ lugar: Lugar, _ saida: Saida) async throws {
        let (cena, app) = try await chegar(lugar)
        let simulador = cena.simulador
        // A janela agora é a que teve o sim.
        await cena.mac.mostrar(itens)
        let chamadas: Int
        switch saida {
        case .pararEComecar, .comecar:
            if saida == .pararEComecar { simulador.parar() }
            simulador.comecar("cuida da mensagem", em: app)
            chamadas = 0
        case .pararETentar:
            simulador.parar()
            // Só a prévia recusada deixa tentar de novo.
            guard lugar == .previaQueMudou else { return #expect(simulador.estado == .parou(motivo: nil)) }
            chamadas = 0
            simulador.tentarDeNovo()
        case .falharETentar:
            // Nos outros não há leitura a falhar.
            guard [.conferindo, .esperandoOSegundoApp].contains(lugar) else { return }
            chamadas = simulador.relatorio.chamadas.count
            await cena.mac.falhar(true)
            await cena.mac.prender(false)
            guard case .falhou = try await cena.parada() else { throw Inesperado(simulador.estado) }
            await cena.mac.falhar(false)
            simulador.tentarDeNovo()
        }
        await cena.mac.prender(false)
        let vista = try await cena.previa()
        #expect(vista.anterior == nil && vista.app == app && simulador.relatorio.chamadas.count == chamadas)
        // Só o pedido aberto pode ter levado a janela. Nos outros, a ponte não chegou a chamar o modelo.
        #expect(vista.jaFoi == (lugar == .noModelo))
    }

    @Test("Se a janela muda no teto, o sim de continuar espera a prévia nova")
    func continuarComJanelaNova() async throws {
        let (cena, _) = try await chegar(.limiteSemEnvio)
        await cena.mac.mostrar(mudou)
        cena.simulador.dizerSim()
        #expect(try await cena.previa().anterior != nil)
        cena.simulador.aceitarEnvio()
        #expect(try await cena.parada() == .semConfirmacao(motivo: nil))
    }

    @Test("No teto, a tela não diz que enviou, porque a ponte pode só perguntar de novo", arguments: [false, true])
    func tetoNaoDizQueEnviou(recusando: Bool) async throws {
        let (cena, _) = try await chegar(.limiteSemEnvio)
        var vistos: [Momento] = []
        cena.simulador.aoMudar = { vistos.append($0) }
        if recusando { await cena.mac.mostrar(mudou) }
        cena.simulador.dizerSim()
        if recusando {
            _ = try await cena.previa()
            cena.simulador.parar()
            cena.simulador.tentarDeNovo()
            try await cena.aceitar()
        }
        #expect(try await cena.parada() == (recusando ? .limite : .semConfirmacao(motivo: nil)))
        #expect(vistos.contains(.pensando) && !vistos.contains(.enviou(agenda)), "\(vistos)")
    }

    @Test("Recusar a prévia no teto também esquece o sim de continuar")
    func recusarNoTeto() async throws {
        let (cena, _) = try await chegar(.limiteSemEnvio)
        await cena.mac.mostrar(mudou)
        cena.simulador.dizerSim()
        _ = try await cena.previa()
        cena.simulador.parar()
        cena.simulador.tentarDeNovo()
        _ = try await cena.previa()
        cena.simulador.aceitarEnvio()
        #expect(try await cena.parada() == .limite)
    }

    @Test("O sim a um passo não vale para uma janela sem identidade, mesmo depois da prévia dela")
    func confirmarSemIdentidade() async throws {
        let (cena, _) = try await chegar(.confirmar)
        await cena.mac.trocarAFrente(soNome)
        cena.simulador.dizerSim()
        #expect(try await cena.previa().app == soNome)
        cena.simulador.aceitarEnvio()
        // A ponte não checa o risco sem saber que app é, e para antes de usar o sim.
        #expect(try await cena.parada() == .parou(motivo: "Parei porque não consegui checar o risco do passo."))
    }

    @Test("Uma identidade que aparece e some também acaba na parada")
    func identidadeQueAlterna() async throws {
        let (cena, _) = try await chegar(.previa)
        for app in [soNome, correio] {
            await cena.mac.trocarAFrente(app)
            cena.simulador.aceitarEnvio()
            #expect(try await cena.previa().app == app)
        }
        await cena.mac.trocarAFrente(soNome)
        cena.simulador.aceitarEnvio()
        #expect(try await cena.parada() == naoParaDeMudar)
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
    }

    @Test("Outro app na frente depois do sim falha, sem enviar, e o sim não fica")
    func outroAppNaFrente() async throws {
        let (cena, _) = try await chegar(.previa)
        await cena.mac.trocarAFrente(agenda)
        cena.simulador.aceitarEnvio()
        guard case .falhou = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(cena.simulador.relatorio.chamadas.isEmpty)
        await cena.mac.trocarAFrente(correio)
        cena.simulador.tentarDeNovo()
        #expect(try await cena.previa().anterior == nil)
    }

    @Test("Não enviar zera a conta das mudanças")
    func recusarZeraAConta() async throws {
        let (cena, _) = try await chegar(.previa)
        func mudar(_ vez: Int) async throws {
            await cena.mac.mostrar(itens + [ItemLido.texto("Mudança \(vez)")])
            cena.simulador.aceitarEnvio()
            #expect(try await cena.previa().anterior != nil, "\(vez)")
        }
        for vez in 1...2 { try await mudar(vez) }
        cena.simulador.parar()
        cena.simulador.tentarDeNovo()
        _ = try await cena.previa()
        for vez in 3...4 { try await mudar(vez) }
    }
}
