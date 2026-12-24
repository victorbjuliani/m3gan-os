import Leitura

/// Os apps que nunca são lidos.
public struct Bloqueio: Sendable {
    /// Os que a pessoa escolheu.
    public var daPessoa: Set<AppDoMac>

    public init(daPessoa: Set<AppDoMac> = []) {
        self.daPessoa = daPessoa
    }

    /// Começo da identidade, conferido nas receitas do Homebrew em 2026-12-23. Os dois da Apple
    /// não estão lá.
    private static let cofres = [
        "com.1password.", "com.agilebits.", "com.bitwarden.", "com.lastpass.", "com.dashlane.",
        "org.keepassx.", "org.keepassxc.", "in.sinew.", "com.nordsec.nordpass", "me.proton.pass",
        "com.keepersecurity.", "com.sibersystems.roboform", "com.hicknhacksoftware.macpass",
        "com.apple.passwords", "com.apple.keychainaccess",
    ]
    private static let nomes = [
        "1password", "bitwarden", "lastpass", "dashlane", "keepass", "macpass", "enpass", "nordpass",
        "proton pass", "keeper password manager", "roboform", "senhas", "passwords", "acesso às chaves",
        "keychain access",
    ]

    /// O nome também bloqueia: um cofre com a identidade trocada continua fora.
    public func impede(_ app: AppDoMac) -> Bool {
        let nome = app.nome.lowercased()
        let identidade = app.identidade?.lowercased() ?? ""
        return Self.cofres.contains { identidade.hasPrefix($0) }
            || Self.nomes.contains { nome.hasPrefix($0) }
            || nome.contains("m3gan") || identidade.contains("m3gan")
            || daPessoa.contains { outro in
                let mesma = outro.identidade.map { $0.lowercased() == identidade } ?? false
                return mesma || outro.nome.lowercased() == nome
            }
    }
}
