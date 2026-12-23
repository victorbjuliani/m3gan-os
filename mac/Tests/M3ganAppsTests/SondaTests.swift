#if canImport(AppKit)
    import AppKit
    import Testing

    @testable import M3ganApps

    @Test func sonda() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("sonda.swift")
        try #"""
        import AppKit
        for a in ["/System/Applications/Calendar.app", "/System/Applications/Notes.app", "/System/Library/CoreServices/Finder.app"] {
            let r = try? URL(fileURLWithPath: a).resourceValues(forKeys: [.localizedNameKey]).localizedName
            print("SONDA", Locale.preferredLanguages.first ?? "-", a, FileManager.default.displayName(atPath: a), r ?? "-", Bundle(path: a)?.localizedInfoDictionary?["CFBundleDisplayName"] ?? "-")
        }
        """#.write(to: script, atomically: true, encoding: .utf8)
        func rodar(_ linha: String) throws {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", linha]
            try p.run(); p.waitUntilExit()
        }
        try rodar("swiftc -o /tmp/sonda \(script.path) && /tmp/sonda; /tmp/sonda -AppleLanguages '(pt-BR)'; ls -ld /Applications/Safari.app /System/Cryptexes/App; ls /System/Cryptexes/App/System/Applications /System/Library/CoreServices/Applications; ls -d /System/Applications/Calendar.app/Contents/Resources/*Info*; sw_vers")
        let apps = AppsDoMac()
        for _ in 0..<3 {
            let antes = Date()
            _ = await apps.identidade(doApp: "Calendar")
            print("SONDA busca", Date().timeIntervalSince(antes))
        }
        for e in ["example.com", "zoommtg://example.com/join", "msteams:/l/x", "mailto:a@example.com"] {
            print("SONDA", e, await apps.identidade(doEndereco: e) ?? "nil")
        }
        for n in ["Siri", "Notes", "Google Chrome", "Mail", "System Settings", "Xcode"] {
            print("SONDA", n, await apps.identidade(doApp: n) ?? "nil")
        }
    }
#endif
