import Foundation
import Testing

/// O app só olha. Nenhum arquivo dele cita algo que mande clique, tecla ou texto a outro app, que
/// abra ou feche um app, que use a rede, que ouça ou que capture a tela.
@Suite("Só olha")
struct SoOlhaTests {
    static let proibidos = [
        // Eventos e Acessibilidade.
        #"\bCGEvent"#, #"\bCGPost"#, #"\bCGWarp"#, #"\bIOHID"#, #"AXUIElementPerformAction"#,
        #"AXUIElementSet(?!MessagingTimeout)"#, #"AXUIElementPost"#, #"\.perform\b"#, #"\.set\("#, #"\.post\("#,
        // Rede, voz e captura de tela.
        #"\bURLSession"#, #"\bURLRequest\b"#, #"\bNW[A-Z]\w+"#, #"\bCFSocket"#, #"\bCFStream"#, #"\bsocket\("#,
        #"\bAV[A-Z]\w+"#, #"\bSF[A-Z]\w+"#, #"\bSC[A-Z]\w+"#, #"CreateImage"#, #"contentsOf: (url|URL\()"#, #""https?:"#,
        // Abrir, fechar, esconder e trazer para a frente.
        #"\bopen\w*\("#, #"\bLSOpen"#, #"\.activate\b"#, #"\bterminate\b"#, #"\bforceTerminate\b"#, #"\.hide\b"#,
        #"\.unhide\b"#,
        // Rodar outra coisa ou chegar a uma função pelo nome.
        #"\bProcess\("#, #"AppleScript"#, #"\bOSA\w+"#, #"osascript"#, #"\bposix_spawn"#, #"\bexecv"#, #"\bpopen\b"#,
        #"\bsystem\("#, #"\bkill\("#, #"\bdlopen\b"#, #"\bdlsym\b"#, #"NSClassFromString"#, #"NSSelectorFromString"#, #"#selector"#,
        #"\bunsafeBitCast\b"#, #"@_silgen_name"#,
    ]
    /// Módulo novo entra aqui por decisão.
    static let modulos: Set = ["Foundation", "AppKit", "ApplicationServices", "Leitura", "Percurso", "LeituraNoMac"]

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
        #expect(arquivos.contains("LeituraNoMac/NoDoMac.swift") && arquivos.contains("ContarJanela/main.swift"))
        for arquivo in arquivos {
            var codigo = try String(contentsOf: fontes.appendingPathComponent(arquivo), encoding: .utf8)
            // A única mudança em outro app: o ajuste que deixa a janela ser lida, num lugar só.
            if arquivo == "LeituraNoMac/AcessibilidadeDoMac.swift" {
                let ajuste = "AXUIElementSetAttributeValue(app, Self.ajuste as CFString, "
                #expect(codigo.contains(#"let ajuste = "AXManualAccessibility""#))
                #expect(codigo.components(separatedBy: ajuste).count == 2)
                codigo = codigo.replacingOccurrences(of: ajuste, with: "")
            }
            #expect(Self.achados(em: codigo) == [], "\(arquivo)")
        }
    }

    @Test(
        "A procura acha cada jeito de agir",
        arguments: [
            "CGEvent(source: nil)", "AXUIElementSetMultipleAttributeValues(a, b, c, d)",
            "evento.post(tap: .cghidEventTap)", "CGPostMouseEvent(ponto, true, 1, true)", "CGWarpMouseCursorPosition(p)",
            "IOHIDPostEvent(a, b, c, d, e, f, g)", "AXUIElementPerformAction(item, acao)",
            "AXUIElementSetAttributeValue(item, nome, valor)", "AXUIElementPostKeyboardEvent(app, 0, 0, true)",
            "no.perform(kAXPressAction)", "no.set(kAXValueAttribute, texto)", "URLSession.shared", "URLRequest(url: u)",
            "NWConnection(to: a, using: .tcp)", "CFSocketCreate()", "CFStreamCreatePairWithSocket()", "socket(2, 1, 0)",
            "AVAudioEngine()", "SFSpeechRecognizer()", "SCStream()", "CGWindowListCreateImage(a, b, c, d)",
            "CGDisplayCreateImage(d)", "try Data(contentsOf: url)", #"String(contentsOf: URL(string: s)!)"#, #"let u = "https://exemplo.com""#,
            "kill(pid, SIGKILL)", "NSWorkspace.shared.open(url)",
            "NSWorkspace.shared.openApplication(at: url)", "LSOpenCFURLRef(url, nil)", "app.activate()",
            "app.terminate()", "app.forceTerminate()", "app.hide()", "app.unhide()", "Process()",
            "NSAppleScript(source: texto)", "OSAScript(source: texto)", #"let a = "/usr/bin/osascript""#,
            "posix_spawn(&p, c, nil, nil, a, nil)", "execv(c, a)", "popen(c, r)", "system(c)", "dlopen(c, 1)",
            "dlsym(h, n)", "NSClassFromString(n)", "NSSelectorFromString(n)", "alvo.responds(to: #selector(f))",
            "unsafeBitCast(a, to: B.self)", #"@_silgen_name("CGEventPost") func f()"#, "import AVFoundation",
            "@testable import FreefallClient", "import struct Darwin.pid_t",
            // Depois de um texto que parece comentário.
            #"let a = "//"; app.hide()"#,
        ])
    func procura(_ codigo: String) {
        #expect(!Self.achados(em: codigo).isEmpty)
    }
}
