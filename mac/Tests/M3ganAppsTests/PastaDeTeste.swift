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

    /// `mostrado` é o nome em inglês, o idioma da máquina da CI, guardado como tradução.
    @discardableResult
    func app(_ caminho: String, id: String?, mostrado: String? = nil) throws -> URL {
        let app = raiz.appendingPathComponent(
            caminho.lowercased().hasSuffix(".app") ? caminho : caminho + ".app")
        let conteudo = app.appendingPathComponent("Contents")
        let arquivo = app.deletingPathExtension().lastPathComponent
        var info: [String: Any] = [
            "CFBundleName": arquivo, "CFBundleDisplayName": arquivo, "CFBundlePackageType": "APPL",
            "CFBundleDevelopmentRegion": "en", "LSHasLocalizedDisplayName": true,
        ]
        info["CFBundleIdentifier"] = id
        try gravar(info, em: conteudo.appendingPathComponent("Info.plist"))
        if let mostrado {
            try gravar(
                ["CFBundleName": mostrado, "CFBundleDisplayName": mostrado],
                em: conteudo.appendingPathComponent("Resources/en.lproj/InfoPlist.strings"))
        }
        return app
    }

    func atalho(_ caminho: String, para destino: URL) throws {
        try FileManager.default.createSymbolicLink(
            at: raiz.appendingPathComponent(caminho), withDestinationURL: destino)
    }

    /// `mostrados` troca o nome que o Finder mostraria, por nome de arquivo.
    func busca(_ pastas: [String] = [""], mostrados: [String: String] = [:]) -> AppsDoMac {
        AppsDoMac(lugares: pastas.map { $0.isEmpty ? raiz : raiz.appendingPathComponent($0) }) {
            let arquivo = ($0 as NSString).lastPathComponent
            return mostrados[arquivo] ?? arquivo
        }
    }

    private func gravar(_ conteudo: [String: Any], em arquivo: URL) throws {
        try FileManager.default.createDirectory(
            at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: conteudo, format: .xml, options: 0)
            .write(to: arquivo)
    }
}
