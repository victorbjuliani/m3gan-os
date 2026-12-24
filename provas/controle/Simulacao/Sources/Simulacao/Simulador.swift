import Leitura
import M3ganNucleo

/// Quem lê a janela do app escolhido para a simulação.
public protocol LeitorDaSimulacao: LeitorDoMac {
    /// O app que o macOS abriria para o nome ou endereço, sem abrir. `nil` se não há certeza.
    func quemAbre(_ citado: String) async -> AppDoMac?
    /// Desfaz o que a leitura mudou em outro app. Devolve se não sobrou nada.
    @discardableResult func soltar() async -> Bool
}

/// O passo atual, com o que a pessoa precisa para conferir ou fazer ela mesma.
public struct PassoMostrado: Equatable, Sendable {
    public let passo: PassoDoPlano
    /// O item achado na janela. `nil` se a ação não tem alvo.
    public let achado: ElementoMostrado?
    /// O que ela perguntaria antes de agir. `nil` se não perguntaria nada.
    public let motivo: String?
}

public enum Momento: Equatable, Sendable {
    case pronto
    /// Nada saiu do Mac. A pessoa precisa aceitar que a janela deste app vá para o Claude.
    case avisoDeEnvio(AppDoMac)
    case pensando
    /// O app ainda está reagindo. Não há nada para a pessoa fazer.
    case esperandoOApp
    /// A vez da pessoa: fazer o passo e chamar `fiz()`, ou parar.
    case passo(PassoMostrado)
    /// Ela pediria o sim antes de agir. O sim só leva ao passo seguinte da simulação.
    case confirmar(PassoMostrado)
    case escolher([ElementoMostrado])
    /// Um atalho resolvido no Mac. `nil` se o teclado em uso não tem as teclas.
    case atalho(TeclasMostradas?)
    /// Outro comando simples, resolvido no Mac.
    case comandoSimples(ComandoSimples)
    /// Chegou ao teto de tentativas e pergunta se continua.
    case limite
    /// O fim normal: os passos acabaram, e a pessoa confere se deu certo. `motivo` só vem se uma
    /// falha impediu a conferência.
    case semConfirmacao(motivo: String?)
    case parou(motivo: String?)
    /// Este app nunca é lido.
    case appBloqueado(AppDoMac)
    /// A leitura ou o modelo falhou. `tentarDeNovo()` segue de onde estava.
    case falhou(motivo: String)
}

/// Conduz uma simulação: lê a janela, pede o próximo passo e mostra. Quem faz os passos é a
/// pessoa. Este tipo nunca tira a ação de um `PassoLiberado`, e nada aqui age em outro app.
@MainActor
public final class Simulador {
    public private(set) var estado = Momento.pronto {
        didSet { aoMudar?(estado) }
    }
    /// O plano inteiro. Os `feitos` primeiros já passaram.
    public private(set) var plano: [PassoDoPlano] = []
    public private(set) var feitos = 0
    /// Diz que o texto da janela não foi lido, e por quê. Vale para a última leitura.
    public private(set) var aviso: String?
    /// Leia de novo depois de `parar()`: o uso do pedido cancelado chega um pouco depois.
    public var relatorio: Relatorio {
        var agora = medido
        agora.chamadas = ((try? tarefa?.usos()) ?? []).map(Relatorio.Chamada.init)
        return agora
    }
    public var aoMudar: ((Momento) -> Void)?

    private let cerebro: Cerebro
    private let leitor: any LeitorDaSimulacao
    private let teclado: () -> any Teclado
    private let bloqueio: Bloqueio
    private let intervalo: Duration
    private let memoriaMB: () -> Int

    private var medido = Relatorio()
    private var aceitos: [AppDoMac] = []
    private var app = AppDoMac(nome: "", identidade: nil)
    private var tarefa: TarefaEmAndamento?
    private var trabalho: Task<Void, Never>?
    private var soltura: Task<Bool, Never>?
    private var pergunta: UInt64?
    private var comeco = ContinuousClock.now
    private var vezDaPessoa: ContinuousClock.Instant?

    /// O teclado é visto de novo a cada atalho. `memoriaMB` diz o pico de memória do app até agora.
    public init(
        cerebro: Cerebro, leitor: any LeitorDaSimulacao, teclado: @escaping @autoclosure () -> any Teclado,
        bloqueio: Bloqueio = Bloqueio(),
        intervalo: Duration = .milliseconds(300), memoriaMB: @escaping () -> Int
    ) {
        (self.cerebro, self.leitor, self.teclado) = (cerebro, leitor, teclado)
        (self.bloqueio, self.intervalo, self.memoriaMB) = (bloqueio, intervalo, memoriaMB)
    }

