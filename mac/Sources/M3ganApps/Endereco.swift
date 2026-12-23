import Foundation

/// O endereço que o modelo escreveu, como o macOS o entende.
enum Endereco {
    /// Site, e-mail e reunião no Zoom ou no Teams. Tipo novo entra aqui por decisão: `file`,
    /// `javascript` e os que mandam num app ou no sistema ficam de fora.
    private static let tipos = ["http", "https", "mailto", "zoommtg", "msteams"]

    /// `nil` para o que não é endereço ou é de um tipo fora da lista. Sem tipo, vale `https`.
    static func url(_ endereco: String) -> URL? {
        let texto = endereco.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.contains(where: \.isWhitespace) else { return nil }
        // Em `example.com:8080`, o que vem antes dos dois-pontos é o site, e não o tipo.
        let tipo = #"^[a-z][a-z0-9+.-]*:(?![0-9]+([/?#]|$))"#
        let temTipo = texto.range(of: tipo, options: [.regularExpression, .caseInsensitive]) != nil
        guard let partes = URLComponents(string: temTipo ? texto : "https://" + texto),
            let tipo = partes.scheme?.lowercased(), tipos.contains(tipo)
        else { return nil }
        if tipo.hasPrefix("http") {
            // O que vem antes de `@` disfarça o site. Sem tipo, uma palavra só é nome de app.
            guard let site = partes.host, !site.isEmpty, partes.user == nil,
                temTipo || site == "localhost" || site.contains(".")
            else { return nil }
        }
        return partes.url
    }
}
