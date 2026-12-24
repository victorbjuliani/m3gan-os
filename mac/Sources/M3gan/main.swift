// O app. Por enquanto, só abre uma janela transparente em cada monitor, vazia sem `--teste`.
#if canImport(AppKit)
    import AppKit
    import M3ganVisual

    let app = NSApplication.shared
    // Sem ícone no Dock e fora da troca de apps.
    app.setActivationPolicy(.accessory)
    let janelas = Janelas()
    janelas.mostra()
    app.run()
#else
    print("O app só roda no macOS.")
#endif
