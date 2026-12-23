#if canImport(AppKit)
    import Foundation
    import Testing

    @testable import M3ganApps

    /// Perguntas ao macOS de verdade. Nenhuma abre um app.
    @Suite("Consulta ao macOS")
    struct SistemaTests {
        /// O nome mostrado vem do sistema, e não do teste.
        @Test("Acha pelo nome traduzido que o sistema mostra")
        func traduzido() async throws {
            let pasta = try PastaDeTeste()
            try pasta.app("Agenda Original", id: "teste.agenda", mostrado: "Agenda Traduzida")
            let busca = AppsDoMac(lugares: [pasta.raiz]) {
                FileManager.default.displayName(atPath: $0)
            }
            #expect(await busca.identidade(doApp: "agenda traduzida") == "teste.agenda")
            #expect(await busca.identidade(doApp: "Agenda Original") == "teste.agenda")
        }

        @Test(
            "Acha os apps que vêm no macOS",
            arguments: [
                ("Calendar", "com.apple.iCal"), ("Safari", "com.apple.Safari"),
                ("Finder", "com.apple.finder"), ("Terminal", "com.apple.Terminal"),
                ("Keychain Access", "com.apple.keychainaccess"),
            ])
        func doSistema(_ nome: String, _ identidade: String) async {
            #expect(await AppsDoMac().identidade(doApp: nome) == identidade)
        }

        @Test("O endereço leva ao app que o macOS abriria")
        func endereco() async {
            let apps = AppsDoMac()
            let site = await apps.identidade(doEndereco: "example.com")
            #expect(site?.isEmpty == false)
            #expect(await apps.identidade(doEndereco: "https://example.com") == site)
            #expect(await apps.identidade(doEndereco: "mailto:ana@example.com") == "com.apple.mail")
            #expect(await apps.identidade(doEndereco: "file:///etc/hosts") == nil)
        }

        /// O `lsappinfo` do sistema diz o mesmo por outro caminho.
        @Test("O app da frente é o que o sistema informa")
        func daFrente() throws {
            let doSistema = try lsappinfo("info", "-only", "bundleid", lsappinfo("front"))
            print("lsappinfo: \(doSistema)")
            let daFrente = AppsDoMac().identidadeDaFrente()
            print("frente: \(daFrente ?? "nenhum")")
            #expect(doSistema.contains("\"\(daFrente ?? "nenhum")\""))
        }

        private func lsappinfo(_ argumentos: String...) throws -> String {
            let processo = Process()
            let saida = Pipe()
            processo.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
            processo.arguments = argumentos
            processo.standardOutput = saida
            try processo.run()
            let dados = saida.fileHandleForReading.readDataToEndOfFile()
            processo.waitUntilExit()
            return String(decoding: dados, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
#endif
