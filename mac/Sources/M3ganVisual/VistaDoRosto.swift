#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal

    /// O rosto numa vista, desenhado pelo Metal. Só desenha de novo quando algum número do
    /// desenho muda. Com o rosto parado, não gasta placa de vídeo. Se um desenho não sai, ou se
    /// a placa o termina com erro, tenta de novo daqui a pouco, as vezes que `UltimoDesenho`
    /// deixa.
    final class VistaDoRosto: NSView {
        /// Quanto o rosto do app espera para tentar de novo um desenho que não saiu.
        static let espera: TimeInterval = 0.25

        let pintor: Pintor
        /// A espera desta vista. Vem de quem cria, para o teste não esperar o tempo do app.
        private let pausa: TimeInterval
        private var ultimo = UltimoDesenho()
        /// A nova tentativa marcada depois de um desenho que não saiu ou que a placa terminou com
        /// erro. Quem lê é o teste.
        private(set) var novaTentativa: Timer?
        /// Entra no lugar da chamada ao pintor, para o teste fazer o desenho devolver `nil`.
        var tenta: (@MainActor ([Float], MTLTexture, MTLDrawable?) -> MTLCommandBuffer?)?
        /// Diz se a placa terminou o comando sem erro. Quem chama é a placa, numa thread dela.
        /// Vem de fora para o teste fazer o quadro da tela terminar com erro.
        var terminou: @Sendable (MTLCommandBuffer) -> Bool = { Pintor.terminou($0.status) }
        /// Chamado pela placa, na thread dela, quando a vista acabou de tratar ali o fim de um
        /// quadro: se houve erro, o aviso já está na fila da thread da tela. No app fica vazio.
        /// Quem põe é o teste, para conferir só depois que a thread da tela atendeu o aviso.
        var fimTratado: (@Sendable () -> Void)?

        var pose: Pose {
            didSet { desenha() }
        }

        init(
            frame: CGRect, pintor: Pintor, pose: Pose, espera: TimeInterval = VistaDoRosto.espera
        ) {
            self.pintor = pintor
            self.pose = pose
            pausa = espera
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

        /// O que um aviso do AppKit traz: a janela, a escala dela e o tamanho da vista.
        private struct Aviso: Equatable {
            let janela: ObjectIdentifier
            let escala: CGFloat
            let tamanho: CGSize
        }

        /// O último aviso que pediu o desenho. Fora de uma janela, nenhum.
        private var avisado: Aviso?

        /// O desenho tem os pixels da tela em que a vista está. O AppKit avisa a entrada numa
        /// janela mais de uma vez. O aviso que repete a janela, a escala e o tamanho do anterior
        /// acerta a camada e não pede o desenho de novo: com o desenho falhando, cada pedido
        /// contaria como uma tentativa, sem a espera. Fora da janela a vista esquece o aviso, e
        /// a volta pede o desenho.
        private func ajusta() {
            guard let camada = layer as? CAMetalLayer, let janela = window else {
                avisado = nil
                return
            }
            let escala = janela.backingScaleFactor
            camada.contentsScale = escala
            camada.drawableSize = CGSize(
                width: bounds.width * escala, height: bounds.height * escala)
            let aviso = Aviso(
                janela: ObjectIdentifier(janela), escala: escala, tamanho: bounds.size)
            guard aviso != avisado else { return }
            avisado = aviso
            desenha()
        }

        /// Desenha quando `UltimoDesenho` pede: antes do primeiro desenho e quando a pose ou o
        /// tamanho mudou. Fora de uma janela, não desenha.
        private func desenha() {
            // A nova tentativa marcada antes deixa de valer: esta chamada decide de novo.
            novaTentativa?.invalidate()
            novaTentativa = nil
            guard let camada = layer as? CAMetalLayer else { return }
            let tamanho = camada.drawableSize
            let numeros = pose.numeros(
                tamanho: SIMD2(Float(tamanho.width), Float(tamanho.height)))
            // Fora de uma janela a pergunta também é feita: a pose que muda ali é outro desenho.
            guard ultimo.pede(numeros), window != nil else { return }
            if sai(numeros, em: camada) {
                ultimo.desenhou(numeros)
            } else if ultimo.falhou(numeros) {
                marca()
            }
        }

        /// Marca a nova tentativa. Sem ela, o rosto parado ficaria sem desenho até a próxima
        /// mudança. O relógio dispara uma vez só.
        private func marca() {
            let relogio = Timer(timeInterval: pausa, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.desenha() }
            }
            RunLoop.main.add(relogio, forMode: .common)
            novaTentativa = relogio
        }

        /// A placa terminou com erro o quadro destes números, que já contava como desenhado.
        /// Com outra tentativa já marcada, `UltimoDesenho` responde não, e a marcada segue.
        private func errou(_ numeros: [Float]) {
            if ultimo.errou(numeros) { marca() }
        }

        /// Pede o quadro à camada e desenha nele. Falso se a camada não entrega o quadro ou se o
        /// desenho não sai. A vista não espera a placa: se ela terminar o comando com erro, o
        /// aviso volta depois à thread da tela, com os números deste quadro.
        private func sai(_ numeros: [Float], em camada: CAMetalLayer) -> Bool {
            guard let quadro = camada.nextDrawable() else { return false }
            if let tenta { return tenta(numeros, quadro.texture, quadro) != nil }
            let terminou = self.terminou
            let fimTratado = self.fimTratado
            let aviso: @Sendable (MTLCommandBuffer) -> Void = { [weak self] comandos in
                // Roda por último, com erro ou sem: depois que o aviso do erro entrou na fila.
                defer { fimTratado?() }
                guard !terminou(comandos) else { return }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.errou(numeros) }
                }
            }
            return pintor.desenha(numeros, em: quadro.texture, mostra: quadro, aoTerminar: aviso)
                != nil
        }
    }
#endif
