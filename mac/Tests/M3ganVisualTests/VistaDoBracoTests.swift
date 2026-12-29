#if canImport(AppKit)
    import AppKit
    import Testing

    @testable import M3ganPresenca
    @testable import M3ganVisual

    /// Tampa um pedaço da janela com uma cor só.
    final class Tampa: NSView {
        static let cor = 0x1A4DE6
        /// A cor desta tampa. Sem outra, é a de cima.
        var valor = Tampa.cor

        static func tinta(_ valor: Int) -> NSColor {
            NSColor(
                srgbRed: CGFloat(valor >> 16 & 0xFF) / 255, green: CGFloat(valor >> 8 & 0xFF) / 255,
                blue: CGFloat(valor & 0xFF) / 255, alpha: 1)
        }

        override func draw(_ sujo: NSRect) {
            Self.tinta(valor).setFill()
            bounds.fill()
        }
    }

    /// Um círculo cor de osso no lugar do rosto, para as capturas. O rosto de verdade é desenhado
    /// pela placa de vídeo, fora do alcance da imagem do teste.
    final class RostoDeMentira: NSView {
        override func draw(_ sujo: NSRect) {
            let circulo = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
            Tampa.tinta(0xECE8D8).setFill()
            circulo.fill()
            Tampa.tinta(0x0D0F0D).setStroke()
            circulo.lineWidth = 2
            circulo.stroke()
        }
    }

    @MainActor
    @Suite("Braço parado, do ombro à ponta do dedo", .serialized)
    struct VistaDoBracoTests {
        typealias Apontando = Janelas.Apontando
        typealias Base = VistaDoTrabalhoTests
        typealias DoPedido = VistaDoPedidoTests

        /// Quanto um canal de um ponto opaco pode ficar longe da cor do protótipo, de 0 a 255. No
        /// Mac da CI, os pontos conferidos ficam a até 5 dela: quem desenha lá e quem desenha aqui
        /// arredondam de outro jeito o degradê e a borda das peças.
        static let folga = 8
        /// O mesmo para a opacidade da sombra, que cada um esfuma com a própria conta.
        static let folgaDaSombra = 8

        /// Um braço posto à mão, em medidas redondas, para o teste saber em que pixel cai cada
        /// peça: a haste sobe 160 pontos do ombro ao cotovelo, e o antebraço e a mão seguem
        /// deitados, para a direita ou para a esquerda, até a ponta do dedo, a 240 pontos do
        /// cotovelo. A conta do braço não devolve um assim.
        static func emL(paraEsquerda: Bool = false, cotovelo: CGPoint? = nil) -> Braco {
            let lado: CGFloat = paraEsquerda ? -1 : 1
            let cotovelo = cotovelo ?? CGPoint(x: paraEsquerda ? 450 : 150, y: 160)
            return Braco(
                ombro: CGPoint(x: cotovelo.x, y: cotovelo.y + 160), cotovelo: cotovelo,
                punho: CGPoint(x: cotovelo.x + lado * 144, y: cotovelo.y),
                dedo: CGPoint(x: cotovelo.x + lado * 240, y: cotovelo.y),
                direcao: CGPoint(x: lado, y: 0), virada: paraEsquerda)
        }

        /// Um braço da conta, com o rosto de 120 pontos de lado.
        static func daConta(
            rosto: (CGFloat, CGFloat), ponto: (CGFloat, CGFloat), _ gesto: Braco.Gesto
        ) throws -> Braco {
            try #require(
                Braco(
                    rosto: CGPoint(x: rosto.0, y: rosto.1), tamanho: 120,
                    ponto: CGPoint(x: ponto.0, y: ponto.1), gesto: gesto))
        }

        /// Os braços da conta que os testes desenham: para a direita e para baixo, para a esquerda
        /// e para baixo, por baixo para a direita, por baixo para a esquerda e quase a prumo.
        static func daConta() throws -> [(nome: String, braco: Braco, noPedido: Bool)] {
            [
                (
                    "direita",
                    try Self.daConta(rosto: (150, 250), ponto: (430.5, 300.5), .noAlvo), false
                ),
                (
                    "esquerda",
                    try Self.daConta(
                        rosto: (470, 260), ponto: (150.5, 212.5), .noAr(porBaixo: false)), true
                ),
                (
                    "por-baixo",
                    try Self.daConta(
                        rosto: (150, 300), ponto: (440.5, 60.5), .noAr(porBaixo: true)), true
                ),
                (
                    "por-baixo-esquerda",
                    try Self.daConta(
                        rosto: (450, 300), ponto: (160.5, 60.5), .noAr(porBaixo: true)), false
                ),
                (
                    "a-prumo", try Self.daConta(rosto: (300, 150), ponto: (330.5, 380.5), .noAlvo),
                    false
                ),
            ]
        }

        /// Os braços que os testes comparam com o desenho do protótipo e que as capturas guardam:
        /// os cinco da conta e os dois postos à mão.
        static func todos() throws -> [(nome: String, braco: Braco, noPedido: Bool)] {
            var todos = try Self.daConta()
            todos.append((nome: "em-l", braco: Self.emL(), noPedido: false))
            todos.append(
                (nome: "em-l-esquerda", braco: Self.emL(paraEsquerda: true), noPedido: true))
            return todos
        }

        static func vistas(_ janela: NSWindow) -> [VistaDoBraco] {
            (janela.contentView?.subviews ?? []).compactMap { $0 as? VistaDoBraco }
        }

        /// As janelas sobre `Base.um`, abertas, com o braço dado no primeiro monitor, e o desenho
        /// da primeira.
        static func desenha(_ braco: Braco, noPedido: Bool = false) throws -> NSBitmapImageRep {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.braco = Apontando(monitor: 0, braco: braco, noPedido: noPedido)
            return try Base.desenha(try #require(janelas.paineis.first))
        }

        /// A cor de um ponto em sRGB, de 0 a 255, com a opacidade por último. O ponto é contado de
        /// cima para baixo, a partir do canto da janela. A imagem do teste guarda as cores no
        /// perfil do monitor, e o `colorAt` as devolve como se fossem de outro: no Mac da CI, o
        /// vermelho E0261A volta como E84228. Aqui o ponto é lido cru e convertido a partir do
        /// perfil da própria imagem, e o teste da leitura confere que a cor pintada volta.
        static func cor(_ imagem: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> [Int] {
            // Quatro números de 8 bits por ponto, com a opacidade por último e as cores já
            // multiplicadas por ela. Com outro formato, a conta daqui não vale.
            try #require(imagem.bitmapFormat.rawValue == 0)
            try #require(imagem.samplesPerPixel == 4 && imagem.bitsPerSample == 8)
            let escala = imagem.pixelsWide / Int(imagem.size.width)
            var bruto = [Int](repeating: 0, count: 4)
            imagem.getPixel(&bruto, atX: x * escala, y: y * escala)
            let alfa = CGFloat(bruto[3]) / 255
            guard alfa > 0 else { return [0, 0, 0, 0] }
            let vermelho = CGFloat(bruto[0]) / 255 / alfa
            let verde = CGFloat(bruto[1]) / 255 / alfa
            let azul = CGFloat(bruto[2]) / 255 / alfa
            let partes: [CGFloat] = [vermelho, verde, azul, alfa]
            let noPerfil = NSColor(colorSpace: imagem.colorSpace, components: partes, count: 4)
            let cor = try #require(noPerfil.usingColorSpace(.sRGB))
            return [cor.redComponent, cor.greenComponent, cor.blueComponent, cor.alphaComponent]
                .map { Int(($0 * 255).rounded()) }
        }

        /// Confere a cor de pontos opacos do desenho, com a folga de cada canal.
        static func confere(
            _ imagem: NSBitmapImageRep, _ pontos: [(Int, Int, Int)], _ quando: String = ""
        ) throws {
            for (x, y, esperada) in pontos {
                let cor = try Self.cor(imagem, x, y)
                let alvo = [esperada >> 16 & 0xFF, esperada >> 8 & 0xFF, esperada & 0xFF, 255]
                let certo = zip(cor, alvo).allSatisfy { abs($0 - $1) <= Self.folga }
                #expect(certo, "em \(x) por \(y) há \(cor), e o esperado é \(alvo) \(quando)")
            }
        }

        /// Confere que não há braço nos pontos dados: nada, ou só a sombra, que não passa de 35%
        /// de opacidade, 89 em 255.
        static func semBraco(
            _ imagem: NSBitmapImageRep, _ pontos: [(Int, Int)], _ quando: String = ""
        ) throws {
            for (x, y) in pontos {
                let cor = try Self.cor(imagem, x, y)
                #expect(cor[3] <= 100, "em \(x) por \(y) há \(cor) \(quando)")
            }
        }

        /// Confere que não há nada nos pontos dados, nem sombra.
        static func vazio(
            _ imagem: NSBitmapImageRep, _ pontos: [(Int, Int)], _ quando: String = ""
        ) throws {
            for (x, y) in pontos {
                let cor = try Self.cor(imagem, x, y)
                #expect(cor[3] < 6, "em \(x) por \(y) há \(cor) \(quando)")
            }
        }

        /// O pixel de um ponto medido a partir da ponta do dedo: `atras` pontos para trás, no
        /// rumo do cotovelo, e `acima` pontos para o lado de cima da tela. A conta não usa a marca
        /// de mão virada: quem diz o que é em cima é a tela.
        static func naMao(_ braco: Braco, atras: CGFloat, acima: CGFloat = 0) -> (Int, Int) {
            let para = braco.direcao
            let cima = para.x >= 0 ? CGPoint(x: para.y, y: -para.x) : CGPoint(x: -para.y, y: para.x)
            let x = braco.dedo.x - atras * para.x + acima * cima.x
            let y = braco.dedo.y - atras * para.y + acima * cima.y
            return (Int(x.rounded(.down)), Int(y.rounded(.down)))
        }

        // As cores esperadas dos dois braços postos à mão foram lidas do desenho do protótipo
        // aprovado, aberto no Chromium com os mesmos pontos e a escala em 1.

        @Test("A leitura devolve a cor que foi pintada, a até 2 em cada canal")
        func leituraDeCor() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            let cores = [0xE0261A, 0xFFC726, 0x1A4DE6, 0x808080, 0x161917, 0xCDC7AF]
            for (i, cor) in cores.enumerated() {
                let tampa = Tampa(frame: CGRect(x: 20 + 30 * i, y: 20, width: 20, height: 20))
                tampa.valor = cor
                conteudo.addSubview(tampa)
            }
            let imagem = try Base.desenha(janela)
            for (i, cor) in cores.enumerated() {
                // A janela conta de baixo para cima: a tampa fica de 360 a 380 na imagem.
                let lida = try Self.cor(imagem, 30 + 30 * i, 370)
                let pintada = [cor >> 16 & 0xFF, cor >> 8 & 0xFF, cor & 0xFF, 255]
                let certo = zip(lida, pintada).allSatisfy { abs($0 - $1) <= 2 }
                #expect(certo, "a cor \(pintada) voltou como \(lida)")
            }
        }

        @Test("Sem valor, não há braço em nenhuma janela")
        func semValor() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            #expect(janelas.braco == nil)
            for janela in janelas.paineis {
                #expect(Self.vistas(janela).isEmpty)
                #expect((janela.contentView?.subviews ?? []).isEmpty)
                try Self.vazio(Base.desenha(janela), [(150, 160), (150, 240), (222, 160)])
            }
        }

        @Test("A haste, o cotovelo com o anel, o antebraço e a mão ficam onde o valor manda")
        func pecasNoLugar() throws {
            let imagem = try Self.desenha(Self.emL())
            try Self.confere(
                imagem,
                [
                    // A haste sobe de 320 a 160, com 12,5 pontos: a borda escura dos dois lados, o
                    // meio cinza e o fio claro à esquerda do meio.
                    (144, 240, 0x161917), (147, 240, 0xA3AAA5), (150, 240, 0x4B514E),
                    (152, 240, 0x4B514E), (155, 240, 0x161917), (150, 322, 0x4B514E),
                    // O cotovelo: o anel amarelo a 5,5 pontos do centro, dos quatro lados, e o
                    // metal por dentro e por fora dele, mais escuro para longe da luz.
                    (155, 160, 0xFFC726), (144, 160, 0xFFC726), (150, 154, 0xFFC726),
                    (150, 165, 0xFFC726), (150, 160, 0x6B736E), (159, 160, 0x383E3A),
                    // O antebraço, a 72 pontos do cotovelo: o osso no eixo, o brilho 5 pontos
                    // acima e o osso mais escuro 6 pontos abaixo.
                    (222, 160, 0xCDC7AF), (222, 155, 0xF6F3E3), (222, 166, 0xBBB59E),
                    // A mão: a junta do punho, a primeira falange, a junta do meio do dedo, a
                    // ponta, o polegar em cima e os dedos dobrados embaixo.
                    (292, 160, 0x68706B), (345, 160, 0xCEC7B0), (358, 160, 0x616964),
                    (370, 160, 0xCDC7AF), (387, 160, 0xCEC7B0), (328, 140, 0xF0EAD7),
                    (328, 180, 0x928C78),
                    // O contorno escuro do osso, em cima e embaixo, e o osso junto do cotovelo, que
                    // ali vai até 11 pontos de cada lado do eixo.
                    (166, 149, 0x22241D), (198, 169, 0x22241D), (170, 170, 0x22241D),
                    (170, 151, 0xE2DBC5), (170, 168, 0xB5AF99),
                    // O contorno do cotovelo, à esquerda dele.
                    (138, 160, 0x262A27),
                    // A palma, atrás do polegar e abaixo do brilho dela, o brilho, a borda de baixo
                    // do polegar, que fecha o contorno dele, e a junta entre a palma e o dedo.
                    (304, 156, 0xD9D2BA), (318, 154, 0xDED7BF), (304, 152, 0xF7F5E5),
                    (309, 148, 0x272921), (335, 160, 0x646B66),
                    // Logo depois da fenda, o osso volta.
                    (204, 163, 0xC5BEA7),
                ])
            try Self.semBraco(
                imagem,
                [
                    // Dos dois lados da haste e abaixo do ombro.
                    (142, 240), (157, 240), (150, 328),
                    // À esquerda do cotovelo, acima e abaixo do antebraço.
                    (136, 160), (222, 148), (222, 172),
                    // Perto do punho o antebraço é mais fino: a 9 pontos do eixo já não há osso.
                    (280, 151), (280, 169),
                    // Dos dois lados do indicador, a 7 pontos do eixo.
                    (380, 153), (380, 166),
                ])
            // A fenda corta o antebraço a um terço do caminho: o ponto dela é mais escuro que o
            // osso 4 pontos antes.
            let naFenda = try Self.cor(imagem, 201, 163)
            let antes = try Self.cor(imagem, 197, 163)
            #expect(naFenda[0] <= antes[0] - 20, "na fenda há \(naFenda), e antes dela, \(antes)")
            #expect(naFenda[3] == 255)
        }

        @Test("Com a mão para a esquerda, o desenho é o espelho, e o polegar continua em cima")
        func paraAEsquerda() throws {
            let imagem = try Self.desenha(Self.emL(paraEsquerda: true), noPedido: true)
            try Self.confere(
                imagem,
                [
                    // A haste é a mesma: o fio claro fica à esquerda do meio.
                    (444, 240, 0x161917), (447, 240, 0xA3AAA5), (450, 240, 0x4B514E),
                    (455, 240, 0x161917),
                    // No pedido, o anel é vermelho. A luz do cotovelo fica do mesmo lado.
                    (444, 160, 0xE0261A), (455, 160, 0xE0261A), (450, 154, 0xE0261A),
                    (450, 165, 0xE0261A), (450, 160, 0x6B736E), (441, 160, 0x646B66),
                    // O antebraço, com o brilho em cima.
                    (377, 160, 0xCDC7AF), (377, 155, 0xF6F4E4), (377, 166, 0xBBB59E),
                    // A mão, com o polegar em cima e os dedos dobrados embaixo.
                    (307, 160, 0x68706B), (254, 160, 0xCEC7B0), (241, 160, 0x616964),
                    (229, 160, 0xCDC7AF), (212, 160, 0xCDC6AF), (271, 140, 0xF0EAD7),
                    (271, 180, 0x928C78),
                    // O contorno do osso, o osso junto do cotovelo e o contorno do cotovelo.
                    (433, 149, 0x22241D), (401, 169, 0x22241D), (429, 151, 0xE2DCC5),
                    (429, 168, 0xB5AF99), (461, 160, 0x1B1F1D),
                    // A palma, o brilho dela, a borda de baixo do polegar, a junta entre a palma e
                    // o dedo e o osso depois da fenda.
                    (295, 156, 0xD9D2BA), (281, 154, 0xDED7BF), (295, 152, 0xF7F5E5),
                    (290, 148, 0x272921), (264, 160, 0x636B66), (395, 163, 0xC5BEA7),
                ])
            try Self.semBraco(
                imagem,
                [
                    (442, 240), (457, 240), (464, 160), (377, 148), (377, 172), (319, 151),
                    (319, 169), (219, 153), (219, 166),
                ])
        }

        @Test("A ponta do dedo fica no ponto que a conta devolve")
        func pontaDoDedo() throws {
            for (nome, braco, noPedido) in try Self.daConta() {
                let imagem = try Self.desenha(braco, noPedido: noPedido)
                // Logo atrás da ponta há dedo, e 2 pontos à frente dela não há.
                for atras in [1.5, 4] as [CGFloat] {
                    let (x, y) = Self.naMao(braco, atras: atras)
                    let cor = try Self.cor(imagem, x, y)
                    #expect(cor[3] >= 200, "\(nome): a \(atras) da ponta há \(cor)")
                }
                let (x, y) = Self.naMao(braco, atras: 4)
                let dedo = try Self.cor(imagem, x, y)
                #expect(dedo[0] >= 150, "\(nome): o dedo não é cor de osso: \(dedo)")
                try Self.semBraco(imagem, [Self.naMao(braco, atras: -2)], nome)
            }
        }

        @Test("Com a mão virada ou não, o polegar fica em cima e os dedos dobrados, embaixo")
        func polegarEmCima() throws {
            for (nome, braco, noPedido) in try Self.daConta().dropLast() {
                let imagem = try Self.desenha(braco, noPedido: noPedido)
                // A 62 pontos da ponta: 20 acima do eixo, o polegar, claro. 20 abaixo, os dedos
                // dobrados, na sombra da mão.
                let (x, y) = Self.naMao(braco, atras: 62, acima: 20)
                let polegar = try Self.cor(imagem, x, y)
                #expect(polegar[3] == 255 && polegar[0] >= 215, "\(nome): em cima há \(polegar)")
                let (xis, ipsilon) = Self.naMao(braco, atras: 62, acima: -20)
                let dobrados = try Self.cor(imagem, xis, ipsilon)
                #expect(
                    dobrados[3] == 255 && (110...185).contains(dobrados[0]),
                    "\(nome): embaixo há \(dobrados)")
            }
            let viradas = try Self.daConta().map { $0.braco.virada }
            #expect(viradas == [false, true, false, true, true])
        }

        @Test("Em sete braços, as cores e a sombra são as do desenho do protótipo")
        func comoNoPrototipo() throws {
            for (nome, braco, noPedido) in try Self.todos() {
                let imagem = try Self.desenha(braco, noPedido: noPedido)
                let opacos = try #require(Self.opacosDoPrototipo[nome])
                #expect(opacos.count >= 3 * 25, "\(nome)")
                try Self.confere(
                    imagem,
                    stride(from: 0, to: opacos.count, by: 3).map {
                        (opacos[$0], opacos[$0 + 1], opacos[$0 + 2])
                    }, nome)
                // A sombra é preta, e a opacidade dela em cada ponto é a do protótipo.
                let sombra = try #require(Self.sombraDoPrototipo[nome])
                #expect(sombra.count >= 3 * 5, "\(nome)")
                for i in stride(from: 0, to: sombra.count, by: 3) {
                    let (x, y, esperada) = (sombra[i], sombra[i + 1], sombra[i + 2])
                    let cor = try Self.cor(imagem, x, y)
                    let certo =
                        cor[0...2].allSatisfy { $0 <= 2 }
                        && abs(cor[3] - esperada) <= Self.folgaDaSombra
                    #expect(certo, "\(nome): em \(x) por \(y) há \(cor), e a sombra é \(esperada)")
                }
            }
        }

        @Test("O fio claro da haste corre do lado de cima, para onde quer que ela aponte")
        func fioDaHaste() throws {
            // A haste deitada, do ombro para a direita e do ombro para a esquerda. O resto do
            // braço sobe, para longe dela.
            for (ombro, cotovelo) in [(100.0, 300.0), (300.0, 100.0)] as [(CGFloat, CGFloat)] {
                var braco = Self.emL()
                braco.ombro = CGPoint(x: ombro, y: 300)
                braco.cotovelo = CGPoint(x: cotovelo, y: 300)
                braco.punho = CGPoint(x: cotovelo, y: 200)
                braco.dedo = CGPoint(x: cotovelo, y: 104)
                braco.direcao = CGPoint(x: 0, y: -1)
                let imagem = try Self.desenha(braco)
                // O fio fica 2,4 pontos acima do meio da haste.
                try Self.confere(
                    imagem, [(200, 297, 0xA3AAA5), (200, 300, 0x4B514E), (200, 302, 0x4B514E)],
                    "com o ombro em \(ombro)")
            }
        }

        @Test("No segundo monitor, o braço fica onde a conta mede do principal")
        func noSegundoMonitor() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            // O segundo monitor começa em 600 por 60 nas medidas de cima para baixo. Na janela
            // dele, o cotovelo fica em 150 por 160.
            let braco = Self.emL(cotovelo: CGPoint(x: 750, y: 220))
            janelas.braco = Apontando(monitor: 1, braco: braco, noPedido: false)
            #expect(Self.vistas(janelas.paineis[0]).isEmpty)
            let vista = try #require(Self.vistas(janelas.paineis[1]).first)
            #expect(Self.vistas(janelas.paineis[1]).count == 1)
            #expect(vista.frame == CGRect(x: 0, y: 0, width: 500, height: 300))
            #expect(vista.bounds.origin == CGPoint(x: 600, y: 60))
            #expect(vista.braco == braco)
            try Self.confere(
                Base.desenha(janelas.paineis[1]),
                [
                    (150, 240, 0x4B514E), (147, 240, 0xA3AAA5), (155, 160, 0xFFC726),
                    (222, 160, 0xCDC7AF), (345, 160, 0xCEC7B0), (387, 160, 0xCEC7B0),
                    (328, 140, 0xF0EAD7),
                ])
            // No primeiro, nada: nem onde o braço ficaria se fosse medido dele.
            try Self.vazio(
                Base.desenha(janelas.paineis[0]), [(150, 160), (150, 240), (222, 160), (550, 220)])
        }

        @Test("O braço não sobe na barra de menus")
        func barraDeMenus() throws {
            let (janelas, monitores) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            // O cotovelo fica a 20 pontos do alto: o círculo dele vai de 7 a 33, e o polegar passa
            // do alto da janela.
            let braco = Self.emL(cotovelo: CGPoint(x: 150, y: 20))
            janelas.braco = Apontando(monitor: 0, braco: braco, noPedido: false)
            #expect(Self.vistas(janelas.paineis[0]).map(\.teto) == [10])
            var imagem = try Base.desenha(janelas.paineis[0])
            try Self.vazio(imagem, [(150, 8), (150, 9), (144, 9), (156, 9), (222, 9), (328, 0)])
            try Self.confere(
                imagem, [(150, 14, 0xFFC726), (150, 20, 0x6B736E), (222, 20, 0xCDC7AF)])
            #expect(try Self.cor(imagem, 150, 10)[3] == 255)
            // Com a barra de 30 pontos, o braço começa mais embaixo.
            monitores.lista = [DoPedido.barraAlta[0]]
            janelas.braco = Apontando(monitor: 0, braco: braco, noPedido: false)
            #expect(Self.vistas(janelas.paineis[0]).map(\.teto) == [30])
            imagem = try Base.desenha(janelas.paineis[0])
            try Self.vazio(imagem, [(150, 14), (150, 20), (222, 20), (150, 29), (345, 25)])
            try Self.confere(imagem, [(150, 100, 0x4B514E)])
            #expect(try Self.cor(imagem, 150, 30)[3] == 255)
        }

        @Test("O braço fica na frente do véu e atrás do que a janela já mostra")
        func camadas() throws {
            let (janelas, _) = Base.janelas(teste: true, Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            // No lugar do rosto, uma tampa em cima do ombro: de 110 a 190 e de 280 a 360, de
            // cima para baixo.
            conteudo.addSubview(Tampa(frame: CGRect(x: 110, y: 40, width: 80, height: 80)))
            let antes = conteudo.subviews
            let controles = janelas.controles
            let braco = Apontando(monitor: 0, braco: Self.emL(), noPedido: true)
            let trabalho = Janelas.Trabalho(
                monitor: 0, alvo: CGRect(x: 380, y: 150, width: 60, height: 20), verbo: .clicando)
            let pedido = DoPedido.pedido(0, CGRect(x: 300, y: 250, width: 200, height: 100), nil)
            let poe: [(String, () -> Void)] = [
                ("o braço", { janelas.braco = braco }), ("o pedido", { janelas.pedido = pedido }),
                ("o trabalho", { janelas.trabalho = trabalho }),
            ]
            // Em qualquer ordem de chegada, o véu é a primeira vista, o braço vem logo acima
            // dele, depois o que a janela já mostrava, e a moldura do trabalho é a última.
            for ordem in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
                let quando = "pondo " + ordem.map { poe[$0].0 }.joined(separator: ", ")
                ordem.forEach { poe[$0].1() }
                let vistas = conteudo.subviews
                #expect(vistas.count == antes.count + 3, "\(quando)")
                #expect(vistas.first is VistaDoPedido, "\(quando)")
                #expect(vistas.dropFirst().first is VistaDoBraco, "\(quando)")
                #expect(Array(vistas.dropFirst(2).dropLast()) == antes, "\(quando)")
                #expect(vistas.last is VistaDoTrabalho, "\(quando)")
                #expect(janelas.controles == controles, "\(quando)")
                let imagem = try Base.desenha(janela)
                // O antebraço e a haste por cima do véu, e a tampa por cima do ombro.
                try Self.confere(
                    imagem,
                    [
                        (222, 160, 0xCDC7AF), (150, 240, 0x4B514E), (150, 320, Tampa.cor),
                        (150, 300, Tampa.cor), (120, 290, Tampa.cor),
                    ], quando)
                #expect(try DoPedido.tinta(imagem, 500, 100) == .veu, "\(quando)")
                // Tirar o pedido deixa o braço embaixo de tudo, e tirar o braço não deixa vista.
                janelas.pedido = nil
                #expect(conteudo.subviews.first is VistaDoBraco, "\(quando)")
                #expect(conteudo.subviews.count == antes.count + 2, "\(quando)")
                janelas.braco = nil
                #expect(Self.vistas(janela).isEmpty, "\(quando)")
                #expect(conteudo.subviews.dropLast() == antes[...], "\(quando)")
                janelas.trabalho = nil
                #expect(conteudo.subviews == antes, "\(quando)")
            }
        }

        @Test("Com o rosto de teste na janela, o braço entra por baixo dele")
        func atrasDoRosto() throws {
            let (janelas, _) = JanelasTests.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let conteudo = try #require(janelas.paineis.first?.contentView)
            let antes = conteudo.subviews
            // Sem placa de vídeo, o rosto de teste não aparece, e o app avisa.
            #expect(antes.contains { $0 is VistaDoRosto } == (janelas.erroDoRosto == nil))
            janelas.braco = Apontando(monitor: 0, braco: Self.emL(), noPedido: false)
            #expect(conteudo.subviews.first is VistaDoBraco)
            #expect(conteudo.subviews.dropFirst() == antes[...])
        }

        @Test("Nada do braço recebe clique: o clique chega a quem está embaixo")
        func semClique() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            janelas.braco = Apontando(monitor: 0, braco: Self.emL(), noPedido: false)
            let vista = try #require(Self.vistas(janela).first)
            // Uma vista por baixo do braço, para receber o que ele deixa passar.
            let embaixo = VistaQueConta(frame: conteudo.bounds)
            conteudo.addSubview(embaixo, positioned: .below, relativeTo: nil)
            #expect(conteudo.subviews.first === embaixo)
            #expect(conteudo.subviews.last === vista)
            // O braço não é controle: o mouse da janela segue desligado.
            #expect(janelas.controles.isEmpty)
            #expect(janelas.relogio == nil)
            #expect(janela.ignoresMouseEvents)
            // Como fica com o ponteiro em cima de um controle de outra parte da janela.
            janela.ignoresMouseEvents = false
            // Na haste, no cotovelo, no antebraço, na mão e na ponta do dedo, de cima para baixo.
            let pontos = [
                CGPoint(x: 150, y: 240), CGPoint(x: 150, y: 160), CGPoint(x: 222, y: 160),
                CGPoint(x: 345, y: 160), CGPoint(x: 388, y: 160),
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

        @Test("Com a mão em cima do botão de teste, o clique ainda é do botão")
        func botaoDeTeste() throws {
            let (janelas, _) = Base.janelas(teste: true, Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let janela = try #require(janelas.paineis.first)
            let conteudo = try #require(janela.contentView)
            let botao = try #require(JanelasTests.botoes(janela).first)
            let controles = janelas.controles
            // O botão de teste vai de 380 a 500 e de 284 a 316. A mão passa por cima dele.
            janelas.braco = Apontando(
                monitor: 0, braco: Self.emL(cotovelo: CGPoint(x: 250, y: 300)), noPedido: false)
            #expect(Self.vistas(janela).count == 1)
            for ponto in [CGPoint(x: 440, y: 400 - 300), CGPoint(x: 487, y: 400 - 300)] {
                #expect(conteudo.hitTest(ponto) === botao)
            }
            #expect(janelas.controles == controles)
        }

        @Test("Tirar o valor tira o braço na mesma chamada")
        func parar() throws {
            let (janelas, _) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            janelas.braco = Apontando(monitor: 0, braco: Self.emL(), noPedido: false)
            try Self.confere(
                Base.desenha(janelas.paineis[0]), [(150, 240, 0x4B514E), (222, 160, 0xCDC7AF)])
            janelas.braco = nil
            #expect(janelas.paineis.allSatisfy { Self.vistas($0).isEmpty })
            #expect(janelas.paineis.allSatisfy { ($0.contentView?.subviews ?? []).isEmpty })
            try Self.vazio(
                Base.desenha(janelas.paineis[0]),
                [(150, 240), (222, 160), (155, 160), (345, 160), (222, 176)])
        }

        @Test("O valor posto com as janelas fechadas aparece quando elas abrem")
        func antesDeMostrar() throws {
            let (janelas, _) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            let valor = Apontando(monitor: 0, braco: Self.emL(), noPedido: false)
            janelas.braco = valor
            #expect(janelas.paineis.isEmpty)
            janelas.mostra()
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            // Esconder fecha as janelas e não tira o valor: quem tira é quem para a tarefa. Ao
            // mostrar de novo, o braço volta.
            let fechada = janelas.paineis[0]
            janelas.esconde()
            #expect(Self.vistas(fechada).isEmpty)
            #expect(janelas.braco == valor)
            janelas.mostra()
            #expect(Self.vistas(janelas.paineis[0]).count == 1)
            try Self.confere(
                Base.desenha(janelas.paineis[0]), [(150, 240, 0x4B514E), (222, 160, 0xCDC7AF)])
        }

        /// O que uma janela mostra do braço.
        struct Mostrado: Equatable {
            var braco: Braco
            var anel: [Int]
            var teto: CGFloat
            var origem: CGPoint
            var quadro: CGRect
        }

        static func mostrado(_ janelas: Janelas) -> [[Mostrado]] {
            janelas.paineis.map { janela in
                Self.vistas(janela).map { vista in
                    let cor = vista.anel.usingColorSpace(.sRGB)
                    let anel = [cor?.redComponent, cor?.greenComponent, cor?.blueComponent]
                        .map { Int((($0 ?? -1) * 255).rounded()) }
                    return Mostrado(
                        braco: vista.braco, anel: anel, teto: vista.teto,
                        origem: vista.bounds.origin, quadro: vista.frame)
                }
            }
        }

        /// O que as janelas de `um` e de `outro` devem mostrar com um valor, com a barra de menus
        /// da altura dada. A segunda janela começa em 600 por 60 nas medidas de cima para baixo.
        static func esperado(_ valor: Apontando?, barra: CGFloat) -> [[Mostrado]] {
            let janelas = [
                CGRect(x: 0, y: 0, width: 600, height: 400),
                CGRect(x: 600, y: 60, width: 500, height: 300),
            ]
            return janelas.indices.map { indice in
                guard let valor, valor.monitor == indice else { return [] }
                return [
                    Mostrado(
                        braco: valor.braco,
                        anel: valor.noPedido ? [0xE0, 0x26, 0x1A] : [0xFF, 0xC7, 0x26],
                        teto: janelas[indice].minY + barra, origem: janelas[indice].origin,
                        quadro: CGRect(origin: .zero, size: janelas[indice].size))
                ]
            }
        }

        /// Os valores das trocas: cada braço difere do primeiro num campo só.
        static var valores: [Apontando?] {
            let base = Self.emL()
            var bracos = [base]
            for ponto in [\Braco.ombro, \.cotovelo, \.punho, \.dedo, \.direcao] {
                for medida in [\CGPoint.x, \.y] {
                    var outro = base
                    outro[keyPath: ponto][keyPath: medida] += 7
                    bracos.append(outro)
                }
            }
            var virado = base
            virado.virada = true
            bracos.append(virado)
            var valores: [Apontando?] = [nil]
            for braco in bracos {
                valores.append(Apontando(monitor: 0, braco: braco, noPedido: false))
            }
            // O anel do pedido, o braço no segundo monitor e um monitor que não existe.
            valores.append(Apontando(monitor: 0, braco: base, noPedido: true))
            valores.append(Apontando(monitor: 1, braco: base, noPedido: false))
            valores.append(
                Apontando(
                    monitor: 1, braco: Self.emL(cotovelo: CGPoint(x: 750, y: 220)), noPedido: true))
            valores.append(Apontando(monitor: 2, braco: base, noPedido: false))
            valores.append(Apontando(monitor: -1, braco: base, noPedido: true))
            return valores
        }

        @Test("Braço que não dá para desenhar não aparece em janela nenhuma")
        func semDesenho() {
            let (janelas, monitores) = Base.janelas(Base.um, Base.outro)
            defer { janelas.esconde() }
            janelas.mostra()
            let nada = { janelas.paineis.allSatisfy { Self.vistas($0).isEmpty } }
            // O monitor da ação não existe.
            for monitor in [2, -1] {
                janelas.braco = Apontando(monitor: monitor, braco: Self.emL(), noPedido: false)
                #expect(nada(), "monitor \(monitor)")
            }
            // O segundo monitor saiu e o aviso do macOS ainda não chegou: a janela dele existe, e
            // a área dele já não. Com a ação nele, nada é desenhado.
            monitores.lista.removeLast()
            janelas.braco = Apontando(monitor: 1, braco: Self.emL(), noPedido: false)
            #expect(janelas.paineis.count == 2)
            #expect(nada())
            // Com a ação no primeiro, o braço aparece nele.
            janelas.braco = Apontando(monitor: 0, braco: Self.emL(), noPedido: false)
            #expect(janelas.paineis.map { Self.vistas($0).count } == [1, 0])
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
            // Os valores que desenham dão desenhos diferentes entre si e entre as duas barras.
            let desenham = valores.indices.filter { antes[$0] != [[], []] }
            #expect(desenham.count == 15)
            for i in desenham {
                #expect(antes[i] != depois[i], "o valor \(i) não muda com a barra")
                for j in desenham where j > i {
                    #expect(antes[i] != antes[j], "os valores \(i) e \(j) dão o mesmo desenho")
                }
            }
            for de in valores.indices {
                for para in valores.indices {
                    monitores.lista = baixa
                    janelas.braco = valores[de]
                    var certo = Self.mostrado(janelas) == antes[de]
                    #expect(certo, "o valor \(de), com a barra baixa, antes de ir para o \(para)")
                    // Um erro basta: os seguintes dependeriam dele.
                    guard certo else { return }
                    monitores.lista = DoPedido.barraAlta
                    janelas.braco = valores[para]
                    certo = Self.mostrado(janelas) == depois[para]
                    #expect(certo, "do valor \(de) para o \(para), com a barra alta")
                    guard certo else { return }
                }
            }
        }

        @Test("Quando um monitor entra, muda de lugar ou sai, o braço é refeito nas janelas novas")
        func monitorQueMuda() async throws {
            let (janelas, monitores) = Base.janelas(Base.um)
            defer { janelas.esconde() }
            janelas.mostra()
            let noPrimeiro = Apontando(monitor: 0, braco: Self.emL(), noPedido: false)
            janelas.braco = noPrimeiro
            #expect(Self.mostrado(janelas) == [Self.esperado(noPrimeiro, barra: 10)[0]])
            // Um segundo monitor entra, e o macOS avisa: o braço volta na janela nova do primeiro.
            let sozinha = janelas.paineis
            monitores.lista = MonitoresDeTeste([Base.um, Base.outro]).lista
            try await JanelasTests.avisa { janelas.paineis.count == 2 }
            #expect(sozinha.allSatisfy { Self.vistas($0).isEmpty })
            #expect(Self.mostrado(janelas) == Self.esperado(noPrimeiro, barra: 10))
            try Self.confere(
                Base.desenha(janelas.paineis[0]), [(150, 240, 0x4B514E), (222, 160, 0xCDC7AF)])
            // A ação passa para o segundo monitor. Na janela dele, o cotovelo fica em 150 por 160.
            let noSegundo = Apontando(
                monitor: 1, braco: Self.emL(cotovelo: CGPoint(x: 750, y: 220)), noPedido: true)
            janelas.braco = noSegundo
            #expect(Self.mostrado(janelas) == Self.esperado(noSegundo, barra: 10))
            try Self.confere(
                Base.desenha(janelas.paineis[1]), [(155, 160, 0xE0261A), (222, 160, 0xCDC7AF)])
            // O segundo monitor muda de lugar: 60 pontos para a direita e 20 para cima. A janela
            // dele passa a começar em 660 por 40, e o mesmo cotovelo fica em 90 por 180 nela.
            let antigas = janelas.paineis
            let mudado = Base.outro.offsetBy(dx: 60, dy: 20)
            monitores.lista = MonitoresDeTeste([Base.um, mudado]).lista
            try await JanelasTests.avisa { janelas.paineis.first !== antigas.first }
            #expect(antigas.allSatisfy { Self.vistas($0).isEmpty })
            #expect(janelas.paineis.map(\.frame) == [Base.um, mudado])
            #expect(
                Self.mostrado(janelas) == [
                    [],
                    [
                        Mostrado(
                            braco: noSegundo.braco, anel: [0xE0, 0x26, 0x1A], teto: 50,
                            origem: CGPoint(x: 660, y: 40),
                            quadro: CGRect(x: 0, y: 0, width: 500, height: 300))
                    ],
                ])
            try Self.confere(
                Base.desenha(janelas.paineis[1]), [(95, 180, 0xE0261A), (162, 180, 0xCDC7AF)])
            // O monitor da ação sai: não sobra braço em janela nenhuma, e o valor segue guardado.
            monitores.lista.removeLast()
            try await JanelasTests.avisa { janelas.paineis.count == 1 }
            #expect(janelas.paineis.map { Self.vistas($0).count } == [0])
            #expect(janelas.braco == noSegundo)
            try Self.vazio(Base.desenha(janelas.paineis[0]), [(150, 160), (222, 160)])
            // Quando ele volta, o braço volta com ele.
            monitores.lista = MonitoresDeTeste([Base.um, Base.outro]).lista
            try await JanelasTests.avisa { janelas.paineis.count == 2 }
            #expect(Self.mostrado(janelas) == Self.esperado(noSegundo, barra: 10))
            try Self.confere(
                Base.desenha(janelas.paineis[1]), [(155, 160, 0xE0261A), (222, 160, 0xCDC7AF)])
        }

        @Test("Com cada valor, os monitores que mudam e esconder refazem o braço nas janelas novas")
        func estadosQueVoltam() async throws {
            for (numero, valor) in Self.valores.enumerated() {
                guard let valor else { continue }
                let (janelas, monitores) = Base.janelas(Base.um, Base.outro)
                defer { janelas.esconde() }
                let baixa = monitores.lista
                /// Confere o que as janelas de agora mostram, com a barra de menus dada.
                func mostram(_ barra: CGFloat, _ quando: String) {
                    let certo = Self.mostrado(janelas) == Self.esperado(valor, barra: barra)
                    #expect(certo, "\(quando), com o valor \(numero)")
                }
                janelas.mostra()
                janelas.braco = valor
                mostram(10, "ao começar")
                // A barra de menus cresce nos dois monitores, e o macOS avisa: as janelas são
                // refeitas, e o braço volta nas novas, com a área que sobrou.
                let primeiras = janelas.paineis
                monitores.lista = DoPedido.barraAlta
                try await JanelasTests.avisa { janelas.paineis.first !== primeiras.first }
                let refeitas = janelas.paineis.first !== primeiras.first
                #expect(refeitas, "as janelas não foram refeitas, com o valor \(numero)")
                #expect(primeiras.allSatisfy { Self.vistas($0).isEmpty })
                mostram(30, "com a barra alta, depois do aviso")
                // Esconder fecha as janelas, sem deixar braço em nenhuma, e guarda o valor.
                let fechadas = janelas.paineis
                janelas.esconde()
                #expect(janelas.paineis.isEmpty)
                #expect(fechadas.allSatisfy { Self.vistas($0).isEmpty })
                #expect(janelas.braco == valor)
                // Mostrar de novo traz o braço de volta.
                janelas.mostra()
                mostram(30, "ao mostrar de novo")
                // A barra volta ao que era, e o macOS avisa de novo.
                let reabertas = janelas.paineis
                monitores.lista = baixa
                try await JanelasTests.avisa { janelas.paineis.first !== reabertas.first }
                #expect(reabertas.allSatisfy { Self.vistas($0).isEmpty })
                mostram(10, "com a barra baixa, depois do aviso")
            }
        }

        /// Com `CAPTURAS` no ambiente, guarda cada imagem nessa pasta, para uma pessoa olhar. A
        /// mesa, o alvo e o botão são inventados, e um círculo fica no lugar do rosto.
        @Test("O braço aparece sobre uma mesa inventada, no trabalho e no pedido de confirmação")
        func capturas() throws {
            let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map {
                URL(fileURLWithPath: $0)
            }
            // Os braços dos outros testes, sozinhos, para comparar com o desenho do protótipo.
            for (nome, braco, noPedido) in try Self.todos() {
                let imagem = try Self.desenha(braco, noPedido: noPedido)
                guard let pasta else { continue }
                let png = try #require(imagem.representation(using: .png, properties: [:]))
                try png.write(to: pasta.appendingPathComponent("braco-sozinho-\(nome).png"))
            }
            for (largura, altura) in [(640, 420), (900, 560)] as [(CGFloat, CGFloat)] {
                // O rosto de 120 pontos fica embaixo, de um lado ou do outro, e o alvo, do lado
                // oposto. Na cena por baixo, o rosto fica abaixo do botão, que está no alto.
                let cenas: [(nome: String, rosto: CGPoint, alvo: CGRect, gesto: Braco.Gesto)] = [
                    (
                        "trabalho-direita", CGPoint(x: 150, y: altura - 150),
                        CGRect(x: largura - 230, y: altura - 130, width: 96, height: 26), .noAlvo
                    ),
                    (
                        "trabalho-esquerda", CGPoint(x: largura - 150, y: altura - 150),
                        CGRect(x: 120, y: altura - 160, width: 96, height: 26), .noAlvo
                    ),
                    (
                        "pedido-direita", CGPoint(x: 150, y: altura - 150),
                        CGRect(x: largura - 230, y: altura - 130, width: 96, height: 26),
                        .noAr(porBaixo: false)
                    ),
                    (
                        "pedido-esquerda", CGPoint(x: largura - 150, y: altura - 150),
                        CGRect(x: 120, y: altura - 160, width: 96, height: 26),
                        .noAr(porBaixo: false)
                    ),
                    (
                        "pedido-por-baixo", CGPoint(x: 170, y: altura - 110),
                        CGRect(x: largura - 230, y: 70, width: 96, height: 26),
                        .noAr(porBaixo: true)
                    ),
                    // O alvo perto dela, na altura do ombro. A 180 pontos do ombro, a mão de 96
                    // pontos ainda cabe entre o cotovelo e o dedo. A 120, não cabe, e não há braço.
                    (
                        "trabalho-perto", CGPoint(x: 150, y: altura - 150),
                        CGRect(x: 276, y: altura - 123, width: 96, height: 26), .noAlvo
                    ),
                    (
                        "trabalho-perto-sem-braco", CGPoint(x: 150, y: altura - 150),
                        CGRect(x: 216, y: altura - 123, width: 96, height: 26), .noAlvo
                    ),
                ]
                for cena in cenas {
                    for mesaEscura in [false, true] {
                        let (janelas, _) = Base.janelas(
                            CGRect(x: 0, y: 0, width: largura, height: altura))
                        defer { janelas.esconde() }
                        janelas.mostra()
                        let janela = try #require(janelas.paineis.first)
                        let conteudo = try #require(janela.contentView)
                        let centro = CGPoint(x: cena.alvo.midX, y: cena.alvo.midY)
                        let braco = Braco(
                            rosto: cena.rosto, tamanho: 120, ponto: centro, gesto: cena.gesto)
                        #expect(
                            (braco == nil) == cena.nome.hasSuffix("sem-braco"),
                            "\(cena.nome) em \(Int(largura))")
                        let noPedido = cena.gesto != .noAlvo
                        if noPedido {
                            // O que vai ser enviado fica no meio da janela inventada, e o botão é
                            // o alvo. Os dois com a folga de 5 pt da conta do lugar.
                            var lugar = DoPedido.lugar(nil, nil)
                            lugar.recorte = CGRect(
                                x: 100, y: altura / 2 - 40, width: largura - 200, height: 60
                            ).insetBy(dx: -5, dy: -5)
                            lugar.aceso = cena.alvo.insetBy(dx: -5, dy: -5)
                            janelas.pedido = Janelas.Pedido(monitor: 0, lugar: lugar)
                            #expect(DoPedido.vistas(janela).count == 1, "\(cena.nome)")
                        } else {
                            janelas.trabalho = Janelas.Trabalho(
                                monitor: 0, alvo: cena.alvo, verbo: .clicando)
                        }
                        janelas.braco = braco.map {
                            Apontando(monitor: 0, braco: $0, noPedido: noPedido)
                        }
                        let vista = Self.vistas(janela).first
                        #expect((vista == nil) == (braco == nil), "\(cena.nome)")
                        // O círculo do rosto vai logo acima do braço, e a mesa, por baixo de tudo.
                        let lado: CGFloat = 0.9 * 120
                        let rosto = RostoDeMentira(
                            frame: CGRect(
                                x: cena.rosto.x - lado / 2, y: altura - cena.rosto.y - lado / 2,
                                width: lado, height: lado))
                        if let vista {
                            conteudo.addSubview(rosto, positioned: .above, relativeTo: vista)
                        } else {
                            conteudo.addSubview(rosto, positioned: .below, relativeTo: nil)
                        }
                        conteudo.addSubview(
                            MesaInventada(
                                frame: conteudo.bounds, botao: cena.alvo, escuro: mesaEscura),
                            positioned: .below, relativeTo: nil)
                        let imagem = try Base.desenha(janela)
                        // A ponta do dedo está onde a conta manda, por cima da mesa e do véu.
                        if let braco {
                            let (x, y) = Self.naMao(braco, atras: 4)
                            let dedo = try Self.cor(imagem, x, y)
                            #expect(dedo[3] == 255 && dedo[0] >= 150, "\(cena.nome): \(dedo)")
                        }
                        guard let pasta else { continue }
                        let png = try #require(
                            imagem.representation(using: .png, properties: [:]))
                        let tema = mesaEscura ? "escuro" : "claro"
                        try png.write(
                            to: pasta.appendingPathComponent(
                                "braco-\(Int(largura))-\(cena.nome)-\(tema).png"))
                    }
                }
            }
        }
    }

    extension VistaDoBracoTests {
        /// Pontos lidos do desenho do protótipo aprovado, aberto no Chromium com os mesmos braços e
        /// a escala em 1: de três em três números, o x, o y e a cor. O ponto e os vizinhos a até
        /// 2 pixels são opacos, e os oito mais próximos têm quase a mesma cor. A diferença de
        /// borda entre quem desenha lá e quem desenha aqui não chega a eles.
        static let opacosDoPrototipo: [String: [Int]] = [
            "direita": [
                167, 275, 0x4B514E, 223, 240, 0x4B514E, 274, 208, 0x4B514E, 313, 188, 0x404642,
                322, 194, 0xBEB8A1, 326, 192, 0xCAC4AD, 330, 191, 0xD6CFB7, 335, 207, 0xC0B9A2,
                336, 204, 0xC8C1AA, 337, 203, 0xCCC5AE, 345, 216, 0xC3BDA6, 348, 216, 0xC9C3AB,
                349, 214, 0xD0C9B2, 363, 261, 0x87826F, 365, 240, 0xBDB7A0, 365, 269, 0x898471,
                371, 237, 0xD0C9B2, 372, 267, 0x928D79, 373, 252, 0xB6B09A, 373, 276, 0x8D8874,
                378, 237, 0xDED7BF, 381, 240, 0xDFD8C0, 384, 277, 0x9D9782, 389, 235, 0xEAE4CF,
                391, 252, 0xDDD6BE, 395, 240, 0xECE6D1, 396, 237, 0xEFEAD6, 396, 240, 0xECE6D2,
                397, 267, 0xCBC4AD, 408, 246, 0xF2EDDA, 415, 285, 0xCDC6AF, 418, 289, 0xCCC5AE,
                422, 293, 0xCCC5AE,
            ],
            "esquerda": [
                163, 192, 0xCFC8B1, 167, 189, 0xCFC9B1, 170, 187, 0xD0C9B2, 185, 180, 0xC9C3AC,
                188, 150, 0xF3EEDB, 189, 174, 0xD2CCB4, 198, 192, 0x9B9681, 199, 146, 0xF0EBD7,
                203, 159, 0xDFD8C0, 203, 176, 0xB7B19A, 203, 186, 0x9D9782, 204, 147, 0xEBE6D1,
                204, 159, 0xDED7C0, 204, 168, 0xC8C2AB, 208, 192, 0x918C78, 209, 180, 0x9B9681,
                216, 156, 0xD3CDB5, 217, 151, 0xDED7BF, 217, 168, 0xB4AE98, 220, 192, 0x837F6C,
                222, 181, 0x8B8672, 229, 158, 0xBAB49D, 243, 144, 0xC7C1AA, 249, 136, 0xD2CBB4,
                255, 132, 0xD2CCB4, 260, 129, 0xD2CBB4, 265, 132, 0xC2BCA5, 275, 119, 0xD3CCB4,
                275, 120, 0xD0CAB2, 277, 120, 0xCDC7AF, 287, 112, 0xD1CBB3, 291, 108, 0xD5CEB7,
                299, 103, 0xD4CEB6, 304, 108, 0xC0B9A2, 309, 96, 0xD7D0B8, 311, 95, 0xD5CEB7,
                312, 96, 0xD1CAB3, 322, 87, 0xD8D1B9, 324, 88, 0xD2CBB4, 324, 96, 0xBEB7A1,
                360, 122, 0x4B514E, 399, 192, 0x4B514E, 441, 264, 0x4B514E,
            ],
            "por-baixo": [
                178, 312, 0x4B514E, 236, 264, 0x4B514E, 294, 216, 0x4B514E, 331, 180, 0xD4CDB6,
                335, 176, 0xD4CDB6, 336, 180, 0xC9C3AB, 346, 165, 0xD4CDB5, 347, 168, 0xCBC5AD,
                348, 168, 0xC9C2AB, 356, 156, 0xD1CAB3, 358, 154, 0xD1CAB2, 362, 150, 0xD1CAB2,
                362, 156, 0xC4BDA6, 376, 132, 0xD9D2BA, 383, 100, 0xF2EDDA, 383, 113, 0xE6E0CA,
                383, 121, 0xDFD8C0, 384, 121, 0xDED7C0, 384, 132, 0xC8C1AA, 387, 96, 0xF2EDDA,
                388, 93, 0xF4EFDC, 389, 115, 0xDFD8C0, 396, 118, 0xCCC5AE, 396, 120, 0xC8C1AA,
                407, 104, 0xD2CCB4, 407, 132, 0x928D79, 409, 124, 0x9E9883, 409, 132, 0x918B77,
                412, 100, 0xD0C9B1, 418, 119, 0x9D9782, 420, 127, 0x928C78, 422, 117, 0x9C9782,
                429, 85, 0xCBC4AD, 431, 82, 0xCEC7B0, 434, 78, 0xCFC8B1,
            ],
            "por-baixo-esquerda": [
                166, 79, 0xCEC7B0, 168, 81, 0xCEC7B0, 172, 86, 0xCCC5AE, 178, 117, 0x9E9883,
                179, 128, 0x908B77, 180, 118, 0x9E9883, 184, 129, 0x928D79, 187, 101, 0xCDC7AF,
                191, 132, 0x938D79, 192, 104, 0xD2CBB3, 193, 133, 0x918C78, 199, 120, 0xC1BAA3,
                202, 119, 0xC9C2AB, 204, 132, 0xB2AC95, 210, 116, 0xDED7C0, 213, 98, 0xF2ECD9,
                214, 121, 0xDED7BF, 216, 100, 0xF2EDDA, 216, 122, 0xDED7C0, 217, 108, 0xECE7D2,
                223, 132, 0xDCD5BD, 235, 152, 0xCCC6AE, 239, 156, 0xCCC6AF, 240, 155, 0xD0CAB2,
                242, 157, 0xD1CAB2, 245, 168, 0xC0BAA3, 255, 170, 0xD2CBB4, 255, 180, 0xBDB7A0,
                300, 215, 0x4B514E, 354, 264, 0x4B514E, 408, 309, 0x4B514E,
            ],
            "a-prumo": [
                299, 180, 0x4B514E, 310, 324, 0xF3EEDC, 311, 159, 0x4B514E, 311, 317, 0xF3EDDB,
                312, 324, 0xF1ECD8, 313, 312, 0xF1ECD8, 320, 302, 0xE8E2CC, 323, 138, 0x4B514E,
                327, 300, 0xDFD9C1, 327, 313, 0xDED7C0, 328, 297, 0xDED7C0, 330, 372, 0xD0C9B1,
                331, 214, 0xDFD8C1, 331, 333, 0xD2CBB3, 331, 356, 0xCFC9B1, 331, 360, 0xCFC8B1,
                332, 156, 0xE0DAC3, 332, 179, 0xE0D9C1, 332, 180, 0xDFD8C1, 333, 115, 0xE2DBC4,
                333, 144, 0xE1DAC3, 334, 264, 0xD2CBB3, 335, 223, 0xD4CDB6, 335, 228, 0xD4CDB5,
                335, 240, 0xD2CCB4, 335, 252, 0xD1CAB3, 335, 337, 0xC5BFA8, 336, 192, 0xD5CEB6,
                338, 300, 0xC1BAA3, 339, 253, 0xC4BEA7, 339, 264, 0xC3BDA6, 339, 313, 0xBCB69F,
                340, 117, 0xD3CCB4, 340, 216, 0xC6BFA8, 340, 232, 0xC4BDA6, 340, 240, 0xC3BCA5,
                341, 291, 0xB9B39C, 343, 159, 0xC4BEA7, 343, 175, 0xC2BCA5, 343, 183, 0xC1BBA4,
                343, 207, 0xBEB8A1, 344, 120, 0xC6BFA8, 344, 132, 0xC4BEA7, 344, 144, 0xC3BDA5,
                348, 116, 0xBAB49E, 348, 120, 0xBAB49D, 348, 132, 0xB8B29C, 348, 325, 0x9D9782,
                351, 336, 0x9C9681, 356, 307, 0x86816E, 357, 312, 0x8B8572, 360, 317, 0x8A8572,
            ],
            "em-l": [
                146, 167, 0x404743, 150, 192, 0x4B514E, 150, 240, 0x4B514E, 150, 288, 0x4B514E,
                162, 152, 0xE0DAC2, 166, 164, 0xC1BBA4, 168, 152, 0xE0DAC2, 180, 152, 0xE0DAC2,
                194, 160, 0xCDC6AF, 211, 153, 0xDFD8C1, 242, 160, 0xCDC6AF, 302, 168, 0xB5AF99,
                306, 156, 0xD9D2BA, 310, 153, 0xDFD9C1, 313, 144, 0xEBE5D1, 314, 156, 0xD9D2BA,
                318, 168, 0xB5AF99, 321, 184, 0x8A8572, 323, 140, 0xF1EBD8, 324, 144, 0xEBE5D0,
                326, 160, 0xCDC6AF, 326, 168, 0xB5AF99, 327, 140, 0xF1EBD8, 330, 181, 0x928D79,
                336, 185, 0x8F8A76, 337, 137, 0xF4EFDC, 338, 176, 0x9D9782, 343, 158, 0xD4CDB5,
            ],
            "em-l-esquerda": [
                250, 161, 0xCAC4AC, 252, 158, 0xD4CDB5, 261, 176, 0x9D9782, 262, 137, 0xF4EFDC,
                263, 186, 0x8C8774, 265, 175, 0x9D9882, 270, 141, 0xEFE9D5, 272, 188, 0x8A8572,
                275, 144, 0xEBE5D0, 276, 168, 0xB6B099, 278, 141, 0xEFE9D5, 278, 157, 0xD6CFB8,
                278, 184, 0x8A8572, 281, 147, 0xE8E1CC, 288, 153, 0xDFD8C1, 288, 168, 0xB6B099,
                294, 157, 0xD6CFB8, 338, 161, 0xCAC4AC, 386, 161, 0xCAC4AC, 388, 153, 0xDFD8C1,
                406, 157, 0xD6CFB8, 420, 152, 0xE1DAC3, 432, 152, 0xE1DAC3, 446, 167, 0x404742,
                450, 192, 0x4B514E, 450, 240, 0x4B514E, 450, 288, 0x4B514E,
            ],
        ]

        /// Pontos de sombra do mesmo desenho: o x, o y e a opacidade, de 0 a 255. O ponto e os
        /// vizinhos a até 2 pixels são só sombra.
        static let sombraDoPrototipo: [String: [Int]] = [
            "direita": [
                167, 286, 43, 175, 281, 43, 194, 269, 43, 216, 255, 43, 223, 251, 42, 251, 233, 42,
                264, 225, 43, 278, 216, 43, 297, 204, 44, 411, 293, 39, 419, 254, 13,
            ],
            "esquerda": [
                167, 200, 37, 170, 198, 39, 179, 193, 45, 251, 149, 51, 333, 101, 68, 393, 197, 39,
            ],
            "por-baixo": [
                160, 338, 42, 165, 334, 42, 194, 310, 42, 197, 308, 42, 223, 286, 42, 231, 280, 42,
                246, 267, 42, 252, 262, 42, 298, 224, 42, 304, 219, 43, 308, 216, 45, 364, 112, 10,
            ],
            "por-baixo-esquerda": [
                168, 118, 15, 297, 224, 42, 311, 236, 42, 329, 252, 42, 336, 258, 42, 361, 280, 42,
                368, 286, 42, 393, 308, 42, 425, 336, 42,
            ],
            "a-prumo": [
                314, 172, 44, 317, 167, 48, 318, 328, 63, 342, 332, 78, 363, 129, 13,
            ],
            "em-l": [
                159, 174, 69, 167, 204, 11, 167, 224, 11, 167, 252, 11, 167, 280, 11, 205, 172, 60,
                239, 171, 55, 269, 170, 52, 280, 170, 53, 308, 178, 68, 358, 169, 44, 366, 169, 39,
            ],
            "em-l-esquerda": [
                228, 169, 36, 252, 171, 55, 322, 170, 52, 336, 171, 52, 390, 172, 60, 421, 173, 62,
            ],
        ]
    }
#endif
