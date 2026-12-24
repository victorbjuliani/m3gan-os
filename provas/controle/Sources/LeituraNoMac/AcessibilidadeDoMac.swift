import AppKit
import Percurso

/// O ajuste que faz um app Electron mostrar a janela à Acessibilidade. É a única mudança que este
/// pacote faz em outro app. O Chrome não o tem: ele se abre sozinho quando alguém pergunta o papel
/// do app, e fica assim até ser fechado.
public struct AcessibilidadeDoMac: Acessibilidade {
    private static let ajuste = "AXManualAccessibility"

    public init() { NoDoMac.prazoCurto() }

    /// `nil` se não dá para saber.
    public static func precisa(_ aberto: AppAberto) -> Bool? {
        let electron = aberto.pasta?.appendingPathComponent("Contents/Frameworks/Electron Framework.framework")
        return electron.map { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Liga o ajuste se o app precisa dele. Sem saber, não mexe, e quem lê diz que pode faltar algo.
    public static func ligar(_ aberto: AppAberto, com ajustes: Ajustes<Self>) throws -> Ajuste {
        switch precisa(aberto) {
        case true?: try ajustes.ligar(em: aberto.pid)
        case false?: .semNecessidade
        case nil: .semResposta
        }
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

    public func jaLigada(_ pid: Int32) -> Bool? {
        var valor: CFTypeRef?
        switch AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), Self.ajuste as CFString, &valor) {
        case .success: return valor as? Bool == true
        case .noValue, .attributeUnsupported: return false
        default: return nil
        }
    }

    public func mudar(_ pid: Int32, ligada: Bool) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        return AXUIElementSetAttributeValue(app, Self.ajuste as CFString, ligada as CFBoolean) == .success
    }
}
