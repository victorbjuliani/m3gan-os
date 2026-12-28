import Foundation
import Leitura
import M3ganNucleo

@testable import Simulacao

let correio = AppDoMac(nome: "Correio", identidade: "com.exemplo.correio")
let agenda = AppDoMac(nome: "Agenda", identidade: "com.exemplo.agenda")
let principal = Monitor(nome: "Tela do Mac", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900))

func botao(_ nome: String, detalhe: String? = nil, em lugar: Retangulo? = nil) -> ItemLido {
    .controle("botão", nome, detalhe: detalhe, lugar: lugar)
}

func decisao(_ intencao: String, _ acao: String) -> String {
    #"{"intencao": "\#(intencao)", "acao": \#(acao)}"#
}

let abrirMensagem = decisao("abrir a mensagem", #"{"clicar": 1}"#)
let arquivar = decisao("arquivar", #"{"clicar": 2}"#)
let enviar = decisao("enviar", #"{"clicar": 1}"#)
let abrirAgenda = decisao("ver os compromissos", #"{"abrir": "Agenda"}"#)
let fim = #"{"fim": "pronto"}"#

/// Um Mac de mentira. Conta cada leitura e guarda de quem foi.
actor MacDeMentira: LeitorDaSimulacao {
    private var itens: [ItemLido]
    /// O que as próximas leituras mostram, antes de voltar a `itens`.
    private var antes: [[ItemLido]] = []
    private var preso = false
    /// Uma leitura do macOS termina mesmo depois de cancelada.
    private var surdo = false
    private var perguntaPresa = false
    private var falha: (any Error)?
    private var incompleta = false
    private var solturaPresa = false
    private(set) var solturas = 0
    private var naFrente: AppDoMac?
    private(set) var lidos: [AppDoMac] = []
    private(set) var perguntados: [String] = []
    private let apps: [String: AppDoMac]

    init(_ itens: [ItemLido], apps: [String: AppDoMac] = [:]) {
        self.itens = itens
        self.apps = apps
    }

    struct SemJanela: Error, CustomStringConvertible {
        var description: String { "Não achei a janela do app." }
    }

    func mostrar(_ itens: [ItemLido]) { self.itens = itens }
    func mostrar(antes: [[ItemLido]]) { self.antes = antes }
    func prender(_ sim: Bool, surdo: Bool = false) { (preso, self.surdo) = (sim, surdo) }
    func prenderPergunta(_ sim: Bool) { perguntaPresa = sim }
    func falhar(_ sim: Bool, com erro: any Error = SemJanela()) { falha = sim ? erro : nil }
    func incompletar(_ sim: Bool) { incompleta = sim }
    func prenderSoltura(_ sim: Bool) { solturaPresa = sim }
    func trocarAFrente(_ app: AppDoMac) { naFrente = app }

    func janela(de app: AppDoMac) async throws -> JanelaLida {
        lidos.append(app)
        while preso {
            if surdo { await Task.yield() } else { try await Task.sleep(for: .milliseconds(1)) }
        }
        if let falha { throw falha }
        let agora = antes.isEmpty ? itens : antes.removeFirst()
        return JanelaLida(
            app: naFrente ?? app, titulo: "Entrada", itens: agora, monitores: [principal],
            incompleta: incompleta)
    }

    func quemAbre(_ citado: String) async -> (app: AppDoMac, nomes: [String])? {
        perguntados.append(citado)
        while perguntaPresa { await Task.yield() }
        return apps[citado].map { ($0, [$0.nome]) }
    }

    func soltar() async -> Bool {
        solturas += 1
        while solturaPresa { await Task.yield() }
        return true
    }
}

/// Um teclado em que "[" sai com Option e "=", com Shift. Não tem "ß".
struct TecladoDeMentira: Teclado {
    let nome = "Inventado"

    func combinacao(para caractere: String) -> Combinacao? {
        switch caractere {
        case "[": Combinacao(tecla: "5", option: true)
        case "=": Combinacao(tecla: "0", shift: true)
        case "ß": nil
        default: Combinacao(tecla: caractere.uppercased())
        }
    }
}

extension ConfiguracaoDoCerebro {
    static func deTeste(limite: Double? = nil) -> Self {
        let modelo = "claude-haiku-5-5"
        return Self(
            modeloDaDecisao: modelo, modeloDaConferencia: modelo, limiteDaConferencia: limite)
    }
}

extension Previa {
    static func deTeste(janela: String = "Entrada") -> Self {
        Previa(pedido: "cuida da mensagem", app: "Outlook", janela: janela, elementos: [], texto: "Oi", aviso: nil)
    }
}

@MainActor
struct Cena {
    /// Se a próxima prévia é aceita sem o teste pedir.
    final class Aceite { var sozinho = false }

    private let aceite = Aceite()
    let mac: MacDeMentira
    let provedor: ProvedorDeProva
    let simulador: Simulador

    init(
        _ decisoes: [String], _ itens: [ItemLido], preparo: Preparo = .responder, bloqueio: Bloqueio = Bloqueio(),
        envioLiberado: Bool = true, apps: [String: AppDoMac] = [:], limite: Double? = nil
    ) throws {
        mac = MacDeMentira(itens, apps: apps)
        provedor = try ProvedorDeProva(preparo: preparo, decisoes: decisoes)
        let cerebro = try provedor.cerebro(configuracao: .deTeste(limite: limite))
        simulador = Simulador(
            cerebro: cerebro, leitor: mac, teclado: TecladoDeMentira(), bloqueio: bloqueio, envioLiberado: envioLiberado,
            intervalo: .milliseconds(20), memoriaMB: { 42 })
    }

    /// Começa, e `parada()` aceita a primeira prévia.
    func comecar(_ comando: String = "cuida da mensagem", em app: AppDoMac = correio) {
        aceite.sozinho = true
        simulador.comecar(comando, em: app)
    }

    /// Espera a vez da pessoa ou o fim, por até 10 segundos.
    func parada() async throws -> Momento {
        for _ in 0..<2000 {
            switch simulador.estado {
            case .pensando, .esperandoOApp, .lendo, .enviou: try await Task.sleep(for: .milliseconds(5))
            case .previa where aceite.sozinho:
                aceite.sozinho = false
                simulador.aceitarEnvio()
            default: return simulador.estado
            }
        }
        return simulador.estado
    }

    /// Espera a prévia.
    func previa() async throws -> PreviaDoEnvio {
        aceite.sozinho = false
        guard case .previa(let vista) = try await parada() else { throw Inesperado(simulador.estado) }
        return vista
    }

    /// Espera a prévia e diz que sim, sem esperar o que vem depois.
    func aceitar() async throws {
        _ = try await previa()
        simulador.aceitarEnvio()
    }

    /// A pessoa faz o passo, a janela muda, e o simulador segue.
    func fazer(_ itens: [ItemLido]) async throws -> Momento {
        await mac.mostrar(itens)
        simulador.fiz()
        return try await parada()
    }
}
