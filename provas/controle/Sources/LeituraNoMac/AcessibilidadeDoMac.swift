import AppKit
import Percurso

/// O ajuste que faz um app Electron ou um navegador Chromium mostrar a janela à Acessibilidade.
/// É a única mudança que este pacote faz em outro app.
public struct AcessibilidadeDoMac: Acessibilidade {
    private static let ajuste = "AXManualAccessibility"
    private static let navegadores: Set = [
        "com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser",
        "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    public init() {}

    public static func precisa(_ app: NSRunningApplication) -> Bool {
        let electron = app.bundleURL?.appendingPathComponent("Contents/Frameworks/Electron Framework.framework")
        return app.bundleIdentifier.map(navegadores.contains) ?? false
            || electron.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    public func processo(_ pid: Int32) -> Processo? {
        var (dados, tamanho) = (kinfo_proc(), MemoryLayout<kinfo_proc>.stride)
        var pergunta = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&pergunta, 4, &dados, &tamanho, nil, 0) == 0, tamanho > 0, dados.kp_proc.p_pid == pid else {
            return nil
        }
        let inicio = dados.kp_proc.p_starttime
        return Processo(pid: pid, inicio: Int64(inicio.tv_sec) * 1_000_000 + Int64(inicio.tv_usec))
    }

    public func jaLigada(_ pid: Int32) -> Bool {
        var valor: CFTypeRef?
        let resposta = AXUIElementCopyAttributeValue(app(pid), Self.ajuste as CFString, &valor)
        return resposta == .success && valor as? Bool == true
    }

    public func mudar(_ pid: Int32, ligada: Bool) -> Bool {
        AXUIElementSetAttributeValue(app(pid), Self.ajuste as CFString, ligada as CFBoolean) == .success
    }

    private func app(_ pid: Int32) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return app
    }
}
