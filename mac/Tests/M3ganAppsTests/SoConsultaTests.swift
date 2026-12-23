import Foundation
import Testing

/// O alvo só consulta. Lê o código dele e acusa o que abre, ativa, muda ou registra algo.
@Suite("Só consulta")
struct SoConsultaTests {
    static let proibidas = [
        #"\.open\w*\("#, #"\bopen\w*\("#, #"launch"#, #"activat"#, #"\.(un)?hide\w*\("#,
        #"terminate"#, #"\bProcess\b"#, #"NSTask"#, #"posix_spawn"#, #"\bsystem\("#, #"\bexec\w*\("#,
        #"AppleScript"#, #"AppleEvent"#, #"\bLS[A-Z]\w+\("#, #"setDefaultApplication"#,
        #"\.(remove|move|copy|create|replace|trash|set)\w*\("#, #"\bwrite\w*\("#,
        #"\bprint\("#, #"debugPrint"#, #"\bdump\("#, #"NSLog"#, #"\bLogger\b"#, #"os_log"#,
        #"\bthrows?\b"#, #"fatalError"#, #"precondition"#, #"\bassert"#,
        // Do NSWorkspace, só as duas consultas.
        #"NSWorkspace\b(?!\.shared\.(urlForApplication\(toOpen:|frontmostApplication\?))"#,
    ]

    static func achadas(em codigo: String) -> [String] {
        proibidas.filter { codigo.range(of: $0, options: .regularExpression) != nil }
    }

    @Test("Nenhuma chamada que abre, ativa, muda ou registra")
    func codigo() throws {
        let alvo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/M3ganApps").standardizedFileURL
        let arquivos = try FileManager.default.subpathsOfDirectory(atPath: alvo.path)
            .filter { $0.hasSuffix(".swift") }
        #expect(arquivos.contains("AppsDoMac.swift"))
        for arquivo in arquivos {
            let codigo = try String(contentsOf: alvo.appendingPathComponent(arquivo), encoding: .utf8)
            #expect(Self.achadas(em: codigo) == [], "\(arquivo)")
        }
    }

    @Test(
        "A procura acusa as chamadas conhecidas",
        arguments: [
            "NSWorkspace.shared.open(url)", "NSWorkspace.shared.openApplication(at: url)",
            "let sistema = NSWorkspace.shared", "app.activate()", "app.hide()", "app.terminate()",
            "Process()", "print(nome)", "NSLog(nome)", "Logger()", "LSOpenCFURLRef(url, nil)",
            "NSWorkspace.shared.frontmostApplication?.activate()",
        ])
    func procura(_ codigo: String) {
        #expect(!Self.achadas(em: codigo).isEmpty)
    }
}
