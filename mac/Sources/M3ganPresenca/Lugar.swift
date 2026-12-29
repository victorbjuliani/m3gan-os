import Foundation

// No Mac, as contas do retângulo vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Quanto a etiqueta do pedido de confirmação mostra.
public enum FormatoDaEtiqueta: Sendable, CaseIterable {
    /// Tudo, com o que vai ser enviado repetido nela.
    case inteira
    /// Sem repetir o que vai ser enviado, que aparece no recorte.
    case justa
    /// Como a justa, com a letra e as margens menores.
    case compacta
}

/// Onde ficam o rosto, a etiqueta e o recorte num monitor. As medidas são em pontos, com a origem
/// no canto de cima, à esquerda, e o y crescendo para baixo, como o macOS dá o lugar das janelas.
/// Os números são os do protótipo aprovado, para um monitor em tela larga.
public struct Lugar: Equatable, Sendable {
    /// O centro do rosto, sem o abaixar da espera.
    public var rosto: CGPoint
    /// O lado do quadrado em que o rosto é desenhado.
    public var tamanho: CGFloat
    /// Quem desenha põe a etiqueta na frente do rosto. Se o texto pedir mais altura do que esta,
    /// só o texto rola dentro dela: o sim, o não e o Parar ficam sempre à vista.
    public var etiqueta: CGRect
    public var formato: FormatoDaEtiqueta
    /// A parte da tela que fica acesa no pedido de confirmação.
    public var recorte: CGRect? = nil
    /// Onde a ponta do dedo encosta: o centro do botão.
    public var dedo: CGPoint? = nil
    /// Verdadeiro quando não há lugar ao lado do que vai ser enviado e ela fica por cima de parte
    /// dele. A etiqueta vai inteira, para a pessoa ler nela tudo o que ficou coberto, e o recorte
    /// mostra só o resto.
    public var envioCoberto = false
    /// Verdadeiro quando ela ou a etiqueta ficam por cima de parte do botão. Só acontece com um
    /// botão largo demais para ela desviar. Com este aviso ligado, quem desenha não mostra o
    /// pedido de confirmação.
    public var botaoCoberto = false
    /// O botão aceso: a parte do botão que está no monitor, com a folga de 5 pt. No pedido de
    /// confirmação, fica clara e ganha contorno. `nil` sem botão à vista.
    public var aceso: CGRect? = nil

    /// A parte do quadrado que a cabeça ocupa.
    public var cabeca: CGRect {
        CGRect(
            x: rosto.x - 0.30 * tamanho, y: rosto.y - 0.35 * tamanho, width: 0.60 * tamanho,
            height: 0.60 * tamanho)
    }
}

extension Lugar {
    /// A altura que a etiqueta ocupa num formato e numa largura. Vem de quem a desenha.
    public typealias Altura = (FormatoDaEtiqueta, CGFloat) -> CGFloat

    /// - Parameters:
    ///   - area: o monitor, sem a barra de menus.
    ///   - doca: o Dock, se estiver à vista. Fora do pedido, a etiqueta fica acima dele.
    ///   - alvo: o alvo do passo, enquanto ela trabalha.
    ///   - envio: o que vai ser enviado, no pedido de confirmação.
    ///   - botao: o botão em que ela clica depois do sim. Nem ela nem a etiqueta o cobrem.
    ///   - altura: a altura da etiqueta em cada formato e largura.
    public init(
        _ expressao: Expressao, em area: CGRect, doca: CGRect? = nil, alvo: CGRect? = nil,
        envio: CGRect? = nil, botao: CGRect? = nil, altura: Altura
    ) {
        guard expressao == .pedindoConfirmacao else {
            self = Self.canto(expressao, area, doca, alvo, altura)
            return
        }
        // Sem envio e sem botão para deixar livres, o pedido fica no canto.
        self =
            Self.pedido(area, envio, botao, altura)
            ?? Self.canto(expressao, area, doca, alvo, altura)
        if let botao {
            dedo = CGPoint(x: botao.midX, y: botao.midY)
            // O aviso olha o mesmo botão da conta do lugar: só a parte que está no monitor.
            if let livre = noMonitor(botao, area) {
                aceso = livre
                botaoCoberto = cruza(etiqueta, livre) || cruza(cabeca, livre)
            }
        }
    }

