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
    private(set) var relatorio = Relatorio()
    /// Os passos que a pessoa já fez, em ordem.
    var feitos: [String] = []
    var aviso: String?
    private var disseSim: ProximoPasso?
    private var disseNao: String?
    private var aberta: Aberta?
    private var chaveAberta = ""
    private var abrindo = false
    private let abrir: Abrir
    private let abertos: @MainActor () -> [AppDoMac]

    init(
        abertos: @escaping @MainActor () -> [AppDoMac] = Modelo.appsDoMac,
        abrir: @escaping Abrir = Modelo.abrirNoMac
    ) {
        (self.abertos, self.abrir) = (abertos, abrir)
    }

    var pedido: String { caso.map { Self.comandos[$0] } ?? escrito.trimmingCharacters(in: .whitespacesAndNewlines) }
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
        let simulador = aberta?.simulador
        switch acao {
        case .comecar: await comecar()
        case .aceitarEnvio: simulador?.aceitarEnvio()
        case .fizOPasso: simulador?.fiz()
        case .dizerSim:
            disseSim = quadro?.passo
            simulador?.dizerSim()
        case .dizerNao:
            disseNao = quadro?.passo?.intencao
            simulador?.parar()
        case .continuar: simulador?.dizerSim()
        case .tentarDeNovo: simulador?.tentarDeNovo()
        case .parar: simulador?.parar()
        case .verRelatorio:
            relatorio = simulador?.relatorio ?? Relatorio()
            vendoRelatorio = true
        case .novoComando:
            simulador?.parar()
            (quadro, vendoRelatorio) = (nil, false)
            atualizarApps()
        }
    }

    private func comecar() async {
        guard let app, motivoParaEsperar == nil, !abrindo else { return }
        abrindo = true
        defer { abrindo = false }
        do {
            if aberta == nil || chaveAberta != chave {
                await aberta?.encerrar()
                aberta = nil
                let nova = try await abrir(chave)
                let envioLiberado = nova.simulador.envioLiberado
                nova.simulador.aoMudar = { [weak self] in self?.mostrar($0, envioLiberado: envioLiberado) }
                (aberta, chaveAberta) = (nova, chave)
            }
            (disseSim, disseNao, vendoRelatorio) = (nil, nil, false)
            aberta?.simulador.comecar(pedido, em: app)
        } catch let falta as FaltaParaSimular { quadro = Quadro(falta) } catch {
            quadro = Quadro(.falhou(motivo: emTexto(error)), app: app, envioLiberado: false)
        }
    }

    func mostrar(
        _ momento: Momento, em monitores: [Leitura.Monitor] = LeitorPorAcessibilidade.monitores(), envioLiberado: Bool
    ) {
        guard let app else { return }
        if let simulador = aberta?.simulador { (feitos, aviso) = (simulador.feitos, simulador.aviso) }
        self.monitores = monitores
        quadro = Quadro(momento, app: app, envioLiberado: envioLiberado, disseSim: disseSim, disseNao: disseNao)
    }

    /// Antes de fechar o app: para tudo e desfaz o ajuste nos outros apps.
    func encerrar() async {
        await aberta?.encerrar()
        (aberta, chave, chaveAberta) = (nil, "", "")
    }
}
