import AppKit
import Leitura
import Percurso

public enum FaltaParaLer: Error, Equatable, CustomStringConvertible {
    case permissao, appFechado, doisAbertos, semResposta, janela

    public var description: String {
        switch self {
        case .permissao:
            "Falta a permissão de Acessibilidade. Nos Ajustes do Sistema, em Privacidade e Segurança, Acessibilidade, "
                + "\(Self.quemLigar(Bundle.main.bundleURL)) Depois, rode de novo. Nada foi lido."
        case .appFechado: "Este app não está aberto. Nada foi lido."
        case .doisAbertos: "Há mais de um app aberto com este nome. Feche um deles. Nada foi lido."
        case .semResposta: "O app não respondeu. Veja se ele está travado e tente de novo. Nada foi lido."
        case .janela: "Este app não tem uma janela aberta que eu possa ler. Nada foi lido."
        }
    }

    /// Um app pede a permissão para si. Um programa solto usa a do app que o abriu.
    static func quemLigar(_ programa: URL) -> String {
        guard programa.pathExtension == "app" else { return "ligue o app de onde você rodou isto, como o Terminal." }
        return "ligue só o \(programa.deletingPathExtension().lastPathComponent)."
    }
}

/// Um app achado uma vez. Quem faz várias leituras guarda este: a lista de apps do macOS às vezes vem
/// atrasada ou vazia, e o processo não muda. Se o app fechar, a leitura diz que ele não respondeu.
public struct AppAberto: Sendable {
    public let pid: Int32
    public let app: AppDoMac
    /// Onde o app está instalado. `nil` se o macOS não disse.
    public let pasta: URL?

    /// Pela primeira das `formas` que achar algum. Insiste por 1 segundo.
    public static func achar(
        _ formas: AppDoMac..., em lista: (AppDoMac) -> [NSRunningApplication] = LeitorPorAcessibilidade.abertos
    ) async throws -> Self {
        for _ in 0..<5 {
            if let abertos = formas.map(lista).first(where: { !$0.isEmpty }) {
                guard abertos.count == 1 else { throw FaltaParaLer.doisAbertos }
                let app = AppDoMac(nome: abertos[0].localizedName ?? "", identidade: abertos[0].bundleIdentifier)
                return Self(pid: abertos[0].processIdentifier, app: app, pasta: abertos[0].bundleURL)
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw FaltaParaLer.appFechado
    }
}

/// Lê a janela da frente de um app pela API de Acessibilidade da Apple. Não captura a tela.
public struct LeitorPorAcessibilidade: LeitorDoMac {
    private let teto: Teto
    private let permitido: @Sendable () -> Bool

    public init(teto: Teto = Teto()) { self.init(teto: teto) { AXIsProcessTrusted() } }
    init(teto: Teto = Teto(), permitido: @escaping @Sendable () -> Bool) {
        (self.teto, self.permitido) = (teto, permitido)
    }

    public func janela(de app: AppDoMac) async throws -> JanelaLida { try await janela(de: AppAberto.achar(app)) }

    public func janela(de aberto: AppAberto) async throws -> JanelaLida {
        let (titulo, lido) = try await percorrer(aberto)
        return JanelaLida(
            app: aberto.app, titulo: titulo, itens: lido.itens, monitores: Self.monitores(),
            incompleta: lido.incompleto)
    }

    /// As perguntas ao outro app podem demorar, e por isso saem da thread de quem chama.
    public func percorrer(_ aberto: AppAberto) async throws -> (titulo: String, lido: Percurso) {
        guard permitido() else { throw FaltaParaLer.permissao }
        let leitura = Task.detached { [teto] in
            let raiz = NoDoMac(elemento: AXUIElementCreateApplication(aberto.pid))
            NoDoMac.prazoCurto()
            do {
                // Esta pergunta faz o Chrome mostrar a página.
                _ = try raiz.papel
                try Task.checkCancellation()
                let daFrente = try raiz.no(kAXFocusedWindowAttribute) ?? raiz.no(kAXMainWindowAttribute)
                try Task.checkCancellation()
                guard let janela = try daFrente ?? raiz.nos(kAXWindowsAttribute).first else { throw FaltaParaLer.janela }
                return (try janela.titulo, try Percurso.ler(janela, teto: teto))
            } catch is SemResposta { throw FaltaParaLer.semResposta }
        }
        return try await withTaskCancellationHandler { try await leitura.value } onCancel: { leitura.cancel() }
    }

    /// Pela identidade, se houver uma, ou pelo nome que o macOS mostra.
    public static func abertos(_ app: AppDoMac) -> [NSRunningApplication] {
        if let identidade = app.identidade { return NSRunningApplication.runningApplications(withBundleIdentifier: identidade) }
        return NSWorkspace.shared.runningApplications.filter { $0.localizedName?.lowercased() == app.nome.lowercased() }
    }

    public static func monitores() -> [Monitor] {
        var quantos: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &quantos)
        var numeros = [CGDirectDisplayID](repeating: 0, count: Int(quantos))
        CGGetActiveDisplayList(quantos, &numeros, &quantos)
        return numeros.map { numero in
            let lugar = CGDisplayBounds(numero)
            return Monitor(
                nome: CGDisplayIsMain(numero) != 0 ? "principal" : "monitor \(numero)",
                lugar: Retangulo(x: lugar.minX, y: lugar.minY, largura: lugar.width, altura: lugar.height))
        }
    }
}
