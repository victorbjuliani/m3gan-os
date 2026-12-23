import Foundation

@testable import M3ganApps

/// Uma pasta temporária com apps inventados, só com os metadados. Nada nela executa.
final class PastaDeTeste: Sendable {
    let raiz: URL

    init() throws {
        raiz = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("m3gan-apps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: raiz) }

    /// `traduzido` traz o nome por idioma: um arquivo para cada um ou, com `tabela`, todos no
    /// mesmo, como nos apps da Apple. `declarado` é o nome original, se não for o do arquivo.
    @discardableResult
    func app(
        _ caminho: String, id: String?, declarado: String? = nil, traduzido: [String: String] = [:],
        tabela: Bool = false
    ) throws -> URL {
        let caminho = caminho.lowercased().hasSuffix(".app") ? caminho : caminho + ".app"
        let app = raiz.appendingPathComponent(caminho)
        let conteudo = app.appendingPathComponent("Contents")
        let nome = declarado ?? app.deletingPathExtension().lastPathComponent
        var info = ["CFBundleName": nome, "CFBundlePackageType": "APPL"]
        info["CFBundleIdentifier"] = id
        try gravar(info, em: conteudo.appendingPathComponent("Info.plist"))
        let recursos = conteudo.appendingPathComponent("Resources")
        let textos = traduzido.mapValues { ["CFBundleName": "Curto", "CFBundleDisplayName": $0] }
        if tabela {
            var tudo: [String: Any] = textos
            tudo["LocProvenance"] = "teste"
            try gravar(tudo, em: recursos.appendingPathComponent("InfoPlist.loctable"))
        } else {
            for (idioma, texto) in textos {
                try gravar(texto, em: recursos.appendingPathComponent("\(idioma).lproj/InfoPlist.strings"))
            }
        }
        return app
    }

    func atalho(_ caminho: String, para destino: URL) throws {
        try FileManager.default.createSymbolicLink(
            at: raiz.appendingPathComponent(caminho), withDestinationURL: destino)
    }

    func busca(_ pastas: [String] = [""], idiomas: [String] = ["pt-BR", "en-US"]) -> AppsDoMac {
        AppsDoMac(
            lugares: pastas.map { $0.isEmpty ? raiz : raiz.appendingPathComponent($0) },
            idiomas: idiomas)
    }

    private func gravar(_ conteudo: [String: Any], em arquivo: URL) throws {
        try FileManager.default.createDirectory(
            at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: conteudo, format: .xml, options: 0)
            .write(to: arquivo)
    }
}