    /// `comando` é o que a pessoa escreveu ou escolheu, e nunca um texto lido na tela.
    public func comecar(_ comando: String, em app: AppDoMac) {
        trabalho?.cancel()
        (plano, feitos, aviso, medido) = ([], 0, nil, Relatorio())
        (self.app, tarefa, comeco, vezDaPessoa) = (app, nil, .now, nil)
        do {
            switch try reconhecerFalaAAssistente(falaFinal: comando, appAtivo: app.nome) {
            case .comando(.apertar(let teclas)):
                acabar(.comandoSimples, .atalho(TeclasMostradas(teclas, em: teclado())))
            case .comando(let simples): acabar(.comandoSimples, .comandoSimples(simples))
            case .precisaDoModelo:
                tarefa = try cerebro.novaTarefa(pedido: comando)
                seguir()
            }
        } catch { acabar(.falhou, .parou(motivo: "\(error)")) }
    }

    /// O sim da pessoa ao envio vale para este app, até este simulador ser solto. Antes de soltar,
    /// chame `parar()`: uma leitura em andamento o segura.
    public func aceitarEnvio() {
        guard case .avisoDeEnvio(let app) = estado else { return }
        aceitos.append(app)
        seguir()
    }

    /// A pessoa fez o passo ela mesma.
    public func fiz() {
        guard case .passo(let mostrado) = estado else { return }
        medido.passosFeitos += 1
        fecharAVez()
        guard case .abrir(let citado) = mostrado.passo.acao else { return seguir() }
        // Agora a janela que interessa é a do app que ela abriu.
        trabalhar { [self] in
            guard !Task.isCancelled else { return }
            let aberto = await leitor.quemAbre(citado)
            guard !Task.isCancelled else { return }
            app = aberto ?? app
            seguir()
        }
        estado = .pensando
    }

    public func dizerSim() {
        switch estado {
        case .confirmar, .limite: seguir(.sim)
        default: break
        }
    }

    public func escolher(_ posicao: Int) {
        guard case .escolher(let opcoes) = estado, opcoes.indices.contains(posicao) else { return }
        seguir(.opcao(posicao: UInt32(posicao)))
    }

    public func tentarDeNovo() {
        guard case .falhou = estado else { return }
        seguir()
    }

    /// Para na hora, em qualquer estado. Depois disto nada é lido nem enviado. O que já tinha
    /// acabado continua com o resultado que teve.
    public func parar() {
        trabalho?.cancel()
        switch estado {
        case .atalho, .comandoSimples, .semConfirmacao, .parou, .appBloqueado: break
        default: acabar(.parou, .parou(motivo: nil))
        }
    }

    private func seguir(_ escolha: Escolha? = nil) {
        fecharAVez()
        aviso = nil
        guard !bloqueio.impede(app) else { return acabar(.falhou, .appBloqueado(app)) }
        guard aceitou(app) else { return passarAVez(.avisoDeEnvio(app)) }
        let resposta = escolha.flatMap { escolha in
            pergunta.map { RespostaDaPessoa(pergunta: $0, escolha: escolha) }
        }
        pergunta = nil
        trabalhar { [self] in
            do { try await conduzir(resposta) } catch {
                if !Task.isCancelled { acabar(.falhou, .falhou(motivo: "\(error)")) }
            }
        }
        estado = .pensando
    }

    /// O ok vale para uma identidade. Só o nome não basta, porque outro app pode ter o mesmo.
    private func aceitou(_ app: AppDoMac) -> Bool {
        aceitos.contains { $0.eOMesmo(que: app) && ($0.identidade == nil) == (app.identidade == nil) }
    }

    /// Antes de mudar o `estado`: quem escuta a mudança pode parar, e isso cancela este trabalho.
    /// O fim anterior acaba de soltar o app antes de uma leitura nova.
    private func trabalhar(_ fazer: @escaping @MainActor () async -> Void) {
        trabalho = Task { [soltura] in
            _ = await soltura?.value
            await fazer()
        }
    }

