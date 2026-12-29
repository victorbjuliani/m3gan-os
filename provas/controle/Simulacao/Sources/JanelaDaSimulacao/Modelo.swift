import AppKit
import Leitura
import LeituraNoMac
import Observation
import Simulacao
import SimulacaoNoMac

/// O que a pessoa escolheu e em que pé está a simulação. A chave fica só aqui e na ponte, na memória.
@MainActor @Observable
final class Modelo {
    /// Uma simulação aberta e como encerrá-la.
    typealias Aberta = (simulador: Simulador, encerrar: @MainActor () async -> Void)
    typealias Abrir = @MainActor (_ chave: String) async throws -> Aberta

    static let comandos = [
        "abrir o Outlook", "pesquisar no navegador", "resumir os e-mails novos",
        "responder um e-mail e parar antes de enviar", "escrever um parágrafo no Word", "somar uma coluna no Excel",
        "criar um slide no PowerPoint", "abrir o Claude em outra conta", "explicar o que está na tela",
        "parar no meio de uma tarefa",
    ]

    var chave = ""
    var app: AppDoMac?
    /// A posição na lista de comandos. `nil` é "escrever outro".
    var caso: Int?
    var escrito = ""
    private(set) var vendoRelatorio = false
    private(set) var apps: [AppDoMac] = []
    private(set) var monitores: [Leitura.Monitor] = []
    /// `nil` no começo, que é o formulário.
    private(set) var quadro: Quadro?
    /// O app da tarefa em andamento, que pode não ser mais o escolhido.
    private(set) var appEmUso: AppDoMac?
    /// O que aconteceu ao salvar o relatório.
    private(set) var salvamento: (texto: String, certo: Bool)?
    /// Os passos que a pessoa já fez, em ordem.
    var feitos: [String] = []
    var aviso: String?
    private var disseSim: ProximoPasso?
    private var disseNao: String?
    private var aberta: Aberta?
    /// Os apps de que alguma janela já pode ter saído, por qualquer simulação aberta desde que este app abriu.
    /// Só os apps: a chave de cada uma não fica aqui.
    private var sairam: Set<AppDoMac> = []
    private var chaveAberta = ""
    private(set) var abrindo = false
    /// No primeiro segundo de cada prévia: um clique dado para o que havia ali antes não envia.
    private(set) var segurandoOEnvio = false
    private var soltura: Task<Void, Never>?
    private let abrir: Abrir
    private let abertos: @MainActor () -> [AppDoMac]

    init(
        abertos: @escaping @MainActor () -> [AppDoMac] = Modelo.appsDoMac,
        abrir: @escaping Abrir = Modelo.abrirNoMac
    ) {
        (self.abertos, self.abrir) = (abertos, abrir)
    }

    var pedido: String { caso.map { Self.comandos[$0] } ?? escrito.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Lido a cada vez: o uso de um pedido cancelado chega um pouco depois da parada.
    var relatorio: Relatorio { aberta?.simulador.relatorio ?? Relatorio() }
    /// Só para a tela. Salvar guarda só o relatório.
    func envios(em relatorio: Relatorio) -> [Envio] { aberta?.simulador.envios(em: relatorio) ?? [] }
    /// `nil` se dá para começar.
    var motivoParaEsperar: String? {
        if chave.isEmpty { return "Cole a chave para começar." }
        if app == nil { return "Escolha um app para começar." }
        return pedido.isEmpty ? "Escreva um comando para começar." : nil
    }

    static func abrirNoMac(_ chave: String) async throws -> Aberta {
        let pasta = URL.applicationSupportDirectory.appendingPathComponent("M3gan OS Simulação")
        let sessao = try await Sessao.abrir(chave: chave, bloqueio: Bloqueio(), pasta: pasta)
        return (sessao.simulador, { _ = await sessao.encerrar() })
    }

    static func appsDoMac() -> [AppDoMac] {
        let comJanela = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current }
        return comJanela.compactMap { um in um.localizedName.map { AppDoMac(nome: $0, identidade: um.bundleIdentifier) } }
    }

    func atualizarApps() {
        apps = abertos().sorted { $0.nome.localizedCompare($1.nome) == .orderedAscending }
        if app.map(apps.contains) != true { app = apps.first }
    }

    func fazer(_ acao: Quadro.Acao) async {
        // Abrir leva um instante. O que a pessoa fizesse nele se perderia.
        guard !abrindo else { return }
        let simulador = aberta?.simulador
        switch acao {
        case .comecar: await comecar()
        case .aceitarEnvio: if !segurandoOEnvio { simulador?.aceitarEnvio() }
        case .fizOPasso: simulador?.fiz()
        case .dizerSim:
            disseSim = quadro?.passo
            simulador?.dizerSim()
        case .dizerNao:
            disseNao = quadro?.passo?.intencao
            simulador?.parar()
        case .continuar: simulador?.dizerSim()
        case .tentarDeNovo:
            // Sem simulação, o que falhou foi abrir.
            if let simulador { simulador.tentarDeNovo() } else { await comecar() }
        case .parar: simulador?.parar()
        case .verRelatorio: vendoRelatorio = true
        case .novoComando:
            simulador?.parar()
            (quadro, vendoRelatorio, salvamento) = (nil, false, nil)
            atualizarApps()
        }
    }

    private func comecar() async {
        guard let app, motivoParaEsperar == nil else { return }
        (abrindo, appEmUso, feitos, aviso) = (true, app, [], nil)
        defer { abrindo = false }
        do {
            if aberta == nil || chaveAberta != chave {
                if let aberta {
                    await aberta.encerrar()
                    sairam = aberta.simulador.sairam
                }
                aberta = nil
                let nova = try await abrir(chave)
                nova.simulador.lembrar(sairam)
                nova.simulador.aoMudar = { [weak self] in self?.mostrar($0) }
                (aberta, chaveAberta) = (nova, chave)
            }
            (disseSim, disseNao, vendoRelatorio) = (nil, nil, false)
            aberta?.simulador.comecar(pedido, em: app)
        } catch let falta as FaltaParaSimular { quadro = Quadro(falta) } catch {
            quadro = Quadro(.falhou(motivo: emTexto(error)), app: app)
        }
    }

    func mostrar(_ momento: Momento, em monitores: [Leitura.Monitor] = LeitorPorAcessibilidade.monitores()) {
        guard let app = aberta?.simulador.app ?? app else { return }
        if let simulador = aberta?.simulador { (feitos, aviso) = (simulador.feitos, simulador.aviso) }
        appEmUso = app
        self.monitores = monitores
        quadro = Quadro(momento, app: app, disseSim: disseSim, disseNao: disseNao)
        guard quadro?.previa != nil else { return }
        segurandoOEnvio = true
        soltura?.cancel()
        soltura = Task {
            try? await Task.sleep(for: .seconds(1))
            // Cancelada, mesmo no último instante, outra prévia já conta o segundo dela.
            if !Task.isCancelled { segurandoOEnvio = false }
        }
    }

    func salvarRelatorio(em lugar: URL) {
        do {
            try relatorio.json().write(to: lugar)
            salvamento = ("Relatório salvo como \(lugar.lastPathComponent), na pasta que você escolheu.", true)
        } catch {
            salvamento = ("Não consegui salvar o relatório. Escolha outra pasta ou veja se o disco tem espaço.", false)
        }
    }

    /// Antes de fechar o app: para tudo e desfaz o ajuste nos outros apps.
    func encerrar() async {
        await aberta?.encerrar()
        (aberta, chave, chaveAberta, sairam) = (nil, "", "", [])
    }
}
