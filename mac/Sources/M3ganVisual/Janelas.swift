#if canImport(AppKit)
    import AppKit
    import M3ganPresenca

    /// As janelas transparentes do app: uma por monitor, refeitas quando um monitor entra, sai
    /// ou muda de lugar.
    ///
    /// O relógio de 60 Hz, o aviso de mudança de monitor e a ordem de mostrar, esconder e
    /// refazer partem do `OverlayController` do Freefall, em
    /// `vendor/freefall/app/Sources/FreefallClient/UI/Overlay.swift`. Copyright (c) 2026 Freefall
    /// contributors, licença MIT, com o aviso inteiro em `vendor/freefall/LICENSE`. Aqui a lista
    /// de monitores vem de fora e o relógio só roda enquanto há controle na tela.
    @MainActor
    public final class Janelas {
        /// O `frame` e o `visibleFrame` de um monitor, nas medidas do macOS.
        typealias Monitor = (tela: CGRect, visivel: CGRect)

        private let monitores: @MainActor () -> [Monitor]
        /// Fora do modo de teste, as janelas ficam vazias e nunca aceitam o mouse.
        private let teste: Bool
        /// Quem cria o desenho do rosto. Vem de fora para o teste trocar.
        private let fabrica: @MainActor () throws(ErroDoRosto) -> Pintor
        private var pintor: Pintor?
        /// Por que o rosto não aparece no modo de teste, quando não aparece. O app segue sem ele.
        private(set) var erroDoRosto: ErroDoRosto?
        /// Escreve uma linha na saída de erro. Vem de fora para o teste ler o que saiu.
        private let escreve: @MainActor (String) -> Void
        private(set) var paineis: [JanelaTransparente] = []
        private(set) var relogio: Timer?
        private var aviso: NSObjectProtocol?

        /// Os controles que recebem clique, com a origem no canto de cima do monitor principal.
        /// Com a lista vazia, o mouse passa sempre e o ponteiro deixa de ser acompanhado.
        public internal(set) var controles: [CGRect] = [] {
            didSet { acompanha() }
        }

        /// O que as janelas mostram enquanto ela trabalha: a moldura no monitor da ação e a
        /// marca no alvo do passo.
        public struct Trabalho: Equatable, Sendable {
            /// O monitor da ação, na ordem de `areas`.
            public var monitor: Int
            /// O alvo do passo atual, com a origem no canto de cima do monitor principal, como
            /// em `areas`. `nil` entre um passo e outro.
            public var alvo: CGRect?
            /// O verbo do passo. `nil` na ação que ainda não tem verbo aprovado.
            public var verbo: Verbo?

            public init(monitor: Int, alvo: CGRect? = nil, verbo: Verbo? = nil) {
                self.monitor = monitor
                self.alvo = alvo
                self.verbo = verbo
            }
        }

        /// `nil` fora do trabalho. A troca vale na mesma chamada, sem animação: quem para a
        /// tarefa põe `nil` aqui, e a moldura e a marca saem na hora. Esconder as janelas não
        /// mexe neste valor.
        public var trabalho: Trabalho? {
            didSet { marca() }
        }
        private var vistaDoTrabalho: VistaDoTrabalho?

        /// O que as janelas mostram no pedido de confirmação: o véu em todos os monitores e, no
        /// da ação, o recorte e o botão aceso.
        public struct Pedido: Equatable, Sendable {
            /// O monitor da ação, na ordem de `areas`.
            public var monitor: Int
            /// O resultado da conta do lugar na área desse monitor.
            public var lugar: Lugar

            public init(monitor: Int, lugar: Lugar) {
                self.monitor = monitor
                self.lugar = lugar
            }
        }

        /// `nil` fora do pedido de confirmação. A troca vale na mesma chamada, sem animação: quem
        /// para a tarefa ou recusa o envio põe `nil` aqui, e o véu, o recorte e os contornos saem
        /// na hora. Esconder as janelas não mexe neste valor.
        public var pedido: Pedido? {
            didSet { marca() }
        }
        private var veus: [VistaDoPedido] = []

        /// O braço que as janelas mostram enquanto ela trabalha e no pedido de confirmação.
        public struct Apontando: Equatable, Sendable {
            /// O monitor da ação, na ordem de `areas`.
            public var monitor: Int
            /// O resultado da conta do braço, com a origem das medidas de `areas`.
            public var braco: Braco
            /// O anel do cotovelo é vermelho no pedido de confirmação e amarelo no trabalho.
            public var noPedido: Bool

            public init(monitor: Int, braco: Braco, noPedido: Bool) {
                self.monitor = monitor
                self.braco = braco
                self.noPedido = noPedido
            }
        }

        /// `nil` sem braço: fora do trabalho e do pedido, e quando a conta do braço não devolve
        /// um. A troca vale na mesma chamada, sem animação: quem para a tarefa põe `nil` aqui, e
        /// o braço sai na hora. Esconder as janelas não mexe neste valor.
        public var braco: Apontando? {
            didSet { marca() }
        }
        private var vistaDoBraco: VistaDoBraco?

        /// O modo de teste liga com `--teste` na linha de comando do app.
        public convenience init(argumentos: [String] = ProcessInfo.processInfo.arguments) {
            self.init(teste: argumentos.contains("--teste")) {
                NSScreen.screens.map { (tela: $0.frame, visivel: $0.visibleFrame) }
            }
        }

        /// Os monitores vêm de fora para o teste trocar a lista sem trocar de máquina. O
        /// principal é o primeiro, como em `NSScreen.screens`.
        init(
            teste: Bool,
            rosto: @escaping @MainActor () throws(ErroDoRosto) -> Pintor = {
                () throws(ErroDoRosto) in try Pintor()
            },
            escreve: @escaping @MainActor (String) -> Void = { linha in
                FileHandle.standardError.write(Data((linha + "\n").utf8))
            },
            monitores: @escaping @MainActor () -> [Monitor]
        ) {
            self.teste = teste
            fabrica = rosto
            self.escreve = escreve
            self.monitores = monitores
        }

        /// A altura do monitor principal, onde fica a origem das medidas do macOS.
        private var principal: CGFloat { monitores().first?.tela.height ?? 0 }

        /// A área de cada monitor para a conta do lugar, na ordem das janelas.
        public var areas: [AreaDoMonitor] {
            let principal = principal
            return monitores().map {
                AreaDoMonitor(tela: $0.tela, visivel: $0.visivel, principal: principal)
            }
        }

        public func mostra() {
            refaz()
            guard aviso == nil else { return }
            aviso = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refaz() }
            }
        }

        public func esconde() {
            if let aviso { NotificationCenter.default.removeObserver(aviso) }
            aviso = nil
            fecha()
        }

        /// Fecha todas e abre uma por monitor. Não sobra janela de monitor que saiu.
        func refaz() {
            fecha()
            let principal = principal
            let monitores = monitores()
            // O shader é compilado uma vez só, na primeira vez em que o rosto vai aparecer.
            if teste, pintor == nil, erroDoRosto == nil {
                do throws(ErroDoRosto) { pintor = try fabrica() } catch {
                    erroDoRosto = error
                    escreve(Self.linha(error))
                }
            }
            paineis = monitores.enumerated().map { indice, monitor in
                let janela = JanelaTransparente(quadro: monitor.tela)
                if teste {
                    let conteudo = Self.conteudoDeTeste(em: monitor.tela.size)
                    // O rosto de teste fica só no monitor principal.
                    if indice == 0, let pintor {
                        conteudo.addSubview(
                            VistaDoRosto(
                                frame: Self.rostoDeTeste(em: conteudo.frame), pintor: pintor,
                                pose: Pose(.esperando, semMovimento: true)))
                    }
                    janela.contentView = conteudo
                }
                janela.orderFrontRegardless()
                return janela
            }
            marca()
            guard teste else { return }
            controles = monitores.map {
                let botao = Self.botaoDeTeste(em: $0.tela)
                return CGRect(
                    x: botao.minX, y: principal - botao.maxY, width: botao.width,
                    height: botao.height)
            }
        }

        /// O erro do rosto numa linha só, para quem abriu o app com `--teste` e não viu o rosto.
        /// O texto do Metal vem com uma linha por erro.
        static func linha(_ erro: ErroDoRosto) -> String {
            switch erro {
            case .semMetal:
                "O rosto não aparece: a máquina não tem placa de vídeo que o Metal use."
            case .shader(let texto):
                "O rosto não aparece: o shader não compilou. "
                    + texto.split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            }
        }

        /// Os controles das janelas fechadas deixam de valer, para nenhum clique ficar preso
        /// num lugar onde já não há controle.
        private func fecha() {
            paineis.forEach { $0.orderOut(nil) }
            paineis = []
            controles = []
            marca()
        }

        /// Tira a moldura, a marca, o braço e o véu de onde estavam. Durante o trabalho, desenha a
        /// moldura e a marca de novo na janela do monitor da ação, por cima do que ela já mostra.
        /// No pedido de confirmação, desenha o véu de novo em cada janela. Com braço, ele volta
        /// para a janela do monitor da ação.
        private func marca() {
            vistaDoTrabalho?.removeFromSuperview()
            vistaDoTrabalho = nil
            let areas = areas
            // O braço entra antes do véu. Os dois vão para baixo do que a janela já mostra, e
            // assim o véu fica atrás do braço.
            aponta(areas)
            escurece(areas)
            guard let trabalho, paineis.indices.contains(trabalho.monitor),
                areas.indices.contains(trabalho.monitor),
                let conteudo = paineis[trabalho.monitor].contentView
            else { return }
            // A vista mede a partir do canto de cima da janela, e as áreas e o alvo, a partir do
            // canto de cima do monitor principal.
            let janela = paineis[trabalho.monitor].frame
            let (x, y) = (-janela.minX, janela.maxY - principal)
            let vista = VistaDoTrabalho(
                frame: conteudo.bounds, area: areas[trabalho.monitor].area.offsetBy(dx: x, dy: y),
                alvo: trabalho.alvo?.offsetBy(dx: x, dy: y), verbo: trabalho.verbo)
            conteudo.addSubview(vista)
            vistaDoTrabalho = vista
        }

        /// Tira o braço de onde estava. Com braço, desenha-o de novo na janela do monitor da
        /// ação, por baixo do que ela já mostra: o rosto, a etiqueta e a moldura ficam na frente
        /// dele. A janela sem área fica sem braço.
        private func aponta(_ areas: [AreaDoMonitor]) {
            vistaDoBraco?.removeFromSuperview()
            vistaDoBraco = nil
            guard let braco, paineis.indices.contains(braco.monitor),
                areas.indices.contains(braco.monitor),
                let conteudo = paineis[braco.monitor].contentView
            else { return }
            let cor = braco.noPedido ? Paleta.vermelho : Paleta.amarelo
            let vista = VistaDoBraco(
                frame: conteudo.bounds, braco: braco.braco,
                anel: NSColor(
                    srgbRed: CGFloat(cor.x), green: CGFloat(cor.y), blue: CGFloat(cor.z), alpha: 1),
                teto: areas[braco.monitor].area.minY)
            // A vista mede como a conta do braço: a partir do canto de cima do monitor principal.
            let janela = paineis[braco.monitor].frame
            vista.bounds.origin = CGPoint(x: janela.minX, y: principal - janela.maxY)
            conteudo.addSubview(vista, positioned: .below, relativeTo: nil)
            vistaDoBraco = vista
        }

        /// Tira o véu de todas as janelas. No pedido de confirmação, põe um em cada uma, por
        /// baixo do que ela já mostra: o rosto, a etiqueta e a moldura ficam acesos.
        private func escurece(_ areas: [AreaDoMonitor]) {
            veus.forEach { $0.removeFromSuperview() }
            veus = []
            guard let pedido else { return }
            // As contas medem a partir do canto de cima do monitor principal, e o macOS dá o
            // quadro das janelas de baixo para cima. A janela sem área fica sem véu.
            let principal = principal
            let monitores: [Veu.Monitor] = zip(paineis, areas).map { janela, area in
                let quadro = janela.frame
                let naConta = CGRect(
                    x: quadro.minX, y: principal - quadro.maxY, width: quadro.width,
                    height: quadro.height)
                return (janela: naConta, area: area.area)
            }
            let cada = Veu.deCadaJanela(pedido.lugar, monitor: pedido.monitor, monitores: monitores)
            for (janela, veu) in zip(paineis, cada) {
                guard let veu, let conteudo = janela.contentView else { continue }
                let vista = VistaDoPedido(frame: conteudo.bounds, veu: veu)
                conteudo.addSubview(vista, positioned: .below, relativeTo: nil)
                veus.append(vista)
            }
        }

        /// Liga o mouse das janelas só com o ponteiro em cima de um controle.
        func passo() {
            let lugar = NSEvent.mouseLocation
            let aceita = EntradaNaJanela.aceitaMouse(
                ponteiro: CGPoint(x: lugar.x, y: principal - lugar.y), controles: controles)
            for janela in paineis where janela.ignoresMouseEvents == aceita {
                janela.ignoresMouseEvents = !aceita
            }
        }

        /// Com controle na tela, olha o ponteiro 60 vezes por segundo. Sem controle, para.
        private func acompanha() {
            passo()
            if controles.isEmpty {
                relogio?.invalidate()
                relogio = nil
            } else if relogio == nil {
                let novo = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.passo() }
                }
                RunLoop.main.add(novo, forMode: .common)
                relogio = novo
            }
        }

        /// O lugar do botão de teste de um monitor, nas medidas do macOS: perto do canto de
        /// baixo, à direita.
        static func botaoDeTeste(em tela: CGRect) -> CGRect {
            CGRect(x: tela.maxX - 220, y: tela.minY + 84, width: 120, height: 32)
        }

        /// O lugar do rosto de teste: 250 pontos de lado, acima do retângulo do botão. É
        /// provisório. O lugar de verdade vem da conta do lugar, na #136.
        static func rostoDeTeste(em tela: CGRect) -> CGRect {
            CGRect(x: tela.maxX - 290, y: tela.minY + 176, width: 250, height: 250)
        }

        /// O que cada janela mostra no modo de teste, só para conferir o clique: um retângulo
        /// amarelo com um botão sem texto e sem ação, que fica marcado quando recebe o clique.
        /// A etiqueta vem numa issue seguinte. A moldura e a marca não fazem parte do modo de
        /// teste: aparecem com `trabalho`.
        private static func conteudoDeTeste(em tamanho: CGSize) -> NSView {
            let inteiro = CGRect(origin: .zero, size: tamanho)
            let fundo = NSView(frame: inteiro)
            let quadro = NSView(frame: botaoDeTeste(em: inteiro).insetBy(dx: -60, dy: -44))
            let cor = Paleta.amarelo
            quadro.wantsLayer = true
            quadro.layer?.borderWidth = 2
            quadro.layer?.borderColor =
                NSColor(
                    srgbRed: CGFloat(cor.x), green: CGFloat(cor.y), blue: CGFloat(cor.z), alpha: 1
                ).cgColor
            let botao = NSButton(title: "", target: nil, action: nil)
            botao.setButtonType(.pushOnPushOff)
            botao.frame = botaoDeTeste(em: inteiro)
            fundo.addSubview(quadro)
            fundo.addSubview(botao)
            return fundo
        }
    }
#endif
