import Foundation
import Testing

/// O app abre sem pedir permissão e a janela não age em outro app. Os alvos das janelas e do
/// registro só importam os módulos da lista e não usam o que o AppKit traz junto e que pede
/// Acessibilidade, Gravação de Tela ou microfone, lê o teclado ou envia clique e tecla. Módulo novo
/// entra na lista por decisão. A procura é um alarme: a prova de que o macOS não pede nada é abrir
/// o app num Mac.
@Suite("Sem pedido de permissão")
struct SemPermissaoTests {
    static let modulos: Set<String> = [
        "AppKit", "M3ganNucleo", "M3ganPresenca", "M3ganRegistro", "M3ganRegistroNoDisco",
        "M3ganVisual", "Metal",
    ]

    /// Os alvos que a procura lê, com o que cada um importa além da lista.
    static let alvos: [(nome: String, importa: Set<String>)] = [
        ("M3gan", []), ("M3ganVisual", []), ("M3ganRegistro", ["Foundation"]),
        ("M3ganRegistroNoDisco", ["Foundation"]), ("M3ganNucleo", ["Foundation", "Ponte"]),
    ]

    /// Nomes que não entram, nem em comentário.
    static let proibidos =
        #"\b(AX[A-Z]\w*|CGEventTap\w*|tapCreate|CGEventPost\w*|post\(tap|postToPid|CGWindowList\w*"#
        + #"|CGDisplayStream\w*|CGDisplayCreateImage\w*|CG(Request|Preflight)\w+Access"#
        + #"|addGlobalMonitorForEvents|IOHID\w*|NSSpeechRecognizer|Audio(Queue|Unit|Object|Device)\w*)"#

    /// O que o código tem e não podia: módulo fora da lista e nome proibido.
    static func achados(em codigo: String, importa: Set<String> = []) throws -> Set<String> {
        let inteiro = NSRange(codigo.startIndex..., in: codigo)
        let texto = { (achado: NSTextCheckingResult, grupo: Int) in
            String(codigo[Range(achado.range(at: grupo), in: codigo)!])
        }
        let importado = try NSRegularExpression(
            pattern: #"^[ \t]*(?:@?\w+[ \t]+)*import[ \t]+(?:\w+[ \t]+)?(\w+)"#,
            options: .anchorsMatchLines)
        let nome = try NSRegularExpression(pattern: proibidos)
        return Set(importado.matches(in: codigo, range: inteiro).map { texto($0, 1) })
            .subtracting(modulos.union(importa))
            .union(nome.matches(in: codigo, range: inteiro).map { texto($0, 0) })
    }

    @Test("O código das janelas e do executável não pede permissão nem age em outro app")
    func codigo() throws {
        let fontes = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources").standardizedFileURL
        for (alvo, importa) in Self.alvos {
            let pasta = fontes.appendingPathComponent(alvo)
            let arquivos = try FileManager.default.subpathsOfDirectory(atPath: pasta.path)
                .filter { $0.hasSuffix(".swift") }
            #expect(!arquivos.isEmpty, "\(alvo)")
            for arquivo in arquivos {
                let codigo = try String(
                    contentsOf: pasta.appendingPathComponent(arquivo), encoding: .utf8)
                #expect(
                    try Self.achados(em: codigo, importa: importa) == [], "\(alvo)/\(arquivo)")
            }
        }
    }

    @Test("A procura deixa passar o que só abre janela e lê o lugar do ponteiro")
    func permitido() throws {
        let codigo = """
            #if canImport(AppKit)
                import AppKit
                @testable import M3ganVisual
                let janela = NSPanel()
                let lugar = NSEvent.mouseLocation
                let marca = evento.getIntegerValueField(.eventSourceUserData)
            #endif
            """
        #expect(try Self.achados(em: codigo) == [])
    }

    @Test(
        "A procura acusa o que pede permissão, lê o teclado ou age em outro app",
        arguments: [
            "import AVFoundation", "import ScreenCaptureKit", "    import Speech",
            "@preconcurrency import AVFAudio", "import class CoreAudio.AudioDevice",
            "AXIsProcessTrustedWithOptions(opcoes)", "let item = AXUIElementCreateSystemWide()",
            "CGEvent.tapCreate(tap: lugar, place: ordem, options: tipo)",
            "CGWindowListCreateImage(tudo, opcoes, 0, [])", "CGDisplayCreateImage(monitor)",
            "CGDisplayStream(display: monitor)", "CGRequestScreenCaptureAccess()",
            "CGPreflightListenEventAccess()", "CGRequestPostEventAccess()",
            "NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in }",
            "evento.post(tap: .cghidEventTap)", "evento.postToPid(1234)",
            "CGEventPost(lugar, evento)",
            "IOHIDRequestAccess(tipo)", "NSSpeechRecognizer()",
            "AudioQueueNewInput(&formato, nil, nil, nil, nil, 0, &fila)",
            "// AXIsProcessTrusted() fica para depois",
        ])
    func procura(_ codigo: String) throws {
        #expect(try !Self.achados(em: codigo).isEmpty)
    }
}
