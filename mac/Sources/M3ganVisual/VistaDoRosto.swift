#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal

    /// O rosto numa vista, desenhado pelo Metal. Só desenha de novo quando algum número do
    /// desenho muda. Com o rosto parado, não gasta placa de vídeo.
    final class VistaDoRosto: NSView {
        let pintor: Pintor
        private var ultimo = UltimoDesenho()

        var pose: Pose {
            didSet { desenha() }
        }

        init(frame: CGRect, pintor: Pintor, pose: Pose) {
            self.pintor = pintor
            self.pose = pose
            super.init(frame: frame)
            wantsLayer = true
        }

        /// A vista só nasce pelo código.
        required init?(coder: NSCoder) { nil }

        override func makeBackingLayer() -> CALayer {
            let camada = CAMetalLayer()
            camada.device = pintor.aparelho
            // O fundo do rosto é transparente, para o app de baixo aparecer.
            camada.isOpaque = false
            return camada
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            ajusta()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            ajusta()
        }

        override func setFrameSize(_ tamanho: NSSize) {
            super.setFrameSize(tamanho)
            ajusta()
        }

        /// O desenho tem os pixels da tela em que a vista está.
        private func ajusta() {
            guard let camada = layer as? CAMetalLayer, let escala = window?.backingScaleFactor
            else { return }
            camada.contentsScale = escala
            camada.drawableSize = CGSize(
                width: bounds.width * escala, height: bounds.height * escala)
            desenha()
        }

        /// Desenha quando `UltimoDesenho` pede: antes do primeiro desenho e quando a pose ou o
        /// tamanho mudou. Fora de uma janela, não desenha.
        private func desenha() {
            guard window != nil, let camada = layer as? CAMetalLayer else { return }
            let tamanho = camada.drawableSize
            let numeros = pose.numeros(
                tamanho: SIMD2(Float(tamanho.width), Float(tamanho.height)))
            guard ultimo.pede(numeros), let quadro = camada.nextDrawable() else { return }
            pintor.desenha(numeros, em: quadro.texture, mostra: quadro)
            ultimo.desenhou(numeros)
        }
    }
#endif
