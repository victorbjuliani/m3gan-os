import Foundation
import M3ganNucleo
import M3ganRegistro

#if canImport(AppKit)
    import AppKit
#endif

/// O registro neste Mac: a janela lê e manda por aqui, e quem recebe um pedido da pessoa o anota aqui.
/// Sem conseguir abrir o arquivo, a assistente funciona do mesmo jeito, e nada é guardado.
///
/// Fique com um só no app inteiro. O arquivo não abre duas vezes.
@MainActor
public final class RegistroNoDisco: GuardaDoRegistro {
    private let pasta: String
    private let nomeDoApp: @Sendable (String) -> String?
    private var aberto: SoltaFora<Ponte.Registro>?
    private var abrindo: Task<SoltaFora<Ponte.Registro>, any Error>?
    private var saida: Task<Void, Never>?
    /// Como a saída grava o que falta, e até quando espera. Só os testes mudam.
    var grava: @Sendable (Ponte.Registro) async throws -> Void = { try await $0.esvaziar() }
    var limite = Duration.seconds(5)
    /// Quando a leitura falha, a janela diz que nada é guardado até ela dar certo.
    private var ilegivel = false

    /// `pasta` é a pasta de dados do app e já existe. `nomeDoApp` diz como o Mac chama o app com este
    /// identificador, ou `nil` se ele não estiver instalado.
    public init(
        pasta: String, nomeDoApp: @escaping @Sendable (String) -> String? = RegistroNoDisco.nome
    ) {
        (self.pasta, self.nomeDoApp) = (pasta, nomeDoApp)
    }

    /// Chame quando o app abre, para os pedidos já serem anotados sem ninguém abrir a janela.
    public func inicia() async { _ = try? await abre() }

    /// Chame na hora em que a pessoa faz o pedido, e passe o que voltar à tarefa ou ao comando. Não
    /// espera o disco: se o arquivo não estiver aberto, volta `nil`, e o pedido segue sem registro.
    public func anota(_ meio: Meio, quando: Date = Date()) -> Anotacao? {
        ilegivel ? nil : try? aberto?.usa { try $0.anotar(meio: meio, quando: quando) }
    }

    /// Chame antes de o app sair, depois de cancelar as tarefas. O registro já fecha aqui, e a tarefa
    /// que volta acaba quando o que falta está gravado, ou depois de `limite`, para o app sempre
    /// conseguir sair. Quem chamar de novo espera a mesma gravação. Ela não passa pela thread da tela,
    /// que pode estar esperando por ela.
    public func fecha() -> Task<Void, Never> {
        if let saida { return saida }
        // Um arquivo que ainda abre não tem pedido nenhum para gravar.
        let (ultimo, grava, limite) = (aberto, grava, limite)
        aberto = nil
        let saida = Task.detached {
            let (fins, fim) = AsyncStream.makeStream(of: Void.self)
            Task.detached {
                try? await ultimo?.faz(grava)
                fim.yield()
            }
            let relogio = Task {
                try? await Task.sleep(for: limite)
                fim.yield()
            }
            for await _ in fins { break }
            relogio.cancel()
        }
        self.saida = saida
        return saida
    }

    /// Só uma abertura por vez. A que falha é tentada de novo na próxima vez. `recomecando` apaga o
    /// arquivo danificado que não abre.
    @discardableResult
    private func abre(recomecando: Bool = false) async throws -> SoltaFora<Ponte.Registro> {
        if saida != nil { throw ErroRegistro.SemAcesso }
        if let aberto { return aberto }
        let pasta = pasta
        let abertura =
            abrindo
            ?? Task.detached {
                SoltaFora(
                    recomecando
                        ? try await Ponte.Registro.recomecar(pasta: pasta)
                        : try await Ponte.Registro.abrir(pasta: pasta))
            }
        abrindo = abertura
        defer { if abrindo == abertura { abrindo = nil } }
        let novo = try await traduz { try await abertura.value }
        if saida == nil { aberto = novo }
        return novo
    }

    /// Os erros que a janela distingue.
    private func traduz<T: Sendable>(_ ordem: () async throws -> T) async throws -> T {
        do { return try await ordem() } catch ErroRegistro.VersaoMaisNova {
            throw VersaoMaisNova()
        } catch ErroRegistro.Danificado {
            // Nada se lê, nem a resposta da pessoa, que será pedida de novo.
            throw Danificado(
                pedidos: nil, temTotais: true, pausado: false, respondeu: false, prazo: nil)
        } catch ErroRegistro.Mudou {
            throw Mudou()
        }
    }

    public func ler() async throws -> M3ganRegistro.Registro {
        let registro = try await abre()
        let lido: Leitura
        do { lido = try await registro.faz { try await $0.ler() } } catch {
            ilegivel = true
            let estrago = try? await registro.faz { try await $0.estrago() }
            if let estrago { throw Danificado(estrago) }
            throw error
        }
        ilegivel = false
        // Procurar um app instalado pode demorar, e muitos pedidos são do mesmo.
        let nomeDoApp = nomeDoApp
        let ids = Set(lido.interacoes.flatMap(\.dados.apps))
        let nomes = await Task.detached {
            Dictionary(uniqueKeysWithValues: ids.map { ($0, nomeDoApp($0) ?? $0) })
        }.value
        return M3ganRegistro.Registro(lido, nomes: nomes)
    }