    /// No canto de baixo, à direita, com a etiqueta ao lado.
    private static func canto(
        _ expressao: Expressao, _ a: CGRect, _ doca: CGRect?, _ alvo: CGRect?, _ altura: Altura
    ) -> Lugar {
        let espera = expressao == .esperando
        let trabalho = expressao == .trabalhando || expressao == .surfe
        let lado: CGFloat =
            switch expressao {
            case .esperando: 250
            case .ouvindo: 390
            case .pensando, .conferindoNaTela: 380
            case .trabalhando, .surfe: 300
            case .pedindoConfirmacao, .concluido, .semConfirmacao, .travou, .recusa, .parei: 400
            }
        // Quanto do rosto fica acima da borda de baixo. Na espera, só o alto da cabeça.
        let sobe: CGFloat = espera ? 0.07 : trabalho ? 0.62 : 0.42
        // Numa área menor do que um monitor, o rosto encolhe para a cabeça caber.
        let t = max(0, min(lado, (a.width - 18) / 0.72, a.height / (sobe + 0.35)))
        let rosto = CGPoint(x: a.maxX - 0.42 * t - 14, y: a.maxY - sobe * t)
        let largura = max(0, min(espera ? 330 : 400, a.width - 32))
        var esquerda = max(a.minX + 6, rosto.x - 0.34 * t - largura)
        var pe: CGFloat = espera ? 18 : 28
        if let doca, esquerda < doca.maxX + 8, esquerda + largura > doca.minX - 8 {
            pe = a.maxY - doca.minY + 8
        }
        let alta = min(altura(.inteira, largura), max(0, a.height - pe - 6))
        var cima = a.maxY - alta - pe
        if trabalho, let alvo {
            // A etiqueta não fica em cima do alvo do passo: sobe para cima da cabeça dela ou
            // para cima do alvo. Se nenhum dos dois lugares serve, fica no canto.
            let perto = folga(alvo, 10)
            let teto = a.minY + 6
            let bate = { (x: CGFloat, y: CGFloat) in
                cruza(CGRect(x: x, y: y, width: largura, height: alta), perto)
            }
            if bate(esquerda, cima) {
                let naCabeca = CGPoint(x: a.maxX - largura - 14, y: rosto.y - 0.35 * t - 4 - alta)
                let noAlvo = alvo.minY - 12 - alta
                if naCabeca.y >= teto, !bate(naCabeca.x, naCabeca.y) {
                    (esquerda, cima) = (naCabeca.x, naCabeca.y)
                } else if noAlvo >= teto {
                    cima = noAlvo
                }
            }
        }
        let etiqueta = CGRect(x: esquerda, y: cima, width: largura, height: alta)
        return Lugar(rosto: rosto, tamanho: t, etiqueta: etiqueta, formato: .inteira)
    }

    /// No pedido de confirmação, ela e a etiqueta vão para o lado oposto ao que vai ser enviado
    /// e ao botão. `nil` se nenhum dos dois está no monitor.
    private static func pedido(
        _ a: CGRect, _ envio: CGRect?, _ botao: CGRect?, _ altura: Altura
    ) -> Lugar? {
        let recorte = envio.flatMap { noMonitor($0, a) }
        var botao = botao.flatMap { noMonitor($0, a) }
        // Um botão que não deixa lugar nem do lado mais folgado é largo demais para ela fugir
        // dele.
        let largo = botao.map { faixa(ate: $0, $0.midX > a.midX, a) < 230 } ?? false
        // Com envio, esse botão sai da conta: ela fica onde ficaria sem ele, e `botaoCoberto`
        // avisa se ficou por cima dele.
        if largo, recorte != nil { botao = nil }
        guard let tudo = recorte.map({ recorte in botao.map(recorte.union) ?? recorte }) ?? botao
        else { return nil }
        var naEsquerda = tudo.midX > a.midX
        if faixa(ate: tudo, naEsquerda, a) >= 230 {
            var lugar = aoLado(de: tudo, naEsquerda, a, so: nil, altura)
            lugar.recorte = recorte
            return lugar
        }
        if let recorte, let botao {
            // Com o botão longe do envio, ela cabe no vão entre os dois sem cobrir nenhum.
            let antes = botao.midX < recorte.midX
            let de = antes ? botao.maxX : recorte.maxX
            let ate = antes ? recorte.minX : botao.minX
            let vao = CGRect(x: de, y: a.minY, width: ate - de, height: a.height)
            if faixa(ate: recorte, antes, vao) >= 230 {
                var lugar = aoLado(de: recorte, antes, vao, so: nil, altura)
                lugar.recorte = recorte
                return lugar
            }
        }
        // Sem lugar ao lado, ela fica por cima do que vai ser enviado, longe do botão.
        if let botao { naEsquerda = botao.midX > a.midX }
        let borda = CGRect(x: naEsquerda ? a.maxX : a.minX, y: a.minY, width: 0, height: a.height)
        let semCobrir = largo ? nil : botao
        var lugar = aoLado(de: semCobrir ?? borda, naEsquerda, a, so: .inteira, altura)
        lugar.recorte = recorte
        if let recorte, cruza(lugar.etiqueta, recorte) || cruza(lugar.cabeca, recorte) {
            // O recorte encolhe para o que continua à vista ao lado dela.
            let dela = lugar.etiqueta.union(lugar.cabeca)
            let de = naEsquerda ? dela.maxX + 12 : recorte.minX
            let ate = naEsquerda ? recorte.maxX : dela.minX - 12
            lugar.envioCoberto = true
            lugar.recorte =
                ate > de
                ? CGRect(x: de, y: recorte.minY, width: ate - de, height: recorte.height) : nil
        }
        return lugar
    }

