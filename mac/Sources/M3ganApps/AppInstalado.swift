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
        let tabela = lista(recursos.appendingPathComponent("InfoPlist.loctable"))
        let itens = (try? FileManager.default.contentsOfDirectory(atPath: recursos.path)) ?? []
        let pastas = itens.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }
        // Sem idioma em comum, a escolha do sistema é um qualquer, que ninguém vê na tela.
        let escolha = Bundle.preferredLocalizations(
            from: tabela.keys.sorted() + pastas, forPreferences: idiomas
        ).first { achado in idiomas.contains { lingua($0) == lingua(achado) } }
        guard let escolha else { return nil }
        let textos = tabela[escolha] as? [String: Any]
        return nome(textos ?? lista(recursos.appendingPathComponent("\(escolha).lproj/InfoPlist.strings")))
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
