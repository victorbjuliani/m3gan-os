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
            let programa = "/usr/bin/lsappinfo"
            let doSistema = try rodar(programa, ["info", "-only", "bundleid", rodar(programa, ["front"])])
            let daFrente = AppsDoMac().identidadeDaFrente()
            #expect(doSistema.contains("\"\(daFrente ?? "nenhum")\""))
        }

        /// O macOS traduz conforme o `Info.plist` do programa que pergunta, e o dos testes não
        /// permite. Por isso o alvo é compilado num programa com a chave que o app vai ter.
        @Test("Num Mac em português, o nome traduzido e o do arquivo levam ao mesmo app")
        func emPortugues() throws {
            let pasta = try PastaDeTeste()
            let alvo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../Sources/M3ganApps").standardizedFileURL
            let principal = pasta.raiz.appendingPathComponent("main.swift")
            let info = pasta.raiz.appendingPathComponent("Info.plist")
            let programa = pasta.raiz.appendingPathComponent("consulta").path
            try Data(
                """
                for nome in CommandLine.arguments.dropFirst(3) {
                    print(await AppsDoMac().identidade(doApp: nome) ?? "nenhum")
                }
                """.utf8
            ).write(to: principal)
            try PropertyListSerialization.data(
                fromPropertyList: [
                    "CFBundleIdentifier": "teste.consulta", "CFBundleAllowMixedLocalizations": true,
                ], format: .xml, options: 0
            ).write(to: info)
            let fontes = try FileManager.default.contentsOfDirectory(atPath: alvo.path)
                .map { alvo.appendingPathComponent($0).path }
            let secao = ["-sectcreate", "__TEXT", "__info_plist", info.path].flatMap { ["-Xlinker", $0] }
            _ = try rodar(
                "/usr/bin/xcrun",
                ["swiftc", "-swift-version", "6", "-o", programa, principal.path] + fontes + secao)
            let nomes = [
                "Calendário", "Calendar", "Notas", "ajustes do sistema", "Compartilhamento de Tela", "Agenda",
            ]
            let respostas = try rodar(programa, ["-AppleLanguages", "(pt-BR)"] + nomes)
            #expect(
                respostas.split(separator: "\n") == [
                    "com.apple.iCal", "com.apple.iCal", "com.apple.Notes", "com.apple.systempreferences",
                    "com.apple.ScreenSharing", "nenhum",
                ])
        }

        private func rodar(_ programa: String, _ argumentos: [String]) throws -> String {
            let processo = Process()
            let saida = Pipe()
            processo.executableURL = URL(fileURLWithPath: programa)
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
