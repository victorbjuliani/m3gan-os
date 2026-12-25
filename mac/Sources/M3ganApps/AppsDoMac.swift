import Foundation

#if canImport(AppKit)
    import AppKit
#endif

/// Descobre a identidade que o macOS dá a um app, sem abrir, ativar nem mudar nada.
///
/// É um actor para a busca nas pastas nunca ocupar a thread da tela. Sem certeza, a resposta
/// é `nil`. Os apps instalados são dado da pessoa: nenhum nome vai para log ou erro.
public actor AppsDoMac {
    private let lugares: [URL]
    private let nomeMostrado: @Sendable (String) -> String

    /// O nome traduzido pede `CFBundleAllowMixedLocalizations` no `Info.plist` de quem usa
    /// este alvo. Sem a chave, o macOS só traduz para os idiomas que esse app declara.
    public init() {
        self.init(lugares: Self.lugaresDoMac) { FileManager.default.displayName(atPath: $0) }
    }

    /// Cada lugar é uma pasta, vista com as subpastas, ou um app só.
    init(lugares: [URL], nomeMostrado: @escaping @Sendable (String) -> String) {
        self.lugares = lugares
        self.nomeMostrado = nomeMostrado
    }

    /// O app com este nome, no arquivo ou como o Finder mostra. A caixa das letras não conta.
    ///
    /// `nil` quando nenhum app ou mais de um tem o nome. Também quando outro app instalado
    /// declara a mesma identidade, que aí não diz qual dos dois é.
    public func identidade(doApp nome: String) -> String? {
        let nome = Self.comparavel(nome)
        guard !nome.isEmpty else { return nil }
        let apps = lugares.flatMap(Self.apps)
        let achados = apps.filter { app in
            [app.lastPathComponent, nomeMostrado(app.path)].contains { Self.comparavel($0) == nome }
        }
        guard achados.count == 1, let identidade = Self.identidade(achados[0]) else { return nil }
        let donos = apps.filter { Self.identidade($0)?.lowercased() == identidade.lowercased() }
        return donos.count == 1 ? identidade : nil
    }

    /// O nome do arquivo do app, que costuma estar em inglês, e o que o Finder mostra. Vazio se
    /// nenhum app ou mais de um tem a identidade.
    public func nomes(daIdentidade identidade: String) -> [String] {
        let donos = lugares.flatMap(Self.apps).filter { Self.identidade($0)?.lowercased() == identidade.lowercased() }
        guard donos.count == 1 else { return [] }
        let nomes = [donos[0].lastPathComponent, nomeMostrado(donos[0].path)].map(Self.comparavel)
        return nomes.filter { !$0.isEmpty }
    }

    #if canImport(AppKit)
        /// O app que o macOS abriria para este endereço, com ou sem `https://`. `nil` para
        /// endereço de tipo fora da lista de `Endereco`.
        public func identidade(doEndereco endereco: String) -> String? {
            Endereco.url(endereco)
                .flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
                .flatMap(Self.identidade)
        }

        /// O app que recebe o teclado agora. Não espera a busca nas pastas.
        public nonisolated func identidadeDaFrente() -> String? {
            Self.preenchida(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        }
    #endif

    /// As pastas de aplicativos do sistema e da pessoa. O Safari mora na terceira, e em
    /// `/Applications` há só um atalho. O Finder fica fora de todas.
    static var lugaresDoMac: [URL] {
        let doSistema = [
            "/Applications", "/System/Applications", "/System/Cryptexes/App/System/Applications",
            "/System/Library/CoreServices/Applications", "/System/Library/CoreServices/Finder.app",
        ]
        let casa = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
        return doSistema.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }
            + [casa.appendingPathComponent("Applications")]
    }

    private static func apps(em lugar: URL) -> [URL] {
        if eApp(lugar) { return [lugar] }
        // Não entra em pasta que é atalho, nem quando o próprio lugar é um.
        let itens = FileManager.default.enumerator(at: lugar, includingPropertiesForKeys: nil)
        var apps: [URL] = []
        while let item = itens?.nextObject() as? URL {
            guard eApp(item) else { continue }
            itens?.skipDescendants()
            let valores = try? item.resourceValues(forKeys: [.isSymbolicLinkKey])
            if valores?.isSymbolicLink != true { apps.append(item) }
        }
        return apps
    }

    private static func eApp(_ item: URL) -> Bool { item.pathExtension.lowercased() == "app" }

    /// Sem a extensão, os espaços das pontas e os caracteres invisíveis de formatação, que
    /// apps de verdade trazem no nome e um app falso poderia usar para parecer outro.
    private static func comparavel(_ nome: String) -> String {
        let visiveis = nome.unicodeScalars.filter { $0.properties.generalCategory != .format }
        let nome = String(String.UnicodeScalarView(visiveis)).lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return nome.hasSuffix(".app") ? String(nome.dropLast(4)) : nome
    }

    /// Lida do arquivo a cada vez. O `Bundle` guarda a de um app que já foi trocado.
    private static func identidade(_ app: URL) -> String? {
        let arquivo = app.appendingPathComponent("Contents/Info.plist")
        guard let dados = try? Data(contentsOf: arquivo) else { return nil }
        let info = try? PropertyListSerialization.propertyList(from: dados, format: nil)
        return preenchida((info as? [String: Any])?["CFBundleIdentifier"] as? String)
    }

    /// Identidade vazia seria igual à de outro app sem identidade.
    private static func preenchida(_ identidade: String?) -> String? {
        identidade?.isEmpty == false ? identidade : nil
    }
}
