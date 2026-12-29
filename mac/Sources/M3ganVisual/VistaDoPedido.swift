#if canImport(AppKit)
    import AppKit
    import M3ganPresenca

    /// O véu do pedido de confirmação num monitor, parado, como no protótipo aprovado: o quase
    /// preto que cobre 76% da luz, os trechos claros de cantos redondos e o contorno vermelho em
    /// volta de cada um. As medidas vêm de `Veu`.
    ///
    /// A vista cobre a janela inteira, mede de cima para baixo, como as contas, e nunca recebe
    /// clique.
    final class VistaDoPedido: NSView {
        let veu: Veu

        init(frame: CGRect, veu: Veu) {
            self.veu = veu
            super.init(frame: frame)
        }

        /// A vista só nasce pelo código.
        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        /// O clique passa para o que está embaixo.
        override func hitTest(_ ponto: NSPoint) -> NSView? { nil }

        private static func cor(_ partes: SIMD3<Float>, _ opacidade: CGFloat) -> NSColor {
            NSColor(
                srgbRed: CGFloat(partes.x), green: CGFloat(partes.y), blue: CGFloat(partes.z),
                alpha: opacidade)
        }

        override func draw(_ sujo: NSRect) {
            // Nada sai da parte escura: nem o véu sobe na barra de menus, nem o contorno.
            NSBezierPath(rect: veu.escuro).addClip()
            NSGraphicsContext.saveGraphicsState()
            for furo in veu.furos {
                // Cada trecho claro sai do que ainda vai ser pintado.
                let resto = NSBezierPath(rect: veu.escuro)
                resto.appendRoundedRect(furo.lugar, xRadius: furo.canto, yRadius: furo.canto)
                resto.windingRule = .evenOdd
                resto.addClip()
            }
            Self.cor(Veu.cor, Veu.opacidade).setFill()
            NSBezierPath(rect: veu.escuro).fill()
            NSGraphicsContext.restoreGraphicsState()
            // O contorno vai por cima de tudo, inteiro, também onde passa por outro trecho claro.
            Self.cor(Paleta.vermelho, 1).setStroke()
            for furo in veu.furos where furo.contorno {
                let raio = furo.canto + Veu.afastado
                let anel = NSBezierPath(roundedRect: furo.traco, xRadius: raio, yRadius: raio)
                anel.lineWidth = Veu.espessura
                anel.stroke()
            }
        }
    }
#endif
