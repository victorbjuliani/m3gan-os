import Foundation

/// O que um app declara nos próprios arquivos, lido a cada busca. O `Bundle` guardaria os
/// dados de um app que já foi trocado.
struct AppInstalado {
    /// O do arquivo e, quando há, o traduzido.
    let nomes: [String]
    let identidade: String?

    init(_ app: URL, idiomas: [String]) {
        let conteudo = app.appendingPathComponent("Contents")
        let info = Self.lista(conteudo.appendingPathComponent("Info.plist"))
        let arquivo = app.deletingPathExtension().lastPathComponent
        identidade = Self.preenchida(info["CFBundleIdentifier"] as? String)
        // Como no Finder, a tradução só vale se a pessoa não mudou o nome do arquivo.
        let traduzido =
            Self.nome(info) == arquivo
            ? Self.traduzido(conteudo.appendingPathComponent("Resources"), idiomas: idiomas) : nil
        nomes = [arquivo] + [traduzido].compactMap { $0 }
    }

    /// Identidade vazia seria igual à de outro app sem identidade.
    static func preenchida(_ identidade: String?) -> String? {
        identidade?.isEmpty == false ? identidade : nil
    }

    /// O `displayName` do sistema não serve: só traduz para os idiomas em que o programa que
    /// pergunta também existe. Os apps da Apple trazem todos os idiomas num arquivo só, e os
    /// outros, um arquivo por idioma.
    private static func traduzido(_ recursos: URL, idiomas: [String]) -> String? {
        var textos = lista(recursos.appendingPathComponent("InfoPlist.loctable"))
            .compactMapValues { $0 as? [String: Any] }
        let itens = (try? FileManager.default.contentsOfDirectory(atPath: recursos.path)) ?? []
        for pasta in itens where pasta.hasSuffix(".lproj") {
            let arquivo = recursos.appendingPathComponent(pasta + "/InfoPlist.strings")
            textos[String(pasta.dropLast(6))] = lista(arquivo)
        }
        // Sem idioma em comum, a escolha do sistema é um qualquer, que ninguém vê na tela.
        return Bundle.preferredLocalizations(
            from: textos.keys.sorted(), forPreferences: idiomas
        ).first { achado in idiomas.contains { lingua($0) == lingua(achado) } }
        .flatMap { textos[$0] }.flatMap(nome)
    }

    private static func lingua(_ idioma: String) -> Substring {
        idioma.prefix { $0 != "-" && $0 != "_" }
    }

    private static func nome(_ textos: [String: Any]) -> String? {
        (textos["CFBundleDisplayName"] ?? textos["CFBundleName"]) as? String
    }

    private static func lista(_ arquivo: URL) -> [String: Any] {
        guard let dados = try? Data(contentsOf: arquivo) else { return [:] }
        let lista = try? PropertyListSerialization.propertyList(from: dados, format: nil)
        return lista as? [String: Any] ?? [:]
    }
}
