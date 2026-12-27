// O app. Por enquanto, abre uma janela transparente em cada monitor, vazia sem `--teste`, e o registro.
#if canImport(AppKit)
    import AppKit
    import M3ganRegistroNoDisco
    import M3ganVisual

    let app = NSApplication.shared
    // Sem ícone no Dock e fora da troca de apps.
    app.setActivationPolicy(.accessory)
    let janelas = Janelas()
    janelas.mostra()
    // Sem a pasta ou sem o arquivo, o app funciona do mesmo jeito, e nada é guardado.
    let registro = (try? RegistroNoDisco.pastaDoApp()).map { RegistroNoDisco(pasta: $0) }
    let saida = SaidaDoApp(registro)
    app.delegate = saida
    Task { await registro?.inicia() }
    app.run()
#else
    print("O app só roda no macOS.")
#endif
