import AppKit
import Simulacao

/// Escuta o Esc em qualquer app. A tecla continua indo para o app da frente: nada é engolido.
///
/// O macOS não entrega teclas enquanto um campo de senha está em uso. Ali, a parada é o botão.
@MainActor
public final class EscDuasVezes {
    private var escutas: [Any] = []
    private var toques = DoisToques()

    /// `nil` se o macOS não deixa escutar. Sem a permissão de Acessibilidade, ele aceita a escuta de
    /// outros apps e não entrega nada.
    public convenience init?(parar: @escaping @MainActor () -> Void) {
        self.init(permitido: AXIsProcessTrusted(), parar: parar)
    }

    init?(permitido: Bool, parar: @escaping @MainActor () -> Void) {
        guard permitido else { return nil }
        let tocou = { [weak self] (tecla: NSEvent) in
            let (esc, repetida, agora) = (tecla.keyCode == 53, tecla.isARepeat, tecla.timestamp)
            if self?.toques.tocou(esc: esc, repetida: repetida, em: agora) == true { parar() }
        }
        guard let fora = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: tocou) else { return nil }
        escutas.append(fora)
        let dentro = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { tecla in
            tocou(tecla)
            return tecla
        }
        guard let dentro else { return nil }
        escutas.append(dentro)
    }

    isolated deinit { escutas.forEach(NSEvent.removeMonitor) }
}
