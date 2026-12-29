#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal
    import Testing

    @testable import M3ganVisual

    /// Uma janela que diz ter a escala que o teste quer, porque a tela da CI não é Retina.
    final class JanelaComEscala: NSWindow {
        var escala: CGFloat = 1
        override var backingScaleFactor: CGFloat { escala }
    }

    /// O que o teste responde no lugar da placa a cada quadro que ela termina, quantos ela já
    /// terminou e os fins de quadro que a thread da tela já atendeu. A placa pergunta e avisa
    /// de uma thread dela.
    final class Placa: @unchecked Sendable {
        private let trava = NSLock()
        private var respostas: [Bool] = []
        private var contados = 0
        private var marcadas: [Bool] = []

        /// Quantos quadros a placa já terminou.
        var terminados: Int { trava.withLock { contados } }

        /// Um item por fim de quadro que a thread da tela já atendeu, na ordem em que atendeu:
        /// se a vista tinha nova tentativa marcada logo depois de tratar aquele fim.
        var atendidos: [Bool] { trava.withLock { marcadas } }

        /// As respostas dos próximos quadros, na ordem em que terminam. Sem resposta combinada,
        /// o quadro terminou bem.
        func combina(_ novas: Bool...) { trava.withLock { respostas += novas } }

        /// Conta um quadro terminado e diz se ele terminou bem.
        func responde() -> Bool {
            trava.withLock {
                contados += 1
                return respostas.isEmpty ? true : respostas.removeFirst()
            }
        }

        /// O sinal de que a vista tratou o fim de um quadro, para pôr em `fimTratado`. A vista
        /// chama da thread da placa, depois de mandar à thread da tela o aviso do erro, se
        /// houve. A marca daqui entra na mesma fila, atrás do aviso: quando ela roda, a thread
        /// da tela já atendeu o aviso daquele quadro, e a marca anota o que a vista tem marcado.
        func sinal(de vista: VistaDoRosto) -> @Sendable () -> Void {
            return { [weak vista] in
                DispatchQueue.main.async { [weak vista] in
                    let marcada = MainActor.assumeIsolated { vista?.novaTentativa != nil }
                    self.trava.withLock { self.marcadas.append(marcada) }
                }
            }
        }
    }

    @MainActor
    @Suite(
        "Vista do rosto", .serialized,
        .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
    struct VistaDoRostoTests {
        static func janela(escala: CGFloat = 1) -> JanelaComEscala {
            _ = NSApplication.shared
            let janela = JanelaComEscala(
                contentRect: CGRect(x: 40, y: 40, width: 300, height: 300),
                styleMask: [.borderless], backing: .buffered, defer: false)
            janela.isReleasedWhenClosed = false
            janela.escala = escala
            return janela
        }

        static func vista(
            _ expressao: Expressao = .esperando, espera: TimeInterval = VistaDoRosto.espera
        ) throws -> VistaDoRosto {
            VistaDoRosto(
                frame: CGRect(x: 20, y: 20, width: 250, height: 250), pintor: try Pintor(),
                pose: Pose(expressao, semMovimento: true), espera: espera)
        }

        @Test("A camada é do Metal, com fundo transparente e os pixels da vista")
        func camada() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            // A vista já nasce com a camada do Metal, antes de entrar numa janela.
            #expect(vista.layer is CAMetalLayer)
            janela.contentView?.addSubview(vista)
            let camada = try #require(vista.layer as? CAMetalLayer)
            #expect(!camada.isOpaque)
            #expect(camada.pixelFormat == Pintor.formato)
            #expect(camada.device != nil)
            #expect(camada.contentsScale == 1)
            #expect(camada.drawableSize == CGSize(width: 250, height: 250))
            // O aviso de entrada na janela, sozinho, acerta o tamanho do desenho.
            camada.drawableSize = CGSize(width: 10, height: 10)
            vista.viewDidMoveToWindow()
            #expect(camada.drawableSize == CGSize(width: 250, height: 250))
        }

        @Test("Só desenha de novo quando a pose ou o tamanho muda")
        func soQuandoMuda() throws {
            let janela = Self.janela()
            defer { janela.orderOut(nil) }
            let vista = try Self.vista()
            janela.contentView?.addSubview(vista)
            janela.orderFrontRegardless()
            let pintor = vista.pintor
            #expect(pintor.desenhos == 1)
            // A mesma pose, o aviso de escala sem mudança e o mesmo tamanho não pedem desenho.
            vista.pose = Pose(.esperando, semMovimento: true)
            vista.viewDidChangeBackingProperties()
            vista.setFrameSize(NSSize(width: 250, height: 250))
            #expect(pintor.desenhos == 1)
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(pintor.desenhos == 2)
            vista.setFrameSize(NSSize(width: 200, height: 180))
            #expect(pintor.desenhos == 3)
            #expect(
                (vista.layer as? CAMetalLayer)?.drawableSize == CGSize(width: 200, height: 180))
            // Cinco poses seguidas, sem esperar a tela: cinco desenhos.
            for expressao in [Expressao.pensando, .trabalhando, .concluido, .parei, .surfe] {
                vista.pose = Pose(expressao, semMovimento: true)
            }
            #expect(pintor.desenhos == 8)
            // Todo desenho da vista vai para a tela.
            #expect(pintor.mostrados == 8)
        }

        @Test("Um desenho que não sai é tentado de novo três vezes, e depois o rosto espera")
        func novaTentativa() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            // Conta as tentativas de desenho, que aqui falham todas: a camada entrega o quadro,
            // com a textura do tamanho da vista, e o pintor devolve `nil`.
            let conta = Conta()
            let comQuadro = Conta()
            vista.tenta = { _, textura, tela in
                conta.vezes += 1
                if tela != nil, textura.width == 250, textura.height == 250 {
                    comQuadro.vezes += 1
                }
                return nil
            }
            var falha = Date()
            janela.contentView?.addSubview(vista)
            // A entrada na janela tenta o desenho uma vez só, por mais avisos que o AppKit mande.
            // O desenho falhou, e a vista marcou uma tentativa.
            #expect(conta.vezes == 1 && vista.novaTentativa != nil)
            var disparos = 0
            while let relogio = vista.novaTentativa, disparos < 10 {
                // O relógio dispara uma vez só, e cada disparo é uma tentativa.
                #expect(relogio.isValid && relogio.timeInterval == 0)
                // Cada nova tentativa fica marcada para uma espera depois da falha anterior.
                #expect(relogio.fireDate >= falha.addingTimeInterval(VistaDoRosto.espera))
                let antes = conta.vezes
                falha = Date()
                relogio.fire()
                disparos += 1
                #expect(conta.vezes == antes + 1)
            }
            // Depois de três novas tentativas, nada fica marcado: não vira desenho contínuo.
            #expect(conta.vezes == 4 && vista.novaTentativa == nil)
            #expect(disparos == 3)
            #expect(vista.pintor.desenhos == 0)
            // Toda tentativa chegou ao lugar do pintor com o quadro da camada na mão.
            #expect(comQuadro.vezes == 4)
            // A pose seguinte é outro desenho, com as tentativas dele.
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(conta.vezes == 5 && vista.novaTentativa != nil)
            // Quando o desenho volta a sair, a tentativa marcada deixa de existir.
            vista.tenta = nil
            try #require(vista.novaTentativa).fire()
            #expect(vista.novaTentativa == nil)
            #expect(vista.pintor.desenhos == 1 && vista.pintor.mostrados == 1)
        }

        @Test("Outra chamada do desenho desmarca a tentativa que estava marcada")
        func tentativaDesmarcada() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            vista.tenta = { _, _, _ in nil }
            janela.contentView?.addSubview(vista)
            let primeira = try #require(vista.novaTentativa)
            // A pose muda antes de o relógio disparar: a tentativa antiga é desmarcada.
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(!primeira.isValid)
            let segunda = try #require(vista.novaTentativa)
            #expect(segunda !== primeira && segunda.isValid)
            // Fora da janela, o relógio dispara e não desenha nem marca outra.
            vista.removeFromSuperview()
            segunda.fire()
            #expect(vista.novaTentativa == nil)
        }

        @Test("Se a camada não entrega o quadro, o rosto tenta de novo e desenha quando ela volta")
        func semQuadro() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            janela.contentView?.addSubview(vista)
            let camada = try #require(vista.layer as? CAMetalLayer)
            #expect(vista.pintor.desenhos == 1 && vista.novaTentativa == nil)
            // Sem a placa de vídeo, a camada não entrega o quadro.
            camada.device = nil
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(vista.pintor.desenhos == 1)
            let relogio = try #require(vista.novaTentativa)
            // Com a placa de volta, a nova tentativa desenha a pose que ficou devendo.
            camada.device = vista.pintor.aparelho
            relogio.fire()
            #expect(vista.pintor.desenhos == 2 && vista.pintor.mostrados == 2)
            #expect(vista.novaTentativa == nil)
        }

        /// Roda o laço principal até a condição valer, por no máximo `limite` segundos. É nele
        /// que o relógio da nova tentativa dispara. O modo é o do laço parado, se o teste não
        /// pedir outro.
        static func roda(
            por limite: TimeInterval = 4, modo: RunLoop.Mode = .default,
            ate pronto: () -> Bool = { false }
        ) {
            let fim = Date().addingTimeInterval(limite)
            while !pronto(), Date() < fim {
                // Sem nada marcado neste modo, o laço volta na hora: a pausa evita girar à toa.
                if !RunLoop.main.run(mode: modo, before: Date().addingTimeInterval(0.02)) {
                    Thread.sleep(forTimeInterval: 0.02)
                }
            }
        }

        @Test("A nova tentativa acontece sozinha, depois da espera, e as tentativas acabam")
        func tentativaSozinha() throws {
            let janela = Self.janela()
            // A espera é curta para o teste não segurar a thread da tela pelo tempo do app.
            let vista = try Self.vista(espera: 0.02)
            let conta = Conta()
            vista.tenta = { _, _, _ in
                conta.vezes += 1
                return nil
            }
            let antes = Date()
            janela.contentView?.addSubview(vista)
            let primeiras = conta.vezes
            // A entrada tentou uma vez só: as outras tentativas são as que o relógio traz.
            #expect(primeiras == 1)
            let relogio = try #require(vista.novaTentativa)
            // A espera é contada de quando o desenho falhou.
            #expect(relogio.fireDate >= antes.addingTimeInterval(0.02))
            // Ninguém chama o relógio: ele está no laço principal e dispara sozinho.
            Self.roda { conta.vezes > primeiras }
            #expect(conta.vezes > primeiras)
            Self.roda { vista.novaTentativa == nil }
            // Foram quatro tentativas, a da entrada e as três novas, e depois delas o rosto
            // espera: não vira desenho contínuo.
            #expect(conta.vezes == 4 && vista.novaTentativa == nil)
            // Cinco esperas depois, nenhuma tentativa a mais.
            Self.roda(por: 0.1)
            #expect(conta.vezes == 4)
        }

        @Test("A espera da nova tentativa vem de quem cria a vista, e a do app é de 0,25 s")
        func esperaDaVista() throws {
            #expect(VistaDoRosto.espera == 0.25)
            // Sem dizer a espera, como o app faz, vale a do app. Com ela dita, vale a dita.
            let doApp = VistaDoRosto(
                frame: CGRect(x: 20, y: 20, width: 250, height: 250), pintor: try Pintor(),
                pose: Pose(.esperando, semMovimento: true))
            let outra = try Self.vista(espera: 60)
            let casos: [(VistaDoRosto, TimeInterval)] = [(doApp, 0.25), (outra, 60)]
            for (vista, espera) in casos {
                let janela = Self.janela()
                vista.tenta = { _, _, _ in nil }
                let antes = Date()
                janela.contentView?.addSubview(vista)
                let depois = Date()
                let relogio = try #require(vista.novaTentativa)
                // O relógio nasceu entre os dois instantes, e dispara a uma espera dali. O teste
                // não espera por ele.
                #expect(relogio.fireDate >= antes.addingTimeInterval(espera))
                #expect(relogio.fireDate <= depois.addingTimeInterval(espera))
                relogio.invalidate()
            }
        }

        @Test("A nova tentativa dispara também com o laço principal ocupado por um menu ou arraste")
        func tentativaComOLacoOcupado() throws {
            let janela = Self.janela()
            let vista = try Self.vista(espera: 0.02)
            let conta = Conta()
            vista.tenta = { _, _, _ in
                conta.vezes += 1
                return nil
            }
            janela.contentView?.addSubview(vista)
            let primeiras = conta.vezes
            #expect(vista.novaTentativa != nil)
            // Com um menu aberto ou um arraste em curso, o laço principal roda neste modo.
            Self.roda(modo: .eventTracking) { conta.vezes > primeiras }
            #expect(conta.vezes > primeiras)
        }

        @Test("Voltar à pose já desenhada devolve as tentativas à pose que tinha falhado")
        func voltaAoDesenhado() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            janela.contentView?.addSubview(vista)
            #expect(vista.pintor.desenhos == 1 && vista.novaTentativa == nil)
            // A pose nova falha e gasta as três novas tentativas.
            vista.tenta = { _, _, _ in nil }
            vista.pose = Pose(.ouvindo, semMovimento: true)
            var disparos = 0
            while let relogio = vista.novaTentativa, disparos < 10 {
                relogio.fire()
                disparos += 1
            }
            #expect(disparos == 3 && vista.novaTentativa == nil)
            // O rosto volta à pose que está desenhada: nada a desenhar, nada marcado.
            vista.pose = Pose(.esperando, semMovimento: true)
            #expect(vista.novaTentativa == nil)
            // A pose que tinha falhado é pedida de novo, falha e tem nova tentativa marcada.
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(vista.novaTentativa != nil)
            #expect(vista.pintor.desenhos == 1)
        }

        @Test("A pose que muda fora da janela é outro desenho, com as tentativas dele")
        func poseMudaForaDaJanela() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            let conta = Conta()
            vista.tenta = { _, _, _ in
                conta.vezes += 1
                return nil
            }
            janela.contentView?.addSubview(vista)
            // A entrada tenta uma vez, e o desenho gasta as três novas tentativas dele.
            #expect(conta.vezes == 1)
            var disparos = 0
            while let relogio = vista.novaTentativa, disparos < 10 {
                relogio.fire()
                disparos += 1
            }
            #expect(disparos == 3 && conta.vezes == 4)
            #expect(vista.novaTentativa == nil)
            // Sair da janela e voltar com a mesma pose não devolve as tentativas: a entrada tenta
            // o desenho uma vez, e nada fica marcado.
            vista.removeFromSuperview()
            janela.contentView?.addSubview(vista)
            #expect(conta.vezes == 5)
            #expect(vista.novaTentativa == nil)
            // Fora da janela, a pose muda e volta. Ali o rosto não desenha nem marca tentativa.
            vista.removeFromSuperview()
            vista.pose = Pose(.ouvindo, semMovimento: true)
            vista.pose = Pose(.esperando, semMovimento: true)
            #expect(conta.vezes == 5)
            #expect(vista.novaTentativa == nil)
            // De volta à janela, a entrada tenta uma vez, o desenho falha de novo e tem nova
            // tentativa marcada.
            janela.contentView?.addSubview(vista)
            #expect(conta.vezes == 6)
            #expect(vista.novaTentativa != nil)
        }

        @Test("O aviso repetido do AppKit não é outro pedido de desenho")
        func avisoRepetido() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            let conta = Conta()
            vista.tenta = { _, _, _ in
                conta.vezes += 1
                return nil
            }
            janela.contentView?.addSubview(vista)
            let relogio = try #require(vista.novaTentativa)
            #expect(conta.vezes == 1)
            // Os três avisos de novo, com a mesma janela, a mesma escala e o mesmo tamanho:
            // nenhuma tentativa a mais, e a tentativa marcada é a mesma e segue valendo.
            vista.viewDidMoveToWindow()
            vista.viewDidChangeBackingProperties()
            vista.setFrameSize(NSSize(width: 250, height: 250))
            #expect(conta.vezes == 1)
            #expect(vista.novaTentativa === relogio && relogio.isValid)
            // Com as três novas tentativas gastas, o aviso repetido também não tenta de novo.
            var disparos = 0
            while let marcado = vista.novaTentativa, disparos < 10 {
                marcado.fire()
                disparos += 1
            }
            #expect(disparos == 3 && conta.vezes == 4)
            vista.viewDidMoveToWindow()
            vista.viewDidChangeBackingProperties()
            vista.setFrameSize(NSSize(width: 250, height: 250))
            #expect(conta.vezes == 4 && vista.novaTentativa == nil)
        }

        @Test("O aviso com outra escala, outro tamanho ou outra janela pede o desenho na hora")
        func avisoComMudanca() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            let conta = Conta()
            vista.tenta = { _, _, _ in
                conta.vezes += 1
                return nil
            }
            janela.contentView?.addSubview(vista)
            let primeira = try #require(vista.novaTentativa)
            #expect(conta.vezes == 1)
            // Outra escala: a tentativa marcada deixa de valer, e o desenho é tentado na hora.
            janela.escala = 2
            vista.viewDidChangeBackingProperties()
            #expect(conta.vezes == 2 && !primeira.isValid)
            let segunda = try #require(vista.novaTentativa)
            #expect(segunda !== primeira && segunda.isValid)
            // Outro tamanho.
            vista.setFrameSize(NSSize(width: 200, height: 180))
            #expect(conta.vezes == 3 && !segunda.isValid)
            let terceira = try #require(vista.novaTentativa)
            #expect(terceira.isValid)
            // Outra janela, com a mesma escala e o mesmo tamanho: é outra entrada, e a vista
            // tenta uma vez.
            let outra = Self.janela(escala: 2)
            outra.contentView?.addSubview(vista)
            #expect(conta.vezes == 4 && !terceira.isValid)
            #expect(vista.novaTentativa != nil)
        }

        /// Espera a condição valer sem prender a thread da tela: entre uma conferência e outra,
        /// ela atende o aviso que a placa mandou. Falso se o prazo acaba antes. O prazo só serve
        /// para o teste não travar: quem diz a hora de conferir é a condição.
        static func aguarda(por limite: TimeInterval = 20, _ pronto: () -> Bool) async -> Bool {
            let fim = Date().addingTimeInterval(limite)
            while !pronto() {
                guard Date() < fim else { return false }
                try? await Task.sleep(for: .milliseconds(2))
            }
            return true
        }

        /// Espera a condição valer sem soltar a thread da tela: o aviso que a placa mandar para
        /// ela fica na fila. Falso se o prazo acaba antes.
        static func segura(por limite: TimeInterval = 20, _ pronto: () -> Bool) -> Bool {
            let fim = Date().addingTimeInterval(limite)
            while !pronto() {
                guard Date() < fim else { return false }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return true
        }

        @Test(
            "Com erro da placa no quadro da tela, o rosto percebe e tenta de novo três vezes",
            .timeLimit(.minutes(1)))
        func erroDaPlaca() async throws {
            let janela = Self.janela()
            // A espera é longa para o relógio não disparar sozinho: quem dispara é o teste.
            let vista = try Self.vista(espera: 3600)
            let placa = Placa()
            // A placa desenha de verdade. O que o teste troca é a resposta dela sobre o comando.
            vista.terminou = { _ in placa.responde() }
            vista.fimTratado = placa.sinal(de: vista)
            placa.combina(false, false, false, false)
            janela.contentView?.addSubview(vista)
            let pintor = vista.pintor
            // Na entrega, o quadro conta como desenhado e nada fica marcado. A vista não espera
            // a placa.
            #expect(pintor.desenhos == 1 && vista.novaTentativa == nil)
            for tentativa in 1...3 {
                // A thread da tela atende o aviso do erro, e o rosto marca a nova tentativa.
                let atendeu = await Self.aguarda { placa.atendidos.count == tentativa }
                #expect(atendeu && placa.atendidos.last == true)
                let relogio = try #require(vista.novaTentativa)
                #expect(relogio.isValid && relogio.timeInterval == 0)
                // O quadro com erro deixou de contar como desenhado: a nova tentativa desenha.
                relogio.fire()
                #expect(pintor.desenhos == 1 + tentativa && vista.novaTentativa == nil)
            }
            // O quarto quadro também termina com erro, e depois dele o rosto espera: não vira
            // desenho contínuo.
            let quarto = await Self.aguarda { placa.atendidos.count == 4 }
            #expect(quarto && placa.atendidos == [true, true, true, false])
            #expect(vista.novaTentativa == nil)
            #expect(pintor.desenhos == 4 && pintor.mostrados == 4)
            // A pose seguinte é outro desenho. A placa termina bem, e ele fica contado.
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(pintor.desenhos == 5)
            let quinto = await Self.aguarda { placa.atendidos.count == 5 }
            #expect(quinto && placa.atendidos.last == false && vista.novaTentativa == nil)
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(pintor.desenhos == 5)
        }

        @Test(
            "O quadro que a placa termina bem segue contado como desenhado, sem nova tentativa",
            .timeLimit(.minutes(1)))
        func placaTerminaBem() async throws {
            let janela = Self.janela()
            let vista = try Self.vista(espera: 3600)
            let placa = Placa()
            // A resposta é a da placa de verdade. O teste só põe o sinal do fim do quadro.
            vista.fimTratado = placa.sinal(de: vista)
            janela.contentView?.addSubview(vista)
            let atendeu = await Self.aguarda { placa.atendidos.count == 1 }
            #expect(atendeu && placa.atendidos == [false] && vista.novaTentativa == nil)
            // O quadro continua contado: a mesma pose não pede desenho.
            vista.pose = Pose(.esperando, semMovimento: true)
            #expect(vista.pintor.desenhos == 1)
        }

        @Test("Sem a troca do teste, a resposta é da placa: o comando nunca enviado não terminou")
        func respostaDaPlaca() throws {
            let vista = try Self.vista()
            // A resposta que o app usa lê o estado que a placa dá ao comando. Um comando que
            // nunca foi enviado não chega à placa, e a resposta não pode ser que ele terminou bem.
            let parado = try #require(
                vista.pintor.aparelho.makeCommandQueue()?.makeCommandBuffer())
            #expect(!vista.terminou(parado))
        }

        @Test("A vista entrega o quadro e volta sem esperar a placa terminar o comando")
        func semEsperarAPlaca() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            let voltou = DispatchSemaphore(value: 0)
            let livre = DispatchSemaphore(value: 0)
            // A placa pergunta de uma thread dela, quando termina o comando. A resposta espera a
            // vista voltar do desenho, por até 5 s, e só avisa o teste se a encontrou de volta.
            vista.terminou = { _ in
                if voltou.wait(timeout: .now() + 5) == .success {
                    // O sinal fica para o comando seguinte, se a entrada desenhar mais de um.
                    voltou.signal()
                    livre.signal()
                }
                return true
            }
            janela.contentView?.addSubview(vista)
            voltou.signal()
            // Se a vista esperasse a placa terminar, a thread da tela estaria presa enquanto a
            // resposta espera por ela: o prazo da resposta acabaria, e este aviso não viria.
            #expect(livre.wait(timeout: .now() + 20) == .success)
        }

        @Test(
            "O erro de um quadro que já deu lugar a outro não desfaz o quadro novo",
            .timeLimit(.minutes(1)))
        func erroDeQuadroAntigo() async throws {
            let janela = Self.janela()
            let vista = try Self.vista(espera: 3600)
            let placa = Placa()
            vista.terminou = { _ in placa.responde() }
            vista.fimTratado = placa.sinal(de: vista)
            // Só o primeiro quadro termina com erro.
            placa.combina(false)
            janela.contentView?.addSubview(vista)
            // A placa termina o primeiro quadro, mas a thread da tela ainda não atendeu o aviso
            // do erro quando a pose muda e o quadro novo é entregue.
            let primeiro = Self.segura { placa.terminados == 1 }
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(primeiro && vista.pintor.desenhos == 2 && placa.atendidos.isEmpty)
            let segundo = await Self.aguarda { placa.atendidos.count == 2 }
            // O aviso antigo não marcou nova tentativa, e o quadro novo segue contado.
            #expect(segundo && placa.atendidos == [false, false] && vista.novaTentativa == nil)
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(vista.pintor.desenhos == 2)
        }

        @Test(
            "Com uma nova tentativa já marcada, o erro do quadro anterior não marca outra",
            .timeLimit(.minutes(1)))
        func erroComTentativaMarcada() async throws {
            let janela = Self.janela()
            let vista = try Self.vista(espera: 3600)
            let placa = Placa()
            vista.terminou = { _ in placa.responde() }
            vista.fimTratado = placa.sinal(de: vista)
            placa.combina(false)
            janela.contentView?.addSubview(vista)
            // O primeiro quadro está entregue. A pose muda, e o desenho novo não sai.
            vista.tenta = { _, _, _ in nil }
            vista.pose = Pose(.ouvindo, semMovimento: true)
            let marcada = try #require(vista.novaTentativa)
            // A thread da tela ainda não atendeu o aviso do erro do primeiro quadro. Quando
            // atende, a tentativa marcada é a mesma e segue valendo.
            #expect(placa.atendidos.isEmpty)
            let atendeu = await Self.aguarda { placa.atendidos.count == 1 }
            #expect(atendeu && placa.atendidos == [true])
            #expect(vista.novaTentativa === marcada && marcada.isValid)
            // A conta é a do desenho novo, que já tinha uma falha: são três novas tentativas.
            var disparos = 0
            while let relogio = vista.novaTentativa, disparos < 10 {
                relogio.fire()
                disparos += 1
            }
            #expect(disparos == 3 && vista.novaTentativa == nil)
            // O primeiro quadro deixou de contar como desenhado: de volta à pose dele, com o
            // desenho saindo de novo, o rosto desenha.
            vista.tenta = nil
            vista.pose = Pose(.esperando, semMovimento: true)
            #expect(vista.pintor.desenhos == 2)
        }

        @Test("Numa tela com o dobro dos pixels, o desenho tem o dobro de lado")
        func retina() throws {
            let janela = Self.janela(escala: 2)
            let vista = try Self.vista()
            janela.contentView?.addSubview(vista)
            let camada = try #require(vista.layer as? CAMetalLayer)
            #expect(camada.contentsScale == 2)
            #expect(camada.drawableSize == CGSize(width: 500, height: 500))
            #expect(vista.pintor.desenhos == 1)
            // A janela vai para uma tela comum: o desenho é refeito com os pixels dela.
            janela.escala = 1
            vista.viewDidChangeBackingProperties()
            #expect(camada.contentsScale == 1)
            #expect(camada.drawableSize == CGSize(width: 250, height: 250))
            #expect(vista.pintor.desenhos == 2)
        }

        @Test("Fora de uma janela, não desenha. Ao entrar, desenha a pose que estiver valendo")
        func foraDaJanela() throws {
            let janela = Self.janela()
            let vista = try Self.vista()
            let pintor = vista.pintor
            vista.pose = Pose(.ouvindo, semMovimento: true)
            #expect(pintor.desenhos == 0)
            janela.contentView?.addSubview(vista)
            #expect(pintor.desenhos == 1)
            vista.removeFromSuperview()
            vista.pose = Pose(.pensando, semMovimento: true)
            #expect(pintor.desenhos == 1)
            janela.contentView?.addSubview(vista)
            #expect(pintor.desenhos == 2)
            #expect(pintor.mostrados == 2)
        }
    }
#endif
