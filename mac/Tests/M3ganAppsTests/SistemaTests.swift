#if canImport(AppKit)
    import Foundation
    import Testing

    @testable import M3ganApps

    /// Perguntas ao macOS de verdade. Nenhuma abre um app.
    @Suite("Consulta ao macOS")
    struct SistemaTests {
        @Test(
            "Acha os apps que vêm no macOS pelo nome em português",
            arguments: [
                ("Calendário", "com.apple.iCal"), ("Notas", "com.apple.Notes"),
                ("Ajustes do Sistema", "com.apple.systempreferences"),
                ("Calendar", "com.apple.iCal"), ("Safari", "com.apple.Safari"),
            ])
        func emPortugues(_ nome: String, _ identidade: String) async {
            let apps = AppsDoMac(lugares: AppsDoMac.lugaresDoMac, idiomas: ["pt-BR"])
            #expect(await apps.identidade(doApp: nome) == identidade)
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
            let daFrente = AppsDoMac().identidadeDaFrente()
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
