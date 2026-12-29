import Leitura
import M3ganNucleo

/// Quem lê a janela do app escolhido para a simulação.
public protocol LeitorDaSimulacao: LeitorDoMac {
    /// O app que o macOS abriria para o nome ou endereço, sem abrir, e os nomes dele em cada idioma.
    /// `nil` se não há certeza.
    func quemAbre(_ citado: String) async -> (app: AppDoMac, nomes: [String])?
    /// Desfaz o que a leitura mudou em outro app. Devolve se não sobrou nada.
    @discardableResult func soltar() async -> Bool
}

/// O próximo passo, com o que a pessoa precisa para conferir ou fazer ela mesma.
public struct ProximoPasso: Equatable, Sendable {
    public let intencao: String
    public let acao: Acao
    /// O item da janela em que a ação mexe. `nil` se ela não tem alvo.
    public let alvo: ElementoMostrado?
    /// O que ela perguntaria antes de agir, um motivo por linha. Vazio se não perguntaria nada.
    public let motivos: [String]
}

/// O que sairia do Mac, para a pessoa ver antes do primeiro envio de cada app.
public struct PreviaDoEnvio: Equatable, Sendable {
    /// Como a leitura o identificou.
    public let app: AppDoMac
    public let conteudo: Previa
    /// Os passos que a tarefa já deu em outro app. Vão junto com esta janela.
    public var feitos: [String] = []
    /// Uma janela deste app já pode ter saído, num pedido que parou ou falhou.
    public var jaFoi = false
    /// O que a pessoa tinha aceitado, se a janela mudou antes de ir.
    public let anterior: Previa?
}

public enum Momento: Equatable, Sendable {
    case pronto
    /// Lê a janela para montar a prévia, ou para conferir se ela ainda é a que a pessoa aceitou.
    case lendo
    /// Esta leitura não saiu do Mac. A pessoa precisa aceitar.
    case previa(PreviaDoEnvio)
    /// A primeira janela deste app foi para o modelo, que ainda não respondeu.
    case enviou(AppDoMac)
    /// A pessoa não aceitou. `tentarDeNovo()` mostra outra prévia. `jaFoi` diz se alguma janela já
    /// pode ter saído do Mac, por este simulador ou por um anterior que ele lembra.
    case naoEnviou(AppDoMac, jaFoi: Bool)
    /// Desta janela, nada pode ir ao modelo.
    case nadaVai(motivo: String, jaFoi: Bool)
    case pensando
    /// O app ainda está reagindo. Não há nada para a pessoa fazer.
    case esperandoOApp
    /// A vez da pessoa: fazer o passo e chamar `fiz()`, ou parar.
    case passo(ProximoPasso)
    /// Ela pediria o sim antes de agir. O sim só leva ao passo seguinte da simulação.
    case confirmar(ProximoPasso)
    /// Um atalho resolvido no Mac. `nil` se o teclado em uso não tem as teclas.
    case atalho(TeclasMostradas?)
    /// Outro comando simples, resolvido no Mac.
    case comandoSimples(ComandoSimples)
    /// Chegou ao teto de tentativas e pergunta se continua.
    case limite
    /// O fim normal: o modelo acha que acabou, e a pessoa confere se deu certo. `motivo` só vem se uma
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
    /// Os passos já feitos, em ordem, para mostrar. Quantos faltam ninguém sabe.
    public private(set) var feitos: [String] = []
    /// Diz que o texto da janela não foi lido, e por quê. Vale para a última leitura.
    public private(set) var aviso: String?
    /// Leia de novo depois de `parar()`: o uso do pedido cancelado chega um pouco depois.
    public var relatorio: Relatorio {
        var agora = medido
        agora.chamadas = ((try? tarefa?.usos()) ?? []).map(Relatorio.Chamada.init)
        return agora
    }
    /// De que apps foram as janelas das chamadas deste relatório, na ordem do primeiro envio. Cada chamada
    /// leva uma janela, também a que parou, a que falhou e a da conferência.
    public func envios(em relatorio: Relatorio) -> [Envio] {
        var envios: [Envio] = []
        let ate = idas.dropFirst().map(\.antes) + [relatorio.chamadas.count]
        for (ida, ate) in zip(idas, ate) where ate > ida.antes {
            let vezes = ate - ida.antes
            if let igual = envios.firstIndex(where: { $0.app.identificadoComo(ida.app) }) {
                envios[igual].vezes += vezes
            } else {
                envios.append(Envio(app: ida.app, vezes: vezes))
            }
        }
        return envios
    }
    public var aoMudar: ((Momento) -> Void)?
    /// O app da tarefa agora. Muda quando um passo abre outro.
    public private(set) var app = AppDoMac(nome: "", identidade: nil)

