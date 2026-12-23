import Foundation
import Testing

@testable import M3ganApps

@Suite("Endereço")
struct EnderecoTests {
    @Test(
        "Sem esquema, vale https",
        arguments: [
            ("example.com", "https://example.com"),
            (" example.com/a?b=c#d ", "https://example.com/a?b=c#d"),
            ("example.com:8080/a", "https://example.com:8080/a"),
            ("example.com:8080", "https://example.com:8080"),
            ("localhost:3000", "https://localhost:3000"),
            ("http://intranet/", "http://intranet/"),
            ("HTTPS://example.com", "HTTPS://example.com"),
            ("mailto:ana@example.com", "mailto:ana@example.com"),
            ("zoommtg://example.com/join?confno=1", "zoommtg://example.com/join?confno=1"),
            ("msteams:/l/meetup-join/1", "msteams:/l/meetup-join/1"),
        ])
    func aceito(_ texto: String, _ url: String) {
        #expect(Endereco.url(texto)?.absoluteString == url)
    }

    @Test(
        "Tipo perigoso ou texto que não é endereço não tem app",
        arguments: [
            "javascript:alert(1)", "JavaScript:alert(1)", " javascript:alert(1)", "javascript:1",
            "java\nscript:alert(1)", "file:///etc/hosts", "FILE:///etc/hosts", "file:etc.txt",
            "data:text/html,oi", "about:blank", "vbscript:x", "tel:11999", "ssh://example.com",
            "x-apple.systempreferences:com.apple.preference.security", "example:abrir",
            "Calendar", "/Applications/Calendar.app", "~/a.txt", "//example.com", "https://",
            "https:example.com", "abrir example.com", "https://example.com/a b", "ana@example.com",
            "https://example.com@teste.example", "", " ",
        ])
    func recusado(_ texto: String) {
        #expect(Endereco.url(texto) == nil)
    }
}
