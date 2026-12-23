import AppKit
import Leitura
import Percurso

public enum FaltaParaLer: Error, Equatable, CustomStringConvertible {
    case permissao, appFechado, janela

    public var description: String {
        switch self {
        case .permissao:
            """
            Falta a permissão de Acessibilidade. Abra Ajustes do Sistema, Privacidade e Segurança, \
            Acessibilidade, e ligue o app de onde você rodou isto, como o Terminal. Depois, rode de \
            novo. Nada foi lido.
            """
        case .appFechado: "Este app não está aberto. Nada foi lido."
        case .janela: "Este app não tem uma janela aberta que eu possa ler. Nada foi lido."
        }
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

    public func janela(de app: AppDoMac) async throws -> JanelaLida {
        let lida = try await percorrer(app)
        return JanelaLida(app: lida.app, titulo: lida.titulo, itens: lida.lido.itens, monitores: Self.monitores())
    }

    /// As perguntas ao outro app podem demorar, e por isso saem da thread de quem chama. O app volta
    /// com o nome e a identidade que o macOS dá a ele.
    public func percorrer(_ app: AppDoMac) async throws -> (app: AppDoMac, titulo: String, lido: Percurso) {
        guard permitido() else { throw FaltaParaLer.permissao }
        guard let aberto = Self.aberto(app) else { throw FaltaParaLer.appFechado }
        let (pid, dele) = (aberto.processIdentifier, AppDoMac(nome: aberto.localizedName ?? app.nome, identidade: aberto.bundleIdentifier))
        let leitura = Task.detached { [teto] in
            let raiz = NoDoMac(elemento: AXUIElementCreateApplication(pid))
            AXUIElementSetMessagingTimeout(raiz.elemento, 0.5)
            let janela =
                raiz.no(kAXFocusedWindowAttribute) ?? raiz.no(kAXMainWindowAttribute) ?? raiz.nos(kAXWindowsAttribute).first
            guard let janela else { throw FaltaParaLer.janela }
            return (dele, janela.titulo, try Percurso.ler(janela, teto: teto))
        }
        return try await withTaskCancellationHandler { try await leitura.value } onCancel: { leitura.cancel() }
    }

    /// Pela identidade, se houver uma, ou pelo nome que o macOS mostra. Dois com o mesmo nome não servem.
    public static func aberto(_ app: AppDoMac) -> NSRunningApplication? {
        let abertos = NSWorkspace.shared.runningApplications.filter {
            app.identidade.map { [atual = $0.bundleIdentifier] in atual?.lowercased() == $0.lowercased() }
                ?? ($0.localizedName?.lowercased() == app.nome.lowercased())
        }
        return abertos.count == 1 ? abertos[0] : nil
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