    private let cerebro: Cerebro
    private let leitor: any LeitorDaSimulacao
    private let teclado: () -> any Teclado
    private let bloqueio: Bloqueio
    private let intervalo: Duration
    private let memoriaMB: () -> Int

    private var medido = Relatorio()
    private var aceitos: [AppDoMac] = []
    /// Os apps de que alguma janela já pode ter saído do Mac, desde que este simulador abriu ou o anterior a ele.
    public private(set) var sairam: Set<AppDoMac> = []
    /// Cada janela entregue à ponte neste comando, e quantas chamadas havia antes. As que vieram depois são
    /// dela, mesmo se o uso só chega depois de parar.
    private var idas: [(app: AppDoMac, antes: Int)] = []
    /// O que a pessoa aceitou e ainda não valeu. Um envio, uma parada, uma falha e um comando novo o apagam.
    private struct Aceite {
        /// A prévia que teve o sim, até a janela dela ir ao modelo.
        var previa: PreviaDoEnvio?
        /// Quantas vezes seguidas a janela mudou depois de um sim.
        var trocas = 0
        /// O sim a uma pergunta da ponte, até ela o receber. Uma prévia no meio não o perde.
        var sim: UInt64?
    }
    private var aceite = Aceite()
    private var tarefa: TarefaEmAndamento?
    private var trabalho: Task<Void, Never>?
    private var soltura: Task<Bool, Never>?
    private var pergunta: UInt64?
    /// O passo que a pessoa acabou de fazer. A ponte só o conta quando o app reage ou o prazo acaba.
    private var recente: String?
    private var comeco = ContinuousClock.now
    private var vezDaPessoa: ContinuousClock.Instant?

    /// O teclado é visto de novo a cada atalho. `memoriaMB` diz o pico de memória do app até agora.
    package init(
        cerebro: Cerebro, leitor: any LeitorDaSimulacao, teclado: @escaping @autoclosure () -> any Teclado,
        bloqueio: Bloqueio = Bloqueio(), intervalo: Duration = .milliseconds(300), memoriaMB: @escaping () -> Int
    ) {
        (self.cerebro, self.leitor, self.teclado) = (cerebro, leitor, teclado)
        (self.bloqueio, self.intervalo, self.memoriaMB) = (bloqueio, intervalo, memoriaMB)
    }

    /// `comando` é o que a pessoa escreveu ou escolheu, e nunca um texto lido na tela.
    public func comecar(_ comando: String, em app: AppDoMac) {
        trabalho?.cancel()
        if app != self.app { soltar() }
        (feitos, recente, aviso, medido, idas) = ([], nil, nil, Relatorio(), [])
        (self.app, tarefa, aceite, comeco, vezDaPessoa) = (app, nil, Aceite(), .now, nil)
        do {
            switch try reconhecerFalaAAssistente(falaFinal: comando, appAtivo: app.nome) {
            case .comando(.apertar(let teclas)):
                acabar(.comandoSimples, .atalho(TeclasMostradas(teclas, em: teclado())))
            case .comando(let simples): acabar(.comandoSimples, .comandoSimples(simples))
            case .precisaDoModelo:
                tarefa = try cerebro.novaTarefa(pedido: comando)
                seguir()
            }
        } catch { acabar(.falhou, .parou(motivo: emTexto(error))) }
    }

