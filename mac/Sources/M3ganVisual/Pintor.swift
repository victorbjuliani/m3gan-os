#if canImport(AppKit)
    import M3ganPresenca
    import Metal

    /// O que impede o desenho do rosto. Nenhum dos casos fecha o app: quem recebe o erro segue
    /// sem o rosto.
    public enum ErroDoRosto: Error, Equatable {
        /// A máquina não tem placa de vídeo que o Metal use.
        case semMetal
        /// O shader não compilou. O texto é o do Metal, com a linha de cada erro.
        case shader(String)
    }

    /// Desenha o rosto numa textura, com o shader já compilado.
    @MainActor
    final class Pintor {
        static let formato = MTLPixelFormat.bgra8Unorm

        let aparelho: MTLDevice
        private let fila: MTLCommandQueue
        private let encanamento: MTLRenderPipelineState
        /// Quantos desenhos foram enviados à placa e quantos deles foram para a tela. Quem lê é
        /// o teste.
        private(set) var desenhos = 0
        private(set) var mostrados = 0

        /// Compila o shader. O aparelho e o texto vêm de fora para o teste trocar os dois.
        init(
            aparelho: MTLDevice? = MTLCreateSystemDefaultDevice(),
            texto: String = ShaderDoRosto.texto
        ) throws(ErroDoRosto) {
            guard let aparelho, let fila = aparelho.makeCommandQueue() else { throw .semMetal }
            let biblioteca = try Self.metal {
                try aparelho.makeLibrary(source: texto, options: nil)
            }
            guard let vertice = biblioteca.makeFunction(name: ShaderDoRosto.vertice),
                let fragmento = biblioteca.makeFunction(name: ShaderDoRosto.fragmento)
            else {
                throw .shader(
                    "O texto não tem as funções \(ShaderDoRosto.vertice) e \(ShaderDoRosto.fragmento)."
                )
            }
            let descricao = MTLRenderPipelineDescriptor()
            descricao.vertexFunction = vertice
            descricao.fragmentFunction = fragmento
            descricao.colorAttachments[0].pixelFormat = Self.formato
            encanamento = try Self.metal {
                try aparelho.makeRenderPipelineState(descriptor: descricao)
            }
            self.aparelho = aparelho
            self.fila = fila
        }

        /// Faz o pedido ao Metal e troca o erro dele pelo do rosto, com o mesmo texto.
        private static func metal<Valor>(
            _ pedido: () throws -> Valor
        ) throws(ErroDoRosto) -> Valor {
            do { return try pedido() } catch { throw .shader(error.localizedDescription) }
        }

        /// Desenha os números na textura inteira e devolve o comando já enviado, para quem mede
        /// esperar o fim. `tela` é o quadro da camada, quando o desenho vai para a janela. Sem
        /// os números de `NumeroDoRosto`, todos, devolve `nil` e não desenha. `aviso` recebe o
        /// comando quando a placa o termina, numa thread dela. O Metal só aceita esse pedido
        /// antes do envio, por isso ele entra aqui.
        @discardableResult
        func desenha(
            _ numeros: [Float], em textura: MTLTexture, mostra tela: MTLDrawable? = nil,
            aoTerminar aviso: (@Sendable (MTLCommandBuffer) -> Void)? = nil
        ) -> MTLCommandBuffer? {
            // O shader lê um bloco de tamanho certo. Com menos, leria o que não foi enviado.
            guard numeros.count == NumeroDoRosto.allCases.count else { return nil }
            // O triângulo cobre a textura inteira, então não há o que limpar antes.
            let passe = MTLRenderPassDescriptor()
            passe.colorAttachments[0].texture = textura
            guard let comandos = fila.makeCommandBuffer(),
                let pincel = comandos.makeRenderCommandEncoder(descriptor: passe)
            else { return nil }
            pincel.setRenderPipelineState(encanamento)
            pincel.setFragmentBytes(
                numeros, length: numeros.count * MemoryLayout<Float>.stride, index: 0)
            pincel.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            pincel.endEncoding()
            if let tela {
                comandos.present(tela)
                mostrados += 1
            }
            if let aviso { comandos.addCompletedHandler(aviso) }
            comandos.commit()
            desenhos += 1
            return comandos
        }

        /// Desenha as poses do medidor, uma por quadro, numa textura de `lado` pixels, e junta o
        /// tempo de cada quadro, do pedido até a placa terminar. A textura não aparece na tela
        /// nem é lida de volta: da medição só ficam os tempos. Antes de medir, desenha um quadro
        /// que não entra na conta, porque o primeiro desenho prepara a placa e demora muito mais
        /// do que os outros. O tempo dele vai à parte. Se a placa não termina um dos quadros com
        /// sucesso, o de preparo inclusive, devolve `nil`: medição com quadro em erro não vale.
        /// `terminou` vem de fora para o teste fazer um quadro falhar.
        func mede(
            lado: Int, terminou: (MTLCommandBuffer) -> Bool = { Pintor.terminou($0.status) }
        ) -> Estatistica? {
            let descricao = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Self.formato, width: lado, height: lado, mipmapped: false)
            descricao.usage = .renderTarget
            descricao.storageMode = .private
            guard let textura = aparelho.makeTexture(descriptor: descricao) else { return nil }
            let tamanho = SIMD2(repeating: Float(lado))
            var medidor: Medidor?
            for pose in [Medidor.poses[0]] + Medidor.poses {
                let inicio = ProcessInfo.processInfo.systemUptime
                guard let comandos = desenha(pose.numeros(tamanho: tamanho), em: textura)
                else { return nil }
                comandos.waitUntilCompleted()
                guard terminou(comandos) else { return nil }
                let tempo = (ProcessInfo.processInfo.systemUptime - inicio) * 1000
                // O primeiro tempo é o do quadro de preparo e fica fora da conta.
                medidor?.anota(tempo)
                medidor = medidor ?? Medidor(preparo: tempo)
            }
            return medidor?.estatistica
        }

        /// Verdadeiro só para o estado do comando que a placa terminou sem erro.
        nonisolated static func terminou(_ estado: MTLCommandBufferStatus) -> Bool {
            estado == .completed
        }
    }
#endif
