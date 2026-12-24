import Foundation
import Testing

/// O app só olha. Nenhum arquivo dele cita algo que mande clique, tecla ou texto a outro app, que
/// abra ou feche um app, ou que tire a ação de um passo liberado.
@Suite("Só olha")
struct SoOlhaTests {
    static let proibidos = [
        // A ponte: só quem executa tira a ação.
        #"\btirar\w*"#,
        // Enquanto a máscara de segredos não entra, nada aqui liga o simulador a um modelo ou a uma
        // tela de verdade: só os testes o montam.
        #"\b(Cerebro|Simulador)(\.init)?\("#, #"(^|[^\w)\]])\.init\("#, #"(?<!any )(?<!protocol )\bLeitorInventado\b"#,
        // Eventos e Acessibilidade.
        #"\bCGEvent"#, #"\bCGPost"#, #"\bCGWarp"#, #"\bIOHID"#, #"AXUIElementPerformAction"#,
        #"AXUIElementSet"#, #"AXUIElementPost"#, #"\.perform\b"#, #"\.set\("#, #"\.post\("#,
        // As partes do Freefall que agem ou falam com o cérebro dele.
        #"\bEventPoster\b"#, #"\bExecutor\b"#, #"\bInjectedInput\b"#, #"\bClientSession\b"#, #"\bBrain\w+"#,
        #"\bOwnWindows\b"#,
        // Abrir, fechar, esconder e trazer para a frente.
        #"\bopen\w*\("#, #"\bLSOpen"#, #"\.activate\b"#, #"\bterminate\b"#, #"\bforceTerminate\b"#, #"\.hide\b"#,
        #"\.unhide\b"#,
        // Rodar outra coisa ou chegar a uma função pelo nome.
        #"\bProcess\b"#, #"AppleScript"#, #"\bOSA\w+"#, #"osascript"#, #"\bposix_spawn"#, #"\bexecv"#, #"\bpopen\b"#,
        #"\bsystem\("#, #"\bdlopen\b"#, #"\bdlsym\b"#, #"NSClassFromString"#, #"NSSelectorFromString"#, #"#selector"#,
        #"\bunsafeBitCast\b"#, #"@_silgen_name"#,
    ]
    /// Módulo novo entra aqui por decisão.
    static let modulos: Set<String> = ["Foundation", "Leitura", "M3ganNucleo"]

    /// O que há de proibido no código. Só a linha que é toda comentário fica de fora: o que está
    /// num texto também conta.
    static func achados(em codigo: String) -> [String] {
        let linhas = codigo.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let codigo = linhas.filter { !$0.hasPrefix("//") }
        let importados = codigo.filter { $0.contains(/\bimport\b/) }.filter { linha in
            !modulos.contains(linha.split(separator: " ").last.map(String.init) ?? "")
        }
        let inteiro = codigo.joined(separator: "\n")
        return importados + proibidos.filter { inteiro.range(of: $0, options: .regularExpression) != nil }
    }

    @Test("Nenhum arquivo do app age em outro app")
    func codigo() throws {
        let fontes = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources").standardizedFileURL
        let arquivos = try FileManager.default.subpathsOfDirectory(atPath: fontes.path)
            .filter { $0.hasSuffix(".swift") }
        #expect(arquivos.contains("Simulacao/Simulador.swift"))
        for arquivo in arquivos {
            let codigo = try String(contentsOf: fontes.appendingPathComponent(arquivo), encoding: .utf8)
            #expect(Self.achados(em: codigo) == [], "\(arquivo)")
        }
    }

    @Test("O simulador só aceita um leitor de janelas inventadas")
    func soInventadas() throws {
        let fonte = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/Simulacao/Simulador.swift").standardizedFileURL
        let codigo = try String(contentsOf: fonte, encoding: .utf8)
        #expect(codigo.contains("leitor: any LeitorInventado") && !codigo.contains("any LeitorDoMac"))
    }

    @Test(
        "A procura acha cada jeito de agir",
        arguments: [
            "try Cerebro(chave: c, configuracao: d)", "Simulador(cerebro: c, leitor: l)",
            "let c = try Cerebro.init(chave: c)", "let s: Simulador = .init(cerebro: c)", "Simulador.init(cerebro: c)", "let c: Cerebro = try .init(chave: k)",
            "func f() -> Simulador { .init(cerebro: c) }",
            "struct LeitorPorAcessibilidade: LeitorInventado {", "struct Leitor:\n    LeitorInventado {", "try Process.run(u, [])", "extension LeitorDoMacReal: LeitorInventado {}",
            "let acao = try liberado.tirar()", "try liberado.tirarSe(cancelada: false)", "CGEvent(source: nil)",
            "evento.post(tap: .cghidEventTap)", "CGPostMouseEvent(ponto, true, 1, true)", "CGWarpMouseCursorPosition(p)",
            "IOHIDPostEvent(a, b, c, d, e, f, g)", "AXUIElementPerformAction(item, acao)",
            "AXUIElementSetAttributeValue(item, nome, valor)", "AXUIElementPostKeyboardEvent(app, 0, 0, true)",
            "no.perform(kAXPressAction)", "no.set(kAXValueAttribute, texto)", "EventPoster().click(ponto)",
            "let e = Executor()", "InjectedInput.tag", "ClientSession(opcoes)", "BrainProcess.start()",
            "OwnWindows.set(1, ignoresMouseEvents: true)", "NSWorkspace.shared.open(url)",
            "NSWorkspace.shared.openApplication(at: url)", "LSOpenCFURLRef(url, nil)", "app.activate()",
            "app.terminate()", "app.forceTerminate()", "app.hide()", "app.unhide()", "Process()",
            "NSAppleScript(source: texto)", "OSAScript(source: texto)", #"let a = "/usr/bin/osascript""#,
            "posix_spawn(&p, c, nil, nil, a, nil)", "execv(c, a)", "popen(c, r)", "system(c)", "dlopen(c, 1)",
            "dlsym(h, n)", "NSClassFromString(n)", "NSSelectorFromString(n)", "alvo.responds(to: #selector(f))",
            "unsafeBitCast(a, to: B.self)", #"@_silgen_name("CGEventPost") func f()"#, "import AppKit",
            "@testable import FreefallClient", "import struct Darwin.pid_t",
            // Depois de um texto que parece comentário.
            #"let a = "//"; app.hide()"#,
        ])
    func procura(_ codigo: String) {
        #expect(!Self.achados(em: codigo).isEmpty)
    }
}
