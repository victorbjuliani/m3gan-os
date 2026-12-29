#if canImport(AppKit)
    import AppKit
    import M3ganPresenca

    /// O braço dela, parado, como no protótipo aprovado: a haste escura do ombro ao cotovelo, o
    /// cotovelo com o anel na cor do estado, o antebraço cor de osso, com o brilho e a fenda, e a
    /// mão que aponta com o indicador, com os outros dedos dobrados. Os pontos vêm de `Braco`. As
    /// medidas, as cores, os degradês e a sombra são os do desenho `#visada` do protótipo.
    ///
    /// A vista cobre a janela inteira e nunca recebe clique. Quem a cria põe a origem dela no
    /// canto de cima do monitor principal, e assim ela mede como a conta do braço.
    final class VistaDoBraco: NSView {
        let braco: Braco
        /// A cor do anel do cotovelo, que é a do estado.
        let anel: NSColor
        /// Onde a área do monitor começa, abaixo da barra de menus. O braço não sobe além daqui:
        /// no protótipo, a barra fica por cima dele.
        let teto: CGFloat

        init(frame: CGRect, braco: Braco, anel: NSColor, teto: CGFloat) {
            self.braco = braco
            self.anel = anel
            self.teto = teto
            super.init(frame: frame)
        }

        /// A vista só nasce pelo código.
        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        /// O clique passa para o que está embaixo.
        override func hitTest(_ ponto: NSPoint) -> NSView? { nil }

        private static func cor(_ valor: UInt32, _ opacidade: CGFloat = 1) -> CGColor {
            CGColor(
                srgbRed: CGFloat(valor >> 16 & 0xFF) / 255, green: CGFloat(valor >> 8 & 0xFF) / 255,
                blue: CGFloat(valor & 0xFF) / 255, alpha: opacidade)
        }

        /// As cores e as paradas são fixas, e com elas o degradê sempre existe.
        private static func degrade(_ paradas: [(CGFloat, UInt32)]) -> CGGradient {
            CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: paradas.map { cor($0.1) } as CFArray, locations: paradas.map { $0.0 })!
        }

        /// O osso do antebraço e da mão, mais claro em cima: `gOsso` no protótipo.
        private static let osso = degrade([(0, 0xF6F1DF), (0.42, 0xDDD6BE), (1, 0x8D8873)])
        /// O osso dos dedos dobrados, que ficam na sombra da mão: `gOsso2`.
        private static let ossoNaSombra = degrade([(0, 0xBDB69E), (1, 0x6F6B5A)])
        /// O metal das juntas: `gJunta`.
        private static let metal = degrade([(0, 0xAAB1AC), (0.45, 0x525A55), (1, 0x131614)])

        /// A palma, o polegar e as duas falanges do indicador, com a ponta dele na origem e o dedo
        /// para a direita. Cada trecho é uma reta até um ponto ou, com dois, uma curva.
        private static let pecas: [[[CGFloat]]] = [
            [[-52, -9], [-70, -19, -94, -9], [-96, 9], [-78, 20, -54, 10]],
            [[-84, -13], [-70, -27, -50, -25], [-44, -23, -48, -19], [-62, -16, -70, -7]],
            [[-56, -7], [-33, -6], [-33, 6], [-56, 7]],
            [[-31, -5.5], [-9, -4], [-1, -1.5, 0, 0], [-1, 3, -9, 4.5], [-31, 5.5]],
        ]
        /// Os três brilhos da mão: na palma e nas duas falanges.
        private static let brilhos: [[[CGFloat]]] = [
            [[-90, -6], [-72, -13, -57, -6]], [[-53, -4.2], [-36, -3.6]],
            [[-28, -3.2], [-10, -2.2]],
        ]
        /// Os três dedos dobrados: o canto, o tamanho e os graus do giro em volta do canto.
        private static let dobrados: [[CGFloat]] = [
            [-66, 9, 27, 9, 16], [-70, 14, 25, 9, 24], [-75, 17, 21, 8, 34],
        ]
        /// As juntas da mão, no eixo do dedo: onde ficam e o raio de cada uma.
        private static let juntas: [(CGFloat, CGFloat)] = [(-32, 5), (-55, 5.5), (-98, 8.5)]

        private static func caminho(_ trechos: [[CGFloat]], fechado: Bool) -> CGPath {
            let caminho = CGMutablePath()
            caminho.move(to: CGPoint(x: trechos[0][0], y: trechos[0][1]))
            for trecho in trechos.dropFirst() {
                if trecho.count == 4 {
                    caminho.addQuadCurve(
                        to: CGPoint(x: trecho[2], y: trecho[3]),
                        control: CGPoint(x: trecho[0], y: trecho[1]))
                } else {
                    caminho.addLine(to: CGPoint(x: trecho[0], y: trecho[1]))
                }
            }
            if fechado { caminho.closeSubpath() }
            return caminho
        }

        /// Uma peça cor de osso: o degradê de cima para baixo, entre as duas alturas, e o contorno.
        private static func peca(
            _ tela: CGContext, _ caminho: CGPath, _ degrade: CGGradient, de: CGFloat, a: CGFloat
        ) {
            tela.saveGState()
            tela.addPath(caminho)
            tela.clip()
            tela.drawLinearGradient(
                degrade, start: CGPoint(x: 0, y: de), end: CGPoint(x: 0, y: a),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            tela.restoreGState()
            tela.addPath(caminho)
            tela.setStrokeColor(cor(0x22241D))
            tela.setLineWidth(1.3)
            tela.setLineJoin(.round)
            tela.strokePath()
        }

        /// Uma junta de metal: o círculo com a luz acima e à esquerda do meio e o contorno.
        private static func junta(_ tela: CGContext, _ centro: CGPoint, _ raio: CGFloat) {
            let circulo = CGRect(origin: centro, size: .zero).insetBy(dx: -raio, dy: -raio)
            // A luz fica a 36% da largura e a 30% da altura do círculo e se apaga a 85% da largura.
            let luz = CGPoint(x: circulo.minX + 0.72 * raio, y: circulo.minY + 0.6 * raio)
            tela.saveGState()
            tela.addEllipse(in: circulo)
            tela.clip()
            tela.drawRadialGradient(
                metal, startCenter: luz, startRadius: 0, endCenter: luz, endRadius: 1.7 * raio,
                options: [])
            tela.restoreGState()
            tela.setStrokeColor(cor(0x161917))
            tela.setLineWidth(1.3)
            tela.strokeEllipse(in: circulo)
        }

        /// Um traço fino e claro, de ponta redonda, com 75% de opacidade.
        private static func brilho(_ tela: CGContext, _ trechos: [[CGFloat]]) {
            tela.addPath(caminho(trechos, fechado: false))
            tela.setStrokeColor(cor(0xFFFDF0, 0.75))
            tela.setLineWidth(1.3)
            tela.setLineCap(.round)
            tela.strokePath()
        }

        /// O eixo de uma peça: a origem no ponto dado, o x para onde a mão aponta e o y para
        /// baixo. Com a mão virada, o y aponta para cima, e o polegar continua em cima.
        private func eixo(_ origem: CGPoint) -> CGAffineTransform {
            let (para, lado): (CGPoint, CGFloat) = (braco.direcao, braco.virada ? -1 : 1)
            return CGAffineTransform(
                a: para.x, b: para.y, c: -para.y * lado, d: para.x * lado, tx: origem.x,
                ty: origem.y)
        }

        override func draw(_ sujo: NSRect) {
            guard let tela = NSGraphicsContext.current?.cgContext else { return }
            tela.clip(
                to: CGRect(
                    x: bounds.minX, y: teto, width: bounds.width, height: bounds.maxY - teto))
            // A sombra é uma só, do braço inteiro: 10 pontos abaixo dele, em preto com 35% de
            // opacidade. O protótipo a esfuma com desvio de 10 pontos, e aqui se pede o dobro dele.
            tela.setShadow(
                offset: CGSize(width: 0, height: -10), blur: 20, color: Self.cor(0, 0.35))
            tela.beginTransparencyLayer(auxiliaryInfo: nil)
            defer { tela.endTransparencyLayer() }
            haste(tela)
            antebraco(tela)
            // O cotovelo fica por cima da haste e do antebraço, com o anel.
            Self.junta(tela, braco.cotovelo, 12)
            tela.setStrokeColor(anel.cgColor)
            tela.setLineWidth(1.6)
            tela.strokeEllipse(
                in: CGRect(origin: braco.cotovelo, size: .zero).insetBy(dx: -5.5, dy: -5.5))
            mao(tela)
        }

        /// A haste do ombro ao cotovelo: a borda escura, o meio cinza e um fio claro, que corre
        /// 2,4 pontos para o lado de cima.
        private func haste(_ tela: CGContext) {
            let (ombro, cotovelo) = (braco.ombro, braco.cotovelo)
            let (dx, dy) = (cotovelo.x - ombro.x, cotovelo.y - ombro.y)
            let lado = (dx < 0 ? -2.4 : 2.4) / hypot(dx, dy)
            let fios: [(UInt32, CGFloat, CGFloat)] = [
                (0x161917, 12.5, 0), (0x4B514E, 9, 0), (0xA3AAA5, 1.8, lado),
            ]
            tela.setLineCap(.round)
            for (cor, largura, desvio) in fios {
                tela.setStrokeColor(Self.cor(cor))
                tela.setLineWidth(largura)
                tela.move(to: CGPoint(x: ombro.x + dy * desvio, y: ombro.y - dx * desvio))
                tela.addLine(to: CGPoint(x: cotovelo.x + dy * desvio, y: cotovelo.y - dx * desvio))
                tela.strokePath()
            }
        }

        /// O antebraço, do cotovelo ao punho: mais largo no cotovelo, com o brilho perto da borda
        /// de cima e a fenda a um terço do caminho.
        private func antebraco(_ tela: CGContext) {
            let fim = hypot(braco.punho.x - braco.cotovelo.x, braco.punho.y - braco.cotovelo.y)
            // Metade da largura no cotovelo e no punho.
            let (largo, fino): (CGFloat, CGFloat) = (11, 6.5)
            tela.saveGState()
            defer { tela.restoreGState() }
            tela.concatenate(eixo(braco.cotovelo))
            Self.peca(
                tela,
                Self.caminho([[0, -largo], [fim, -fino], [fim, fino], [0, largo]], fechado: true),
                Self.osso, de: -24, a: 22)
            Self.brilho(tela, [[7, -largo * 0.52], [fim - 5, -fino * 0.46]])
            let fenda = fim * 0.34
            tela.addPath(
                Self.caminho(
                    [
                        [fenda, -largo * 0.86], [fenda + 6, -largo * 0.16],
                        [fenda + 3, largo * 0.34], [fenda + 8, largo * 0.74],
                    ], fechado: false))
            tela.setStrokeColor(Self.cor(0x6B6A58))
            tela.setLineWidth(1.1)
            tela.setLineCap(.butt)
            tela.setLineJoin(.miter)
            tela.strokePath()
        }

        /// A mão, com a ponta do indicador no ponto da conta. Na ordem do protótipo: os dedos
        /// dobrados, a palma, o polegar, o indicador, os brilhos e as juntas.
        private func mao(_ tela: CGContext) {
            tela.saveGState()
            defer { tela.restoreGState() }
            tela.concatenate(eixo(braco.dedo))
            for dobrado in Self.dobrados {
                let canto = CGRect(
                    x: dobrado[0], y: dobrado[1], width: dobrado[2], height: dobrado[3])
                tela.saveGState()
                // O giro é em volta do canto do dedo, e o degradê gira com ele.
                tela.translateBy(x: canto.minX, y: canto.minY)
                tela.rotate(by: dobrado[4] * .pi / 180)
                tela.translateBy(x: -canto.minX, y: -canto.minY)
                Self.peca(
                    tela,
                    CGPath(
                        roundedRect: canto, cornerWidth: canto.height / 2,
                        cornerHeight: canto.height / 2, transform: nil),
                    Self.ossoNaSombra, de: 0, a: 30)
                tela.restoreGState()
            }
            for forma in Self.pecas {
                Self.peca(tela, Self.caminho(forma, fechado: true), Self.osso, de: -24, a: 22)
            }
            Self.brilhos.forEach { Self.brilho(tela, $0) }
            for (onde, raio) in Self.juntas {
                Self.junta(tela, CGPoint(x: onde, y: 0), raio)
            }
        }
    }
#endif