    public func responder(guardar: Bool) async throws {
        try await abre().faz { try await $0.responder(guardar: guardar) }
    }
    public func apagar(_ id: Int64) async throws {
        try await abre().faz { _ = try await $0.apagar(id: id) }
    }
    public func apagarTudo(vistos: [Int64]) async throws {
        try await traduz { try await abre().faz { try await $0.apagarTudo(vistos: vistos) } }
    }
    public func exportar() async throws -> String { try await abre().faz { try await $0.exportar() } }
    public func pausar() async throws { try await abre().faz { try await $0.pausar() } }
    public func voltarAGuardar() async throws {
        try await abre().faz { try await $0.voltarAGuardar() }
    }
    public func apagarSemVer() async throws {
        do { try await abre() } catch is Danificado {
            try await abre(recomecando: true)
            return
        }
        try await traduz { try await abre().faz { try await $0.apagarSemVer() } }
    }
    public func mudarPrazo(dias: Int, vistos: [Int64], ilegiveis: Int) async throws {
        guard let dias = UInt16(exactly: dias) else { throw ErroRegistro.Falhou }
        try await traduz {
            try await abre().faz {
                try await $0.mudarPrazo(
                    dias: dias, vistos: vistos, ilegiveis: UInt32(clamping: ilegiveis))
            }
        }
    }

    /// Como o Finder mostra o app.
    public nonisolated static func nome(_ identificador: String) -> String? {
        #if canImport(AppKit)
            guard
                let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identificador)
            else { return nil }
            let nome = FileManager.default.displayName(atPath: app.path)
            return nome.hasSuffix(".app") ? String(nome.dropLast(4)) : nome
        #else
            return nil
        #endif
    }

    /// A pasta de dados do app, criada só para o usuário do Mac.
    public nonisolated static func pastaDoApp() throws -> String {
        let dados = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let pasta = dados.appendingPathComponent("M3gan OS", isDirectory: true)
        try FileManager.default.createDirectory(
            at: pasta, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return pasta.path
    }
}

/// Guarda o registro e o solta fora da thread da tela, porque soltar o último espera o disco. O que
/// se `faz` corre fora dela. Uma `Anotacao` também segura o registro, por conta própria.
final class SoltaFora<Coisa: AnyObject & Sendable>: Sendable {
    private let coisa: Unmanaged<Coisa>

    init(_ coisa: Coisa) { self.coisa = .passRetained(coisa) }
    deinit {
        Task.detached { [coisa] in coisa.release() }
    }

    func usa<T>(_ ordem: (Coisa) throws -> T) rethrows -> T { try ordem(coisa.takeUnretainedValue()) }
    func faz<T: Sendable>(_ ordem: @Sendable (Coisa) async throws -> T) async rethrows -> T {
        try await ordem(coisa.takeUnretainedValue())
    }
}

extension M3ganRegistro.Registro {
    init(_ lido: Leitura, nomes: [String: String]) {
        self.init(
            pedidos: lido.interacoes.map { Pedido($0, nomes: nomes) },
            totais: lido.totais.map(M3ganRegistro.Total.init),
            pausado: lido.ajustes.pausado, pausaSoAteFechar: lido.ajustes.pausaSoAteFechar,
            prazo: Int(lido.ajustes.prazoEmDias), respondeu: lido.ajustes.respondeu,
            falhas: Int(clamping: lido.falhas), ilegiveis: lido.ilegiveis)
    }
}

extension Pedido {
    fileprivate init(_ um: Interacao, nomes: [String: String]) {
        self.init(
            id: um.id, quando: um.dados.quando, origem: Origem(um.origem), texto: um.pedido,
            apps: um.dados.apps.map { nomes[$0] ?? $0 }, passos: Int(um.dados.passos),
            resultado: Resultado(um.dados.resultado), duracao: um.dados.duracao,
            custo: um.dados.custoEmMicrodolares.map(Int.init), leuDeFora: um.dados.leuDeFora,
            corrige: um.corrige, nota: um.avaliacao.map { $0 == .boa ? .boa : .ruim },
            trabalho: um.trabalho)
    }
}

extension Pedido.Origem {
    fileprivate init(_ origem: Ponte.Origem) {
        self =
            switch origem {
            case .voz: .voz
            case .texto: .texto
            case .outroPrograma: .outroPrograma
            }
    }
}

extension Pedido.Resultado {
    fileprivate init(_ resultado: Ponte.Resultado) {
        self =
            switch resultado {
            case .concluido: .concluido
            case .semConfirmacao: .semConfirmacao
            case .parado: .parado
            case .recusado: .recusado
            case .travou: .travou
            }
    }
}

extension Danificado {
    init(_ um: Estrago) {
        self.init(
            pedidos: um.ids, temTotais: um.temTotais, pausado: um.pausado,
            respondeu: um.respondeu, prazo: um.prazoEmDias.map(Int.init))
    }
}

extension M3ganRegistro.Total {
    fileprivate init(_ um: Ponte.Total) {
        self.init(
            mes: um.mes, pedidos: Int(um.quantidade), passos: Int(um.passos),
            duracao: TimeInterval(um.duracaoEmMs) / 1000, custo: um.custoEmMicrodolares.map(Int.init),
            semCusto: um.semCusto.map(Int.init))
    }
}