    /// O que já saiu por um simulador anterior. O sim dado nele não vem junto.
    public func lembrar(_ apps: Set<AppDoMac>) { sairam.formUnion(apps) }

    /// O sim vale para o que a prévia mostra. Se a janela ainda é aquela, ela vai, e as próximas deste app
    /// vão sem prévia, até este simulador ser solto. Antes de soltar, chame `parar()`: uma leitura em
    /// andamento o segura.
    public func aceitarEnvio() {
        guard case .previa(let vista) = estado else { return }
        aceite.previa = vista
        seguir()
    }

    /// A pessoa fez o passo ela mesma.
    public func fiz() {
        guard case .passo(let mostrado) = estado else { return }
        medido.passosFeitos += 1
        recente = mostrado.intencao
        fecharAVez()
        guard case .abrir(let citado) = mostrado.acao else { return seguir() }
        // Agora a janela que interessa é a do app que ela abriu.
        trabalhar { [self] in
            guard !Task.isCancelled else { return }
            let aberto = await leitor.quemAbre(citado)?.app
            guard !Task.isCancelled else { return }
            app = aberto ?? app
            seguir()
        }
        estado = .pensando
    }

    public func dizerSim() {
        switch estado {
        case .confirmar, .limite:
            aceite.sim = pergunta
            seguir()
        default: break
        }
    }

    public func tentarDeNovo() {
        switch estado {
        case .falhou, .naoEnviou: seguir()
        default: break
        }
    }

    /// Para na hora, em qualquer estado. Depois disto nada é lido nem enviado. O que já tinha
    /// acabado continua com o resultado que teve.
    public func parar() {
        trabalho?.cancel()
        switch estado {
        case .atalho, .comandoSimples, .semConfirmacao, .parou, .appBloqueado, .naoEnviou, .nadaVai: break
        case .previa(let vista): acabar(.parou, .naoEnviou(vista.app, jaFoi: !sairam.isEmpty))
        default: acabar(.parou, .parou(motivo: nil))
        }
    }

    private func seguir() {
        fecharAVez()
        aviso = nil
        guard !bloqueio.impede(app) else { return acabar(.falhou, .appBloqueado(app)) }
        pergunta = nil
        trabalhar { [self] in
            do { try await conduzir() } catch {
                if !Task.isCancelled { acabar(.falhou, .falhou(motivo: emTexto(error))) }
            }
        }
        estado = aceitou(app) ? .pensando : .lendo
    }

