import Foundation
import Testing

/// O app só olha. Nenhum arquivo dele cita algo que mande clique, tecla ou texto a outro app, que
/// abra ou feche um app, ou que tire a ação de um passo liberado.
@Suite("Só olha")
struct SoOlhaTests {
    static let proibidos = [
        // A ponte: só quem executa tira a ação.
        #"\btirar\w*"#,
        // Eventos e Acessibilidade.
        #"\bCGEvent"#, #"\bCGPost"#, #"\bCGWarp"#, #"\bIOHID"#, #"AXUIElementPerformAction"#,
        #"AXUIElementSet"#, #"AXUIElementPost"#, #"\.perform\b"#, #"\.set\("#, #"\.post\("#,
        #"\bAESend"#, #"\bsendEvent\b"#, #"\bNSPerformService\b"#, #"\bNSPasteboard\b"#,
        // O teclado da pessoa, e o ajuste de outro app sem a anotação que o desfaz.
        #"\bTIS(Select|Set|Enable|Disable|Register)"#, #"\bmudar\b"#,
        // Rede, voz e captura de tela.
        #"\bURLSession"#, #"\bURLRequest\b"#, #"\bNW[A-Z]\w+"#, #"\bCFSocket"#, #"\bCFStream"#, #"\bsocket\("#,
        #"\bAV[A-Z]\w+"#, #"\bSF[A-Z]\w+"#, #"\bSC[A-Z]\w+"#, #"CreateImage"#, #"contentsOf: (url|URL\()"#, #""https?:"#,
        // As partes do Freefall que agem ou falam com o cérebro dele.
        #"\bEventPoster\b"#, #"\bExecutor\b"#, #"\bInjectedInput\b"#, #"\bClientSession\b"#, #"\bBrain\w+"#,
        #"\bOwnWindows\b"#,
        // Abrir, fechar, esconder e trazer para a frente.
        #"\bopen\w*\("#, #"\bLSOpen"#, #"\.activate\b"#, #"\bterminate\b"#, #"\bforceTerminate\b"#, #"\.hide\b"#,
        #"\.unhide\b"#, #"\bhideOther"#, #"\blaunch[A-Z]\w*\("#, #"\bselectFile\b"#, #"\bactivateFileViewer"#,
        // Rodar outra coisa ou chegar a uma função pelo nome.
        #"\bProcess\b"#, #"AppleScript"#, #"\bOSA\w+"#, #"osascript"#, #"\bposix_spawn"#, #"\bexecv"#, #"\bpopen\b"#,
        #"\bsystem\("#, #"\bkill\w*\("#, #"\bdlopen\b"#, #"\bdlsym\b"#, #"NSClassFromString"#, #"NSSelectorFromString"#, #"#selector"#,
        #"\bunsafeBitCast\b"#, #"@_silgen_name"#,
    ]
    /// Módulo novo entra aqui por decisão.
    static let modulos: Set<String> = ["Foundation", "Leitura", "M3ganNucleo"]
    /// Os que só a parte do Mac usa.
    static let doMac: Set<String> = [
        "AppKit", "ApplicationServices", "Carbon", "LeituraNoMac", "M3ganApps", "Percurso", "Simulacao",
    ]

    /// Os que só a janela usa, além dos do Mac.
    static let daJanela: Set<String> = ["Observation", "SimulacaoNoMac", "SwiftUI"]

    /// O que há de proibido no código. Só a linha que é toda comentário fica de fora: o que está
    /// num texto também conta.
    static func achados(em codigo: String, com outros: Set<String> = []) -> [String] {
        let modulos = modulos.union(outros)
        let linhas = codigo.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let codigo = linhas.filter { !$0.hasPrefix("//") }
        let importados = codigo.filter { $0.contains(/\bimport\b/) }.filter { linha in
            !modulos.contains(linha.split(separator: " ").last.map(String.init) ?? "")
        }
        // Um texto da tela, e não o método que mexe no ajuste do outro app.
        let inteiro = codigo.joined(separator: "\n").replacingOccurrences(of: "a tela não para de mudar. Espere", with: "")
        return importados + proibidos.filter { inteiro.range(of: $0, options: .regularExpression) != nil }
    }

    @Test("Nenhum arquivo do app age em outro app")
    func codigo() throws {
        let fontes = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources").standardizedFileURL
        let arquivos = try FileManager.default.subpathsOfDirectory(atPath: fontes.path)
            .filter { $0.hasSuffix(".swift") }
        #expect(arquivos.contains("Simulacao/Simulador.swift") && arquivos.contains("SimulacaoNoMac/Sessao.swift"))
        #expect(arquivos.contains("JanelaDaSimulacao/Modelo.swift"))
        for arquivo in arquivos {
            let codigo = try String(contentsOf: fontes.appendingPathComponent(arquivo), encoding: .utf8)
            let outros: Set<String> =
                switch arquivo.split(separator: "/").first {
                case "SimulacaoNoMac": Self.doMac
                case "JanelaDaSimulacao": Self.doMac.union(Self.daJanela)
                default: []
                }
            #expect(Self.achados(em: codigo, com: outros) == [], "\(arquivo)")
            // Só a #126 tira a trava do envio.
            #expect(codigo.range(of: #"envioLiberado\w*(: Bool)? *[:=] *true"#, options: .regularExpression) == nil, "\(arquivo)")
        }
    }

    @Test(
        "A procura acha cada jeito de agir",
        arguments: [
            "try Process.run(u, [])",
            "NSWorkspace.shared.launchApplication(citado)", "kill(1, SIGTERM)", "killpg(1, SIGTERM)", "TISSelectInputSource(fonte)",
            "TISEnableInputSource(fonte)", "AcessibilidadeDoMac().mudar(pid, ligada: true)", "mudar (pid, ligada: true)", "NSWorkspace.shared.hideOtherApplications()",
            "AESendMessage(&a, nil, b, c)", "NSApp.sendEvent(evento)", #"NSPerformService("Buscar", nil)"#, "NSPasteboard.general",
            "NSWorkspace.shared.selectFile(a, inFileViewerRootedAtPath: b)", "NSWorkspace.shared.activateFileViewerSelecting([url])",
            "URLSession.shared", "URLRequest(url: u)", "NWConnection(to: a, using: .tcp)", "CFSocketCreate()", "CFStreamCreatePairWithSocket()",
            "socket(2, 1, 0)", "AVAudioEngine()", "SFSpeechRecognizer()", "SCStream()", "CGWindowListCreateImage(a, b, c, d)",
            "try Data(contentsOf: url)", #"let u = "https://exemplo.com""#,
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
        #expect(!Self.achados(em: codigo, com: codigo == "import AppKit" ? [] : Self.doMac.union(Self.daJanela)).isEmpty)
    }
}
