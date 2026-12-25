import ApplicationServices
import Foundation
import M3ganNucleo
import Simulacao

/// O que falta para começar, com o que fazer.
public enum FaltaParaSimular: Error, Equatable, CustomStringConvertible {
    case permissao, esc, chave, teclado, encerrada

    public var description: String {
        switch self {
        case .permissao:
            """
            Falta a permissão de Acessibilidade. Abra Ajustes do Sistema, Privacidade e Segurança, \
            Acessibilidade, e ligue o M3gan OS Simulação. Depois, tente de novo. Nada foi lido.
            """
        case .esc:
            """
            O macOS não deixou este app escutar o Esc, e sem ele você não teria como parar de outro \
            app. Feche e abra este app e tente de novo. Nada foi lido.
            """
        case .chave: "Falta a chave da API do Claude. Cole a sua para começar. Ela fica só na memória."
        case .teclado: "O macOS não descreveu o teclado em uso. Troque o teclado na barra de menus e tente de novo."
        case .encerrada: "Esta simulação já acabou. Comece outra."
        }
    }
}

/// Uma simulação pronta para receber comandos. Só existe com a permissão dada e com o Esc
/// funcionando. Ao acabar, chame `encerrar()`.
@MainActor
public final class Sessao {
    typealias Escutar = (_ parar: @escaping @MainActor () -> Void) -> EscDuasVezes?

    public let simulador: Simulador
    private let leitor: LeitorDaJanela
    private(set) var esc: EscDuasVezes?

    /// A chave fica só na memória, dentro da ponte.
    public static func abrir(chave: String, bloqueio: Bloqueio, pasta: URL) async throws -> Sessao {
        try await abrir(chave: chave, bloqueio: bloqueio, pasta: pasta, permitido: AXIsProcessTrusted())
    }

    static func abrir(
        chave: String, bloqueio: Bloqueio, pasta: URL, permitido: Bool, teclado: TecladoDoMac? = TecladoDoMac(),
        escutar: Escutar = { EscDuasVezes(parar: $0) }
    ) async throws -> Sessao {
        let chave = chave.trimmingCharacters(in: .whitespacesAndNewlines)
        guard permitido else { throw FaltaParaSimular.permissao }
        guard !chave.isEmpty else { throw FaltaParaSimular.chave }
        let modelo = "claude-haiku-5-5"
        // Nenhum limite da conferência do fim está aprovado. O da escolha foi medido.
        let configuracao = ConfiguracaoDoCerebro(
            modeloDoPlano: modelo, modeloDaEscolha: modelo, limites: [modelo: 0.9], modeloDaConferencia: modelo,
            limiteDaConferencia: nil)
        let cerebro = try await Cerebro.ligar(chave: chave, configuracao: configuracao)
        return try Sessao(cerebro, bloqueio: bloqueio, pasta: pasta, teclado: teclado, escutar: escutar)
    }

    init(
        _ cerebro: Cerebro, bloqueio: Bloqueio, pasta: URL, teclado: TecladoDoMac? = TecladoDoMac(),
        escutar: Escutar = { EscDuasVezes(parar: $0) }
    ) throws {
        guard let teclado else { throw FaltaParaSimular.teclado }
        leitor = try LeitorDaJanela(pasta: pasta, bloqueio: bloqueio)
        simulador = Simulador(
            cerebro: cerebro, leitor: leitor, teclado: TecladoDoMac() ?? teclado, bloqueio: bloqueio,
            memoriaMB: Self.memoriaMB)
        esc = escutar { [weak simulador] in simulador?.parar() }
        guard esc != nil else { throw FaltaParaSimular.esc }
    }

    /// Sem ela, ninguém escuta o Esc.
    isolated deinit { simulador.parar() }

    /// Para, deixa de escutar o Esc e desfaz o ajuste nos outros apps. Devolve se todos confirmaram.
    @discardableResult
    public func encerrar() async -> Bool {
        simulador.parar()
        esc = nil
        return await leitor.encerrar()
    }

    private static func memoriaMB() -> Int {
        var uso = rusage()
        getrusage(RUSAGE_SELF, &uso)
        return uso.ru_maxrss / 1_048_576
    }
}