    /// O ok vale para uma identidade. Só o nome não basta, porque outro app pode ter o mesmo.
    private func aceitou(_ app: AppDoMac) -> Bool {
        aceitos.contains { $0.identificadoComo(app) }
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
    private func conduzir() async throws {
        guard let tarefa else { return }
        while true {
            try Task.checkCancellation()
            let antes = ContinuousClock.now
            let lida = try await leitor.janela(de: app)
            try Task.checkCancellation()
            medido.segundosLendo += Self.desde(antes)
            // O leitor pode ter achado outro app na frente.
            guard !bloqueio.impede(lida.app) else { return acabar(.falhou, .appBloqueado(lida.app)) }
            guard lida.app.eOMesmo(que: app) else {
                let motivo = "O app da frente agora é \(lida.app.comIdentidade). Volte para \(app.comIdentidade) e tente de novo."
                return acabar(.falhou, .falhou(motivo: motivo))
            }
            let montada = TelaMontada(lida)
            let pelaPrevia = !aceitou(lida.app)
            if pelaPrevia {
                // Se o app veio só com o nome, só agora se sabe quem ele é.
                app = lida.app
                let conteudo = try await tarefa.previa(tela: montada.tela)
                try Task.checkCancellation()
                // Sem o pedido, a ponte recusou a tela inteira.
                guard !conteudo.pedido.isEmpty else { return acabar(.parou, .nadaVai(motivo: conteudo.aviso ?? "", jaFoi: !sairam.isEmpty)) }
                let vista = aceite.previa.flatMap { $0.app == app ? $0.conteudo : nil }
                guard vista == conteudo else {
                    if aceite.previa != nil { aceite.trocas += 1 }
                    // Como na ponte, que também para na terceira.
                    guard aceite.trocas < 3 else { return acabar(.parou, .parou(motivo: Self.naoParaDeMudar)) }
                    return passarAVez(
                        .previa(
                            PreviaDoEnvio(
                                app: app, conteudo: conteudo, feitos: feitos + [recente].compactMap { $0 },
                                jaFoi: sairam.contains { $0.podeSer(app) }, anterior: vista)))
                }
            }
            // Só na primeira chamada da tarefa é certo que a ponte vai ao modelo. Depois, ela pode esperar o
            // app, usar uma decisão já tomada ou perguntar se continua.
            if estado == .lendo { estado = pelaPrevia && relatorio.chamadas.isEmpty ? .enviou(app) : .pensando }
            // Vai esta leitura, sem outra no meio. Se o pedido falha ou para, ela já pode ter saído.
            let (chamadas, antesDesta) = (relatorio.chamadas.count, sairam)
            // O app da janela: o da tarefa pode ter só o nome.
            sairam.insert(lida.app)
            idas.append((lida.app, chamadas))
            let andamento = try await tarefa.proximo(tela: montada.tela, sim: aceite.sim)
            if relatorio.chamadas.count == chamadas {
                // Enquanto a ponte só espera o app reagir, nada foi, e a leitura seguinte também é conferida.
                sairam = antesDesta
            } else if pelaPrevia {
                aceitos.append(app)
                aceite = Aceite()
            }
            aceite.sim = nil
            if andamento.feitos.count > feitos.count { recente = nil }
            (feitos, aviso) = (andamento.feitos, andamento.aviso)
            // Antes da próxima leitura, para a ponte saber de quem é o app que ela abriria.
            if let citado = andamento.citado {
                let aberto = await leitor.quemAbre(citado)
                try Task.checkCancellation()
                let app = aberto.flatMap { quem in
                    quem.app.identidade.map { AppAberto(identidade: $0, nomes: quem.nomes) }
                }
                try tarefa.identificar(citado: citado, app: app)
            }
            switch andamento.agora {
            case .olharDeNovo: continue
            case .esperar:
                estado = .esperandoOApp
                let antes = ContinuousClock.now
                try await Task.sleep(for: intervalo)
                try Task.checkCancellation()
                medido.segundosEsperandoOApp += Self.desde(antes)
            case .agir(_, let passo): return passarAVez(.passo(montada.mostrar(passo, motivos: [])))
            case .confirmar(let pergunta, let passo, let motivos):
                self.pergunta = pergunta
                return passarAVez(.confirmar(montada.mostrar(passo, motivos: motivos)))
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

    private static let naoParaDeMudar = "Parei porque a tela não para de mudar. Espere ela parar e peça outra vez."

    private func passarAVez(_ novo: Momento) {
        vezDaPessoa = .now
        medir()
        estado = novo
    }

    private func acabar(_ resultado: Relatorio.Resultado, _ novo: Momento) {
        fecharAVez()
        aceite = Aceite()
        medido.resultado = resultado
        // Tentar de novo é a vez dela.
        switch novo {
        case .falhou, .naoEnviou: vezDaPessoa = .now
        default: break
        }
        medir()
        soltar()
        estado = novo
    }

    private func soltar() { soltura = Task { [leitor] in await leitor.soltar() } }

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

    /// Se não dá para garantir que são dois. O nome não garante: um app muda de nome com o idioma e aberto ou fechado.
    func podeSer(_ outro: Self) -> Bool { identidade == nil || outro.identidade == nil || eOMesmo(que: outro) }

    /// O mesmo, e conhecido do mesmo jeito: só pelo nome, ele pode ser outro.
    func identificadoComo(_ outro: Self) -> Bool { eOMesmo(que: outro) && (identidade == nil) == (outro.identidade == nil) }
}
