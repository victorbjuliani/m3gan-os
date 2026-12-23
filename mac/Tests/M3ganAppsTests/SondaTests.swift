#if canImport(AppKit)
    import AppKit
    import Testing

    @testable import M3ganApps

    @Test func sonda() async throws {
        let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        let script = temp.appendingPathComponent("sonda.swift")
        try #"""
        import AppKit
        for a in CommandLine.arguments.dropFirst().prefix(while: { $0 != "-AppleLanguages" }) { print(a + "\t" + FileManager.default.displayName(atPath: a)) }
        """#.write(to: script, atomically: true, encoding: .utf8)
        let info = temp.appendingPathComponent("Info.plist")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "teste.sonda", "CFBundleAllowMixedLocalizations": true, "CFBundleDevelopmentRegion": "en"], format: .xml, options: 0).write(to: info)
        func rodar(_ linha: String) throws -> String {
            let p = Process(), saida = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", linha]
            p.standardOutput = saida
            try p.run(); let d = saida.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return String(decoding: d, as: UTF8.self)
        }
        _ = try rodar("cd \(temp.path) && swiftc -o sonda sonda.swift -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist")
        for idioma in ["pt-BR", "en-US", "fr-CA"] {
            let saida = try rodar("cd \(temp.path) && find /Applications /System/Applications /System/Library/CoreServices/Applications /System/Volumes/Preboot/Cryptexes/App/System/Applications -maxdepth 3 -name '*.app' -prune -type d -print0 | xargs -0 -J % ./sonda % -AppleLanguages '(\(idioma))'")
            var iguais = 0, traduzidos = 0
            for linha in saida.split(separator: "\n") {
                let partes = linha.split(separator: "\t").map(String.init)
                guard partes.count == 2 else { print("SONDA?", linha); continue }
                let nosso = AppInstalado(URL(fileURLWithPath: partes[0]), idiomas: [idioma]).nomes
                let finder = partes[1].replacingOccurrences(of: ".app", with: "")
                if nosso.count > 1 && nosso[1] != nosso[0] { traduzidos += 1 }
                if nosso.last == finder { iguais += 1 } else { print("SONDA difere", idioma, partes[0], "finder:", finder, "nosso:", nosso) }
            }
            print("SONDA", idioma, "iguais", iguais, "traduzidos", traduzidos)
        }
        for (d, p) in [(["en", "es", "es_419", "pt_BR", "pt_PT"], "pt-BR"), (["en", "es", "es_419", "pt_BR", "pt_PT"], "es-AR"), (["en", "pt_BR"], "pt-PT"), (["ar", "en"], "pt-BR"), (["zh_CN", "zh_TW"], "zh-Hans-BR")] {
            print("SONDA idioma", d, p, Bundle.preferredLocalizations(from: d, forPreferences: [p]))
        }
        let apps = AppsDoMac()
        for _ in 0..<3 {
            let antes = Date()
            _ = await apps.identidade(doApp: "Calendar")
            print("SONDA busca", Date().timeIntervalSince(antes))
        }
        // O enumerador do Mac segue uma raiz que é atalho?
        let pasta = try PastaDeTeste()
        try pasta.app("fora/Alfa", id: "x")
        try pasta.atalho("atalho", para: pasta.raiz.appendingPathComponent("fora"))
        for raiz in [pasta.raiz.appendingPathComponent("atalho"), URL(fileURLWithPath: pasta.raiz.path + "/atalho", isDirectory: true)] {
            print("SONDA raiz", raiz.absoluteString.hasSuffix("/"), FileManager.default.enumerator(at: raiz, includingPropertiesForKeys: nil)?.allObjects.count ?? -1)
        }
    }
#endif
