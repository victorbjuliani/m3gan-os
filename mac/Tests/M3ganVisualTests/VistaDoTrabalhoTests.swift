#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Testing

    @testable import M3ganVisual

    /// O que há num ponto do desenho.
    enum Tinta: Equatable {
        case vazio, amarelo, preto, ouro, sombra, outra
    }

    /// Uma mesa inventada para as capturas, nas cores do protótipo: o fundo, a barra de menus, uma
    /// janela com linhas no lugar do texto e um botão. Nada aqui vem de uma tela de verdade.
    final class MesaInventada: NSView {
        private let botao: CGRect
        private let escuro: Bool

        init(frame: CGRect, botao: CGRect, escuro: Bool) {
            self.botao = botao
            self.escuro = escuro
            super.init(frame: frame)
        }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        override func draw(_ sujo: NSRect) {
            let pinta = { (claro: Int, noEscuro: Int, onde: CGRect) in
                let valor = self.escuro ? noEscuro : claro
                NSColor(
                    srgbRed: CGFloat(valor >> 16 & 0xFF) / 255,
                    green: CGFloat(valor >> 8 & 0xFF) / 255, blue: CGFloat(valor & 0xFF) / 255,
                    alpha: 1
                ).setFill()
                onde.fill()
            }
            pinta(0xAEB2A5, 0x121614, bounds)
            pinta(0xE6E5D8, 0x232826, CGRect(x: 0, y: 0, width: bounds.width, height: 10))
            let janela = CGRect(x: 70, y: 30, width: bounds.width - 140, height: bounds.height - 90)
            pinta(0xF4F3EA, 0x191D1B, janela)
            pinta(
                0xE6E5D8, 0x232826,
                CGRect(x: janela.minX, y: janela.minY, width: janela.width, height: 26))
            for linha in 0..<5 {
                pinta(
                    0xCFCFC0, 0x363D39,
                    CGRect(
                        x: janela.minX + 24, y: janela.minY + 50 + CGFloat(linha) * 18,
                        width: janela.width * (linha % 2 == 0 ? 0.6 : 0.45), height: 8))
            }
            pinta(0xD6D6C5, 0x333A36, botao)
        }
    }

    @MainActor
    @Suite("Moldura e marca do trabalho", .serialized)
    struct VistaDoTrabalhoTests {
        /// O principal, de 600 por 400, e um segundo à direita, que começa 40 pontos acima. Cada um
        /// tem 10 pontos de barra de menus: a área do primeiro tem 600 por 390 e a do segundo, 500
        /// por 290, e as duas começam 10 pontos abaixo do alto da janela.
        static let um = CGRect(x: 0, y: 0, width: 600, height: 400)
        static let outro = CGRect(x: 600, y: 40, width: 500, height: 300)
        /// Um alvo no primeiro monitor. Os colchetes dele vão de 195 a 305 e de 145 a 195.
        static let alvo = CGRect(x: 200, y: 150, width: 100, height: 40)
        /// Um alvo no segundo monitor, que começa em 600 por 60 nas medidas de cima para baixo. Na
        /// janela dele, o alvo fica em 100 por 100 e os colchetes começam em 95 por 95.
        static let alvoNoOutro = CGRect(x: 700, y: 160, width: 80, height: 30)

        typealias Trabalho = Janelas.Trabalho

        /// As janelas sobre monitores inventados. O modo de teste abre sem o rosto.
        static func janelas(teste: Bool = false, _ quadros: CGRect...) -> (
            Janelas, MonitoresDeTeste
        ) {
            _ = NSApplication.shared
            let monitores = MonitoresDeTeste(quadros)
            let janelas = Janelas(
                teste: teste, rosto: { () throws(ErroDoRosto) in throw .semMetal },
                escreve: { _ in }
            ) { monitores.lista }
            return (janelas, monitores)
        }

        static func vistas(_ janela: NSWindow) -> [VistaDoTrabalho] {
            (janela.contentView?.subviews ?? []).compactMap { $0 as? VistaDoTrabalho }
        }

        /// Põe todas as janelas num tema do Mac.
        static func tema(_ janelas: Janelas, _ nome: NSAppearance.Name) {
            for janela in janelas.paineis { janela.appearance = NSAppearance(named: nome) }
        }

        /// Desenha o conteúdo da janela fora da tela.
        static func desenha(_ janela: NSWindow) throws -> NSBitmapImageRep {
            let vista = try #require(janela.contentView)
            let imagem = try #require(vista.bitmapImageRepForCachingDisplay(in: vista.bounds))
            // O AppKit não limpa a imagem antes de desenhar nela.
            if let bytes = imagem.bitmapData {
                memset(bytes, 0, imagem.bytesPerRow * imagem.pixelsHigh)
            }
            vista.cacheDisplay(in: vista.bounds, to: imagem)
            return imagem
        }

        /// A cor de um ponto, em vermelho, verde, azul e opacidade de 0 a 255. O ponto é contado
        /// de cima para baixo, a partir do canto da janela.
        static func cor(_ imagem: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> [Int] {
            let escala = imagem.pixelsWide / Int(imagem.size.width)
            let ponto = try #require(imagem.colorAt(x: x * escala, y: y * escala))
            let cor = try #require(ponto.usingColorSpace(.sRGB))
            return [cor.redComponent, cor.greenComponent, cor.blueComponent, cor.alphaComponent]
                .map { Int(($0 * 255).rounded()) }
        }

        /// O Mac da CI desenha com a curva de cor do monitor dele, que muda um pouco os tons. As
        /// cores daqui ficam a mais de 100 uma da outra em algum canal.
        static func tinta(_ imagem: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> Tinta {
            let cor = try Self.cor(imagem, x, y)
            let perto = { (alvo: [Int]) in zip(cor, alvo).allSatisfy { abs($0 - $1) <= 40 } }
            if cor[3] < 6 { return .vazio }
            // A sombra é o preto do protótipo com metade da opacidade.
            if cor[3] < 230 {
                return (77...178).contains(cor[3]) && perto([13, 15, 13]) ? .sombra : .outra
            }
            if perto([0xFF, 0xC7, 0x26]) { return .amarelo }
            if perto([0x8A, 0x64, 0x00]) { return .ouro }
            if perto([0x0D, 0x0F, 0x0D]) { return .preto }
            return .outra
        }

        /// Confere uma lista de pontos de uma vez, dizendo qual deles não bateu.
        static func confere(_ imagem: NSBitmapImageRep, _ pontos: [(Int, Int, Tinta)]) throws {
            for (x, y, esperada) in pontos {
                let tinta = try Self.tinta(imagem, x, y)
                #expect(tinta == esperada, "em \(x) por \(y)")
            }
        }

        /// Os pontos escuros de um retângulo, como os da letra preta sobre o amarelo: opacos e com
        /// pouco vermelho.
        static func escuros(_ imagem: NSBitmapImageRep, em caixa: CGRect) throws -> [(Int, Int)] {
            var achados: [(Int, Int)] = []
            for y in Int(caixa.minY)..<Int(caixa.maxY) {
                for x in Int(caixa.minX)..<Int(caixa.maxX) {
                    let cor = try Self.cor(imagem, x, y)
                    if cor[3] > 230, cor[0] < 160 { achados.append((x, y)) }
                }
            }
            return achados
        }

        /// O que os colchetes do alvo do primeiro monitor pintam, na cor dada, e o que deixam
        /// livre. Cada braço tem 15 pontos de comprido e 2 de espessura, por dentro do retângulo
        /// de 195 a 305 e de 145 a 195.
        static func colchetes(_ cor: Tinta) -> [(Int, Int, Tinta)] {
            [
                // Em cima, à esquerda.
                (195, 145, cor), (209, 146, cor), (210, 145, .vazio), (200, 147, .vazio),
                (196, 159, cor), (195, 160, .vazio), (197, 150, .vazio),
                // Em cima, à direita.
                (290, 145, cor), (304, 146, cor), (289, 145, .vazio), (303, 159, cor),
                (302, 150, .vazio), (304, 160, .vazio),
                // Embaixo, à esquerda.
                (195, 194, cor), (209, 193, cor), (200, 192, .vazio), (196, 180, cor),
                (196, 179, .vazio),
                // Embaixo, à direita.
                (304, 194, cor), (290, 193, cor), (289, 194, .vazio), (303, 180, cor),
                (304, 179, .vazio),
                // O meio de cada lado, o alvo e o lado de fora ficam livres.
                (250, 145, .vazio), (250, 194, .vazio), (195, 170, .vazio), (304, 170, .vazio),
                (250, 170, .vazio), (194, 145, .vazio), (195, 144, .vazio), (305, 194, .vazio),
                (304, 195, .vazio),
            ]
        }

        /// Os mesmos dois monitores com o Dock à esquerda de cada um, em 60 pontos. Nas medidas do
        /// macOS, de baixo para cima, sobra de 60 a 600 no primeiro e de 660 a 1100 no segundo. A
        /// barra de menus segue com 10 pontos.
        static let comDoca: [Janelas.Monitor] = [
            (tela: um, visivel: CGRect(x: 60, y: 0, width: 540, height: 390)),
            (tela: outro, visivel: CGRect(x: 660, y: 40, width: 440, height: 290)),
        ]

        /// O que as janelas mostram do trabalho: de cada vista de cada janela, o quadro, a moldura
        /// e a marca que ela desenha.
        static func mostrado(_ janelas: Janelas) -> ([[CGRect]], [[Moldura?]], [[Mira?]]) {
            let vistas = janelas.paineis.map { Self.vistas($0) }
            return (
                vistas.map { daJanela in daJanela.map { $0.frame } },
                vistas.map { daJanela in daJanela.map { $0.moldura } },
                vistas.map { daJanela in daJanela.map { $0.mira } }
            )
        }

        /// O que as janelas de `um` e de `outro` devem mostrar com um valor de `trabalho`, pelas
        /// contas de `Moldura` e de `Mira`: nada, ou uma vista só, na janela do monitor da ação.
        /// `doca` é a largura do Dock à esquerda de cada monitor.
        static func esperado(_ trabalho: Trabalho?, doca: CGFloat) -> (
            [[CGRect]], [[Moldura?]], [[Mira?]]
        ) {
            var quadros: [[CGRect]] = [[], []]
            var molduras: [[Moldura?]] = [[], []]
            var miras: [[Mira?]] = [[], []]
            guard let trabalho else { return (quadros, molduras, miras) }
            // O tamanho da janela do monitor da ação e o canto dela, medido do alto do principal.
            let tamanho = [Self.um.size, Self.outro.size][trabalho.monitor]
            let canto = [CGPoint(x: 0, y: 0), CGPoint(x: 600, y: 60)][trabalho.monitor]
            // A área começa depois do Dock e 10 pontos abaixo do alto da janela, e vai até o pé.
            let area = CGRect(
                x: doca, y: 10, width: tamanho.width - doca, height: tamanho.height - 10)
            let verbo = trabalho.verbo.map { ($0, VistaDoTrabalho.tamanho(de: $0)) }
            quadros[trabalho.monitor] = [CGRect(origin: .zero, size: tamanho)]
            molduras[trabalho.monitor] = [Moldura(em: area)]
            miras[trabalho.monitor] = [
                trabalho.alvo.flatMap {
                    Mira(alvo: $0.offsetBy(dx: -canto.x, dy: -canto.y), em: area, verbo: verbo)
                }
            ]
            return (quadros, molduras, miras)
        }

        @Test("Fora do trabalho, nenhuma janela mostra moldura nem marca")
        func foraDoTrabalho() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.trabalho == nil)
            #expect(janelas.paineis.count == 2)
            for janela in janelas.paineis {
                #expect(Self.vistas(janela).isEmpty)
                try Self.confere(
                    Self.desenha(janela),
                    [(250, 10, .vazio), (13, 15, .vazio), (0, 150, .vazio)])
            }
        }

        @Test(
            "Enquanto ela trabalha, só o monitor da ação mostra a linha, abaixo da barra de menus")
        func soNoMonitorDaAcao() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.trabalho = Trabalho(monitor: 1)
            #expect(janelas.paineis.map { Self.vistas($0).count } == [0, 1])
            let vista = try #require(Self.vistas(janelas.paineis[1]).first)
            // A vista cobre a janela inteira, para a sombra poder passar 1 ponto da área.
            #expect(vista.frame == CGRect(x: 0, y: 0, width: 500, height: 300))
            // Sem alvo, a moldura aparece sem a marca.
            #expect(vista.moldura != nil)
            #expect(vista.mira == nil)
            // A linha amarela tem 2 pontos e fica toda dentro da área. A sombra tem 4, no mesmo
            // caminho: sobra 1 ponto de cada lado da linha, e o de fora entra na barra de menus.
            try Self.confere(
                Self.desenha(janelas.paineis[1]),
                [
                    (250, 1, .vazio), (250, 8, .vazio), (250, 9, .sombra), (250, 10, .amarelo),
                    (250, 11, .amarelo), (250, 12, .sombra), (250, 13, .vazio),
                    (0, 150, .amarelo), (1, 150, .amarelo), (2, 150, .sombra), (3, 150, .vazio),
                    (250, 296, .vazio), (250, 297, .sombra), (250, 298, .amarelo),
                    (250, 299, .amarelo),
                    (496, 150, .vazio), (497, 150, .sombra), (498, 150, .amarelo),
                    (499, 150, .amarelo),
                    (250, 150, .vazio),
                ])
            try Self.confere(
                Self.desenha(janelas.paineis[0]), [(300, 10, .vazio), (13, 15, .vazio)])
            // A ação passa para o primeiro monitor, e a moldura vai junto.
            janelas.trabalho = Trabalho(monitor: 0)
            #expect(janelas.paineis.map { Self.vistas($0).count } == [1, 0])
            try Self.confere(Self.desenha(janelas.paineis[0]), [(300, 10, .amarelo)])
            try Self.confere(Self.desenha(janelas.paineis[1]), [(250, 10, .vazio)])
        }

        /// Um ponto no meio de uma listra amarela e um no meio de uma preta em cada braço dos
        /// quatro cantos, contados da origem de uma área de 600 por 390. As cores foram
        /// conferidas no desenho do protótipo aprovado: a listra é amarela onde
        /// ((x − y) / √2) mod 32 fica abaixo de 16.
        static let amarelos = [
            (13, 5), (5, 35), (556, 5), (594, 36), (573, 384), (594, 353), (30, 384), (5, 352),
        ]
        static let pretos = [
            (35, 5), (5, 13), (578, 5), (594, 13), (554, 384), (594, 375), (12, 384), (5, 375),
        ]

        @Test("A fita dos quatro cantos tem as listras do protótipo, contadas da origem da área")
        func fita() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.trabalho = Trabalho(monitor: 0)
            let imagem = try Self.desenha(janelas.paineis[0])
            // A área começa 10 pontos abaixo do alto da janela.
            try Self.confere(imagem, Self.amarelos.map { ($0.0, $0.1 + 10, Tinta.amarelo) })
            try Self.confere(imagem, Self.pretos.map { ($0.0, $0.1 + 10, Tinta.preto) })
            try Self.confere(
                imagem,
                [
                    // A fita tem 10 pontos de largura, a 1 da borda, e cada braço acaba a 46.
                    (10, 40, .preto), (13, 40, .vazio), (49, 16, .vazio), (6, 59, .vazio),
                    (11, 21, .vazio),
                    // A fita passa por cima da linha: aqui a linha sozinha seria amarela.
                    (35, 11, .preto),
                    // Fora da fita, a quina da linha segue amarela.
                    (0, 10, .amarelo),
                ])
        }

        @Test("No segundo monitor, a área e o alvo são medidos do canto de cima do principal")
        func segundoMonitor() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            janelas.trabalho = Trabalho(monitor: 1, alvo: Self.alvoNoOutro)
            let imagem = try Self.desenha(janelas.paineis[1])
            // As listras de uma área de 500 por 290, conferidas no desenho do protótipo.
            let amarelos = [
                (13, 5), (5, 35), (465, 5), (494, 26), (473, 284), (494, 253), (20, 284), (5, 261),
            ]
            let pretos = [(35, 5), (5, 13), (494, 275), (43, 284)]
            try Self.confere(imagem, amarelos.map { ($0.0, $0.1 + 10, Tinta.amarelo) })
            try Self.confere(imagem, pretos.map { ($0.0, $0.1 + 10, Tinta.preto) })
            try Self.confere(
                imagem,
                [
                    (250, 10, .amarelo), (95, 95, .amarelo), (184, 134, .amarelo),
                    (140, 115, .vazio),
                ])
            let vista = try #require(Self.vistas(janelas.paineis[1]).first)
            #expect(vista.mira?.colchetes == CGRect(x: 95, y: 95, width: 90, height: 40))
        }

        @Test("Com o Dock numa lateral, a moldura e as listras começam depois da faixa dele")
        func docaNaLateral() throws {
            let (janelas, monitores) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            // O Dock ocupa 60 pontos à esquerda, e a barra de menus, 10 em cima. Nas medidas do
            // macOS, de baixo para cima, sobra de 60 a 600 e de 0 a 390.
            monitores.lista = [
                (tela: Self.um, visivel: CGRect(x: 60, y: 0, width: 540, height: 390))
            ]
            janelas.mostra()
            #expect(janelas.areas.map(\.area) == [CGRect(x: 60, y: 10, width: 540, height: 390)])
            janelas.trabalho = Trabalho(monitor: 0)
            let imagem = try Self.desenha(janelas.paineis[0])
            try Self.confere(
                imagem,
                [
                    // A linha da esquerda fica depois do Dock, com a sombra dos dois lados.
                    (58, 200, .vazio), (59, 200, .sombra), (60, 200, .amarelo),
                    (61, 200, .amarelo), (62, 200, .sombra), (63, 200, .vazio),
                    (0, 200, .vazio), (30, 10, .vazio),
                    // As outras três seguem na borda do monitor.
                    (300, 10, .amarelo), (599, 200, .amarelo), (300, 399, .amarelo),
                ])
            // As listras do canto de cima, à esquerda, são as da área de 600 por 390: contam da
            // origem da área, que aqui fica 60 pontos à direita do canto da janela.
            try Self.confere(
                imagem,
                [
                    (13 + 60, 5 + 10, .amarelo), (5 + 60, 35 + 10, .amarelo),
                    (35 + 60, 5 + 10, .preto), (5 + 60, 13 + 10, .preto),
                ])
        }

        @Test("O alvo do passo ganha os quatro colchetes, com o traço por dentro deles")
        func marcaNoAlvo() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // Ação sem verbo aprovado: os colchetes aparecem sozinhos.
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo)
            let vista = try #require(Self.vistas(janelas.paineis[0]).first)
            let area = CGRect(x: 0, y: 10, width: 600, height: 390)
            #expect(vista.mira == Mira(alvo: Self.alvo, em: area))
            #expect(vista.mira?.verbo == nil)
            let imagem = try Self.desenha(janelas.paineis[0])
            try Self.confere(imagem, Self.colchetes(.amarelo))
            // Onde o verbo ficaria não há nada.
            try Self.confere(imagem, [(196, 122, .vazio), (220, 131, .vazio), (196, 141, .vazio)])
        }

        @Test("Numa marca baixa, o braço em pé tem a altura dela e o deitado segue com 15 pontos")
        func marcaBaixa() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // O alvo tem 2 pontos de altura: os colchetes vão de 195 a 305 e de 145 a 157.
            janelas.trabalho = Trabalho(
                monitor: 0, alvo: CGRect(x: 200, y: 150, width: 100, height: 2))
            let vista = try #require(Self.vistas(janelas.paineis[0]).first)
            #expect(vista.mira?.braco == CGSize(width: 15, height: 12))
            try Self.confere(
                Self.desenha(janelas.paineis[0]),
                [
                    // O braço deitado: 15 pontos de comprido, 2 de espessura.
                    (195, 145, .amarelo), (209, 146, .amarelo), (210, 146, .vazio),
                    (290, 156, .amarelo), (289, 156, .vazio),
                    // O braço em pé ocupa a altura toda, sem passar dela.
                    (196, 150, .amarelo), (303, 150, .amarelo), (195, 144, .vazio),
                    (196, 157, .vazio), (304, 143, .vazio),
                    // Entre os braços e fora deles não há nada.
                    (250, 150, .vazio), (197, 150, .vazio), (302, 150, .vazio),
                ])
        }

        @Test("Quando o passo troca, a marca vai para o alvo novo e sai do antigo")
        func marcaTrocaDeAlvo() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo, verbo: .abrindo)
            try Self.confere(Self.desenha(janelas.paineis[0]), [(195, 145, .amarelo)])
            // O alvo novo: os colchetes dele vão de 395 a 465 e de 295 a 335.
            let novo = CGRect(x: 400, y: 300, width: 60, height: 30)
            janelas.trabalho = Trabalho(monitor: 0, alvo: novo, verbo: .clicando)
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            let imagem = try Self.desenha(janelas.paineis[0])
            try Self.confere(imagem, [(395, 295, .amarelo), (464, 334, .amarelo)])
            // Do alvo antigo não sobra colchete nem verbo.
            try Self.confere(imagem, Self.colchetes(.vazio))
            try Self.confere(imagem, [(196, 122, .vazio), (220, 131, .vazio)])
            // Entre um passo e outro não há alvo: a marca some e a moldura fica.
            janelas.trabalho = Trabalho(monitor: 0)
            try Self.confere(
                Self.desenha(janelas.paineis[0]),
                [(395, 295, .vazio), (464, 334, .vazio), (300, 10, .amarelo)])
        }

        @Test("Quando só o verbo muda no mesmo alvo, a caixa troca de tamanho, some ou aparece")
        func verboTroca() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // A caixa de todo verbo começa em 195 por 121. Esta é a primeira coluna depois dela.
            let fim = { (verbo: Verbo) in 195 + Int(VistaDoTrabalho.tamanho(de: verbo).width) }
            /// Põe o verbo no mesmo monitor e no mesmo alvo e devolve o desenho.
            func marcada(_ verbo: Verbo?) throws -> NSBitmapImageRep {
                janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo, verbo: verbo)
                #expect(Self.vistas(janelas.paineis[0]).count == 1)
                let vista = try #require(Self.vistas(janelas.paineis[0]).first)
                #expect(vista.mira?.verbo == verbo)
                let imagem = try Self.desenha(janelas.paineis[0])
                // O alvo é o mesmo: os colchetes não saem do lugar.
                try Self.confere(imagem, Self.colchetes(.amarelo))
                return imagem
            }
            try Self.confere(
                marcada(.escrevendo), [(195, 121, .amarelo), (fim(.escrevendo) - 1, 121, .amarelo)])
            // De um verbo para outro, mais curto: a caixa encolhe, e a ponta da antiga fica vazia.
            try Self.confere(
                marcada(.lendo),
                [
                    (195, 121, .amarelo), (fim(.lendo) - 1, 121, .amarelo),
                    (fim(.lendo), 121, .vazio), (fim(.escrevendo) - 1, 121, .vazio),
                ])
            // De um verbo para nenhum: a caixa some.
            try Self.confere(
                marcada(nil), [(195, 121, .vazio), (fim(.lendo) - 1, 121, .vazio)])
            // De nenhum para um verbo: a caixa aparece.
            try Self.confere(
                marcada(.clicando), [(195, 121, .amarelo), (fim(.clicando) - 1, 121, .amarelo)])
        }

        @Test("Quando só o alvo muda, com o mesmo verbo ou sem verbo, a marca sai do antigo")
        func alvoTroca() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // O alvo novo: os colchetes dele vão de 395 a 465 e de 295 a 335, e a caixa do verbo
            // dele começa em 395 por 271. A do primeiro alvo começa em 195 por 121.
            let novo = CGRect(x: 400, y: 300, width: 60, height: 30)
            let verbos: [Verbo?] = [.clicando, nil]
            for verbo in verbos {
                /// Põe o alvo no mesmo monitor, com o mesmo verbo, e devolve o desenho.
                func marcada(_ alvo: CGRect?) throws -> NSBitmapImageRep {
                    janelas.trabalho = Trabalho(monitor: 0, alvo: alvo, verbo: verbo)
                    #expect(Self.vistas(janelas.paineis[0]).count == 1)
                    let imagem = try Self.desenha(janelas.paineis[0])
                    // A moldura não sai do lugar.
                    try Self.confere(imagem, [(300, 10, .amarelo), (13, 15, .amarelo)])
                    return imagem
                }
                // A caixa do verbo só aparece quando há verbo.
                let caixa: Tinta = verbo == nil ? .vazio : .amarelo
                var imagem = try marcada(Self.alvo)
                try Self.confere(imagem, Self.colchetes(.amarelo))
                try Self.confere(
                    imagem, [(195, 121, caixa), (395, 295, .vazio), (395, 271, .vazio)])
                // De um alvo para outro: a marca vai para o novo, e do antigo não sobra nada.
                imagem = try marcada(novo)
                try Self.confere(imagem, Self.colchetes(.vazio))
                try Self.confere(
                    imagem,
                    [
                        (395, 295, .amarelo), (464, 334, .amarelo), (395, 271, caixa),
                        (195, 121, .vazio),
                    ])
                // De um alvo para nenhum: a marca some.
                imagem = try marcada(nil)
                try Self.confere(imagem, Self.colchetes(.vazio))
                try Self.confere(
                    imagem,
                    [
                        (395, 295, .vazio), (464, 334, .vazio), (395, 271, .vazio),
                        (195, 121, .vazio),
                    ])
                // De nenhum para um alvo: a marca aparece.
                imagem = try marcada(Self.alvo)
                try Self.confere(imagem, Self.colchetes(.amarelo))
                try Self.confere(imagem, [(195, 121, caixa), (395, 295, .vazio)])
                // Parar, para a volta sem verbo não começar por uma troca só de verbo.
                janelas.trabalho = nil
            }
        }

        @Test("Quando só o monitor muda, a moldura e a marca trocam de janela, com alvo ou sem")
        func monitorTroca() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            /// Põe o monitor da ação, com o mesmo alvo e o mesmo verbo, e devolve o desenho de
            /// cada janela.
            func posto(_ monitor: Int, _ alvo: CGRect?, _ verbo: Verbo?) throws
                -> [NSBitmapImageRep]
            {
                janelas.trabalho = Trabalho(monitor: monitor, alvo: alvo, verbo: verbo)
                let vistas = janelas.paineis.map { Self.vistas($0).count }
                #expect(vistas == (monitor == 0 ? [1, 0] : [0, 1]))
                return try janelas.paineis.map { try Self.desenha($0) }
            }
            // A ação vai do primeiro monitor para o segundo e volta.
            let idaEVolta = [0, 1, 0]
            // Com o alvo no primeiro monitor. No segundo, esse alvo fica fora, e não há marca.
            for monitor in idaEVolta {
                let imagens = try posto(monitor, Self.alvo, .clicando)
                let noPrimeiro: Tinta = monitor == 0 ? .amarelo : .vazio
                let noSegundo: Tinta = monitor == 1 ? .amarelo : .vazio
                try Self.confere(imagens[0], Self.colchetes(noPrimeiro))
                try Self.confere(imagens[0], [(300, 10, noPrimeiro), (195, 121, noPrimeiro)])
                try Self.confere(imagens[1], [(250, 10, noSegundo), (95, 95, .vazio)])
            }
            janelas.trabalho = nil
            // Com o alvo no segundo monitor: os colchetes começam em 95 por 95, e a caixa do
            // verbo, em 95 por 71. A marca só aparece quando a ação está nele.
            for monitor in idaEVolta {
                let imagens = try posto(monitor, Self.alvoNoOutro, .lendo)
                let noPrimeiro: Tinta = monitor == 0 ? .amarelo : .vazio
                let noSegundo: Tinta = monitor == 1 ? .amarelo : .vazio
                try Self.confere(imagens[0], [(300, 10, noPrimeiro), (13, 15, noPrimeiro)])
                try Self.confere(
                    imagens[1],
                    [
                        (250, 10, noSegundo), (95, 95, noSegundo), (184, 134, noSegundo),
                        (95, 71, noSegundo),
                    ])
            }
            janelas.trabalho = nil
            // Sem alvo, só a moldura troca de janela.
            for monitor in idaEVolta {
                let imagens = try posto(monitor, nil, nil)
                let noPrimeiro: Tinta = monitor == 0 ? .amarelo : .vazio
                let noSegundo: Tinta = monitor == 1 ? .amarelo : .vazio
                try Self.confere(imagens[0], [(300, 10, noPrimeiro), (13, 15, noPrimeiro)])
                try Self.confere(imagens[1], [(250, 10, noSegundo), (13, 15, noSegundo)])
            }
        }

        @Test(
            "O verbo fica numa caixa amarela, com a letra preta, no lugar que a conta da marca dá",
            arguments: Verbo.allCases)
        func verbo(_ verbo: Verbo) throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // A caixa do protótipo: a letra de 12 pontos, seminegrito, com 7 pontos de folga de
            // cada lado, 4 em cima e 5 embaixo de uma linha de 12.
            let letra = NSFont.systemFont(ofSize: 12, weight: .semibold)
            let largura = NSAttributedString(string: verbo.rawValue, attributes: [.font: letra])
                .size().width
            let caixa = CGSize(width: ceil(largura) + 14, height: 21)
            #expect(VistaDoTrabalho.tamanho(de: verbo) == caixa)
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo, verbo: verbo)
            let vista = try #require(Self.vistas(janelas.paineis[0]).first)
            #expect(vista.mira?.verbo == verbo)
            // 3 pontos acima dos colchetes, alinhada à esquerda deles.
            let etiqueta = CGRect(origin: CGPoint(x: 195, y: 121), size: caixa)
            #expect(vista.mira?.etiqueta == etiqueta)
            let imagem = try Self.desenha(janelas.paineis[0])
            try Self.confere(imagem, Self.colchetes(.amarelo))
            let direita = Int(etiqueta.maxX)
            try Self.confere(
                imagem,
                [
                    (195, 121, .amarelo), (direita - 1, 121, .amarelo), (195, 141, .amarelo),
                    (direita - 1, 141, .amarelo),
                    // Fora da caixa, e nos 3 pontos entre ela e os colchetes, não há nada.
                    (194, 121, .vazio), (195, 120, .vazio), (direita, 130, .vazio),
                    (220, 142, .vazio), (220, 144, .vazio),
                ])
            // A letra é escura e fica dentro das folgas da caixa.
            let letras = try Self.escuros(imagem, em: etiqueta)
            #expect(letras.count >= 20, "\(letras.count) pontos escuros")
            #expect(letras.allSatisfy { $0.0 >= 195 + 6 && $0.0 < direita - 6 })
            #expect(letras.allSatisfy { $0.1 >= 121 + 4 && $0.1 <= 121 + 16 })
            // A linha de 12 pontos fica no meio dessa faixa, e o meio da letra, perto do meio dela.
            let meio = Double(letras.map { $0.1 - 121 }.reduce(0, +)) / Double(max(letras.count, 1))
            #expect((9...12.5).contains(meio), "meio da letra a \(meio) pontos do alto da caixa")
        }

        @Test("Os verbos mais compridos ganham caixas mais largas, todas com 21 pontos de altura")
        func tamanhoDoVerbo() {
            let largura = { (verbo: Verbo) in VistaDoTrabalho.tamanho(de: verbo).width }
            #expect(largura(.escrevendo) > largura(.clicando))
            #expect(largura(.clicando) > largura(.lendo))
            #expect(Verbo.allCases.allSatisfy { VistaDoTrabalho.tamanho(de: $0).height == 21 })
        }

        @Test("Com o alvo no alto do monitor, o verbo vai para baixo dos colchetes")
        func verboEmbaixo() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // Os colchetes param no alto da área, em 10, e vão até 57.
            janelas.trabalho = Trabalho(
                monitor: 0, alvo: CGRect(x: 200, y: 12, width: 100, height: 40), verbo: .lendo)
            let vista = try #require(Self.vistas(janelas.paineis[0]).first)
            #expect(vista.mira?.etiqueta?.origin == CGPoint(x: 195, y: 60))
            try Self.confere(
                Self.desenha(janelas.paineis[0]),
                [(195, 60, .amarelo), (195, 80, .amarelo), (195, 81, .vazio), (220, 58, .vazio)])
        }

        @Test("Os colchetes seguem o tema do Mac, como no protótipo, e a linha e o verbo não")
        func temaDoMac() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo, verbo: .escrevendo)
            for (tema, cor) in [(NSAppearance.Name.aqua, Tinta.ouro), (.darkAqua, .amarelo)] {
                Self.tema(janelas, tema)
                let imagem = try Self.desenha(janelas.paineis[0])
                try Self.confere(imagem, Self.colchetes(cor))
                try Self.confere(
                    imagem,
                    [
                        (300, 10, .amarelo), (300, 12, .sombra), (13, 15, .amarelo),
                        (35, 15, .preto), (195, 121, .amarelo),
                    ])
                let caixa = CGRect(x: 195, y: 121, width: 60, height: 21)
                #expect(try Self.escuros(imagem, em: caixa).count >= 20)
            }
        }

        @Test("Parar tira a moldura e a marca na mesma chamada")
        func parar() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo, verbo: .clicando)
            try Self.confere(
                Self.desenha(janelas.paineis[0]),
                [
                    (300, 10, .amarelo), (13, 15, .amarelo), (195, 145, .amarelo),
                    (195, 121, .amarelo),
                ])
            janelas.trabalho = nil
            #expect(janelas.paineis.allSatisfy { Self.vistas($0).isEmpty })
            #expect(janelas.paineis.allSatisfy { ($0.contentView?.subviews ?? []).isEmpty })
            try Self.confere(
                Self.desenha(janelas.paineis[0]),
                [(300, 10, .vazio), (13, 15, .vazio), (195, 145, .vazio), (195, 121, .vazio)])
        }

        @Test("Nada do desenho recebe clique: o clique chega a quem está embaixo")
        func semClique() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            let embaixo = VistaQueConta(frame: conteudo.bounds)
            conteudo.addSubview(embaixo)
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo, verbo: .clicando)
            let vista = try #require(Self.vistas(janela).first)
            // A moldura e a marca não são controles: o mouse da janela segue desligado.
            #expect(janelas.controles.isEmpty)
            #expect(janelas.relogio == nil)
            #expect(janela.ignoresMouseEvents)
            // Como fica com o ponteiro em cima de um controle de outra parte da janela.
            janela.ignoresMouseEvents = false
            // Na linha, na fita, num colchete e no verbo, de cima para baixo.
            let pontos = [
                CGPoint(x: 300, y: 11), CGPoint(x: 13, y: 15), CGPoint(x: 196, y: 146),
                CGPoint(x: 199, y: 125),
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

        @Test("Com os colchetes por cima do botão de teste, o clique ainda é do botão")
        func botaoEmbaixoDaMarca() throws {
            let (janelas, _) = Self.janelas(teste: true, Self.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            let botao = try #require(JanelasTests.botoes(janela).first)
            let controles = janelas.controles
            // O botão vai de 380 a 500 e de 284 a 316. O alvo é o meio dele, e os colchetes, de
            // 387 a 493 e de 289 a 311, ficam por cima do botão.
            janelas.trabalho = Trabalho(
                monitor: 0, alvo: CGRect(x: 392, y: 294, width: 96, height: 12), verbo: .clicando)
            #expect(Self.vistas(janela).count == 1)
            #expect(janelas.controles == controles)
            // Num colchete e no meio do alvo. A janela mede de baixo para cima.
            for ponto in [CGPoint(x: 388, y: 400 - 290), CGPoint(x: 440, y: 400 - 300)] {
                #expect(conteudo.hitTest(ponto) === botao)
            }
        }

        @Test(
            "Se os monitores mudam no meio do trabalho, a moldura e a marca voltam na janela nova")
        func monitorQueMuda() async throws {
            let (janelas, monitores) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            let trabalho = Trabalho(monitor: 1, alvo: Self.alvoNoOutro)
            janelas.trabalho = trabalho
            // Sem tema escolhido, os colchetes têm uma das duas cores.
            let colchete = { (imagem: NSBitmapImageRep, x: Int, y: Int) in
                let tinta = try Self.tinta(imagem, x, y)
                return tinta == .amarelo || tinta == .ouro
            }
            var imagem = try Self.desenha(janelas.paineis[1])
            #expect(try colchete(imagem, 95, 95))
            // O segundo monitor muda de lugar: 60 pontos para a direita e 20 para cima. A janela
            // dele passa a começar em 660 por 40, e o alvo fica em 40 por 120 dentro dela.
            let antigas = janelas.paineis
            let mudado = Self.outro.offsetBy(dx: 60, dy: 20)
            monitores.lista = MonitoresDeTeste([Self.um, mudado]).lista
            try await JanelasTests.avisa { janelas.paineis.first !== antigas.first }
            #expect(janelas.paineis.map { Self.vistas($0).count } == [0, 1])
            #expect(antigas.allSatisfy { Self.vistas($0).isEmpty })
            imagem = try Self.desenha(janelas.paineis[1])
            #expect(try colchete(imagem, 35, 115))
            try Self.confere(imagem, [(95, 95, .vazio), (250, 10, .amarelo)])
            // O monitor da ação sai: não sobra moldura em janela nenhuma, e o trabalho segue
            // guardado.
            monitores.lista.removeLast()
            try await JanelasTests.avisa { janelas.paineis.count == 1 }
            #expect(janelas.paineis.map { Self.vistas($0).count } == [0])
            #expect(janelas.trabalho == trabalho)
            // Quando ele volta, a moldura e a marca voltam com ele.
            monitores.lista = MonitoresDeTeste([Self.um, Self.outro]).lista
            try await JanelasTests.avisa { janelas.paineis.count == 2 }
            #expect(janelas.paineis.map { Self.vistas($0).count } == [0, 1])
            imagem = try Self.desenha(janelas.paineis[1])
            #expect(try colchete(imagem, 95, 95))
            try Self.confere(imagem, [(250, 10, .amarelo)])
        }

        @Test(
            "Monitor que não existe ou que saiu antes do aviso não ganha moldura nem derruba o app")
        func monitorQueNaoExiste() {
            let (janelas, monitores) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            for monitor in [2, -1] {
                janelas.trabalho = Trabalho(monitor: monitor, alvo: Self.alvo)
                #expect(janelas.paineis.allSatisfy { Self.vistas($0).isEmpty })
            }
            // O segundo monitor saiu e o aviso do macOS ainda não chegou: a janela dele existe, e
            // a área dele já não.
            monitores.lista.removeLast()
            janelas.trabalho = Trabalho(monitor: 1, alvo: Self.alvoNoOutro)
            #expect(janelas.paineis.count == 2)
            #expect(janelas.paineis.allSatisfy { Self.vistas($0).isEmpty })
        }

        @Test("O trabalho marcado com as janelas fechadas aparece quando elas abrem")
        func antesDeMostrar() throws {
            let (janelas, _) = Self.janelas(Self.um)
            defer { janelas.esconde() }
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvo)
            #expect(janelas.paineis.isEmpty)
            janelas.mostra()
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            // Esconder fecha as janelas e não encerra o trabalho: quem encerra é quem para a
            // tarefa. Ao mostrar de novo, a moldura volta.
            let fechada = janelas.paineis[0]
            janelas.esconde()
            #expect(Self.vistas(fechada).isEmpty)
            janelas.mostra()
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            try Self.confere(Self.desenha(janelas.paineis[0]), [(300, 10, .amarelo)])
        }

        @Test("Alvo em outro monitor não ganha marca em janela nenhuma")
        func alvoEmOutroMonitor() throws {
            let (janelas, _) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.trabalho = Trabalho(monitor: 0, alvo: Self.alvoNoOutro, verbo: .clicando)
            #expect(janelas.paineis.map { Self.vistas($0).count } == [1, 0])
            let vista = try #require(Self.vistas(janelas.paineis[0]).first)
            #expect(vista.mira == nil)
            #expect(vista.moldura != nil)
            try Self.confere(Self.desenha(janelas.paineis[0]), [(300, 10, .amarelo)])
            try Self.confere(
                Self.desenha(janelas.paineis[1]), [(95, 95, .vazio), (250, 10, .vazio)])
        }

        @Test("Num monitor estreito demais para os quatro cantos, a marca aparece sem a moldura")
        func monitorPequeno() throws {
            // A área tem 90 pontos de largura. Com 92 ou menos, não há moldura.
            let (janelas, _) = Self.janelas(CGRect(x: 0, y: 0, width: 90, height: 400))
            defer { janelas.esconde() }
            janelas.mostra()
            Self.tema(janelas, .darkAqua)
            // Os colchetes vão de 15 a 65 e de 95 a 135.
            janelas.trabalho = Trabalho(
                monitor: 0, alvo: CGRect(x: 20, y: 100, width: 40, height: 30))
            let vista = try #require(Self.vistas(janelas.paineis[0]).first)
            #expect(vista.moldura == nil)
            try Self.confere(
                Self.desenha(janelas.paineis[0]),
                [
                    (45, 10, .vazio), (0, 200, .vazio), (5, 15, .vazio), (15, 95, .amarelo),
                    (64, 134, .amarelo),
                ])
        }

        @Test("Todo valor posto, depois de qualquer outro, é desenhado com as medidas de agora")
        func todasAsTrocas() {
            let (janelas, monitores) = Self.janelas(Self.um, Self.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            // Cinco alvos no primeiro monitor, cada um diferente do primeiro numa medida só, e um
            // no segundo. Com os dois monitores, os três verbos e o valor de fora do trabalho, são
            // 43 valores.
            let alvos: [CGRect?] = [
                nil, Self.alvo, Self.alvo.offsetBy(dx: 60, dy: 0),
                Self.alvo.offsetBy(dx: 0, dy: 60), CGRect(x: 200, y: 150, width: 160, height: 40),
                CGRect(x: 200, y: 150, width: 100, height: 70), Self.alvoNoOutro,
            ]
            let verbos: [Verbo?] = [nil, .clicando, .lendo]
            var valores: [Trabalho?] = [nil]
            for monitor in 0...1 {
                for alvo in alvos {
                    for verbo in verbos {
                        valores.append(Trabalho(monitor: monitor, alvo: alvo, verbo: verbo))
                    }
                }
            }
            // Entre um valor e o seguinte, o Dock aparece ou some à esquerda dos dois monitores, e
            // o aviso do macOS ainda não chegou: as janelas são as mesmas, e a área de cada
            // monitor já é outra. Assim, até o mesmo valor posto de novo muda o que a tela deve
            // mostrar, e nenhuma troca pode ficar sem desenho.
            let semDoca = monitores.lista
            let antes = valores.map { Self.esperado($0, doca: 0) }
            let depois = valores.map { Self.esperado($0, doca: 60) }
            for de in valores.indices {
                for para in valores.indices {
                    monitores.lista = semDoca
                    janelas.trabalho = valores[de]
                    var certo = Self.mostrado(janelas) == antes[de]
                    #expect(certo, "o valor \(de), sem o Dock, antes de ir para o \(para)")
                    // Um erro basta: os seguintes dependeriam dele.
                    guard certo else { return }
                    monitores.lista = Self.comDoca
                    janelas.trabalho = valores[para]
                    certo = Self.mostrado(janelas) == depois[para]
                    #expect(certo, "do valor \(de) para o \(para), com o Dock")
                    guard certo else { return }
                }
            }
        }

        @Test("Com alvo ou sem, com verbo ou sem, os monitores que mudam e esconder refazem tudo")
        func estadosQueVoltam() async throws {
            // O trabalho sem alvo, com alvo e sem verbo, com alvo e verbo, em cada monitor, e
            // com verbo e sem alvo.
            let estados = [
                Trabalho(monitor: 0), Trabalho(monitor: 1), Trabalho(monitor: 0, alvo: Self.alvo),
                Trabalho(monitor: 1, alvo: Self.alvoNoOutro),
                Trabalho(monitor: 0, alvo: Self.alvo, verbo: .clicando),
                Trabalho(monitor: 1, alvo: Self.alvoNoOutro, verbo: .lendo),
                Trabalho(monitor: 0, verbo: .escrevendo),
            ]
            for trabalho in estados {
                let (janelas, monitores) = Self.janelas(Self.um, Self.outro)
                defer { janelas.esconde() }
                let semDoca = monitores.lista
                /// Confere o que as janelas de agora mostram, com o Dock da largura dada.
                func mostram(_ doca: CGFloat, _ quando: String) {
                    let certo = Self.mostrado(janelas) == Self.esperado(trabalho, doca: doca)
                    #expect(certo, "\(quando), com \(trabalho)")
                }
                /// Confere no desenho o que não depende do tema do Mac: a linha da esquerda, que
                /// fica depois do Dock, e a caixa do verbo. Os colchetes têm uma das duas cores.
                func desenhado(_ doca: Int, _ quando: String) throws {
                    let janela = janelas.paineis[trabalho.monitor]
                    let imagem = try Self.desenha(janela)
                    let meio = trabalho.monitor == 0 ? 200 : 150
                    let linha = try Self.tinta(imagem, doca, meio)
                    let depoisDela = try Self.tinta(imagem, doca + 3, meio)
                    #expect(linha == Tinta.amarelo, "\(quando)")
                    #expect(depoisDela == Tinta.vazio, "\(quando)")
                    guard let mira = Self.vistas(janela).first?.mira else { return }
                    let canto = try Self.tinta(
                        imagem, Int(mira.colchetes.minX), Int(mira.colchetes.minY))
                    let pintado = canto == Tinta.amarelo || canto == Tinta.ouro
                    #expect(pintado, "\(quando)")
                    guard let etiqueta = mira.etiqueta else { return }
                    let caixa = try Self.tinta(imagem, Int(etiqueta.minX), Int(etiqueta.minY))
                    #expect(caixa == Tinta.amarelo, "\(quando)")
                }
                janelas.mostra()
                janelas.trabalho = trabalho
                mostram(0, "ao começar")
                // O Dock aparece à esquerda dos dois monitores, e o macOS avisa: as janelas são
                // refeitas, e a moldura volta inteira nas novas, na área que sobrou.
                let primeiras = janelas.paineis
                monitores.lista = Self.comDoca
                try await JanelasTests.avisa { janelas.paineis.first !== primeiras.first }
                let refeitas = janelas.paineis.first !== primeiras.first
                #expect(refeitas, "as janelas não foram refeitas, com \(trabalho)")
                #expect(primeiras.allSatisfy { Self.vistas($0).isEmpty })
                mostram(60, "com o Dock, depois do aviso")
                try desenhado(60, "com o Dock, depois do aviso")
                // Esconder fecha as janelas, sem deixar vista em nenhuma, e guarda o trabalho.
                let fechadas = janelas.paineis
                janelas.esconde()
                #expect(janelas.paineis.isEmpty)
                #expect(fechadas.allSatisfy { Self.vistas($0).isEmpty })
                #expect(janelas.trabalho == trabalho)
                // Mostrar de novo traz a moldura e a marca de volta.
                janelas.mostra()
                mostram(60, "ao mostrar de novo")
                try desenhado(60, "ao mostrar de novo")
                // O Dock some, e o macOS avisa de novo.
                let reabertas = janelas.paineis
                monitores.lista = semDoca
                try await JanelasTests.avisa { janelas.paineis.first !== reabertas.first }
                #expect(reabertas.allSatisfy { Self.vistas($0).isEmpty })
                mostram(0, "sem o Dock, depois do aviso")
                try desenhado(0, "sem o Dock, depois do aviso")
            }
        }

        /// Com `CAPTURAS` no ambiente, guarda cada imagem nessa pasta, para uma pessoa olhar.
        @Test("A moldura e a marca aparecem sobre uma mesa inventada, nos dois temas do Mac")
        func capturas() throws {
            let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map {
                URL(fileURLWithPath: $0)
            }
            let botao = CGRect(x: 396, y: 276, width: 120, height: 30)
            let noAlto = CGRect(x: 94, y: 35, width: 90, height: 16)
            // O segundo item é o controle que a mesa desenha. O alvo no alto leva o verbo para
            // baixo dos colchetes.
            let cenas: [(String, CGRect, Trabalho?)] = [
                ("clicando", botao, Trabalho(monitor: 0, alvo: botao, verbo: .clicando)),
                ("lendo-no-alto", noAlto, Trabalho(monitor: 0, alvo: noAlto, verbo: .lendo)),
                ("sem-verbo", botao, Trabalho(monitor: 0, alvo: botao)),
                ("entre-passos", botao, Trabalho(monitor: 0)),
                ("parado", botao, nil),
            ]
            // O tema do Mac, a cor da mesa, o fim do nome do arquivo e se entram todas as cenas.
            // Nas duas últimas, o app tem a cor contrária à do tema, e os colchetes seguem o tema.
            let temas: [(NSAppearance.Name, Bool, String, Bool)] = [
                (.aqua, false, "claro", true), (.darkAqua, true, "escuro", true),
                (.aqua, true, "app-escuro-em-tema-claro", false),
                (.darkAqua, false, "app-claro-em-tema-escuro", false),
            ]
            for (tema, mesaEscura, rotulo, todas) in temas {
                for (nome, botao, trabalho) in todas ? cenas : Array(cenas.prefix(1)) {
                    let (janelas, _) = Self.janelas(CGRect(x: 0, y: 0, width: 640, height: 420))
                    defer { janelas.esconde() }
                    janelas.mostra()
                    Self.tema(janelas, tema)
                    let janela = try #require(janelas.paineis.first)
                    let conteudo = try #require(janela.contentView)
                    conteudo.addSubview(
                        MesaInventada(frame: conteudo.bounds, botao: botao, escuro: mesaEscura))
                    janelas.trabalho = trabalho
                    let imagem = try Self.desenha(janela)
                    // A linha aparece em toda cena de trabalho, e em nenhuma depois de parar.
                    let linha = try Self.tinta(imagem, 320, 10)
                    #expect((linha == .amarelo) == (trabalho != nil), "\(nome) \(rotulo)")
                    if let alvo = trabalho?.alvo {
                        let canto = try Self.tinta(imagem, Int(alvo.minX) - 5, Int(alvo.minY) - 5)
                        #expect(canto == (tema == .aqua ? .ouro : .amarelo), "\(nome) \(rotulo)")
                    }
                    guard let pasta else { continue }
                    let png = try #require(imagem.representation(using: .png, properties: [:]))
                    try png.write(to: pasta.appendingPathComponent("\(nome)-\(rotulo).png"))
                }
            }
        }
    }
#endif
