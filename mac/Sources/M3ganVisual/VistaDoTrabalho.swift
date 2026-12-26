#if canImport(AppKit)
    import AppKit
    import M3ganPresenca

    /// A moldura do trabalho e a marca do alvo do passo, paradas, como no protótipo aprovado: a
    /// linha amarela fina com a sombra escura, a fita zebrada nos quatro cantos, os colchetes em
    /// volta do alvo e o verbo. As medidas vêm de `Moldura` e de `Mira`.
    ///
    /// A vista cobre a janela inteira do monitor da ação, mede de cima para baixo, como as
    /// contas, e nunca recebe clique.
    final class VistaDoTrabalho: NSView {
        /// `nil` num monitor pequeno demais para os quatro cantos.
        let moldura: Moldura?
        /// `nil` sem alvo ou com o alvo fora deste monitor.
        let mira: Mira?
        /// O canto de cima da área, de onde as listras da fita são contadas.
        private let origem: CGPoint

        /// O dourado escuro dos colchetes no tema claro do Mac. No tema escuro, eles são amarelos.
        private static let ouro = cor(SIMD3<Float>(0x8A, 0x64, 0x00) / 255)

        /// - Parameters:
        ///   - area: o monitor sem a barra de menus, nas medidas da janela, de cima para baixo.
        ///   - alvo: o alvo do passo, nas mesmas medidas.
        ///   - verbo: o verbo do passo. É sempre um dos aprovados, nunca um texto vindo da tela.
        init(frame: CGRect, area: CGRect, alvo: CGRect?, verbo: Verbo?) {
            moldura = Moldura(em: area)
            mira = alvo.flatMap {
                Mira(alvo: $0, em: area, verbo: verbo.map { ($0, VistaDoTrabalho.tamanho(de: $0)) })
            }
            origem = area.origin
            super.init(frame: frame)
        }

        /// A vista só nasce pelo código.
        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        /// O clique passa para o que está embaixo.
        override func hitTest(_ ponto: NSPoint) -> NSView? { nil }

        private static func cor(_ partes: SIMD3<Float>) -> NSColor {
            NSColor(
                srgbRed: CGFloat(partes.x), green: CGFloat(partes.y), blue: CGFloat(partes.z),
                alpha: 1)
        }

        /// O verbo na letra do sistema, seminegrito de 12 pontos, em preto.
        private static func escrito(_ verbo: Verbo) -> NSAttributedString {
            NSAttributedString(
                string: verbo.rawValue,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: cor(Paleta.preto),
                ])
        }

        /// O tamanho da caixa do verbo, como no protótipo: 7 pontos de folga de cada lado, 4 em
        /// cima e 5 embaixo de uma linha de 12.
        static func tamanho(de verbo: Verbo) -> CGSize {
            CGSize(width: ceil(escrito(verbo).size().width) + 14, height: 21)
        }

        override func draw(_ sujo: NSRect) {
            guard let tela = NSGraphicsContext.current?.cgContext else { return }
            let (preto, amarelo) = (Self.cor(Paleta.preto), Self.cor(Paleta.amarelo))
            if let moldura {
                // A sombra escura por baixo e a linha amarela por cima, no mesmo caminho.
                tela.setStrokeColor(preto.withAlphaComponent(0.5).cgColor)
                tela.stroke(moldura.fio, width: Moldura.espessuraDaSombra)
                tela.setStrokeColor(amarelo.cgColor)
                tela.stroke(moldura.fio, width: Moldura.espessuraDoFio)
                // A fita cobre a linha nos cantos. Daqui em diante, só se pinta dentro dela.
                tela.saveGState()
                for canto in moldura.cantos {
                    tela.move(to: canto.inicio)
                    tela.addLine(to: canto.quina)
                    tela.addLine(to: canto.fim)
                }
                tela.setLineWidth(Moldura.larguraDaFita)
                tela.replacePathWithStrokedPath()
                tela.clip()
                tela.setFillColor(preto.cgColor)
                tela.fill(bounds)
                // As listras amarelas descem para a direita a 45 graus. A primeira começa na
                // origem da área, e cada uma fica a duas larguras da anterior.
                tela.translateBy(x: origem.x, y: origem.y)
                tela.rotate(by: -.pi / 4)
                tela.setFillColor(amarelo.cgColor)
                let alcance = bounds.width + bounds.height
                let passo = 2 * Moldura.listra
                let voltas = (alcance / passo).rounded(.up)
                for volta in stride(from: -voltas, through: voltas, by: 1) {
                    tela.fill(
                        CGRect(
                            x: volta * passo, y: -alcance, width: Moldura.listra,
                            height: 2 * alcance))
                }
                tela.restoreGState()
            }
            guard let mira else { return }
            // Os colchetes seguem o tema do Mac, como no protótipo.
            let escuro = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            tela.setFillColor((escuro ? amarelo : Self.ouro).cgColor)
            // Dois braços por canto, com o traço todo por dentro do retângulo dos colchetes.
            let (dentro, braco, traco) = (mira.colchetes, mira.braco, Mira.espessura)
            let deitados = [dentro.minY, dentro.maxY - traco].flatMap { y in
                [dentro.minX, dentro.maxX - braco.width].map {
                    CGRect(x: $0, y: y, width: braco.width, height: traco)
                }
            }
            let emPe = [dentro.minX, dentro.maxX - traco].flatMap { x in
                [dentro.minY, dentro.maxY - braco.height].map {
                    CGRect(x: x, y: $0, width: traco, height: braco.height)
                }
            }
            tela.fill(deitados + emPe)
            guard let verbo = mira.verbo, let etiqueta = mira.etiqueta else { return }
            tela.setFillColor(amarelo.cgColor)
            tela.fill(etiqueta)
            // A linha de 12 pontos começa 4 abaixo do alto da caixa, e a letra fica no meio dela.
            let texto = Self.escrito(verbo)
            texto.draw(
                at: CGPoint(
                    x: etiqueta.minX + 7, y: etiqueta.minY + 10 - texto.size().height / 2))
        }
    }
#endif
