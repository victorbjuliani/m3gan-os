#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal
    import Testing

    @testable import M3ganVisual

    /// A lista de monitores que o teste troca no meio do caminho. A parte à vista de cada um é
    /// menor que ele, para a janela não poder sair dela.
    @MainActor
    final class MonitoresDeTeste {
        var lista: [Janelas.Monitor]

        init(_ quadros: [CGRect]) {
            lista = quadros.map { (tela: $0, visivel: $0.insetBy(dx: 0, dy: 10)) }
        }
    }

    /// Conta quantas vezes o desenho do rosto foi pedido.
    @MainActor
    final class Conta {
        var vezes = 0
    }

    /// Guarda as linhas que iriam para a saída de erro.
    @MainActor
    final class Linhas {
        var escritas: [String] = []
    }

    @MainActor
    @Suite("Janelas por monitor", .serialized)
    struct JanelasTests {
        /// O principal, de 600 por 400, e um segundo à direita, que começa 40 pontos acima.
        static let um = CGRect(x: 0, y: 0, width: 600, height: 400)
        static let outro = CGRect(x: 600, y: 40, width: 500, height: 300)
        /// Um controle que cobre o ponteiro, onde quer que ele esteja na máquina do teste.
        static let tudo = CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
        /// Um controle onde o ponteiro nunca está.
        static let longe = CGRect(x: 90_000, y: 90_000, width: 10, height: 10)

        static func janelas(_ quadros: CGRect...) -> (Janelas, MonitoresDeTeste) {
            _ = NSApplication.shared
            let monitores = MonitoresDeTeste(quadros)
            return (Janelas(teste: true) { monitores.lista }, monitores)
        }

        static func botoes(_ janela: NSWindow) -> [NSView] {
            (janela.contentView?.subviews ?? []).filter { $0 is NSButton }
        }

        /// Avisa da mudança de monitor como o macOS avisa e espera o aviso chegar.
        static func avisa(ate pronto: () -> Bool) async throws {
            NotificationCenter.default.post(
                name: NSApplication.didChangeScreenParametersNotification, object: nil)
            for _ in 0..<200 where !pronto() {
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        @Test("Abre uma janela à vista em cada monitor, do tamanho dele")
        func umaPorMonitor() {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.paineis.map(\.frame) == [Self.um, Self.outro])
            #expect(janelas.paineis.allSatisfy { $0.isVisible })
        }

        @Test("Quando um monitor sai, a janela dele fecha e não sobra nenhuma")
        func monitorQueSai() async throws {
            let (janelas, monitores) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            let antigas = janelas.paineis
            monitores.lista.removeLast()
            try await Self.avisa { janelas.paineis.count == 1 }
            #expect(janelas.paineis.map(\.frame) == [Self.um])
            #expect(janelas.paineis.allSatisfy { $0.isVisible })
            #expect(antigas.allSatisfy { !$0.isVisible })
        }

        @Test("Quando um monitor entra ou muda de lugar, as janelas acompanham")
        func monitorQueEntra() async throws {
            let (janelas, monitores) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let mudado = Self.outro.offsetBy(dx: 60, dy: 20)
            monitores.lista = MonitoresDeTeste([Self.um, mudado]).lista
            try await Self.avisa { janelas.paineis.count == 2 }
            #expect(janelas.paineis.map(\.frame) == [Self.um, mudado])
            #expect(janelas.paineis.allSatisfy { $0.isVisible })
        }

        @Test(
            "Depois de esconder, um aviso de monitor não reabre janela, nem tendo mostrado duas vezes"
        )
        func escondida() async throws {
            let (janelas, _) = Self.janelas(Self.um)
            janelas.mostra()
            janelas.mostra()
            #expect(janelas.paineis.count == 1)
            janelas.esconde()
            try await Self.avisa { false }
            #expect(janelas.paineis.isEmpty)
        }

        @Test("Mostrar de novo depois de esconder volta a acompanhar os monitores")
        func mostraDeNovo() async throws {
            let (janelas, monitores) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.esconde()
            janelas.mostra()
            monitores.lista.removeLast()
            try await Self.avisa { janelas.paineis.count == 1 }
            #expect(janelas.paineis.map(\.frame) == [Self.um])
        }

        @Test("Refazer e esconder tiram as janelas antigas da tela")
        func antigasSaem() {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            janelas.mostra()
            let primeiras = janelas.paineis
            #expect(primeiras.count == 2)
            janelas.refaz()
            #expect(primeiras.allSatisfy { !$0.isVisible })
            let segundas = janelas.paineis
            #expect(segundas.count == 2)
            #expect(segundas.allSatisfy { $0.isVisible })
            #expect(zip(primeiras, segundas).allSatisfy { $0 !== $1 })
            janelas.esconde()
            #expect(segundas.allSatisfy { !$0.isVisible })
            #expect(janelas.paineis.isEmpty)
        }

        @Test("Fora do modo de teste, as janelas abrem vazias, sem controle e sem relógio")
        func semTeste() {
            _ = NSApplication.shared
            let janelas = Janelas(teste: false) { [(tela: Self.um, visivel: Self.um)] }
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.paineis.map(\.frame) == [Self.um])
            #expect(janelas.paineis.allSatisfy { $0.isVisible && $0.ignoresMouseEvents })
            #expect(janelas.paineis.allSatisfy { ($0.contentView?.subviews ?? []).isEmpty })
            #expect(janelas.controles.isEmpty)
            #expect(janelas.relogio == nil)
        }

        static func rostos(_ janela: NSWindow) -> [VistaDoRosto] {
            (janela.contentView?.subviews ?? []).compactMap { $0 as? VistaDoRosto }
        }

        @Test("No modo de teste, o rosto fica só no monitor principal, e o shader compila uma vez")
        func rostoDeTeste() async throws {
            _ = NSApplication.shared
            let monitores = MonitoresDeTeste([Self.um, Self.outro])
            let conta = Conta()
            let janelas = Janelas(
                teste: true,
                rosto: { () throws(ErroDoRosto) in
                    conta.vezes += 1
                    return try Pintor()
                }
            ) { monitores.lista }
            defer { janelas.esconde() }
            janelas.mostra()
            // Sem Metal na máquina, as janelas abrem sem o rosto, e o erro diz por quê.
            let comMetal = MTLCreateSystemDefaultDevice() != nil
            let erro: ErroDoRosto? = comMetal ? nil : .semMetal
            #expect(janelas.erroDoRosto == erro)
            #expect(janelas.paineis.map { Self.rostos($0).count } == [comMetal ? 1 : 0, 0])
            #expect(janelas.paineis.allSatisfy { Self.botoes($0).count == 1 })
            let rosto = Self.rostos(janelas.paineis[0]).first
            if let rosto {
                // 250 pontos de lado, a 40 da borda direita e 176 acima da de baixo.
                #expect(rosto.frame == CGRect(x: 310, y: 176, width: 250, height: 250))
                #expect(rosto.pose == Pose(.esperando, semMovimento: true))
                // Com o relógio do ponteiro rodando, o rosto parado não é desenhado de novo.
                #expect(janelas.relogio != nil)
                try await Task.sleep(for: .milliseconds(150))
                #expect(rosto.pintor.desenhos == 1)
                #expect(rosto.pintor.mostrados == 1)
            }
            monitores.lista.removeLast()
            try await Self.avisa { janelas.paineis.count == 1 }
            #expect(janelas.paineis.map { Self.rostos($0).count } == [comMetal ? 1 : 0])
            #expect(conta.vezes == 1)
            if let rosto {
                // A janela nova usa o desenho já compilado e desenha uma vez.
                #expect(Self.rostos(janelas.paineis[0]).first?.pintor === rosto.pintor)
                #expect(rosto.pintor.desenhos == 2)
            }
        }

        @Test(
            "Sem desenho vindo de fora, o modo de teste cria o do app",
            .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
        func rostoDoApp() {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.erroDoRosto == nil)
            #expect(Self.rostos(janelas.paineis[0]).count == 1)
        }

        @Test(
            "Se o desenho do rosto não pode ser criado, as janelas abrem sem ele e guardam o erro")
        func rostoComErro() async throws {
            _ = NSApplication.shared
            let monitores = MonitoresDeTeste([Self.um, Self.outro])
            let conta = Conta()
            let linhas = Linhas()
            let janelas = Janelas(
                teste: true,
                rosto: { () throws(ErroDoRosto) in
                    conta.vezes += 1
                    throw .shader("program_source:3:1: error")
                },
                escreve: { linhas.escritas.append($0) }
            ) { monitores.lista }
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.erroDoRosto == .shader("program_source:3:1: error"))
            // O erro sai numa linha na saída de erro.
            let linha = "O rosto não aparece: o shader não compilou. program_source:3:1: error"
            #expect(linhas.escritas == [linha])
            #expect(janelas.paineis.map(\.frame) == [Self.um, Self.outro])
            #expect(janelas.paineis.allSatisfy { $0.isVisible && Self.botoes($0).count == 1 })
            #expect(janelas.paineis.allSatisfy { Self.rostos($0).isEmpty })
            // Depois do erro, não tenta de novo a cada mudança de monitor.
            monitores.lista.removeLast()
            try await Self.avisa { janelas.paineis.count == 1 }
            #expect(conta.vezes == 1)
            #expect(janelas.erroDoRosto == .shader("program_source:3:1: error"))
            // A linha não se repete a cada mudança de monitor.
            #expect(linhas.escritas == [linha])
        }

        @Test("O erro do rosto vira uma linha só, mesmo com o texto do Metal em várias")
        func linhaDoErro() {
            #expect(
                Janelas.linha(.semMetal)
                    == "O rosto não aparece: a máquina não tem placa de vídeo que o Metal use.")
            let metal = """
                program_source:3:1: error: use of undeclared identifier 'x'
                    float y = x;

                program_source:9:2: error: expected ';'
                """
            #expect(
                Janelas.linha(.shader(metal))
                    == "O rosto não aparece: o shader não compilou. "
                    + "program_source:3:1: error: use of undeclared identifier 'x' float y = x; "
                    + "program_source:9:2: error: expected ';'")
        }

        /// O que o processo escreveu na saída de erro enquanto `acao` rodava. O descritor 2 vai
        /// para um arquivo e volta no fim. Outros testes escrevem na saída de erro ao mesmo tempo,
        /// então o texto pode trazer linhas deles: tudo é escrito de novo na saída de verdade.
        static func saidaDeErro(durante acao: () -> Void) throws -> String {
            let caminho = NSTemporaryDirectory() + "m3gan-saida-de-erro-\(UUID().uuidString).txt"
            let arquivo = open(caminho, O_RDWR | O_CREAT | O_TRUNC, 0o600)
            let antes = dup(STDERR_FILENO)
            defer {
                close(arquivo)
                close(antes)
                unlink(caminho)
            }
            try #require(arquivo >= 0 && antes >= 0)
            dup2(arquivo, STDERR_FILENO)
            acao()
            dup2(antes, STDERR_FILENO)
            let escrito = try String(contentsOfFile: caminho, encoding: .utf8)
            FileHandle.standardError.write(Data(escrito.utf8))
            return escrito
        }

        @Test("Sem escritor vindo de fora, a linha do erro vai inteira para a saída de erro")
        func linhaNaSaidaDeErro() throws {
            _ = NSApplication.shared
            let monitores = MonitoresDeTeste([Self.um])
            let janelas = Janelas(
                teste: true, rosto: { () throws(ErroDoRosto) in throw .shader("a\n  b") }
            ) { monitores.lista }
            defer { janelas.esconde() }
            let escrito = try Self.saidaDeErro { janelas.mostra() }
            // A linha aparece inteira, sozinha e com a quebra no fim, entre as dos outros testes.
            let linha = "O rosto não aparece: o shader não compilou. a b"
            #expect(("\n" + escrito).contains("\n" + linha + "\n"), "\(escrito.debugDescription)")
            #expect(janelas.erroDoRosto == .shader("a\n  b"))
        }

        @Test("Fora do modo de teste, o desenho do rosto nem é criado")
        func semRosto() {
            _ = NSApplication.shared
            let conta = Conta()
            let janelas = Janelas(
                teste: false,
                rosto: { () throws(ErroDoRosto) in
                    conta.vezes += 1
                    return try Pintor()
                }
            ) { [(tela: Self.um, visivel: Self.um)] }
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(conta.vezes == 0)
            #expect(janelas.erroDoRosto == nil)
            #expect(janelas.paineis.allSatisfy { ($0.contentView?.subviews ?? []).isEmpty })
        }

        @Test(
            "Sem lista de fora, usa os monitores do macOS, e o modo de teste vem da linha de comando"
        )
        func monitoresDoMac() throws {
            _ = NSApplication.shared
            let telas = NSScreen.screens
            let alto = try #require(telas.first).frame.height
            let casos = [
                (Janelas(), 0), (Janelas(argumentos: ["M3gan"]), 0),
                (Janelas(argumentos: ["M3gan", "--teste"]), 1),
            ]
            for (janelas, botoes) in casos {
                defer { janelas.esconde() }
                janelas.mostra()
                #expect(janelas.paineis.map(\.frame) == telas.map(\.frame))
                #expect(
                    janelas.areas
                        == telas.map {
                            AreaDoMonitor(tela: $0.frame, visivel: $0.visibleFrame, principal: alto)
                        })
                #expect(janelas.paineis.allSatisfy { Self.botoes($0).count == botoes })
                #expect(janelas.controles.count == botoes * telas.count)
            }
        }

        @Test("Cada janela mostra um botão de teste, e ele é o controle que recebe o clique")
        func botaoDeTeste() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            // O botão tem 120 por 32 e fica a 220 pontos da borda direita e 84 acima da de
            // baixo. Com a origem em cima, num principal de 400 de altura, o do primeiro monitor
            // começa em 400 - 84 - 32, e o do segundo, em 400 - 40 - 84 - 32.
            #expect(
                janelas.controles == [
                    CGRect(x: 380, y: 284, width: 120, height: 32),
                    CGRect(x: 880, y: 244, width: 120, height: 32),
                ])
            for (janela, controle) in zip(janelas.paineis, janelas.controles) {
                let botoes = Self.botoes(janela)
                let botao = try #require(botoes.first as? NSButton)
                #expect(botoes.count == 1)
                // O botão de teste não dispara nada: não tem alvo nem ação.
                #expect(botao.target == nil)
                #expect(botao.action == nil)
                let naTela = janela.convertToScreen(botao.frame)
                #expect(
                    CGRect(x: naTela.minX, y: 400 - naTela.maxY, width: 120, height: 32)
                        == controle)
            }
        }

        @Test("Só aceita o mouse com o ponteiro em cima de um controle")
        func mouse() {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.paineis.count == 2)
            janelas.controles = []
            #expect(janelas.paineis.allSatisfy { $0.ignoresMouseEvents })
            janelas.controles = [Self.tudo]
            #expect(janelas.paineis.allSatisfy { !$0.ignoresMouseEvents })
            janelas.controles = [Self.longe]
            #expect(janelas.paineis.allSatisfy { $0.ignoresMouseEvents })
            janelas.controles = [Self.longe, Self.tudo]
            #expect(janelas.paineis.allSatisfy { !$0.ignoresMouseEvents })
            janelas.controles = []
            #expect(janelas.paineis.allSatisfy { $0.ignoresMouseEvents })
        }

        @Test("O lugar do ponteiro é medido de cima para baixo, como o dos controles")
        func ponteiroDeCima() {
            // O macOS mede o ponteiro de baixo para cima. A altura do principal inventado põe o
            // lugar certo a 500 pontos ou mais do lugar sem a troca.
            let ponteiro = NSEvent.mouseLocation
            let altura = 2 * abs(ponteiro.y) + 500
            let (janelas, _) = Self.janelas(CGRect(x: 0, y: 0, width: 600, height: altura))
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.paineis.count == 1)
            let emVolta = { (y: CGFloat) in
                CGRect(x: ponteiro.x - 3, y: y - 3, width: 6, height: 6)
            }
            janelas.controles = [emVolta(altura - ponteiro.y)]
            #expect(janelas.paineis.allSatisfy { !$0.ignoresMouseEvents })
            janelas.controles = [emVolta(ponteiro.y)]
            #expect(janelas.paineis.allSatisfy { $0.ignoresMouseEvents })
        }

        @Test("Refazer as janelas troca os controles antigos pelos das janelas novas")
        func controlesAntigos() {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let doBotao = janelas.controles
            janelas.controles = [Self.tudo]
            janelas.refaz()
            #expect(janelas.controles == doBotao)
            #expect(doBotao.count == 1)
        }

        @Test("Só acompanha o ponteiro enquanto há controle na tela")
        func relogio() throws {
            let (janelas, _) = Self.janelas(Self.um)
            #expect(janelas.relogio == nil)
            janelas.mostra()
            let primeiro = try #require(janelas.relogio)
            #expect(primeiro.isValid)
            janelas.controles = [Self.tudo]
            #expect(janelas.relogio === primeiro)
            janelas.controles = []
            #expect(janelas.relogio == nil)
            #expect(!primeiro.isValid)
            janelas.controles = [Self.longe]
            let segundo = try #require(janelas.relogio)
            #expect(segundo.isValid)
            janelas.esconde()
            #expect(janelas.relogio == nil)
            #expect(!segundo.isValid)
        }

        @Test("Com controle na tela, o ponteiro é acompanhado sem ninguém pedir")
        func acompanhaSozinho() async throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.controles = [Self.tudo]
            let janela = try #require(janelas.paineis.first)
            // Alguém desliga o mouse da janela por fora. O relógio liga de novo.
            janela.ignoresMouseEvents = true
            for _ in 0..<400 where janela.ignoresMouseEvents {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(!janela.ignoresMouseEvents)
        }

        @Test("A área de cada monitor usa a altura do principal, que é o primeiro")
        func areas() {
            // Principal com barra de menus de 25 pontos e Dock de 70 embaixo. O segundo fica à
            // esquerda, é mais alto, começa 180 pontos abaixo e só tem a barra de menus.
            let janelas = Janelas(teste: false) {
                [
                    (
                        tela: CGRect(x: 0, y: 0, width: 1440, height: 900),
                        visivel: CGRect(x: 0, y: 70, width: 1440, height: 805)
                    ),
                    (
                        tela: CGRect(x: -1920, y: -180, width: 1920, height: 1080),
                        visivel: CGRect(x: -1920, y: -180, width: 1920, height: 1055)
                    ),
                ]
            }
            #expect(
                janelas.areas.map(\.area) == [
                    CGRect(x: 0, y: 25, width: 1440, height: 875),
                    CGRect(x: -1920, y: 25, width: 1920, height: 1055),
                ])
            #expect(
                janelas.areas.map(\.doca) == [CGRect(x: 0, y: 830, width: 1440, height: 70), nil])
        }
    }

    @Test("Registra se a máquina tem dispositivo Metal, sem reprovar quando não tem")
    func dispositivoMetal() {
        let nome = MTLCreateSystemDefaultDevice()?.name ?? "nenhum"
        print("Dispositivo Metal desta máquina: \(nome)")
    }
#endif