    /// A largura que sobra para a etiqueta entre a borda da área e `cheio`, já sem as margens.
    private static func faixa(ate cheio: CGRect, _ naEsquerda: Bool, _ a: CGRect) -> CGFloat {
        (naEsquerda ? cheio.minX - a.minX : a.maxX - cheio.maxX) - 12 - 28
    }

    /// A etiqueta embaixo e o rosto em cima dela, entre a borda da área e `cheio`.
    private static func aoLado(
        de cheio: CGRect, _ naEsquerda: Bool, _ a: CGRect, so fixo: FormatoDaEtiqueta?,
        _ altura: Altura
    ) -> Lugar {
        let topo = a.minY + 16
        let largura = max(0, min(400, faixa(ate: cheio, naEsquerda, a).rounded(.down)))
        func mede(_ formato: FormatoDaEtiqueta) -> (etiqueta: CGRect, cabe: CGFloat) {
            // A etiqueta para de crescer antes de tirar o lugar do menor rosto.
            let alta = min(altura(formato, largura), max(0, a.height - 130))
            let etiqueta = CGRect(
                x: naEsquerda ? a.minX + 28 : a.maxX - largura - 28, y: a.maxY - alta - 18,
                width: largura, height: alta)
            return (etiqueta, (etiqueta.minY - 6 - topo) / 0.6)
        }
        var formato = fixo ?? (largura < 290 ? .compacta : largura < 340 ? .justa : .inteira)
        var (etiqueta, cabe) = mede(formato)
        // Com pouca altura, a etiqueta deixa de repetir o envio antes de o rosto encolher.
        if fixo == nil, formato == .inteira, cabe < 400 {
            formato = .justa
            (etiqueta, cabe) = mede(.justa)
        }
        // A cabeça não fica mais larga do que a área: no vão, há um vizinho de cada lado.
        var t = max(150, min(560, cabe, (a.width - 8) / 0.6))
        var x = max(a.minX + 0.30 * t + 4, min(a.maxX - 0.30 * t - 4, etiqueta.midX))
        var lugar = Lugar(
            rosto: CGPoint(x: x, y: topo + 0.35 * t), tamanho: t, etiqueta: etiqueta,
            formato: formato)
        if cruza(lugar.cabeca, cheio) {
            // A cabeça larga encolhe até caber na faixa, a 12 pt do que está ao lado.
            let de = naEsquerda ? a.minX + 4 : cheio.maxX + 12
            let ate = naEsquerda ? cheio.minX - 12 : a.maxX - 4
            t = max(150, min(t, (ate - de) / 0.6))
            x = max(de + 0.30 * t, min(ate - 0.30 * t, etiqueta.midX))
            (lugar.rosto, lugar.tamanho) = (CGPoint(x: x, y: topo + 0.35 * t), t)
        }
        return lugar
    }
}

private func folga(_ r: CGRect, _ d: CGFloat) -> CGRect {
    CGRect(x: r.minX - d, y: r.minY - d, width: r.width + 2 * d, height: r.height + 2 * d)
}

/// A parte de `r` que está no monitor, com a folga de 5 pt, que não passa da borda dele. `nil`
/// se `r` está fora.
private func noMonitor(_ r: CGRect, _ a: CGRect) -> CGRect? {
    corta(r, a).flatMap { corta(folga($0, 5), a) }
}

/// A parte de `r` dentro de `a`. `nil` se não sobra área: encostar não conta.
private func corta(_ r: CGRect, _ a: CGRect) -> CGRect? {
    let x = max(r.minX, a.minX)
    let y = max(r.minY, a.minY)
    let largura = min(r.maxX, a.maxX) - x
    let altura = min(r.maxY, a.maxY) - y
    return largura > 0 && altura > 0 ? CGRect(x: x, y: y, width: largura, height: altura) : nil
}

/// Verdadeiro se os dois têm área em comum. Encostar não conta.
private func cruza(_ a: CGRect, _ b: CGRect) -> Bool {
    a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY
}