    /// Lê e pergunta até chegar a vez da pessoa ou o fim. Antes de cada leitura e depois de cada
    /// espera, confere se ela parou.
    private func conduzir(_ primeira: RespostaDaPessoa?) async throws {
        guard let tarefa else { return }
        var resposta = primeira
        while true {
            try Task.checkCancellation()
            let antes = ContinuousClock.now
            let lida = try await leitor.janela(de: app)
            try Task.checkCancellation()
            medido.segundosLendo += Self.desde(antes)
            // O leitor pode ter achado outro app na frente.
            guard !bloqueio.impede(lida.app) else { return acabar(.falhou, .appBloqueado(lida.app)) }
            guard lida.app.eOMesmo(que: app) else {
                let motivo = "O app da frente agora é \(lida.app.nome). Volte para \(app.nome) e tente de novo."
                return acabar(.falhou, .falhou(motivo: motivo))
            }
            // Se o app veio só com o nome, só agora se sabe quem ele é.
            guard aceitou(lida.app) else {
                app = lida.app
                return passarAVez(.avisoDeEnvio(app))
            }
            let montada = TelaMontada(lida)
            let andamento = try await tarefa.proximo(tela: montada.tela, resposta: resposta)
            resposta = nil
            guardar(andamento)
            if lida.incompleta { aviso = "Não consegui ler esta janela até o fim, então não enviei o texto dela." }
            switch andamento.agora {
            case .olharDeNovo: continue
            case .esperar:
                estado = .esperandoOApp
                let antes = ContinuousClock.now
                try await Task.sleep(for: intervalo)
                try Task.checkCancellation()
                medido.segundosEsperandoOApp += Self.desde(antes)
            case .agir(_, let passo, let alvo):
                try await identificar(passo, em: tarefa)
                let achado = montada.mostrar(alvo)
                return passarAVez(.passo(PassoMostrado(passo: passo, achado: achado, motivo: nil)))
            case .confirmar(let pergunta, let passo, let alvo, let motivo):
                self.pergunta = pergunta
                let achado = montada.mostrar(alvo)
                return passarAVez(.confirmar(PassoMostrado(passo: passo, achado: achado, motivo: motivo)))
            case .escolher(let pergunta, let opcoes):
                self.pergunta = pergunta
                return passarAVez(.escolher(opcoes.compactMap(montada.mostrar)))
            case .continuar(let pergunta, _):
                // O texto da ponte diz "já fiz", e aqui quem faz é a pessoa.
                self.pergunta = pergunta
                return passarAVez(.limite)
            // Nenhum limite da conferência está aprovado, então o simulador nunca diz que terminou.
            case .concluido: return acabar(.semConfirmacao, .semConfirmacao(motivo: nil))
            case .semConfirmacao(let motivo): return acabar(.semConfirmacao, .semConfirmacao(motivo: motivo))
            case .parar(let texto): return acabar(.parou, .parou(motivo: texto))
            }
        }
    }

    /// Diz à ponte de quem é o app que o passo cita, para ela reconhecer o certo na volta.
    private func identificar(_ passo: PassoDoPlano, em tarefa: TarefaEmAndamento) async throws {
        var citados: [String] = []
        if case .abrir(let citado) = passo.acao { citados.append(citado) }
        if case .janela(let citado) = passo.efeito { citados.append(citado) }
        for citado in citados {
            let app = await leitor.quemAbre(citado)
            try Task.checkCancellation()
            try tarefa.identificar(citado: citado, identidade: app?.identidade)
        }
    }

    /// A ponte só devolve os passos que faltam. Os que já passaram ficam no começo, e um plano
    /// novo entra depois deles. Sem nenhum, o plano acabou ou foi largado.
    private func guardar(_ andamento: Andamento) {
        (feitos, aviso) = (Int(andamento.provados), andamento.aviso)
        if !andamento.faltam.isEmpty { plano = plano.prefix(feitos) + andamento.faltam }
    }

    private func passarAVez(_ novo: Momento) {
        vezDaPessoa = .now
        medir()
        estado = novo
    }

    private func acabar(_ resultado: Relatorio.Resultado, _ novo: Momento) {
        fecharAVez()
        medido.resultado = resultado
        // Tentar de novo é a vez dela.
        if case .falhou = novo { vezDaPessoa = .now }
        medir()
        soltura = Task { [leitor] in await leitor.soltar() }
        estado = novo
    }

    private func fecharAVez() {
        if let vez = vezDaPessoa { medido.segundosEsperandoAPessoa += Self.desde(vez) }
        vezDaPessoa = nil
    }

    private func medir() {
        medido.segundosNoTotal = Self.desde(comeco)
        medido.picoDeMemoriaMB = memoriaMB()
    }

    private static func desde(_ antes: ContinuousClock.Instant) -> Double {
        (ContinuousClock.now - antes) / .seconds(1)
    }
}

extension AppDoMac {
    /// O nome pode mudar com o idioma ou com quem o citou. Ele só vale se faltar uma identidade.
    func eOMesmo(que outro: Self) -> Bool {
        guard let identidade, let dele = outro.identidade else { return nome.lowercased() == outro.nome.lowercased() }
        return identidade.lowercased() == dele.lowercased()
    }
}
