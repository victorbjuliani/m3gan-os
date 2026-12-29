import Foundation

@testable import M3ganRegistro

struct Quebrou: Error {}

/// Um registro na memória, com as regras do de verdade: vence no instante do prazo e, com a
/// falha ligada, não muda nada.
actor GuardaDeMentira: GuardaDoRegistro {
    var registro: Registro
    var falhaAoLer: (any Error)?
    var falhaAoMudar = false
    /// Tudo o que mudou o arquivo, na ordem.
    private(set) var feitos: [String] = []
    /// Roda uma vez, na próxima leitura, como um pedido que entra enquanto a pessoa pensa.
    private var antesDeLer: (@Sendable (inout Registro) -> Void)?
    /// Roda uma vez, entre a leitura e a ordem.
    private var antesDeMudar: (@Sendable (inout Registro) -> Void)?
    private var quebraDepois = false
    private var presa: CheckedContinuation<Void, Never>?
    private var prender = false
    private var prenderLeitura = false
    let agora: Date

    init(_ registro: Registro, agora: Date) { (self.registro, self.agora) = (registro, agora) }

    func quebra(aoLer erro: (any Error)?) { falhaAoLer = erro }
    func quebra(aoMudar: Bool) { falhaAoMudar = aoMudar }
    func naProximaLeitura(_ muda: @escaping @Sendable (inout Registro) -> Void) { antesDeLer = muda }
    func naProximaOrdem(_ muda: @escaping @Sendable (inout Registro) -> Void) { antesDeMudar = muda }
    func quebraDepoisDaOrdem() { quebraDepois = true }
    func prende() { prender = true }
    func prendeLeitura() { prenderLeitura = true }
    /// O que já está preso continua, e o que vier depois passa.
    func naoPrendeMais() { (prender, prenderLeitura) = (false, false) }
    /// Espera uma ordem ou uma leitura ficar presa. Desiste depois de um tempo, para não travar.
    nonisolated func ficaPresa() async -> Bool {
        for _ in 0..<5000 {
            if await presa != nil { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
    func solta() {
        (prender, prenderLeitura) = (false, false)
        presa?.resume()
        presa = nil
    }

    private(set) var leituras = 0

    func ler() async throws -> Registro {
        leituras += 1
        if prenderLeitura { await withCheckedContinuation { presa = $0 } }
        if let antesDeLer {
            self.antesDeLer = nil
            antesDeLer(&registro)
        }
        if let falhaAoLer { throw falhaAoLer }
        return registro
    }

    private func muda(_ nome: String, _ acao: (inout Registro) -> Void) async throws {
        if prender { await withCheckedContinuation { presa = $0 } }
        if falhaAoMudar { throw Quebrou() }
        feitos.append(nome)
        acao(&registro)
    }

    func responder(guardar: Bool) async throws {
        try await muda("responder \(guardar)") { ($0.respondeu, $0.pausado) = (true, !guardar) }
    }
    func apagar(_ id: Int64) async throws {
        try await muda("apagar \(id)") { $0.pedidos.removeAll { $0.id == id } }
    }
    /// Como a de verdade, confere o que a pessoa viu na hora de apagar.
    private func confere(_ vistos: [Int64], some: (Pedido) -> Bool) throws {
        antesDeMudar?(&registro)
        antesDeMudar = nil
        if quebraDepois { falhaAoLer = Quebrou() }
        let somem = registro.pedidos.filter(some).map(\.id)
        if vistos.sorted() != somem.sorted() { throw Mudou() }
    }
    func apagarTudo(vistos: [Int64]) async throws {
        try confere(vistos) { _ in true }
        try await muda("apagar tudo") {
            ($0.pedidos, $0.totais, $0.ilegiveis) = ([], [], [])
        }
        if falhaAoLer is Danificado { falhaAoLer = nil }
    }
    private var conserta = false
    /// A lista volta a se ler entre a leitura e a ordem.
    func consertaNaOrdem() { conserta = true }
    func apagarSemVer() async throws {
        if conserta { falhaAoLer = nil }
        antesDeMudar?(&registro)
        antesDeMudar = nil
        guard (falhaAoLer as? Danificado).map({ $0.pedidos == nil }) == true else { throw Mudou() }
        try await muda("apagar sem ver") {
            ($0.pedidos, $0.totais, $0.ilegiveis) = ([], [], [])
        }
        falhaAoLer = nil
    }
    func exportar() async throws -> String {
        if falhaAoMudar { throw Quebrou() }
        return "{}"
    }
    /// Como a de verdade, pausa na memória mesmo quando não grava.
    func pausar() async throws {
        (registro.pausado, registro.pausaSoAteFechar) = (true, true)
        try await muda("pausar") { $0.pausaSoAteFechar = false }
    }
    func voltarAGuardar() async throws { try await muda("voltar") { ($0.pausado, $0.pausaSoAteFechar) = (false, false) } }
    func mudarPrazo(dias: Int, vistos: [Int64], ilegiveis: Int) async throws {
        let limite = agora.addingTimeInterval(-86400 * Double(dias))
        try confere(vistos) { $0.quando <= limite }
        if registro.ilegiveis.filter({ $0 <= limite }).count != ilegiveis { throw Mudou() }
        try await muda("prazo \(dias)") {
            $0.prazo = dias
            $0.pedidos.removeAll { $0.quando <= limite }
            $0.ilegiveis.removeAll { $0 <= limite }
        }
    }
}

extension Registro {
    func com(ilegiveis: [Date]) -> Registro {
        var outro = self
        outro.ilegiveis = ilegiveis
        return outro
    }
}

/// Os dados inventados do protótipo, às 9h de 24 de dezembro de 2026, em São Paulo.
enum Exemplo {
    static let calendario: Calendar = {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendario
    }()

    static func data(_ ano: Int, _ mes: Int, _ dia: Int, _ hora: Int, _ minuto: Int) -> Date {
        calendario.date(
            from: DateComponents(year: ano, month: mes, day: dia, hour: hora, minute: minuto))!
    }

    static let agora = data(2026, 12, 24, 9, 0)

    static func pedido(
        _ id: Int64, _ quando: Date, _ texto: String, _ apps: [String] = ["Microsoft Outlook"],
        resultado: Pedido.Resultado = .semConfirmacao, origem: Pedido.Origem = .voz,
        corrige: Int64? = nil
    ) -> Pedido {
        Pedido(
            id: id, quando: quando, origem: origem, texto: texto, apps: apps, passos: 4,
            resultado: resultado, duracao: 56.6, custo: 7_300, leuDeFora: true, corrige: corrige)
    }

    static let pedidos = [
        pedido(12, data(2026, 12, 24, 8, 41), "responder o e-mail da Marina Duarte"),
        pedido(
            11, data(2026, 12, 24, 8, 20), "entrar no portal com a senha [oculto]", ["Safari"],
            resultado: .recusado, origem: .texto),
        pedido(
            9, data(2026, 12, 23, 17, 55), "não, é a planilha de novembro", ["Microsoft Excel"],
            corrige: 8),
        pedido(
            8, data(2026, 12, 23, 17, 53), "somar a coluna de despesas", ["Microsoft Excel"],
            resultado: .parado),
        pedido(
            6, data(2026, 12, 23, 9, 30), "criar um slide", ["Microsoft PowerPoint"],
            resultado: .travou, origem: .outroPrograma),
        pedido(5, data(2026, 11, 18, 15, 18), "resumir os e-mails novos"),
        pedido(4, data(2026, 10, 20, 10, 2), "escrever um parágrafo", ["Microsoft Word"]),
    ]

    static let totais = [
        Total(mes: "2026-08", pedidos: 26, passos: 73, duracao: 660, custo: 140_000, semCusto: 0),
        Total(mes: "2026-09", pedidos: 30, passos: 100, duracao: 1000, custo: 210_000, semCusto: 0),
        Total(mes: "2026-09", pedidos: 11, passos: 18, duracao: 80, custo: nil, semCusto: 11),
    ]

    static func registro(
        _ pedidos: [Pedido] = pedidos, totais: [Total] = totais, pausado: Bool = false,
        respondeu: Bool = true, falhas: Int = 0
    ) -> Registro {
        Registro(
            pedidos: pedidos, totais: totais, pausado: pausado, prazo: 90, respondeu: respondeu,
            falhas: falhas)
    }

    /// A janela já aberta sobre um registro de mentira.
    @MainActor
    static func janela(_ registro: Registro = registro()) async -> (
        JanelaDoRegistro, GuardaDeMentira
    ) {
        let guarda = GuardaDeMentira(registro, agora: agora)
        let janela = JanelaDoRegistro(guarda: guarda, calendario: calendario) { agora }
        await janela.atualiza()
        return (janela, guarda)
    }
}
