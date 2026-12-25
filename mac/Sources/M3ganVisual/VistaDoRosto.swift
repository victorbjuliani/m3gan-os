#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal

    /// O rosto numa vista, desenhado pelo Metal. Só desenha de novo quando algum número do
    /// desenho muda. Com o rosto parado, não gasta placa de vídeo. Se um desenho não sai, tenta
    /// de novo daqui a pouco, as vezes que `UltimoDesenho` deixa.
    final class VistaDoRosto: NSView {
        /// Quanto o rosto espera para tentar de novo um desenho que não saiu.
        static let espera: TimeInterval = 0.25

        let pintor: Pintor
        private var ultimo = UltimoDesenho()
        /// A nova tentativa marcada depois de um desenho que não saiu. Quem lê é o teste.
        private(set) var novaTentativa: Timer?
        /// Entra no lugar da chamada ao pintor, para o teste fazer o desenho devolver `nil`.
        var tenta: (@MainActor ([Float], MTLTexture, MTLDrawable?) -> MTLCommandBuffer?)?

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
            // A nova tentativa marcada antes deixa de valer: esta chamada decide de novo.
            novaTentativa?.invalidate()
            novaTentativa = nil
            guard window != nil, let camada = layer as? CAMetalLayer else { return }
            let tamanho = camada.drawableSize
            let numeros = pose.numeros(
                tamanho: SIMD2(Float(tamanho.width), Float(tamanho.height)))
            guard ultimo.pede(numeros) else { return }
            if sai(numeros, em: camada) {
                ultimo.desenhou(numeros)
            } else if ultimo.falhou(numeros) {
                // Sem a nova tentativa, o rosto parado ficaria sem desenho até a próxima mudança.
                // O relógio dispara uma vez só.
                let relogio = Timer(timeInterval: Self.espera, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.desenha() }
                }
                RunLoop.main.add(relogio, forMode: .common)
                novaTentativa = relogio
            }
        }

        /// Pede o quadro à camada e desenha nele. Falso se a camada não entrega o quadro ou se o
        /// desenho não sai.
        private func sai(_ numeros: [Float], em camada: CAMetalLayer) -> Bool {
            guard let quadro = camada.nextDrawable() else { return false }
            return (tenta ?? pintor.desenha)(numeros, quadro.texture, quadro) != nil
        }
    }
#endif
