import Foundation
import Testing

/// O alvo só consulta. Todo nome que o código dele usa precisa estar na lista, e nenhum da
/// lista abre, ativa ou muda um app, nem escreve em log. Nome novo entra aqui por decisão.
@Suite("Só consulta")
struct SoConsultaTests {
    static let permitidos: Set<String> = [
        // Do próprio alvo.
        "AppsDoMac", "Endereco", "Self", "init", "url", "apps", "eApp", "comparavel", "identidade",
        "identidadeDaFrente", "preenchida", "lugares", "lugaresDoMac", "nomeMostrado", "nomes",
        // Perguntas ao macOS.
        "NSWorkspace", "shared", "urlForApplication", "frontmostApplication", "bundleIdentifier",
        "FileManager", "default", "displayName", "homeDirectoryForCurrentUser", "enumerator",
        "nextObject", "skipDescendants", "resourceValues", "isSymbolicLink", "isSymbolicLinkKey",
        "Data", "PropertyListSerialization", "propertyList",
        // Texto, lista e endereço.
        "AppKit", "Foundation", "Any", "Bool", "Sendable", "String", "URL", "URLComponents",
        "UnicodeScalarView", "append", "appendingPathComponent", "canImport", "caseInsensitive",
        "contains", "count", "dropLast", "escaping", "filter", "flatMap", "format", "generalCategory",
        "hasPrefix", "hasSuffix", "host", "isEmpty", "isWhitespace", "lastPathComponent",
        "lowercased", "map", "path", "pathExtension", "properties", "range", "regularExpression",
        "resolvingSymlinksInPath", "scheme", "trimmingCharacters", "unicodeScalars", "user",
        "whitespacesAndNewlines",
    ]

    /// Os nomes de tipo, os que vêm depois de um ponto e os que são chamados.
    static func usados(em codigo: String) throws -> Set<String> {
        // Código dentro de um texto escaparia da procura.
        if codigo.range(of: #"\\[#]*\("#, options: .regularExpression) != nil { return ["\\("] }
        var codigo = codigo
        for fora in [##"#?"[^"\n]*"#?"##, #"//[^\n]*"#] {
            codigo = codigo.replacingOccurrences(of: fora, with: " ", options: .regularExpression)
        }
        let nome = try NSRegularExpression(
            pattern: #"\b[A-Z]\w*|(?<=\.)[a-z_]\w*|\b[a-z_]\w*(?=\()|(?<=\.)`\w+`"#)
        let inteiro = NSRange(codigo.startIndex..., in: codigo)
        return Set(
            nome.matches(in: codigo, range: inteiro).map {
                String(codigo[Range($0.range, in: codigo)!])
            })
    }

    @Test("O código do alvo só usa nomes que consultam")
    func codigo() throws {
        let alvo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/M3ganApps").standardizedFileURL
        let arquivos = try FileManager.default.subpathsOfDirectory(atPath: alvo.path)
            .filter { $0.hasSuffix(".swift") }
        #expect(arquivos.contains("AppsDoMac.swift"))
        for arquivo in arquivos {
            let codigo = try String(contentsOf: alvo.appendingPathComponent(arquivo), encoding: .utf8)
            #expect(try Self.usados(em: codigo).subtracting(Self.permitidos) == [], "\(arquivo)")
        }
    }

    @Test(
        "A procura acusa o que abre, ativa, muda ou registra",
        arguments: [
            "NSWorkspace.shared.open(url)", "NSWorkspace.shared.openApplication(at: url)",
            "NSWorkspace.shared.frontmostApplication?.activate()", "app.hide()",
            "NSWorkspace.shared.frontmostApplication?.forceTerminate()", "app.terminate()",
            "apps.map(NSRunningApplication.activate)", "NSApp.yieldActivation(to: app)", "kill(1, 9)",
            "Process()", "AXUIElementPerformAction(item, acao)", "evento.post(tap: lugar)",
            "Bundle(url: app)?.load()", "LSOpenCFURLRef(url, nil)", "print(nome)", "NSLog(nome)",
            "Logger()", "fputs(nome, stderr)", "syslog(1, nome)", "OSLog.default", "throw Erro.nome",
            #""\(app.forceTerminate())""#, #"let a = "//"; app.hide()"#,
        ])
    func procura(_ codigo: String) throws {
        #expect(try !Self.usados(em: codigo).isSubset(of: Self.permitidos))
    }
}
