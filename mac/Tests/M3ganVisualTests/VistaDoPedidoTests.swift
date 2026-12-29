#if canImport(AppKit)
    import AppKit
    import Testing

    @testable import M3ganPresenca
    @testable import M3ganVisual

    @MainActor
    @Suite("Véu, recorte e botão aceso do pedido de confirmação", .serialized)
    struct VistaDoPedidoTests {
        typealias Pedido = Janelas.Pedido
        typealias Base = VistaDoTrabalhoTests
        typealias Furo = Veu.Furo

        /// O que há num ponto do desenho.
        enum Tinta: Equatable {
            case vazio, veu, vermelho, outra
        }

        /// Um recorte e um botão no primeiro monitor, longe um do outro. O contorno do recorte
        /// vai de 96 a 304 e de 96 a 224, e o do botão, de 396 a 504 e de 296 a 344.
        static let recorte = CGRect(x: 100, y: 100, width: 200, height: 120)
        static let botao = CGRect(x: 400, y: 300, width: 100, height: 40)
        /// Os mesmos no segundo monitor, que começa em 600 por 60 nas medidas de cima para baixo.
        /// Na janela dele, o recorte fica em 100 por 100 e o botão, em 300 por 240.
        static let recorteNoOutro = CGRect(x: 700, y: 160, width: 80, height: 30)
        static let botaoNoOutro = CGRect(x: 900, y: 300, width: 60, height: 20)

        /// Os dois monitores de `VistaDoTrabalhoTests` com a barra de menus de 30 pontos, no
        /// lugar dos 10.
        static let barraAlta: [Janelas.Monitor] = [
            (tela: Base.um, visivel: CGRect(x: 0, y: 10, width: 600, height: 360)),
            (tela: Base.outro, visivel: CGRect(x: 600, y: 50, width: 500, height: 260)),
        ]

        /// Um resultado da conta do lugar com o recorte, o botão aceso e o aviso postos à mão.
        static func lugar(_ recorte: CGRect?, _ aceso: CGRect?, coberto: Bool = false) -> Lugar {
            var lugar = Lugar(
                .pedindoConfirmacao, em: CGRect(x: 0, y: 10, width: 600, height: 390),
                altura: { _, _ in 96 })
            (lugar.recorte, lugar.aceso, lugar.botaoCoberto) = (recorte, aceso, coberto)
            return lugar
        }

        static func pedido(
            _ monitor: Int, _ recorte: CGRect?, _ aceso: CGRect?, coberto: Bool = false
        ) -> Pedido {
            Pedido(monitor: monitor, lugar: Self.lugar(recorte, aceso, coberto: coberto))
        }

        static func vistas(_ janela: NSWindow) -> [VistaDoPedido] {
            (janela.contentView?.subviews ?? []).compactMap { $0 as? VistaDoPedido }
        }

        /// O Mac da CI desenha com a curva de cor do monitor dele, que muda um pouco os tons. O
        /// véu é o quase preto do protótipo com 76% de opacidade, 194 em 255, e o contorno é
        /// opaco.
        static func tinta(_ imagem: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> Tinta {
            let cor = try Base.cor(imagem, x, y)
            let perto = { (alvo: [Int]) in zip(cor, alvo).allSatisfy { abs($0 - $1) <= 40 } }
            if cor[3] < 6 { return .vazio }
            if cor[3] < 230 {
                return (170...215).contains(cor[3]) && perto([4, 5, 4]) ? .veu : .outra
            }
            return perto([0xE0, 0x26, 0x1A]) ? .vermelho : .outra
        }

        /// Confere uma lista de pontos de uma vez, dizendo qual deles não bateu.
        static func confere(
            _ imagem: NSBitmapImageRep, _ pontos: [(Int, Int, Tinta)], _ quando: String = ""
        ) throws {
            for (x, y, esperada) in pontos {
                let tinta = try Self.tinta(imagem, x, y)
                #expect(tinta == esperada, "em \(x) por \(y) \(quando)")
            }
        }

        /// O véu que cada janela mostra: nenhum, ou um só.
        static func mostrado(_ janelas: Janelas) -> [[Veu]] {
            janelas.paineis.map { Self.vistas($0).map(\.veu) }
        }

        /// O véu que as janelas de `um` e de `outro` devem mostrar com um valor de `pedido`,
        /// pelas contas de `Veu`, com a barra de menus da altura dada.
        static func esperado(_ pedido: Pedido?, barra: CGFloat) -> [[Veu]] {
            guard let pedido else { return [[], []] }
            let monitores: [Veu.Monitor] = [
                (
                    janela: CGRect(x: 0, y: 0, width: 600, height: 400),
                    area: CGRect(x: 0, y: barra, width: 600, height: 400 - barra)
                ),
                (
                    janela: CGRect(x: 600, y: 60, width: 500, height: 300),
                    area: CGRect(x: 600, y: 60 + barra, width: 500, height: 300 - barra)
                ),
            ]
            return Veu.deCadaJanela(pedido.lugar, monitor: pedido.monitor, monitores: monitores)
                .map { veu in veu.map { [$0] } ?? [] }
        }

        @Test("Fora do pedido de confirmação, nenhuma janela escurece")
        func foraDoPedido() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.pedido == nil)
            for janela in janelas.paineis {
                #expect(Self.vistas(janela).isEmpty)
                try Self.confere(
                    Base.desenha(janela), [(250, 10, .vazio), (250, 150, .vazio), (0, 299, .vazio)])
            }
        }

        @Test("No monitor da ação, o véu deixa claros o recorte e o botão, cada um com o contorno")
        func noMonitorDaAcao() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.pedido = Self.pedido(0, Self.recorte, Self.botao)
            // Uma vista por janela, do tamanho dela.
            #expect(
                janelas.paineis.map { Self.vistas($0).map(\.frame) } == [
                    [CGRect(x: 0, y: 0, width: 600, height: 400)],
                    [CGRect(x: 0, y: 0, width: 500, height: 300)],
                ])
            #expect(
                Self.mostrado(janelas) == [
                    [
                        Veu(
                            escuro: CGRect(x: 0, y: 10, width: 600, height: 390),
                            furos: [Furo(lugar: Self.recorte), Furo(lugar: Self.botao)])
                    ],
                    [Veu(escuro: CGRect(x: 0, y: 10, width: 500, height: 290))],
                ])
            let imagem = try Base.desenha(janelas.paineis[0])
            try Self.confere(
                imagem,
                [
                    // A barra de menus fica de fora, e o véu vai dela até as bordas.
                    (300, 0, .vazio), (300, 9, .vazio), (300, 10, .veu), (0, 10, .veu),
                    (599, 10, .veu), (0, 399, .veu), (599, 399, .veu), (50, 50, .veu),
                    // O recorte fica claro até a borda dele.
                    (200, 160, .vazio), (200, 100, .vazio), (200, 219, .vazio), (100, 160, .vazio),
                    (299, 160, .vazio),
                    // Em cima: 2 pontos de véu, 2 de contorno e o véu de novo.
                    (200, 99, .veu), (200, 98, .veu), (200, 97, .vermelho), (200, 96, .vermelho),
                    (200, 95, .veu),
                    // Embaixo, à esquerda e à direita.
                    (200, 220, .veu), (200, 221, .veu), (200, 222, .vermelho),
                    (200, 223, .vermelho), (200, 224, .veu),
                    (99, 160, .veu), (98, 160, .veu), (97, 160, .vermelho), (96, 160, .vermelho),
                    (95, 160, .veu),
                    (300, 160, .veu), (301, 160, .veu), (302, 160, .vermelho),
                    (303, 160, .vermelho), (304, 160, .veu),
                    // O canto do recorte é redondo, com 10 pontos: a ponta dele fica no véu.
                    (102, 102, .veu), (105, 105, .vazio), (297, 217, .veu), (294, 214, .vazio),
                    // O canto do contorno também é redondo: a ponta dele não tem vermelho.
                    (96, 96, .veu), (97, 97, .veu), (303, 223, .veu), (302, 222, .veu),
                    // A curva dele tem 13 pontos de raio, 3 a mais que a do recorte, e passa
                    // por 100 e não por 99.
                    (99, 99, .veu), (100, 100, .vermelho),
                    // O botão fica claro, com o mesmo contorno.
                    (450, 320, .vazio), (400, 320, .vazio), (499, 320, .vazio),
                    (450, 300, .vazio), (450, 339, .vazio),
                    (450, 299, .veu), (450, 298, .veu), (450, 297, .vermelho),
                    (450, 296, .vermelho), (450, 295, .veu),
                    (450, 340, .veu), (450, 342, .vermelho), (450, 343, .vermelho),
                    (450, 344, .veu),
                    (397, 320, .vermelho), (395, 320, .veu), (502, 320, .vermelho),
                    (504, 320, .veu), (402, 302, .veu), (396, 296, .veu),
                    // Entre os dois, só o véu.
                    (350, 260, .veu),
                ])
            // O outro monitor só escurece, da barra de menus para baixo, sem nada claro.
            try Self.confere(
                Base.desenha(janelas.paineis[1]),
                [
                    (250, 0, .vazio), (250, 9, .vazio), (250, 10, .veu), (0, 10, .veu),
                    (499, 299, .veu), (250, 150, .veu), (100, 100, .veu), (140, 115, .veu),
                    (0, 150, .veu), (2, 110, .veu),
                ])
        }

        @Test("No segundo monitor, o recorte e o botão ficam onde a conta mede do principal")
        func noSegundoMonitor() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.pedido = Self.pedido(1, Self.recorteNoOutro, Self.botaoNoOutro)
            #expect(
                Self.mostrado(janelas) == [
                    [Veu(escuro: CGRect(x: 0, y: 10, width: 600, height: 390))],
                    [
                        Veu(
                            escuro: CGRect(x: 0, y: 10, width: 500, height: 290),
                            furos: [
                                Furo(lugar: CGRect(x: 100, y: 100, width: 80, height: 30)),
                                Furo(lugar: CGRect(x: 300, y: 240, width: 60, height: 20)),
                            ])
                    ],
                ])
            try Self.confere(
                Base.desenha(janelas.paineis[1]),
                [
                    (140, 115, .vazio), (140, 99, .veu), (140, 97, .vermelho), (140, 95, .veu),
                    (330, 250, .vazio), (330, 237, .vermelho), (250, 10, .veu), (250, 5, .vazio),
                ])
            // O primeiro só escurece: nada claro onde o recorte ficaria se fosse medido dele.
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [
                    (300, 5, .vazio), (300, 10, .veu), (300, 200, .veu), (140, 115, .veu),
                    (200, 160, .veu), (450, 320, .veu),
                ])
        }

        @Test("O botão dentro do recorte tem contorno próprio. Na leitura da versão 4, não tem")
        func botaoNoRecorte() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            // O recorte vai de 100 a 400 e de 100 a 300. O botão, dentro dele, vai de 300 a 380
            // e de 240 a 280, e o contorno dele, de 296 a 384 e de 236 a 284.
            let grande = CGRect(x: 100, y: 100, width: 300, height: 200)
            let dentro = CGRect(x: 300, y: 240, width: 80, height: 40)
            let pedido = Self.pedido(0, grande, dentro)
            janelas.pedido = pedido
            let janela = try #require(janelas.paineis.first)
            try Self.confere(
                Base.desenha(janela),
                [
                    // O contorno do botão, por cima do recorte claro.
                    (340, 236, .vermelho), (340, 237, .vermelho), (297, 260, .vermelho),
                    (382, 260, .vermelho), (340, 283, .vermelho),
                    // Em volta dele e entre ele e o botão, o recorte segue claro.
                    (340, 235, .vazio), (340, 238, .vazio), (340, 239, .vazio), (340, 260, .vazio),
                    (290, 260, .vazio), (150, 150, .vazio),
                    // O contorno do recorte e o véu de fora.
                    (250, 97, .vermelho), (250, 95, .veu), (50, 200, .veu),
                ])
            // A leitura da versão 4, desenhada pela mesma vista: o botão dentro do recorte fica
            // sem contorno próprio.
            janelas.pedido = nil
            let monitores: [Veu.Monitor] = [
                (
                    janela: CGRect(x: 0, y: 0, width: 600, height: 400),
                    area: CGRect(x: 0, y: 10, width: 600, height: 390)
                )
            ]
            let veu = try #require(
                Veu.deCadaJanela(
                    pedido.lugar, monitor: 0, monitores: monitores, botaoSempreAceso: false)[0])
            #expect(veu.furos.map(\.contorno) == [true, false])
            let conteudo = try #require(janela.contentView)
            conteudo.addSubview(VistaDoPedido(frame: conteudo.bounds, veu: veu))
            try Self.confere(
                Base.desenha(janela),
                [
                    (340, 236, .vazio), (340, 237, .vazio), (297, 260, .vazio), (382, 260, .vazio),
                    (340, 283, .vazio), (340, 260, .vazio),
                    (250, 97, .vermelho), (250, 95, .veu), (50, 200, .veu),
                ])
        }

        @Test("Com o botão na borda do recorte, os dois contornos aparecem inteiros")
        func botaoNaBorda() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            // O botão começa onde o recorte acaba, em 300, e vai de 150 a 180. O contorno do
            // recorte, de 302 a 304, passa por dentro do botão, e o do botão, de 296 a 298, por
            // dentro do recorte.
            janelas.pedido = Self.pedido(
                0, Self.recorte, CGRect(x: 300, y: 150, width: 60, height: 30))
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [
                    (302, 165, .vermelho), (303, 165, .vermelho), (296, 165, .vermelho),
                    (297, 165, .vermelho),
                    // O resto dos dois segue claro.
                    (299, 165, .vazio), (300, 165, .vazio), (301, 165, .vazio), (330, 165, .vazio),
                    (200, 165, .vazio),
                    // Por fora, os contornos de sempre.
                    (330, 147, .vermelho), (362, 165, .vermelho), (97, 165, .vermelho),
                    (330, 145, .veu),
                ])
        }

        @Test("O contorno não sobe na barra de menus nem passa para o monitor ao lado")
        func contornoNaBorda() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            // O recorte encosta no alto da área, em 10, e na borda direita do monitor, em 600. O
            // contorno de cima ficaria de 6 a 8, na barra de menus, e o da direita, no monitor
            // ao lado.
            janelas.pedido = Self.pedido(
                0, CGRect(x: 400, y: 10, width: 200, height: 100), nil)
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [
                    (500, 6, .vazio), (500, 7, .vazio), (500, 8, .vazio), (500, 9, .vazio),
                    (397, 8, .vazio), (396, 9, .vazio), (300, 9, .vazio),
                    // O recorte começa na primeira linha da área, e o resto do contorno aparece.
                    (500, 10, .vazio), (599, 60, .vazio), (396, 60, .vermelho),
                    (397, 60, .vermelho), (500, 112, .vermelho), (500, 113, .vermelho),
                    (395, 60, .veu), (300, 10, .veu),
                ])
            // No monitor ao lado, só o véu: nada de vermelho perto da borda esquerda dele. A
            // linha 60 da primeira janela é a 0 da segunda.
            let aoLado = try Base.desenha(janelas.paineis[1])
            for y in [10, 20, 40, 52, 60] {
                for x in 0..<6 {
                    let tinta = try Self.tinta(aoLado, x, y)
                    #expect(tinta == .veu, "em \(x) por \(y), no monitor ao lado")
                }
            }
        }

        @Test("Com o Dock numa lateral, o véu cobre também a faixa dele")
        func docaNaLateral() throws {
            let (janelas, monitores) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            // O Dock ocupa 60 pontos à esquerda, e a barra de menus, 10 em cima.
            monitores.lista = [
                (tela: Base.um, visivel: CGRect(x: 60, y: 0, width: 540, height: 390))
            ]
            janelas.mostra()
            #expect(janelas.areas.map(\.area) == [CGRect(x: 60, y: 10, width: 540, height: 390)])
            janelas.pedido = Self.pedido(0, Self.recorte, Self.botao)
            #expect(
                Self.mostrado(janelas) == [
                    [
                        Veu(
                            escuro: CGRect(x: 0, y: 10, width: 600, height: 390),
                            furos: [Furo(lugar: Self.recorte), Furo(lugar: Self.botao)])
                    ]
                ])
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [
                    (0, 200, .veu), (30, 200, .veu), (59, 399, .veu), (30, 10, .veu),
                    (30, 5, .vazio), (200, 160, .vazio), (200, 97, .vermelho),
                ])
        }

        @Test("Sem botão, só o recorte fica claro. Sem recorte, só o botão")
        func umTrechoSo() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.pedido = Self.pedido(0, Self.recorte, nil)
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [
                    (200, 160, .vazio), (200, 97, .vermelho), (450, 320, .veu), (450, 297, .veu),
                    (397, 320, .veu),
                ])
            janelas.pedido = Self.pedido(0, nil, Self.botao)
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [
                    (450, 320, .vazio), (450, 297, .vermelho), (200, 160, .veu), (200, 97, .veu),
                    (97, 160, .veu),
                ])
        }

        @Test("Com o aviso de botão coberto, nada é desenhado em nenhum monitor")
        func botaoCoberto() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            // Primeiro sem o aviso, para o véu ter de sair quando ele liga.
            janelas.pedido = Self.pedido(0, Self.recorte, Self.botao)
            #expect(janelas.paineis.map { Self.vistas($0).count } == [1, 1])
            for monitor in 0...1 {
                janelas.pedido = Self.pedido(monitor, Self.recorte, Self.botao, coberto: true)
                #expect(janelas.paineis.allSatisfy { Self.vistas($0).isEmpty })
                #expect(janelas.paineis.allSatisfy { ($0.contentView?.subviews ?? []).isEmpty })
                for janela in janelas.paineis {
                    try Self.confere(
                        Base.desenha(janela),
                        [(250, 10, .vazio), (250, 150, .vazio), (200, 97, .vazio)])
                }
            }
        }

        @Test("Pedido que não dá para desenhar inteiro não escurece monitor nenhum")
        func semDesenho() {
            let (janelas, monitores) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            let nada = { janelas.paineis.allSatisfy { Self.vistas($0).isEmpty } }
            // O monitor da ação não existe.
            for monitor in [2, -1] {
                janelas.pedido = Self.pedido(monitor, Self.recorte, Self.botao)
                #expect(nada(), "monitor \(monitor)")
            }
            // Não há recorte nem botão: a tela não escurece sem nada claro.
            janelas.pedido = Self.pedido(0, nil, nil)
            #expect(nada())
            // O resultado é de outro monitor: o recorte ficaria no escuro.
            janelas.pedido = Self.pedido(0, Self.recorteNoOutro, nil)
            #expect(nada())
            janelas.pedido = Self.pedido(1, Self.recorte, Self.botao)
            #expect(nada())
            // O recorte entra na barra de menus.
            janelas.pedido = Self.pedido(0, CGRect(x: 100, y: 9, width: 200, height: 100), nil)
            #expect(nada())
            // O segundo monitor saiu e o aviso do macOS ainda não chegou: a janela dele existe, e
            // a área dele já não. Com a ação nele, nada é desenhado.
            monitores.lista.removeLast()
            janelas.pedido = Self.pedido(1, Self.recorteNoOutro, Self.botaoNoOutro)
            #expect(janelas.paineis.count == 2)
            #expect(nada())
            // Com a ação no primeiro, a janela que ficou sem área não ganha véu.
            janelas.pedido = Self.pedido(0, Self.recorte, Self.botao)
            #expect(janelas.paineis.map { Self.vistas($0).count } == [1, 0])
        }

        @Test("Nada do véu recebe clique: o clique chega a quem está embaixo")
        func semClique() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            janelas.pedido = Self.pedido(0, Self.recorte, Self.botao)
            let vista = try #require(Self.vistas(janela).first)
            // Uma vista por baixo do véu, para receber o que ele deixa passar.
            let embaixo = VistaQueConta(frame: conteudo.bounds)
            conteudo.addSubview(embaixo, positioned: .below, relativeTo: nil)
            #expect(conteudo.subviews.first === embaixo)
            #expect(conteudo.subviews.last === vista)
            // O véu não é controle: o mouse da janela segue desligado.
            #expect(janelas.controles.isEmpty)
            #expect(janelas.relogio == nil)
            #expect(janela.ignoresMouseEvents)
            // Como fica com o ponteiro em cima de um controle de outra parte da janela.
            janela.ignoresMouseEvents = false
            // No véu, no recorte, no contorno dele, no botão e no contorno do botão, de cima
            // para baixo.
            let pontos = [
                CGPoint(x: 50, y: 50), CGPoint(x: 200, y: 160), CGPoint(x: 200, y: 97),
                CGPoint(x: 450, y: 320), CGPoint(x: 450, y: 297),
            ]
            for (vez, ponto) in pontos.enumerated() {
                // A janela mede o clique de baixo para cima.
                let naJanela = CGPoint(x: ponto.x, y: 400 - ponto.y)
                #expect(vista.hitTest(naJanela) == nil)
                #expect(conteudo.hitTest(naJanela) === embaixo)
                let clique = try #require(
                    NSEvent.mouseEvent(
                        with: .leftMouseDown, location: naJanela, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: janela.windowNumber, context: nil, eventNumber: 0,
                        clickCount: 1, pressure: 1))
                janela.sendEvent(clique)
                #expect(embaixo.cliques == vez + 1)
            }
        }

        @Test("O véu fica por baixo do que a janela já mostra, e o botão de teste segue clicável")
        func porBaixoDoResto() throws {
            let (janelas, _) = Base.janelas(teste: true, Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            let botao = try #require(JanelasTests.botoes(janela).first)
            let antes = conteudo.subviews.count
            let controles = janelas.controles
            // O recorte fica em cima do botão de teste, que vai de 380 a 500 e de 284 a 316.
            let trabalho = Janelas.Trabalho(monitor: 0, alvo: Self.botao, verbo: .clicando)
            let pedido = Self.pedido(0, CGRect(x: 360, y: 270, width: 160, height: 60), nil)
            /// O véu é a primeira vista do conteúdo, e a moldura do trabalho, a última.
            func ordem(_ quando: String) throws {
                let vista = try #require(Self.vistas(janela).first)
                #expect(Self.vistas(janela).count == 1, "\(quando)")
                #expect(conteudo.subviews.first === vista, "\(quando)")
                #expect(conteudo.subviews.last is VistaDoTrabalho, "\(quando)")
                #expect(conteudo.subviews.count == antes + 2, "\(quando)")
                // No véu e no recorte, o clique ainda é do botão. A janela mede de baixo para
                // cima.
                for ponto in [CGPoint(x: 440, y: 400 - 300), CGPoint(x: 385, y: 400 - 290)] {
                    #expect(conteudo.hitTest(ponto) === botao, "\(quando)")
                }
                #expect(janelas.controles == controles, "\(quando)")
            }
            // O pedido posto depois do trabalho, e o trabalho posto depois do pedido.
            janelas.trabalho = trabalho
            janelas.pedido = pedido
            try ordem("com o pedido posto depois do trabalho")
            janelas.trabalho = nil
            janelas.pedido = nil
            #expect(conteudo.subviews.count == antes)
            janelas.pedido = pedido
            janelas.trabalho = trabalho
            try ordem("com o trabalho posto depois do pedido")
            // Tirar o pedido deixa a moldura, e tirar o trabalho deixa o véu.
            janelas.pedido = nil
            #expect(Self.vistas(janela).isEmpty)
            #expect(conteudo.subviews.last is VistaDoTrabalho)
            janelas.pedido = pedido
            janelas.trabalho = nil
            #expect(Self.vistas(janela).count == 1)
            #expect(conteudo.subviews.count == antes + 1)
        }

        @Test("Tirar o pedido tira o véu, o recorte e os contornos na mesma chamada")
        func parar() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.pedido = Self.pedido(0, Self.recorte, Self.botao)
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [(50, 50, .veu), (200, 97, .vermelho), (450, 297, .vermelho)])
            try Self.confere(Base.desenha(janelas.paineis[1]), [(250, 150, .veu)])
            janelas.pedido = nil
            #expect(janelas.paineis.allSatisfy { Self.vistas($0).isEmpty })
            #expect(janelas.paineis.allSatisfy { ($0.contentView?.subviews ?? []).isEmpty })
            try Self.confere(
                Base.desenha(janelas.paineis[0]),
                [(50, 50, .vazio), (200, 97, .vazio), (450, 297, .vazio), (300, 10, .vazio)])
            try Self.confere(
                Base.desenha(janelas.paineis[1]), [(250, 150, .vazio), (250, 10, .vazio)])
        }

        @Test("O pedido posto com as janelas fechadas aparece quando elas abrem")
        func antesDeMostrar() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            let pedido = Self.pedido(0, Self.recorte, Self.botao)
            janelas.pedido = pedido
            #expect(janelas.paineis.isEmpty)
            janelas.mostra()
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            // Esconder fecha as janelas e não encerra o pedido: quem encerra é quem para a
            // tarefa. Ao mostrar de novo, o véu volta.
            let fechada = janelas.paineis[0]
            janelas.esconde()
            #expect(Self.vistas(fechada).isEmpty)
            #expect(janelas.pedido == pedido)
            janelas.mostra()
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            try Self.confere(
                Base.desenha(janelas.paineis[0]), [(50, 50, .veu), (200, 160, .vazio)])
        }

        @Test("Quando um monitor entra, muda de lugar ou sai, o véu é refeito nas janelas novas")
        func monitorQueMuda() async throws {
            let (janelas, monitores) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let noPrimeiro = Self.pedido(0, Self.recorte, Self.botao)
            janelas.pedido = noPrimeiro
            #expect(Self.mostrado(janelas) == [Self.esperado(noPrimeiro, barra: 10)[0]])
            // Um segundo monitor entra, e o macOS avisa: ele só escurece.
            let sozinha = janelas.paineis
            monitores.lista = MonitoresDeTeste([Base.um, Base.outro]).lista
            try await JanelasTests.avisa { janelas.paineis.count == 2 }
            #expect(sozinha.allSatisfy { Self.vistas($0).isEmpty })
            #expect(Self.mostrado(janelas) == Self.esperado(noPrimeiro, barra: 10))
            try Self.confere(
                Base.desenha(janelas.paineis[1]),
                [(250, 5, .vazio), (250, 10, .veu), (250, 150, .veu)])
            try Self.confere(
                Base.desenha(janelas.paineis[0]), [(200, 160, .vazio), (200, 97, .vermelho)])
            // A ação passa para o segundo monitor. Na janela dele, o recorte fica em 100 por 100.
            let noSegundo = Self.pedido(1, Self.recorteNoOutro, Self.botaoNoOutro)
            janelas.pedido = noSegundo
            #expect(Self.mostrado(janelas) == Self.esperado(noSegundo, barra: 10))
            try Self.confere(
                Base.desenha(janelas.paineis[1]), [(140, 115, .vazio), (80, 135, .veu)])
            // O segundo monitor muda de lugar: 60 pontos para a direita e 20 para cima. A janela
            // dele passa a começar em 660 por 40, e o mesmo recorte fica em 40 por 120 nela.
            let antigas = janelas.paineis
            let mudado = Base.outro.offsetBy(dx: 60, dy: 20)
            monitores.lista = MonitoresDeTeste([Base.um, mudado]).lista
            try await JanelasTests.avisa { janelas.paineis.first !== antigas.first }
            #expect(antigas.allSatisfy { Self.vistas($0).isEmpty })
            #expect(janelas.paineis.map(\.frame) == [Base.um, mudado])
            #expect(
                Self.mostrado(janelas) == [
                    [Veu(escuro: CGRect(x: 0, y: 10, width: 600, height: 390))],
                    [
                        Veu(
                            escuro: CGRect(x: 0, y: 10, width: 500, height: 290),
                            furos: [
                                Furo(lugar: CGRect(x: 40, y: 120, width: 80, height: 30)),
                                Furo(lugar: CGRect(x: 240, y: 260, width: 60, height: 20)),
                            ])
                    ],
                ])
            try Self.confere(
                Base.desenha(janelas.paineis[1]),
                [(80, 135, .vazio), (140, 115, .veu), (80, 117, .vermelho)])
            // O monitor da ação sai: não sobra véu em janela nenhuma, e o pedido segue guardado.
            monitores.lista.removeLast()
            try await JanelasTests.avisa { janelas.paineis.count == 1 }
            #expect(janelas.paineis.map { Self.vistas($0).count } == [0])
            #expect(janelas.pedido == noSegundo)
            try Self.confere(Base.desenha(janelas.paineis[0]), [(300, 200, .vazio)])
            // Quando ele volta, o véu volta com ele.
            monitores.lista = MonitoresDeTeste([Base.um, Base.outro]).lista
            try await JanelasTests.avisa { janelas.paineis.count == 2 }
            #expect(Self.mostrado(janelas) == Self.esperado(noSegundo, barra: 10))
            try Self.confere(
                Base.desenha(janelas.paineis[1]), [(140, 115, .vazio), (250, 10, .veu)])
            try Self.confere(Base.desenha(janelas.paineis[0]), [(300, 200, .veu)])
        }

        /// Os valores de `pedido` das trocas: cada recorte e cada botão difere do primeiro numa
        /// medida só, e o último de cada lista tem o mesmo centro e outro tamanho.
        static var valores: [Pedido?] {
            let (r, b) = (Self.recorte, Self.botao)
            let recortes: [CGRect?] = [
                r, r.offsetBy(dx: 60, dy: 0), r.offsetBy(dx: 0, dy: 60),
                CGRect(x: 100, y: 100, width: 260, height: 120),
                CGRect(x: 100, y: 100, width: 200, height: 170), r.insetBy(dx: -20, dy: -20),
                // Só cabe com a barra de menus de 10 pontos.
                CGRect(x: 100, y: 12, width: 200, height: 120), nil,
            ]
            let botoes: [CGRect?] = [
                b.offsetBy(dx: 40, dy: 0), b.offsetBy(dx: 0, dy: 40),
                CGRect(x: 400, y: 300, width: 140, height: 40),
                CGRect(x: 400, y: 300, width: 100, height: 70), b.insetBy(dx: -10, dy: -10), nil,
            ]
            var valores: [Pedido?] = [nil]
            for recorte in recortes { valores.append(Self.pedido(0, recorte, b)) }
            for botao in botoes { valores.append(Self.pedido(0, r, botao)) }
            // O aviso de botão coberto, a ação no segundo monitor e um resultado que não é dele.
            valores.append(Self.pedido(0, r, b, coberto: true))
            valores.append(Self.pedido(1, Self.recorteNoOutro, Self.botaoNoOutro))
            valores.append(Self.pedido(1, Self.recorteNoOutro, nil))
            valores.append(Self.pedido(1, r, b))
            return valores
        }

        @Test("Todo valor posto, depois de qualquer outro, é desenhado com as medidas de agora")
        func todasAsTrocas() {
            let (janelas, monitores) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            let valores = Self.valores
            // Entre um valor e o seguinte, a barra de menus dos dois monitores cresce de 10 para
            // 30 pontos, e o aviso do macOS ainda não chegou: as janelas são as mesmas, e a área
            // de cada monitor já é outra. Assim, até o mesmo valor posto de novo muda o que a
            // tela deve mostrar, e nenhuma troca pode ficar sem desenho.
            let baixa = monitores.lista
            let antes = valores.map { Self.esperado($0, barra: 10) }
            let depois = valores.map { Self.esperado($0, barra: 30) }
            // Os valores que desenham dão véus diferentes entre si e entre as duas barras.
            let desenham = valores.indices.filter { antes[$0] != [[], []] }
            #expect(desenham.count == 16)
            for i in desenham {
                #expect(antes[i] != depois[i], "o valor \(i) não muda com a barra")
                for j in desenham where j > i {
                    #expect(antes[i] != antes[j], "os valores \(i) e \(j) dão o mesmo véu")
                }
            }
            for de in valores.indices {
                for para in valores.indices {
                    monitores.lista = baixa
                    janelas.pedido = valores[de]
                    var certo = Self.mostrado(janelas) == antes[de]
                    #expect(certo, "o valor \(de), com a barra baixa, antes de ir para o \(para)")
                    // Um erro basta: os seguintes dependeriam dele.
                    guard certo else { return }
                    monitores.lista = Self.barraAlta
                    janelas.pedido = valores[para]
                    certo = Self.mostrado(janelas) == depois[para]
                    #expect(certo, "do valor \(de) para o \(para), com a barra alta")
                    guard certo else { return }
                }
            }
        }

        @Test("Com cada valor, os monitores que mudam e esconder refazem o véu nas janelas novas")
        func estadosQueVoltam() async throws {
            for (numero, pedido) in Self.valores.enumerated() {
                guard let pedido else { continue }
                let (janelas, monitores) = Base.janelas(Base.um, Base.outro)
                defer { janelas.esconde() }
                let baixa = monitores.lista
                /// Confere o que as janelas de agora mostram, com a barra de menus dada.
                func mostram(_ barra: CGFloat, _ quando: String) {
                    let certo = Self.mostrado(janelas) == Self.esperado(pedido, barra: barra)
                    #expect(certo, "\(quando), com o valor \(numero)")
                }
                /// Confere no desenho o alto do véu de cada janela que escurece.
                func desenhado(_ barra: Int, _ quando: String) throws {
                    for (janela, largura) in zip(janelas.paineis, [600, 500]) {
                        guard !Self.vistas(janela).isEmpty else { continue }
                        try Self.confere(
                            Base.desenha(janela),
                            [(largura - 1, barra - 1, .vazio), (largura - 1, barra, .veu)],
                            "\(quando), com o valor \(numero)")
                    }
                }
                janelas.mostra()
                janelas.pedido = pedido
                mostram(10, "ao começar")
                try desenhado(10, "ao começar")
                // A barra de menus cresce nos dois monitores, e o macOS avisa: as janelas são
                // refeitas, e o véu volta nas novas, com a área que sobrou.
                let primeiras = janelas.paineis
                monitores.lista = Self.barraAlta
                try await JanelasTests.avisa { janelas.paineis.first !== primeiras.first }
                let refeitas = janelas.paineis.first !== primeiras.first
                #expect(refeitas, "as janelas não foram refeitas, com o valor \(numero)")
                #expect(primeiras.allSatisfy { Self.vistas($0).isEmpty })
                mostram(30, "com a barra alta, depois do aviso")
                try desenhado(30, "com a barra alta, depois do aviso")
                // Esconder fecha as janelas, sem deixar véu em nenhuma, e guarda o pedido.
                let fechadas = janelas.paineis
                janelas.esconde()
                #expect(janelas.paineis.isEmpty)
                #expect(fechadas.allSatisfy { Self.vistas($0).isEmpty })
                #expect(janelas.pedido == pedido)
                // Mostrar de novo traz o véu de volta.
                janelas.mostra()
                mostram(30, "ao mostrar de novo")
                try desenhado(30, "ao mostrar de novo")
                // A barra volta ao que era, e o macOS avisa de novo.
                let reabertas = janelas.paineis
                monitores.lista = baixa
                try await JanelasTests.avisa { janelas.paineis.first !== reabertas.first }
                #expect(reabertas.allSatisfy { Self.vistas($0).isEmpty })
                mostram(10, "com a barra baixa, depois do aviso")
                try desenhado(10, "com a barra baixa, depois do aviso")
            }
        }

        /// Com `CAPTURAS` no ambiente, guarda cada imagem nessa pasta, para uma pessoa olhar. As
        /// capturas mostram só o véu, o recorte e o botão: o rosto, a etiqueta e o braço são de
        /// outras issues.
        @Test("O véu aparece sobre uma mesa inventada, com o botão dentro e fora do recorte")
        func capturas() throws {
            let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map {
                URL(fileURLWithPath: $0)
            }
            for (largura, altura) in [(640, 420), (900, 560)] as [(CGFloat, CGFloat)] {
                // O que vai ser enviado ocupa o alto da janela inventada, e o botão fica na
                // coluna da direita: abaixo dele, dentro dele ou na borda de baixo dele.
                let envio = CGRect(x: 84, y: 64, width: largura - 168, height: 112)
                let cenas: [(String, CGRect)] = [
                    (
                        "botao-fora",
                        CGRect(x: largura - 194, y: altura - 120, width: 96, height: 26)
                    ),
                    ("botao-dentro", CGRect(x: largura - 194, y: 140, width: 96, height: 26)),
                    ("botao-na-borda", CGRect(x: largura - 194, y: 163, width: 96, height: 26)),
                ]
                // A leitura que vale no app, com o botão sempre aceso, e a da versão 4.
                for (leitura, sempre) in [("botao-sempre-aceso", true), ("versao-4", false)] {
                    for (cena, botao) in cenas {
                        for mesaEscura in [false, true] {
                            let (janelas, _) = Base.janelas(
                                CGRect(x: 0, y: 0, width: largura, height: altura))
                            defer { janelas.esconde() }
                            janelas.mostra()
                            let janela = try #require(janelas.paineis.first)
                            let conteudo = try #require(janela.contentView)
                            // O recorte e o botão aceso com a folga de 5 pt da conta do lugar.
                            var lugar = Self.lugar(nil, nil)
                            lugar.recorte = envio.insetBy(dx: -5, dy: -5)
                            lugar.aceso = botao.insetBy(dx: -5, dy: -5)
                            if sempre {
                                janelas.pedido = Pedido(monitor: 0, lugar: lugar)
                            } else {
                                let monitores: [Veu.Monitor] = [
                                    (
                                        janela: CGRect(x: 0, y: 0, width: largura, height: altura),
                                        area: CGRect(
                                            x: 0, y: 10, width: largura, height: altura - 10)
                                    )
                                ]
                                let veu = try #require(
                                    Veu.deCadaJanela(
                                        lugar, monitor: 0, monitores: monitores,
                                        botaoSempreAceso: false)[0])
                                conteudo.addSubview(VistaDoPedido(frame: conteudo.bounds, veu: veu))
                            }
                            #expect(Self.vistas(janela).count == 1, "\(cena) \(leitura)")
                            // A mesa vai por baixo do véu.
                            conteudo.addSubview(
                                MesaInventada(
                                    frame: conteudo.bounds, botao: botao, escuro: mesaEscura),
                                positioned: .below, relativeTo: nil)
                            let imagem = try Base.desenha(janela)
                            // No recorte e no botão, a mesa aparece como é. Fora deles, escura.
                            let noRecorte = try Base.cor(imagem, 90, 70)
                            let noBotao = try Base.cor(imagem, Int(botao.midX), Int(botao.midY))
                            let noVeu = try Base.cor(imagem, 30, Int(altura) - 20)
                            let claro = mesaEscura ? 0x19 : 0xF4
                            #expect(abs(noRecorte[0] - claro) <= 40, "\(cena) \(leitura)")
                            #expect(abs(noBotao[0] - (mesaEscura ? 0x33 : 0xD6)) <= 40, "\(cena)")
                            #expect(noVeu[0] < (mesaEscura ? 30 : 90), "\(cena) \(leitura)")
                            #expect(noVeu[3] == 255)
                            // O contorno do recorte, 3 pontos acima dele.
                            let contorno = try Self.tinta(imagem, Int(largura) / 2, 56)
                            #expect(contorno == .vermelho, "\(cena) \(leitura)")
                            guard let pasta else { continue }
                            let png = try #require(
                                imagem.representation(using: .png, properties: [:]))
                            let tema = mesaEscura ? "escuro" : "claro"
                            let nome = "pedido-\(Int(largura))-\(cena)-\(leitura)-\(tema).png"
                            try png.write(to: pasta.appendingPathComponent(nome))
                        }
                    }
                }
            }
        }
    }
#endif
