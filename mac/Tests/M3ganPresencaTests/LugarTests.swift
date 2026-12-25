import Foundation
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// A área de um monitor, sem a barra de menus, que no protótipo tem 30 pt.
private func area(_ largura: CGFloat, _ altura: CGFloat) -> CGRect {
    CGRect(x: 0, y: 30, width: largura, height: altura - 30)
}

private let telas: [(CGFloat, CGFloat)] = [
    (1440, 900), (1280, 800), (1024, 768), (1440, 760), (900, 720),
]

// Alturas de etiqueta inventadas. A comum tem 96 pt, a do pedido depende do formato e da
// largura, e a alta serve para o caso em que o rosto ficaria pequeno.
private func comum(_: FormatoDaEtiqueta, _: CGFloat) -> CGFloat { 96 }

private func doPedido(_ formato: FormatoDaEtiqueta, _ largura: CGFloat) -> CGFloat {
    switch formato {
    case .inteira: 180 + 48000 / largura
    case .justa: 150 + 28000 / largura
    case .compacta: 190
    }
}

private func alta(_ formato: FormatoDaEtiqueta, _: CGFloat) -> CGFloat {
    switch formato {
    case .inteira: 470
    case .justa: 300
    case .compacta: 260
    }
}

private func perto(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-9 }

private func perto(_ a: CGRect, _ b: CGRect) -> Bool {
    perto(a.minX, b.minX) && perto(a.minY, b.minY) && perto(a.width, b.width)
        && perto(a.height, b.height)
}

/// Encostar não conta.
private func cruza(_ a: CGRect, _ b: CGRect) -> Bool {
    a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY
}

private func dentro(_ r: CGRect, _ a: CGRect) -> Bool {
    r.minX >= a.minX && r.maxX <= a.maxX && r.minY >= a.minY && r.maxY <= a.maxY
}

private func folga(_ r: CGRect, _ d: CGFloat) -> CGRect {
    CGRect(x: r.minX - d, y: r.minY - d, width: r.width + 2 * d, height: r.height + 2 * d)
}

// As quatro tabelas abaixo foram calculadas à parte, com as contas do protótipo aprovado na #3
// para um monitor em tela larga, sem passar por este pacote.

/// Largura e altura do monitor, expressão, centro do rosto (x e y), tamanho do rosto e canto de
/// cima, à esquerda, da etiqueta (x e y).
private let noCanto: [(CGFloat, CGFloat, Expressao, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] =
    [
        (1440, 900, .esperando, 1321, 882.5, 250, 906, 786),
        (1440, 900, .ouvindo, 1262.2, 736.2, 390, 729.5999999999999, 776),
        (1440, 900, .pensando, 1266.4, 740.4, 380, 737.2, 776),
        (1440, 900, .trabalhando, 1300, 714, 300, 798, 776),
        (1440, 900, .concluido, 1258, 732, 400, 722, 776),
        (1440, 900, .travou, 1258, 732, 400, 722, 776),
        (1280, 800, .esperando, 1161, 782.5, 250, 746, 686),
        (1280, 800, .ouvindo, 1102.2, 636.2, 390, 569.6, 676),
        (1280, 800, .pensando, 1106.4, 640.4, 380, 577.2, 676),
        (1280, 800, .trabalhando, 1140, 614, 300, 638, 676),
        (1280, 800, .concluido, 1098, 632, 400, 562, 676),
        (1280, 800, .travou, 1098, 632, 400, 562, 676),
        (1024, 768, .esperando, 905, 750.5, 250, 490, 654),
        (1024, 768, .ouvindo, 846.2, 604.2, 390, 313.6, 644),
        (1024, 768, .pensando, 850.4, 608.4, 380, 321.19999999999993, 644),
        (1024, 768, .trabalhando, 884, 582, 300, 382, 644),
        (1024, 768, .concluido, 842, 600, 400, 306, 644),
        (1024, 768, .travou, 842, 600, 400, 306, 644),
        (1440, 760, .esperando, 1321, 742.5, 250, 906, 646),
        (1440, 760, .ouvindo, 1262.2, 596.2, 390, 729.5999999999999, 636),
        (1440, 760, .pensando, 1266.4, 600.4, 380, 737.2, 636),
        (1440, 760, .trabalhando, 1300, 574, 300, 798, 636),
        (1440, 760, .concluido, 1258, 592, 400, 722, 636),
        (1440, 760, .travou, 1258, 592, 400, 722, 636),
        (900, 720, .esperando, 781, 702.5, 250, 366, 606),
        (900, 720, .ouvindo, 722.2, 556.2, 390, 189.60000000000002, 596),
        (900, 720, .pensando, 726.4, 560.4, 380, 197.19999999999993, 596),
        (900, 720, .trabalhando, 760, 534, 300, 258, 596),
        (900, 720, .concluido, 718, 552, 400, 182, 596),
        (900, 720, .travou, 718, 552, 400, 182, 596),
    ]

private typealias LinhaDoPedido = (
    CGFloat, CGFloat, CGFloat, CGFloat, FormatoDaEtiqueta, CGFloat, CGFloat, CGFloat, CGFloat,
    CGFloat, CGFloat, CGFloat
)

/// Largura e altura do monitor, x e largura do que vai ser enviado, formato, centro do rosto (x e
/// y), tamanho do rosto, e x, y, largura e altura da etiqueta. O que vai ser enviado começa em
/// y 140 e tem metade da altura do monitor.
private let noPedido: [LinhaDoPedido] = [
    (1440, 900, 634, 749, .inteira, 228, 242, 560, 28, 582, 400, 300),
    (1440, 900, 518, 864, .inteira, 228, 242, 560, 28, 582, 400, 300),
    (1440, 900, 58, 749, .inteira, 1212, 242, 560, 1012, 582, 400, 300),
    (1440, 900, 58, 864, .inteira, 1212, 242, 560, 1012, 582, 400, 300),
    (1280, 800, 563, 666, .inteira, 228, 242, 560, 28, 482, 400, 300),
    (1280, 800, 461, 768, .inteira, 228, 242, 560, 28, 482, 400, 300),
    (1280, 800, 51, 666, .inteira, 1052, 242, 560, 852, 482, 400, 300),
    (1280, 800, 51, 768, .inteira, 1052, 242, 560, 852, 482, 400, 300),
    (1024, 768, 451, 532, .inteira, 228, 242, 560, 28, 450, 400, 300),
    (1024, 768, 369, 614, .justa, 190, 242, 560, 28, 513.5802469135803, 324, 236.41975308641975),
    (1024, 768, 41, 532, .inteira, 796, 242, 560, 596, 450, 400, 300),
    (1024, 768, 41, 614, .justa, 834, 242, 560, 672, 513.5802469135803, 324, 236.41975308641975),
    (1440, 760, 634, 749, .inteira, 228, 242, 560, 28, 442, 400, 300),
    (1440, 760, 518, 864, .inteira, 228, 242, 560, 28, 442, 400, 300),
    (1440, 760, 58, 749, .inteira, 1212, 242, 560, 1012, 442, 400, 300),
    (1440, 760, 58, 864, .inteira, 1212, 242, 560, 1012, 442, 400, 300),
    (
        900, 720, 396, 468, .inteira, 203.5, 240.39458689458692, 555.4131054131055, 28,
        385.2478632478633, 351, 316.7521367521367
    ),
    (
        900, 720, 36, 468, .inteira, 696.5, 240.39458689458692, 555.4131054131055, 521,
        385.2478632478633, 351, 316.7521367521367
    ),
]

/// Como a tabela de cima, com o que vai ser enviado de y 400 a 650, abaixo da cabeça. Com ele
/// mais alto, a cabeça do protótipo entrava 21 pt no recorte: esses dois casos estão no teste da
/// cabeça larga, com os números corrigidos.
private let noPedidoBaixo: [LinhaDoPedido] = [
    (900, 720, 324, 540, .compacta, 172, 242, 560, 28, 512, 279, 190),
    (900, 720, 36, 540, .compacta, 728, 242, 560, 593, 512, 279, 190),
]

/// Como a primeira tabela, com a etiqueta alta e 300 pt de altura no que vai ser enviado.
private let noPedidoAlto: [LinhaDoPedido] = [
    (1440, 760, 634, 749, .justa, 228, 242, 560, 28, 442, 400, 300),
    (1280, 640, 563, 666, .justa, 228, 203.5, 450, 28, 322, 400, 300),
    (1280, 560, 563, 666, .justa, 228, 156.83333333333331, 316.6666666666667, 28, 242, 400, 300),
]

/// Num monitor de 1440 por 900: x, y, largura e altura do alvo do passo e canto da etiqueta.
private let comAlvo: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
    (200, 200, 300, 80, 798, 776),
    (850, 800, 200, 40, 1026, 509),
    (900, 480, 400, 360, 798, 372),
    (700, 60, 700, 800, 798, 776),
    (600, 790, 188, 40, 798, 776),
    (600, 790, 188.5, 40, 1026, 509),
    (850, 640, 200, 126, 798, 776),
    (850, 640, 200, 126.5, 1026, 509),
    (1250, 700, 100, 40, 798, 776),
    (1208, 790, 100, 40, 798, 776),
    (1207.5, 790, 100, 40, 1026, 509),
    (850, 882, 200, 10, 798, 776),
    (850, 881.5, 200, 10, 1026, 509),
    (900, 144, 400, 700, 798, 36),
    (900, 143.5, 400, 700, 798, 776),
]

/// Num monitor de 1440 por 900, com o Dock de y 830 a 892: expressão, x e largura do Dock e canto
/// da etiqueta.
private let comDock: [(Expressao, CGFloat, CGFloat, CGFloat, CGFloat)] = [
    (.esperando, 420, 600, 906, 726),
    (.esperando, 420, 470, 906, 786),
    (.esperando, 420, 478, 906, 786),
    (.esperando, 420, 478.5, 906, 726),
    (.ouvindo, 420, 470, 729.5999999999999, 726),
    (.ouvindo, 1138, 200, 729.5999999999999, 776),
    (.ouvindo, 1137.5, 200, 729.5999999999999, 726),
    (.trabalhando, 420, 600, 798, 726),
    (.esperando, 1244, 100, 906, 786),
    (.esperando, 1243.5, 100, 906, 726),
]

@Suite("Lugar no canto")
struct LugarNoCantoTests {
    @Test("Em cada tamanho de monitor, os números são os do protótipo")
    func numerosDoPrototipo() {
        #expect(noCanto.count == 30)
        for (largura, altura, expressao, x, y, tamanho, esquerda, cima) in noCanto {
            let lugar = Lugar(expressao, em: area(largura, altura), altura: comum)
            let nota = "\(expressao) em \(largura) por \(altura): \(lugar)"
            #expect(perto(lugar.rosto.x, x) && perto(lugar.rosto.y, y), "\(nota)")
            #expect(perto(lugar.tamanho, tamanho), "\(nota)")
            let etiqueta = CGRect(
                x: esquerda, y: cima, width: expressao == .esperando ? 330 : 400, height: 96)
            #expect(perto(lugar.etiqueta, etiqueta), "\(nota)")
            #expect(
                lugar.formato == .inteira && lugar.recorte == nil && lugar.dedo == nil, "\(nota)")
            #expect(!lugar.envioCoberto, "\(nota)")
        }
    }

    @Test(
        "A expressão sem tamanho próprio fica no lugar da que ela acompanha",
        arguments: [
            (Expressao.conferindoNaTela, Expressao.pensando), (.semConfirmacao, .travou),
            (.recusa, .concluido), (.parei, .concluido), (.surfe, .trabalhando),
            (.pedindoConfirmacao, .concluido),
        ])
    func mesmaFamilia(expressao: Expressao, acompanha: Expressao) {
        let alvo = CGRect(x: 850, y: 800, width: 200, height: 40)
        for (largura, altura) in telas {
            let a = area(largura, altura)
            #expect(
                Lugar(expressao, em: a, alvo: alvo, altura: comum)
                    == Lugar(acompanha, em: a, alvo: alvo, altura: comum))
        }
    }

    @Test(
        "Na espera, o alto da cabeça aparece no canto de baixo, e a etiqueta fica ao lado"
    )
    func naEspera() {
        for (largura, altura) in telas {
            let a = area(largura, altura)
            let lugar = Lugar(.esperando, em: a, altura: comum)
            // O centro fica quase na borda de baixo, que corta a cabeça.
            #expect(perto(a.maxY - lugar.rosto.y, 0.07 * lugar.tamanho))
            #expect(lugar.cabeca.minY < a.maxY && lugar.cabeca.maxY > a.maxY)
            #expect(lugar.cabeca.minX > a.midX && lugar.cabeca.maxX <= a.maxX)
            #expect(lugar.etiqueta.maxX <= lugar.cabeca.minX && dentro(lugar.etiqueta, a))
        }
    }

    @Test("A caixa da cabeça ocupa o meio do quadrado do rosto")
    func caixaDaCabeca() {
        let lugar = Lugar(.ouvindo, em: area(1440, 900), altura: comum)
        // Centro em 1262,2 e 736,2, com 390 de tamanho.
        #expect(perto(lugar.cabeca, CGRect(x: 1145.2, y: 599.7, width: 234, height: 234)))
    }

    @Test("Trabalhando, a etiqueta sai de cima do alvo do passo")
    func alvoDoPasso() {
        let a = area(1440, 900)
        #expect(comAlvo.count == 15)
        for (x, y, largura, altura, esquerda, cima) in comAlvo {
            let alvo = CGRect(x: x, y: y, width: largura, height: altura)
            let lugar = Lugar(.trabalhando, em: a, alvo: alvo, altura: comum)
            #expect(
                perto(lugar.etiqueta, CGRect(x: esquerda, y: cima, width: 400, height: 96)),
                "\(alvo): \(lugar.etiqueta)")
            // O rosto não sai do lugar.
            #expect(perto(lugar.rosto.x, 1300) && perto(lugar.rosto.y, 714))
            #expect(dentro(lugar.etiqueta, a))
        }
    }

    @Test("Com lugar para fugir, a etiqueta fica a mais de 10 pt do alvo")
    func longeDoAlvo() {
        let a = area(1440, 900)
        // Embaixo da etiqueta, embaixo dela e da cabeça, e só encostando nos 10 pt de folga.
        let alvos = [
            CGRect(x: 850, y: 800, width: 200, height: 40),
            CGRect(x: 900, y: 480, width: 400, height: 360),
            CGRect(x: 600, y: 790, width: 188.5, height: 40),
        ]
        for alvo in alvos {
            let lugar = Lugar(.trabalhando, em: a, alvo: alvo, altura: comum)
            #expect(!cruza(lugar.etiqueta, folga(alvo, 10)), "\(alvo): \(lugar.etiqueta)")
        }
        // Um alvo que toma a tela quase toda não deixa lugar: a etiqueta fica no canto.
        let cheio = CGRect(x: 700, y: 60, width: 700, height: 800)
        let lugar = Lugar(.trabalhando, em: a, alvo: cheio, altura: comum)
        #expect(lugar.etiqueta == Lugar(.trabalhando, em: a, altura: comum).etiqueta)
    }

    @Test("A etiqueta só sobe se couber abaixo da barra de menus, com 6 pt de folga")
    func tetoDaEtiqueta() {
        let a = area(1440, 900)
        let alvo = CGRect(x: 810, y: 700, width: 100, height: 100)
        // Com 569 pt de altura, a etiqueta em cima da cabeça começa em y 36, o limite.
        let cabe = Lugar(.trabalhando, em: a, alvo: alvo) { _, _ in 569 }
        #expect(perto(cabe.etiqueta, CGRect(x: 1026, y: 36, width: 400, height: 569)))
        // Meio ponto a mais e ela não cabe lá: vai para cima do alvo.
        let naoCabe = Lugar(.trabalhando, em: a, alvo: alvo) { _, _ in 569.5 }
        #expect(perto(naoCabe.etiqueta, CGRect(x: 798, y: 118.5, width: 400, height: 569.5)))
    }

    @Test("Fora do trabalho, o alvo, o envio e o botão não mudam nada")
    func soNoEstadoCerto() {
        let a = area(1440, 900)
        let alvo = CGRect(x: 850, y: 800, width: 200, height: 40)
        let envio = CGRect(x: 634, y: 140, width: 749, height: 450)
        let botao = CGRect(x: 1280, y: 540, width: 90, height: 32)
        let outras: [Expressao] = [.trabalhando, .surfe, .pedindoConfirmacao]
        for expressao in Expressao.allCases where !outras.contains(expressao) {
            let lugar = Lugar(
                expressao, em: a, alvo: alvo, envio: envio, botao: botao, altura: comum)
            #expect(lugar == Lugar(expressao, em: a, altura: comum), "\(expressao)")
        }
        // Trabalhando, o envio e o botão também não entram.
        let trabalhando = Lugar(.trabalhando, em: a, envio: envio, botao: botao, altura: comum)
        #expect(trabalhando == Lugar(.trabalhando, em: a, altura: comum))
    }

    @Test("A etiqueta fica acima do Dock quando os dois dividem a mesma faixa")
    func acimaDoDock() {
        let a = area(1440, 900)
        #expect(comDock.count == 10)
        for (expressao, x, largura, esquerda, cima) in comDock {
            let doca = CGRect(x: x, y: 830, width: largura, height: 62)
            let lugar = Lugar(expressao, em: a, doca: doca, altura: comum)
            #expect(perto(lugar.etiqueta.minX, esquerda), "\(expressao), \(doca)")
            #expect(perto(lugar.etiqueta.minY, cima), "\(expressao), \(doca): \(lugar.etiqueta)")
            // O rosto fica onde estava.
            #expect(lugar.rosto == Lugar(expressao, em: a, altura: comum).rosto)
        }
    }

    @Test("Numa área menor do que um monitor, o rosto encolhe para a cabeça caber")
    func areaPequena() {
        // A altura manda em 320 por 240, e a largura, em 200 por 600.
        let baixa = CGRect(x: 0, y: 0, width: 320, height: 240)
        #expect(perto(Lugar(.ouvindo, em: baixa, altura: comum).tamanho, 240 / 0.77))
        #expect(perto(Lugar(.trabalhando, em: baixa, altura: comum).tamanho, 240 / 0.97))
        #expect(Lugar(.esperando, em: baixa, altura: comum).tamanho == 250)
        let estreita = CGRect(x: 0, y: 0, width: 200, height: 600)
        #expect(perto(Lugar(.ouvindo, em: estreita, altura: comum).tamanho, 182 / 0.72))
        #expect(perto(Lugar(.travou, em: estreita, altura: comum).tamanho, 182 / 0.72))
        #expect(Lugar(.esperando, em: estreita, altura: comum).tamanho == 250)
        // A etiqueta para a 6 pt da borda da esquerda.
        let deslocada = CGRect(x: 40, y: 60, width: 320, height: 240)
        #expect(Lugar(.ouvindo, em: deslocada, altura: comum).etiqueta.minX == 46)
        for (largura, altura) in [(600, 400), (320, 240), (200, 150), (200, 600)]
            as [(CGFloat, CGFloat)]
        {
            let a = CGRect(x: 40, y: 60, width: largura, height: altura)
            for expressao in Expressao.allCases {
                let lugar = Lugar(expressao, em: a, altura: comum)
                let nota = "\(expressao) em \(a): \(lugar)"
                #expect(lugar.tamanho > 0, "\(nota)")
                #expect(lugar.cabeca.minX >= a.minX && lugar.cabeca.maxX <= a.maxX, "\(nota)")
                #expect(lugar.cabeca.minY >= a.minY - 1e-9, "\(nota)")
                #expect(dentro(lugar.etiqueta, a), "\(nota)")
            }
        }
    }

    @Test("A etiqueta mais alta do que o espaço para de crescer e não sai do monitor")
    func etiquetaAlta() {
        let a = area(1440, 900)
        let lugar = Lugar(.ouvindo, em: a) { _, _ in 2000 }
        #expect(perto(lugar.etiqueta, CGRect(x: 729.6, y: 36, width: 400, height: 836)))
        let doca = CGRect(x: 420, y: 830, width: 600, height: 62)
        let comDock = Lugar(.ouvindo, em: a, doca: doca) { _, _ in 2000 }
        #expect(comDock.etiqueta.minY == 36 && comDock.etiqueta.maxY == 822)
    }

    @Test("Uma área vazia ou minúscula não quebra a conta")
    func areaVazia() {
        let areas = [
            CGRect.zero, CGRect(x: 0, y: 0, width: 10, height: 10),
            CGRect(x: 0, y: 0, width: 10, height: 300), CGRect(x: 5, y: 5, width: 60, height: 300),
            CGRect(x: 0, y: 0, width: 300, height: 20),
        ]
        let envios = [
            CGRect(x: 2, y: 2, width: 3, height: 3), CGRect(x: 7, y: 2, width: 2, height: 3),
        ]
        let botoes: [CGRect?] = [nil, CGRect(x: 1, y: 1, width: 2, height: 2)]
        for a in areas {
            for expressao in Expressao.allCases {
                for envio in envios {
                    for botao in botoes {
                        let lugar = Lugar(
                            expressao, em: a, doca: botao, alvo: envio, envio: envio, botao: botao,
                            altura: doPedido)
                        let nota = "\(expressao) em \(a), envio \(envio): \(lugar)"
                        let numeros = [
                            lugar.rosto.x, lugar.rosto.y, lugar.tamanho, lugar.etiqueta.origin.x,
                            lugar.etiqueta.origin.y, lugar.etiqueta.size.width,
                            lugar.etiqueta.size.height,
                        ]
                        let finitos = numeros.allSatisfy(\.isFinite)
                        #expect(finitos, "\(nota)")
                        #expect(lugar.tamanho >= 0, "\(nota)")
                        // Sem passar por `width` e `height`, que escondem um tamanho negativo.
                        let tamanho = lugar.etiqueta.size
                        #expect(tamanho.width >= 0 && tamanho.height >= 0, "\(nota)")
                    }
                }
            }
        }
    }

    @Test("A largura pedida a quem desenha é a que a etiqueta usa")
    func larguraPedida() {
        var pedidos: [CGFloat] = []
        let medir: Lugar.Altura = { formato, largura in
            #expect(formato == .inteira)
            pedidos.append(largura)
            return 96
        }
        _ = Lugar(.esperando, em: area(1440, 900), altura: medir)
        _ = Lugar(.ouvindo, em: area(1440, 900), altura: medir)
        // Num monitor estreito, a etiqueta deixa 16 pt de cada lado.
        let estreita = Lugar(
            .ouvindo, em: CGRect(x: 0, y: 0, width: 300, height: 600), altura: medir)
        _ = Lugar(.esperando, em: CGRect(x: 0, y: 0, width: 300, height: 600), altura: medir)
        #expect(pedidos == [330, 400, 268, 268])
        #expect(estreita.etiqueta.width == 268)
    }
}

@Suite("Lugar no pedido de confirmação")
struct LugarNoPedidoTests {
    private func confere(
        _ linhas: [LinhaDoPedido], envioY: CGFloat = 140, alturaDoEnvio: (CGFloat) -> CGFloat,
        _ altura: Lugar.Altura
    ) {
        for (
            largura, alto, envioX, envioLargura, formato, x, y, tamanho, esquerda, cima, larga, alta
        ) in linhas {
            let a = area(largura, alto)
            let envio = CGRect(
                x: envioX, y: envioY, width: envioLargura, height: alturaDoEnvio(alto))
            let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: altura)
            let nota = "\(largura) por \(alto), envio em \(envioX): \(lugar)"
            #expect(lugar.formato == formato, "\(nota)")
            #expect(perto(lugar.rosto.x, x) && perto(lugar.rosto.y, y), "\(nota)")
            #expect(perto(lugar.tamanho, tamanho), "\(nota)")
            #expect(
                perto(lugar.etiqueta, CGRect(x: esquerda, y: cima, width: larga, height: alta)),
                "\(nota)")
            // O recorte envolve o que vai ser enviado, com 5 pt de folga.
            #expect(
                lugar.recorte == folga(envio, 5) && !lugar.envioCoberto && lugar.dedo == nil,
                "\(nota)")
            // Ela e a etiqueta ficam do lado oposto, fora do recorte.
            #expect((lugar.etiqueta.midX < a.midX) == (envio.midX > a.midX), "\(nota)")
            #expect(
                !cruza(lugar.etiqueta, folga(envio, 5)) && !cruza(lugar.cabeca, folga(envio, 5)),
                "\(nota)")
            #expect(
                dentro(lugar.etiqueta, a) && lugar.cabeca.maxY <= lugar.etiqueta.minY, "\(nota)")
        }
    }

    @Test("Em cada tamanho de monitor, os números são os do protótipo")
    func numerosDoPrototipo() {
        #expect(noPedido.count == 18 && noPedidoBaixo.count == 2)
        #expect(Set((noPedido + noPedidoBaixo).map(\.4)) == Set(FormatoDaEtiqueta.allCases))
        confere(noPedido, alturaDoEnvio: { ($0 * 0.5).rounded() }, doPedido)
        confere(noPedidoBaixo, envioY: 400, alturaDoEnvio: { _ in 250 }, doPedido)
    }

    @Test("Com pouca altura, a etiqueta deixa de repetir o envio e depois o rosto encolhe")
    func poucaAltura() {
        #expect(noPedidoAlto.count == 3)
        confere(noPedidoAlto, alturaDoEnvio: { _ in 300 }, alta)
        // Sem a troca, o rosto teria 366,7 pt em 1440 por 760. Com lugar para um rosto de 400 pt,
        // a etiqueta fica inteira.
        let limite = Lugar(
            .pedindoConfirmacao, em: area(1440, 760),
            envio: CGRect(x: 634, y: 140, width: 749, height: 300)
        ) { formato, _ in formato == .inteira ? 450 : 300 }
        #expect(limite.formato == .inteira && perto(limite.tamanho, 400))
        let abaixo = Lugar(
            .pedindoConfirmacao, em: area(1440, 760),
            envio: CGRect(x: 634, y: 140, width: 749, height: 300)
        ) { formato, _ in formato == .inteira ? 450.5 : 300 }
        #expect(abaixo.formato == .justa && abaixo.tamanho == 560)
    }

    @Test("O formato e a largura pedidos a quem desenha são os que a etiqueta usa")
    func larguraPedida() {
        var pedidos: [String] = []
        let medir: Lugar.Altura = { formato, largura in
            pedidos.append("\(formato) \(largura)")
            return 200
        }
        // 324 pt livres: justa. 279: compacta. 340: inteira. 339: justa. 289: compacta. 290: justa.
        for (envioX, esperado) in [
            (369, ["justa 324.0"]), (324, ["compacta 279.0"]), (385, ["inteira 340.0"]),
            (384, ["justa 339.0"]), (334, ["compacta 289.0"]), (335, ["justa 290.0"]),
        ] as [(CGFloat, [String])] {
            pedidos = []
            let envio = CGRect(x: envioX, y: 140, width: 600, height: 300)
            let lugar = Lugar(.pedindoConfirmacao, em: area(1024, 768), envio: envio, altura: medir)
            #expect(pedidos == esperado, "envio em \(envioX)")
            #expect(
                "\(lugar.formato) \(lugar.etiqueta.width)" == esperado.last, "envio em \(envioX)")
        }
        // A largura livre com fração é arredondada para baixo.
        pedidos = []
        _ = Lugar(
            .pedindoConfirmacao, em: area(1024, 768),
            envio: CGRect(x: 369.9, y: 140, width: 600, height: 300), altura: medir)
        #expect(pedidos == ["justa 324.0"])
        // A inteira é medida primeiro. Como o rosto ficaria pequeno, entra a justa.
        pedidos = []
        _ = Lugar(
            .pedindoConfirmacao, em: area(1440, 760),
            envio: CGRect(x: 634, y: 140, width: 749, height: 300)
        ) { formato, largura in
            pedidos.append("\(formato) \(largura)")
            return alta(formato, largura)
        }
        #expect(pedidos == ["inteira 400.0", "justa 400.0"])
    }

    @Test("A cabeça larga encolhe para não entrar no recorte")
    func cabecaForaDoRecorte() throws {
        let a = area(1440, 900)
        // Sobram 255 pt à esquerda. A cabeça de 560 iria de 4 a 340 e entraria no recorte, que
        // começa em 295. Ela encolhe para caber de 4 a 283.
        let direita = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 300, y: 140, width: 1100, height: 500),
            altura: doPedido)
        #expect(
            direita.etiqueta == CGRect(x: 28, y: 692, width: 255, height: 190)
                && direita.formato == .compacta)
        #expect(
            perto(direita.tamanho, 465) && perto(direita.rosto.x, 143.5)
                && perto(direita.rosto.y, 208.75))
        #expect(perto(direita.cabeca.minX, 4) && perto(direita.cabeca.maxX, 283))
        // O mesmo do outro lado.
        let esquerda = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 40, y: 140, width: 1100, height: 500),
            altura: doPedido)
        #expect(esquerda.etiqueta == CGRect(x: 1157, y: 692, width: 255, height: 190))
        #expect(
            perto(esquerda.tamanho, 465) && perto(esquerda.rosto.x, 1296.5)
                && perto(esquerda.rosto.y, 208.75))
        #expect(perto(esquerda.cabeca.minX, 1157) && perto(esquerda.cabeca.maxX, 1436))
        // Em 900 por 720, o protótipo deixava a cabeça entrar 21 pt no recorte (centro em x 172
        // e 728, com 560 de tamanho). Aqui ela encolhe para 505.
        let pequena = area(900, 720)
        let aEsquerda = Lugar(
            .pedindoConfirmacao, em: pequena,
            envio: CGRect(x: 324, y: 140, width: 540, height: 360), altura: doPedido)
        #expect(aEsquerda.etiqueta == CGRect(x: 28, y: 512, width: 279, height: 190))
        #expect(
            perto(aEsquerda.tamanho, 505) && perto(aEsquerda.rosto.x, 155.5)
                && perto(aEsquerda.rosto.y, 222.75))
        let aDireita = Lugar(
            .pedindoConfirmacao, em: pequena, envio: CGRect(x: 36, y: 140, width: 540, height: 360),
            altura: doPedido)
        #expect(aDireita.etiqueta == CGRect(x: 593, y: 512, width: 279, height: 190))
        #expect(
            perto(aDireita.tamanho, 505) && perto(aDireita.rosto.x, 744.5)
                && perto(aDireita.rosto.y, 222.75))
        for lugar in [direita, esquerda, aEsquerda, aDireita] {
            let recorte = try #require(lugar.recorte)
            #expect(!lugar.envioCoberto && !cruza(lugar.cabeca, recorte))
            #expect(!cruza(lugar.etiqueta, recorte))
        }
        // Com o recorte todo abaixo da cabeça, ela fica com o tamanho do protótipo. A cabeça de
        // 560 vai até y 382.
        let abaixo = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 300, y: 387, width: 1100, height: 300),
            altura: doPedido)
        #expect(abaixo.tamanho == 560 && perto(abaixo.rosto.x, 172) && perto(abaixo.rosto.y, 242))
        let encostando = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 300, y: 386.5, width: 1100, height: 300),
            altura: doPedido)
        #expect(perto(encostando.tamanho, 465))
    }

    @Test("O botão fora do que vai ser enviado também fica livre, e o dedo encosta no meio dele")
    func botaoDeFora() {
        let a = area(1440, 900)
        let envio = CGRect(x: 700, y: 200, width: 600, height: 400)
        let botao = CGRect(x: 300, y: 150, width: 90, height: 30)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
        // Sem o botão, sobrariam 655 pt à esquerda. Com ele, 255.
        #expect(
            lugar.etiqueta == CGRect(x: 28, y: 692, width: 255, height: 190)
                && lugar.formato == .compacta)
        #expect(perto(lugar.tamanho, 465) && perto(lugar.rosto.x, 143.5))
        #expect(!cruza(lugar.etiqueta, folga(botao, 5)) && !cruza(lugar.cabeca, folga(botao, 5)))
        #expect(lugar.recorte == folga(envio, 5) && !lugar.envioCoberto)
        #expect(lugar.dedo == CGPoint(x: 345, y: 165))
        // O botão à direita do envio muda o lado dela. Só com o envio, de 300 a 760, ela iria
        // para a direita.
        let central = CGRect(x: 300, y: 200, width: 460, height: 400)
        #expect(
            Lugar(.pedindoConfirmacao, em: a, envio: central, altura: doPedido).etiqueta.minX
                == 1012)
        let aDireita = CGRect(x: 1250, y: 150, width: 90, height: 30)
        let comBotao = Lugar(
            .pedindoConfirmacao, em: a, envio: central, botao: aDireita, altura: doPedido)
        #expect(comBotao.etiqueta == CGRect(x: 28, y: 692, width: 255, height: 190))
        // Fora do pedido não há dedo, e no pedido sem botão também não.
        #expect(Lugar(.trabalhando, em: a, botao: botao, altura: comum).dedo == nil)
        #expect(Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido).dedo == nil)
        // No pedido só com o botão, ela foge dele do mesmo jeito, sem recorte.
        let semEnvio = Lugar(.pedindoConfirmacao, em: a, botao: botao, altura: comum)
        #expect(semEnvio.etiqueta == CGRect(x: 1012, y: 786, width: 400, height: 96))
        #expect(semEnvio.tamanho == 560 && perto(semEnvio.rosto.x, 1212))
        #expect(semEnvio.dedo == CGPoint(x: 345, y: 165) && semEnvio.recorte == nil)
        #expect(!semEnvio.envioCoberto && semEnvio.formato == .inteira)
        // Sem envio e sem botão, o pedido fica no canto, como o Concluído.
        #expect(
            Lugar(.pedindoConfirmacao, em: a, altura: comum)
                == Lugar(.concluido, em: a, altura: comum))
    }

    @Test("Sem lugar ao lado, ela cobre parte do envio, a etiqueta vai inteira e o recorte encolhe")
    func semLugarAoLado() throws {
        let a = area(1440, 900)
        let envio = CGRect(x: 40, y: 160, width: 1360, height: 600)
        // Sem botão, ela vai para a direita. A etiqueta ocupa de 1012 a 1412.
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
        #expect(lugar.envioCoberto && lugar.formato == .inteira)
        #expect(lugar.etiqueta == CGRect(x: 1012, y: 582, width: 400, height: 300))
        #expect(lugar.tamanho == 560 && perto(lugar.rosto.x, 1212) && perto(lugar.rosto.y, 242))
        #expect(lugar.recorte == CGRect(x: 35, y: 155, width: 965, height: 610))
        // Com o botão à direita, ela vai para a esquerda, e o recorte começa depois dela.
        let botaoADireita = CGRect(x: 1280, y: 700, width: 100, height: 36)
        let fugindo = Lugar(
            .pedindoConfirmacao, em: a, envio: envio, botao: botaoADireita, altura: doPedido)
        #expect(fugindo.envioCoberto && fugindo.formato == .inteira)
        #expect(fugindo.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        #expect(fugindo.recorte == CGRect(x: 440, y: 155, width: 965, height: 610))
        #expect(fugindo.dedo == CGPoint(x: 1330, y: 718))
        // Com o botão à esquerda, ela fica à direita.
        let botaoAEsquerda = CGRect(x: 60, y: 100, width: 90, height: 32)
        let aDireita = Lugar(
            .pedindoConfirmacao, em: a, envio: envio, botao: botaoAEsquerda, altura: doPedido)
        #expect(
            aDireita.etiqueta.minX == 1012
                && aDireita.recorte == CGRect(x: 35, y: 155, width: 965, height: 610))
        for (coberto, botao) in [(fugindo, botaoADireita), (aDireita, botaoAEsquerda)] {
            #expect(
                !cruza(coberto.etiqueta, folga(botao, 5)) && !cruza(coberto.cabeca, folga(botao, 5))
            )
            let recorte = try #require(coberto.recorte)
            #expect(!cruza(coberto.etiqueta, recorte) && !cruza(coberto.cabeca, recorte))
        }
    }

    @Test("Perto do botão, a etiqueta inteira estreita e a cabeça encolhe para não cobri-lo")
    func botaoPertoNoEnvioLargo() {
        let a = area(900, 720)
        let envio = CGRect(x: 20, y: 150, width: 860, height: 500)
        // O botão com folga vai de 325 a 595, mais para a direita: sobram 285 pt à esquerda dele.
        let botao = CGRect(x: 330, y: 60, width: 260, height: 36)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: comum)
        #expect(lugar.envioCoberto && lugar.formato == .inteira)
        #expect(lugar.etiqueta == CGRect(x: 28, y: 606, width: 285, height: 96))
        // A cabeça de 560 iria até 338. Ela cabe de 4 a 313.
        #expect(perto(lugar.tamanho, 515) && perto(lugar.cabeca.maxX, 313))
        #expect(!cruza(lugar.etiqueta, folga(botao, 5)) && !cruza(lugar.cabeca, folga(botao, 5)))
        #expect(lugar.recorte == CGRect(x: 325, y: 145, width: 560, height: 510))
    }

    @Test("Um botão largo demais para ela desviar fica coberto em parte, e o resultado avisa")
    func botaoLargoDemais() {
        let a = area(900, 720)
        let envio = CGRect(x: 20, y: 150, width: 860, height: 500)
        // De 255 a 630,5 com a folga: sobram 229,5 pt do lado mais folgado, e a etiqueta pede 230.
        let botao = CGRect(x: 260, y: 600, width: 365.5, height: 36)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
        // Ela fica onde ficaria sem o botão, e a etiqueta, de 472 a 872, cobre a ponta dele.
        var semBotao = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
        #expect(!semBotao.botaoCoberto)
        (semBotao.dedo, semBotao.botaoCoberto) = (CGPoint(x: 442.75, y: 618), true)
        #expect(lugar == semBotao && cruza(lugar.etiqueta, folga(botao, 5)))
        // Com meio ponto a menos no botão, sobram 230 pt à direita e ela desvia dele.
        let menor = CGRect(x: 260, y: 600, width: 365, height: 36)
        let fugindo = Lugar(
            .pedindoConfirmacao, em: a, envio: envio, botao: menor, altura: doPedido)
        #expect(fugindo.etiqueta.width == 230 && !cruza(fugindo.etiqueta, folga(menor, 5)))
        #expect(!fugindo.botaoCoberto && !cruza(fugindo.cabeca, folga(menor, 5)))
    }

    @Test("Sem lugar ao lado, mas sem cobrir nada, o recorte fica inteiro")
    func faixaNoMeio() {
        let a = area(1440, 900)
        // A cabeça vai de y 46 a 382, e a etiqueta, de 582 a 882. O envio fica entre as duas.
        let envio = CGRect(x: 40, y: 420, width: 1360, height: 120)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
        #expect(
            !lugar.envioCoberto && lugar.recorte == folga(envio, 5) && lugar.formato == .inteira)
        // Com o envio encostando na etiqueta por baixo, nada muda. Entrando nela, cobre.
        let encosta = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 40, y: 420, width: 1360, height: 157),
            altura: doPedido)
        #expect(!encosta.envioCoberto)
        let entra = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 40, y: 420, width: 1360, height: 157.5),
            altura: doPedido)
        #expect(
            entra.envioCoberto && entra.recorte == CGRect(x: 35, y: 415, width: 965, height: 167.5))
        // Só a cabeça em cima do envio também cobre.
        let noAlto = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 40, y: 60, width: 1360, height: 100),
            altura: doPedido)
        #expect(
            noAlto.envioCoberto && noAlto.recorte == CGRect(x: 35, y: 55, width: 965, height: 110))
    }

    @Test("Quando ela cobre o envio inteiro, não sobra recorte")
    func semRecorte() {
        let a = area(500, 400)
        let lugar = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 100, y: 100, width: 320, height: 250),
            altura: doPedido)
        #expect(lugar.envioCoberto && lugar.recorte == nil && lugar.formato == .inteira)
        // A etiqueta para de crescer em 240 pt, e sobra o menor rosto em cima dela.
        #expect(
            lugar.etiqueta == CGRect(x: 28, y: 142, width: 400, height: 240) && lugar.tamanho == 150
        )
        // Com o envio 60 pt mais largo, sobra uma tira de 45 pt.
        let tira = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 100, y: 100, width: 380, height: 250),
            altura: doPedido)
        #expect(tira.recorte == CGRect(x: 440, y: 95, width: 45, height: 260))
        // O recorte acaba onde começaria o que fica à vista, em x 440: não sobra nada. Com meio
        // ponto a mais, sobra meio ponto.
        let nada = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 100, y: 100, width: 335, height: 250),
            altura: doPedido)
        #expect(nada.envioCoberto && nada.recorte == nil)
        let quase = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 100, y: 100, width: 335.5, height: 250),
            altura: doPedido)
        #expect(quase.recorte == CGRect(x: 440, y: 95, width: 0.5, height: 260))
    }

    @Test("Com 230 pt livres ao lado, a etiqueta cabe. Com menos, ela cobre o envio")
    func menorFaixa() {
        let a = area(1440, 900)
        let cabe = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 275, y: 400, width: 1100, height: 300),
            altura: doPedido)
        #expect(!cabe.envioCoberto && cabe.formato == .compacta)
        #expect(cabe.etiqueta == CGRect(x: 28, y: 692, width: 230, height: 190))
        #expect(cabe.tamanho == 560 && perto(cabe.rosto.x, 172))
        let naoCabe = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 274.5, y: 400, width: 1100, height: 300),
            altura: doPedido)
        #expect(naoCabe.envioCoberto && naoCabe.formato == .inteira)
        #expect(naoCabe.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        #expect(naoCabe.recorte == CGRect(x: 440, y: 395, width: 939.5, height: 310))
    }

    @Test("A cabeça mais larga do que a etiqueta também conta no corte do recorte")
    func cabecaNoCorte() {
        let a = area(1440, 900)
        let envio = CGRect(x: 40, y: 160, width: 1360, height: 600)
        // O botão largo, embaixo, deixa 255 pt para a etiqueta, de 28 a 283. A cabeça de 560 vai
        // de 4 a 340 e não chega perto do botão.
        let botao = CGRect(x: 300, y: 820, width: 900, height: 36)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
        let alta: CGFloat = 180 + 48000 / 255
        #expect(perto(lugar.etiqueta, CGRect(x: 28, y: 882 - alta, width: 255, height: alta)))
        #expect(lugar.tamanho == 560 && perto(lugar.rosto.x, 172) && lugar.formato == .inteira)
        #expect(
            lugar.envioCoberto && lugar.recorte == CGRect(x: 352, y: 155, width: 1053, height: 610))
        #expect(!cruza(lugar.etiqueta, folga(botao, 5)) && !cruza(lugar.cabeca, folga(botao, 5)))
    }

    @Test("Na faixa estreita, a etiqueta compacta não muda de formato com pouca altura")
    func compactaComPoucaAltura() {
        let lugar = Lugar(
            .pedindoConfirmacao, em: area(900, 560),
            envio: CGRect(x: 324, y: 400, width: 540, height: 120), altura: alta)
        #expect(lugar.formato == .compacta && perto(lugar.tamanho, 230 / 0.6))
        #expect(lugar.etiqueta == CGRect(x: 28, y: 282, width: 279, height: 260))
        #expect(perto(lugar.rosto.x, 167.5))
    }

    @Test("Numa área baixa demais, o rosto fica com o menor tamanho, sem sumir")
    func menorRosto() {
        let a = CGRect(x: 0, y: 0, width: 1440, height: 100)
        let envio = CGRect(x: 800, y: 20, width: 500, height: 60)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: comum)
        #expect(
            lugar.tamanho == 150 && lugar.etiqueta == CGRect(x: 28, y: 82, width: 400, height: 0))
    }

    @Test("A etiqueta mais alta do que o espaço para de crescer e deixa lugar para o menor rosto")
    func etiquetaAlta() {
        let a = area(1280, 560)
        let envio = CGRect(x: 563, y: 140, width: 666, height: 300)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio) { _, _ in 2000 }
        #expect(lugar.etiqueta == CGRect(x: 28, y: 142, width: 400, height: 400))
        #expect(lugar.tamanho == 150 && lugar.formato == .justa)
        #expect(perto(lugar.cabeca.maxY, lugar.etiqueta.minY - 6))
    }

    @Test("Numa grade de monitores e envios, o recorte fica livre e nada sai do monitor")
    func grade() {
        var cobertos = 0
        var livres = 0
        for (largura, alto) in telas + [(800, 600), (1920, 1080)] {
            let a = area(largura, alto)
            for fx in [0.03, 0.2, 0.45, 0.6] as [CGFloat] {
                for fw in [0.25, 0.5, 0.94] as [CGFloat] where fx + fw <= 0.98 {
                    for (fy, fh) in [(0.1, 0.25), (0.3, 0.5), (0.55, 0.4)] as [(CGFloat, CGFloat)] {
                        let envio = CGRect(
                            x: (largura * fx).rounded(), y: (alto * fy).rounded(),
                            width: (largura * fw).rounded(), height: (alto * fh).rounded())
                        let botoes: [CGRect?] = [
                            nil,
                            CGRect(x: envio.maxX - 100, y: envio.maxY - 44, width: 88, height: 32),
                            CGRect(x: envio.minX, y: envio.minY - 44, width: 88, height: 32),
                        ]
                        for botao in botoes {
                            let lugar = Lugar(
                                .pedindoConfirmacao, em: a, envio: envio, botao: botao,
                                altura: doPedido)
                            let onde = "\(largura) por \(alto), envio \(envio)"
                            let nota = "\(onde), botão \(String(describing: botao)): \(lugar)"
                            let recorte = folga(envio, 5)
                            let tudo = botao.map { recorte.union(folga($0, 5)) } ?? recorte
                            let semLugar = max(tudo.minX - a.minX, a.maxX - tudo.maxX) - 40 < 230
                            #expect(dentro(lugar.etiqueta, a), "\(nota)")
                            #expect(
                                lugar.cabeca.minX >= a.minX && lugar.cabeca.maxX <= a.maxX,
                                "\(nota)")
                            #expect(
                                lugar.cabeca.minY >= a.minY
                                    && lugar.cabeca.maxY <= lugar.etiqueta.minY, "\(nota)")
                            #expect((150...560).contains(lugar.tamanho), "\(nota)")
                            if let botao {
                                #expect(
                                    !cruza(lugar.etiqueta, folga(botao, 5))
                                        && !cruza(lugar.cabeca, folga(botao, 5)), "\(nota)")
                                #expect(
                                    lugar.dedo == CGPoint(x: botao.midX, y: botao.midY), "\(nota)")
                            }
                            #expect(!lugar.botaoCoberto, "\(nota)")
                            if lugar.envioCoberto {
                                cobertos += 1
                                // Só cobre quando não há lugar, e aí a etiqueta repete o envio.
                                #expect(semLugar && lugar.formato == .inteira, "\(nota)")
                                if let visivel = lugar.recorte {
                                    #expect(
                                        dentro(visivel, recorte) && visivel.width > 0, "\(nota)")
                                    #expect(
                                        visivel.minY == recorte.minY
                                            && visivel.height == recorte.height, "\(nota)")
                                }
                            } else {
                                livres += 1
                                #expect(lugar.recorte == recorte, "\(nota)")
                            }
                            if let visivel = lugar.recorte {
                                #expect(
                                    !cruza(lugar.etiqueta, visivel)
                                        && !cruza(lugar.cabeca, visivel), "\(nota)")
                            }
                        }
                    }
                }
            }
        }
        #expect(cobertos > 0 && livres > 0)
    }

    @Test("No pedido só com o botão, nem ela nem a etiqueta ficam em cima dele")
    func soComBotao() {
        for (largura, alto) in telas + [(800, 600), (1920, 1080)] {
            let a = area(largura, alto)
            for fx in [0.02, 0.3, 0.5, 0.7, 0.9] as [CGFloat] {
                for fy in [0.1, 0.5, 0.9] as [CGFloat] {
                    let botao = CGRect(x: largura * fx, y: alto * fy, width: 88, height: 32)
                    let lugar = Lugar(.pedindoConfirmacao, em: a, botao: botao, altura: doPedido)
                    let nota = "\(largura) por \(alto), botão \(botao): \(lugar)"
                    let livre = !cruza(lugar.etiqueta, folga(botao, 5))
                    #expect(livre && !cruza(lugar.cabeca, folga(botao, 5)), "\(nota)")
                    #expect(dentro(lugar.etiqueta, a) && lugar.recorte == nil, "\(nota)")
                    #expect(lugar.cabeca.minX >= a.minX && lugar.cabeca.maxX <= a.maxX, "\(nota)")
                    #expect(lugar.dedo == CGPoint(x: botao.midX, y: botao.midY), "\(nota)")
                    #expect(!lugar.botaoCoberto, "\(nota)")
                }
            }
        }
        // O formato segue a largura e a altura também no pedido só com o botão. Em 1440 por 560,
        // a etiqueta inteira deixaria um rosto de 316,7 pt, e ela vem justa, sem recorte. O que a
        // etiqueta mostra quando o recorte não traz o envio inteiro é assunto da #145.
        let botao = CGRect(x: 700, y: 300, width: 100, height: 36)
        let baixa = Lugar(.pedindoConfirmacao, em: area(1440, 560), botao: botao, altura: doPedido)
        #expect(baixa.formato == .justa && baixa.recorte == nil && perto(baixa.tamanho, 450))
        let alta = Lugar(.pedindoConfirmacao, em: area(1440, 900), botao: botao, altura: doPedido)
        #expect(alta.formato == .inteira && alta.recorte == nil && alta.tamanho == 560)
    }

    @Test("Numa grade de monitores e alvos, fora do pedido, nada sai do monitor")
    func gradeNoCanto() {
        for (largura, alto) in telas + [(800, 600), (1920, 1080)] {
            let a = area(largura, alto)
            let doca = CGRect(x: largura * 0.2, y: alto - 70, width: largura * 0.6, height: 62)
            for expressao in Expressao.allCases {
                for fx in [0.0, 0.3, 0.6, 0.85] as [CGFloat] {
                    for fy in [0.05, 0.4, 0.8] as [CGFloat] {
                        let alvo = CGRect(
                            x: largura * fx, y: alto * fy, width: largura * 0.15,
                            height: alto * 0.15)
                        for dock in [nil, doca] {
                            let lugar = Lugar(
                                expressao, em: a, doca: dock, alvo: alvo, altura: comum)
                            let nota =
                                "\(expressao) em \(largura) por \(alto), alvo \(alvo): \(lugar)"
                            #expect(dentro(lugar.etiqueta, a), "\(nota)")
                            #expect(
                                lugar.cabeca.minX >= a.minX && lugar.cabeca.maxX <= a.maxX
                                    && lugar.cabeca.minY >= a.minY, "\(nota)")
                            if let dock { #expect(!cruza(lugar.etiqueta, dock), "\(nota)") }
                        }
                    }
                }
            }
        }
    }
}

@Suite("Lugar no pedido de confirmação: bordas do monitor, vão e botão largo")
struct LugarNoPedidoComBotaoTests {
    /// A parte de `r` que está dentro de `a`. `nil` se não sobra área: encostar não conta.
    private func noMonitor(_ r: CGRect, _ a: CGRect) -> CGRect? {
        let x = max(r.minX, a.minX)
        let y = max(r.minY, a.minY)
        let largura = min(r.maxX, a.maxX) - x
        let altura = min(r.maxY, a.maxY) - y
        return largura > 0 && altura > 0
            ? CGRect(x: x, y: y, width: largura, height: altura) : nil
    }

    /// O que está no monitor, com 5 pt de folga, sem passar da borda.
    private func comFolga(_ r: CGRect, _ a: CGRect) -> CGRect? {
        noMonitor(r, a).flatMap { noMonitor(folga($0, 5), a) }
    }

    @Test("O recorte não passa da borda do monitor")
    func recorteDentroDoMonitor() {
        let a = area(1440, 900)
        // Uma janela na metade direita, encostada em três bordas: a folga de 5 pt passaria delas.
        let metade = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 720, y: 30, width: 720, height: 870),
            altura: doPedido)
        #expect(metade.recorte == CGRect(x: 715, y: 30, width: 725, height: 870))
        #expect(
            !metade.envioCoberto
                && metade.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        // Uma janela do tamanho do monitor: o recorte é o monitor, e ela cobre a ponta direita.
        let cheia = Lugar(.pedindoConfirmacao, em: a, envio: a, altura: doPedido)
        #expect(
            cheia.envioCoberto && cheia.recorte == CGRect(x: 0, y: 30, width: 1000, height: 870))
        // Uma janela que passa da borda de baixo e das dos lados.
        let passando = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: -40, y: 700, width: 1520, height: 400),
            altura: doPedido)
        #expect(
            passando.envioCoberto
                && passando.recorte == CGRect(x: 0, y: 695, width: 1000, height: 205))
    }

    @Test("O que está fora do monitor não entra na conta. Encostar na borda por fora não conta")
    func foraDoMonitor() {
        let a = area(1440, 900)
        let noCanto = Lugar(.concluido, em: a, altura: comum)
        // À direita, encostado à direita, embaixo, à esquerda e em cima.
        let fora = [
            CGRect(x: 1500, y: 100, width: 400, height: 300),
            CGRect(x: 1440, y: 100, width: 400, height: 300),
            CGRect(x: 200, y: 900, width: 400, height: 300),
            CGRect(x: -400, y: 100, width: 400, height: 300),
            CGRect(x: 200, y: -270, width: 400, height: 300),
        ]
        for envio in fora {
            // Sem envio à vista e sem botão, o pedido fica no canto.
            #expect(
                Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: comum) == noCanto,
                "\(envio)")
        }
        // Um botão fora do monitor não muda o lugar dela, e o dedo continua apontando para ele.
        let envio = CGRect(x: 700, y: 200, width: 600, height: 400)
        var semBotao = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
        #expect(semBotao.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        for botao in [
            CGRect(x: -200, y: 300, width: 90, height: 32),
            CGRect(x: -90, y: 300, width: 90, height: 32),
        ] {
            semBotao.dedo = CGPoint(x: botao.midX, y: 316)
            #expect(
                Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
                    == semBotao, "\(botao)")
        }
        // Colado na borda por fora, o botão não liga o aviso. Com este envio, a cabeça começa em
        // x 4, e a folga de 5 pt do botão entraria no monitor por baixo dela.
        let largo = CGRect(x: 275, y: 400, width: 1100, height: 300)
        var naBorda = Lugar(.pedindoConfirmacao, em: a, envio: largo, altura: doPedido)
        #expect(perto(naBorda.cabeca.minX, 4) && perto(naBorda.cabeca.maxY, 382))
        naBorda.dedo = CGPoint(x: -45, y: 116)
        let colado = CGRect(x: -90, y: 100, width: 90, height: 32)
        #expect(
            Lugar(.pedindoConfirmacao, em: a, envio: largo, botao: colado, altura: doPedido)
                == naBorda)
        // Um envio fora do monitor não entra na conta: com botão, o pedido é o mesmo de quando só
        // o botão é dado. Com a folga, o botão largo demais vai de 257 a 1177 e deixa 223 pt do
        // lado mais folgado. O centro dele, em 717, manda ela para a direita. Os números do pedido
        // só com esse botão são os de hoje e mudam com a #190.
        let botaoLargo = CGRect(x: 262, y: 500, width: 910, height: 36)
        let soOLargo = Lugar(.pedindoConfirmacao, em: a, botao: botaoLargo, altura: doPedido)
        #expect(soOLargo.etiqueta == CGRect(x: 1012, y: 582, width: 400, height: 300))
        #expect(perto(soOLargo.cabeca.minX, 1044) && perto(soOLargo.cabeca.minY, 46))
        #expect(soOLargo.recorte == nil && soOLargo.dedo == CGPoint(x: 717, y: 518))
        #expect(!soOLargo.botaoCoberto)
        // O mesmo botão, 100 pt abaixo, fica atrás da etiqueta, e o aviso liga.
        let botaoAtras = CGRect(x: 262, y: 600, width: 910, height: 36)
        let soOAtras = Lugar(.pedindoConfirmacao, em: a, botao: botaoAtras, altura: doPedido)
        #expect(soOAtras.botaoCoberto && soOAtras.etiqueta == soOLargo.etiqueta)
        // Um botão comum com mais de 230 pt livres dos dois lados. O centro dele, em 845, manda
        // ela para a esquerda.
        let botaoComum = CGRect(x: 800, y: 500, width: 90, height: 32)
        let soOComum = Lugar(.pedindoConfirmacao, em: a, botao: botaoComum, altura: doPedido)
        #expect(soOComum.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        #expect(soOComum.recorte == nil && soOComum.dedo == CGPoint(x: 845, y: 516))
        #expect(!soOComum.botaoCoberto)
        for envio in fora {
            for (botao, soOBotao) in [
                (botaoLargo, soOLargo), (botaoAtras, soOAtras), (botaoComum, soOComum),
            ] {
                #expect(
                    Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
                        == soOBotao, "envio \(envio), botão \(botao)")
            }
        }
    }

    @Test("Com o botão longe do envio, ela fica no vão entre os dois e não cobre nenhum")
    func noVao() {
        let a = area(1440, 900)
        // O envio com folga vai de 695 a 1305, e o botão, de 35 a 135. Sobram 135 pt à direita
        // dos dois, 35 à esquerda e 560 entre eles.
        let envio = CGRect(x: 700, y: 200, width: 600, height: 500)
        let botao = CGRect(x: 40, y: 60, width: 90, height: 32)
        let lugar = Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
        #expect(lugar.etiqueta == CGRect(x: 163, y: 582, width: 400, height: 300))
        #expect(lugar.formato == .inteira && lugar.tamanho == 560 && perto(lugar.rosto.x, 363))
        #expect(lugar.recorte == folga(envio, 5) && !lugar.envioCoberto && !lugar.botaoCoberto)
        #expect(lugar.dedo == CGPoint(x: 85, y: 76))
        // O mesmo, espelhado: o botão à direita e o envio à esquerda.
        let outroEnvio = CGRect(x: 140, y: 200, width: 600, height: 500)
        let espelho = Lugar(
            .pedindoConfirmacao, em: a, envio: outroEnvio,
            botao: CGRect(x: 1310, y: 60, width: 90, height: 32), altura: doPedido)
        #expect(espelho.etiqueta == CGRect(x: 877, y: 582, width: 400, height: 300))
        #expect(espelho.tamanho == 560 && perto(espelho.rosto.x, 1077))
        #expect(espelho.recorte == folga(outroEnvio, 5) && !espelho.envioCoberto)
    }

    @Test("O vão precisa de 270 pt: 230 para a etiqueta e as margens. Com menos, ela cobre o envio")
    func menorVao() {
        let a = area(1440, 900)
        let botao = CGRect(x: 40, y: 60, width: 90, height: 32)
        // O botão com folga acaba em 135, e o envio com folga começa em 405.
        let justo = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 410, y: 200, width: 890, height: 500),
            botao: botao, altura: doPedido)
        #expect(justo.etiqueta == CGRect(x: 163, y: 692, width: 230, height: 190))
        #expect(justo.formato == .compacta && !justo.envioCoberto && !justo.botaoCoberto)
        // A cabeça encolhe para caber no vão, a 4 pt de cada lado.
        #expect(perto(justo.tamanho, 262 / 0.6))
        #expect(perto(justo.cabeca.minX, 139) && perto(justo.cabeca.maxX, 401))
        // Com meio ponto a menos, ela cobre parte do envio e vai para longe do botão.
        let apertado = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 409.5, y: 200, width: 890.5, height: 500),
            botao: botao, altura: doPedido)
        #expect(apertado.envioCoberto && apertado.formato == .inteira)
        #expect(apertado.etiqueta == CGRect(x: 1012, y: 582, width: 400, height: 300))
        // Com o botão à direita do envio, num vão de 280 pt e com a etiqueta baixa, a cabeça de
        // 560 não caberia: ela encolhe do mesmo jeito e não encosta no botão.
        let botaoLargo = CGRect(x: 1030, y: 60, width: 270, height: 32)
        let estreito = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 140, y: 200, width: 600, height: 500),
            botao: botaoLargo, altura: comum)
        #expect(estreito.etiqueta == CGRect(x: 757, y: 786, width: 240, height: 96))
        #expect(perto(estreito.cabeca.minX, 749) && perto(estreito.cabeca.maxX, 1021))
        #expect(!estreito.botaoCoberto && !estreito.envioCoberto)
        #expect(!cruza(estreito.cabeca, folga(botaoLargo, 5)))
    }

    @Test("Com o botão no meio exato e sem lugar ao lado do envio, ela vai para a direita")
    func empateDoBotao() {
        let a = area(1440, 900)
        let lugar = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 40, y: 160, width: 1360, height: 600),
            botao: CGRect(x: 670, y: 100, width: 100, height: 36), altura: doPedido)
        #expect(lugar.etiqueta == CGRect(x: 1012, y: 582, width: 400, height: 300))
        #expect(lugar.envioCoberto && !lugar.botaoCoberto)
    }

    @Test(
        "Com um botão largo demais, ela fica onde ficaria só com o envio, e o aviso diz se o cobre")
    func botaoLargoNaoEscolheOLado() {
        let a = area(1440, 900)
        // O envio fica à direita, e sobram 955 pt à esquerda dele.
        let envio = CGRect(x: 1000, y: 100, width: 400, height: 350)
        var semBotao = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
        #expect(semBotao.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        #expect(perto(semBotao.cabeca.maxY, 382) && semBotao.recorte == folga(envio, 5))
        #expect(!semBotao.envioCoberto)
        // O botão com folga vai de 257 a 1177 e deixa 223 pt do lado mais folgado, o direito. O
        // centro dele, em 717, fica à esquerda do meio do monitor. Entre a cabeça e a etiqueta,
        // ele fica livre.
        semBotao.dedo = CGPoint(x: 717, y: 522)
        let entre = CGRect(x: 262, y: 500, width: 910, height: 44)
        #expect(
            Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: entre, altura: doPedido)
                == semBotao)
        // Atrás da etiqueta, ela não muda de lugar, e o resultado avisa.
        (semBotao.dedo, semBotao.botaoCoberto) = (CGPoint(x: 717, y: 622), true)
        let atras = CGRect(x: 262, y: 600, width: 910, height: 44)
        #expect(
            Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: atras, altura: doPedido)
                == semBotao)
        // Em 900 por 720, o centro do botão de 270 a 630 fica no meio exato do monitor, e o do
        // botão de 271 a 631, 1 pt à direita. Nos dois casos ela fica à esquerda, do lado oposto
        // ao envio, com o botão livre entre a cabeça e a etiqueta.
        let menor = area(900, 720)
        let outro = CGRect(x: 640, y: 100, width: 240, height: 250)
        var livre = Lugar(.pedindoConfirmacao, em: menor, envio: outro, altura: comum)
        #expect(livre.etiqueta == CGRect(x: 28, y: 606, width: 400, height: 96))
        #expect(livre.recorte == folga(outro, 5) && !livre.envioCoberto)
        for x in [270, 271] as [CGFloat] {
            livre.dedo = CGPoint(x: x + 180, y: 462)
            let botao = CGRect(x: x, y: 440, width: 360, height: 44)
            #expect(
                Lugar(.pedindoConfirmacao, em: menor, envio: outro, botao: botao, altura: comum)
                    == livre, "botão em x \(x)")
        }
        // Com o envio também largo demais, o lado continua sendo o do envio. O centro dele, em
        // 700, fica à esquerda do meio do monitor, e o do botão, em 740, à direita. Ela cobre a
        // ponta direita do envio, como sem o botão, que fica livre entre a cabeça e a etiqueta.
        let largo = CGRect(x: 100, y: 150, width: 1200, height: 500)
        var cobrindo = Lugar(.pedindoConfirmacao, em: a, envio: largo, altura: doPedido)
        #expect(cobrindo.etiqueta == CGRect(x: 1012, y: 582, width: 400, height: 300))
        #expect(cobrindo.envioCoberto && cobrindo.recorte?.maxX == 1000)
        cobrindo.dedo = CGPoint(x: 740, y: 472)
        let noMeio = CGRect(x: 240, y: 450, width: 1000, height: 44)
        #expect(
            Lugar(.pedindoConfirmacao, em: a, envio: largo, botao: noMeio, altura: doPedido)
                == cobrindo)
    }

    @Test("O aviso do botão coberto diz o que ela e a etiqueta cobrem de fato")
    func avisoDoBotaoCoberto() {
        let a = area(900, 720)
        // O botão de 360 pt no centro vai de 265 a 635 com a folga e deixa 225 pt de cada lado.
        // Sem envio, ela fica à direita: a cabeça de y 46 a 382 e a etiqueta de 606 a 702.
        let casos: [(CGFloat, Bool)] = [
            // Atrás da cabeça.
            (60, true), (386.5, true),
            // Entre a cabeça e a etiqueta, encostando numa e na outra.
            (387, false), (470, false), (557, false),
            // Atrás da etiqueta.
            (557.5, true), (640, true),
        ]
        for (y, coberto) in casos {
            let botao = CGRect(x: 270, y: y, width: 360, height: 44)
            let lugar = Lugar(.pedindoConfirmacao, em: a, botao: botao, altura: comum)
            #expect(lugar.botaoCoberto == coberto, "botão em y \(y)")
            #expect(perto(lugar.cabeca, CGRect(x: 504, y: 46, width: 336, height: 336)), "\(y)")
            #expect(lugar.etiqueta == CGRect(x: 472, y: 606, width: 400, height: 96), "\(y)")
            #expect(lugar.dedo == CGPoint(x: 450, y: y + 22) && lugar.recorte == nil, "\(y)")
            #expect(!lugar.envioCoberto && lugar.formato == .inteira, "\(y)")
        }
        // Fora do pedido de confirmação, o botão não entra na conta e o aviso fica desligado.
        let botao = CGRect(x: 270, y: 640, width: 360, height: 44)
        for expressao in Expressao.allCases where expressao != .pedindoConfirmacao {
            #expect(!Lugar(expressao, em: a, botao: botao, altura: comum).botaoCoberto)
        }
    }

    @Test(
        "Numa grade com botões largos e envios na borda, o aviso diz a verdade e nada sai do monitor"
    )
    func gradeComBotoesLargos() {
        var cobertos = 0
        var largosLivres = 0
        var semEnvioCoberto = 0
        var soComOEnvio = 0
        for (largura, alto) in telas + [(800, 600), (1920, 1080)] {
            let a = area(largura, alto)
            let envios: [CGRect?] = [
                nil,
                // Do tamanho do monitor.
                a,
                // Na metade direita, encostado em três bordas.
                CGRect(x: largura / 2, y: 30, width: largura / 2, height: alto - 30),
                // Encostado na borda esquerda.
                CGRect(
                    x: 0, y: (alto * 0.3).rounded(), width: (largura * 0.45).rounded(),
                    height: (alto * 0.5).rounded()),
                // À direita, longe da borda esquerda.
                CGRect(
                    x: (largura * 0.5).rounded(), y: (alto * 0.25).rounded(),
                    width: (largura * 0.42).rounded(), height: (alto * 0.5).rounded()),
                // Passando das bordas de baixo e dos lados.
                CGRect(x: -40, y: alto - 200, width: largura + 80, height: 400),
            ]
            for envio in envios {
                for fw in [0.08, 0.3, 0.45, 0.62, 0.9] as [CGFloat] {
                    for fx in [0, 0.5, 1] as [CGFloat] {
                        for fy in [0.06, 0.3, 0.5, 0.7, 0.92] as [CGFloat] {
                            let larga = (largura * fw).rounded()
                            let botao = CGRect(
                                x: ((largura - larga) * fx).rounded(), y: (alto * fy).rounded(),
                                width: larga, height: 36)
                            let lugar = Lugar(
                                .pedindoConfirmacao, em: a, envio: envio, botao: botao,
                                altura: doPedido)
                            let onde = "\(largura) por \(alto), envio \(String(describing: envio))"
                            let nota = "\(onde), botão \(botao): \(lugar)"
                            #expect(dentro(lugar.etiqueta, a), "\(nota)")
                            #expect(
                                lugar.cabeca.minX >= a.minX && lugar.cabeca.maxX <= a.maxX
                                    && lugar.cabeca.minY >= a.minY, "\(nota)")
                            #expect((150...560).contains(lugar.tamanho), "\(nota)")
                            #expect(
                                lugar.dedo == CGPoint(x: botao.midX, y: botao.midY), "\(nota)")
                            // O aviso liga quando ela ou a etiqueta ficam em cima do botão, e só
                            // um botão que deixa menos de 230 pt dos dois lados fica coberto.
                            let livre = folga(botao, 5)
                            let cobre = cruza(lugar.etiqueta, livre) || cruza(lugar.cabeca, livre)
                            let visivel = comFolga(botao, a) ?? livre
                            let sobra = max(visivel.minX - a.minX, a.maxX - visivel.maxX)
                            let largo = sobra - 40 < 230
                            #expect(lugar.botaoCoberto == cobre, "\(nota)")
                            if cobre {
                                cobertos += 1
                                #expect(largo, "\(nota)")
                            } else if largo {
                                largosLivres += 1
                            }
                            // O recorte fica dentro do monitor e livre. Sem cobrir o envio, é o
                            // envio inteiro que está no monitor.
                            let inteiro = envio.flatMap { comFolga($0, a) }
                            if let recorte = lugar.recorte {
                                #expect(dentro(recorte, a) && recorte.width > 0, "\(nota)")
                                #expect(
                                    !cruza(lugar.etiqueta, recorte)
                                        && !cruza(lugar.cabeca, recorte), "\(nota)")
                            }
                            if !lugar.envioCoberto {
                                semEnvioCoberto += 1
                                #expect(lugar.recorte == inteiro, "\(nota)")
                            }
                            // Com envio à vista, o botão largo demais não escolhe o lugar: ela
                            // fica onde ficaria só com o envio.
                            if largo, inteiro != nil {
                                soComOEnvio += 1
                                var soOEnvio = Lugar(
                                    .pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
                                (soOEnvio.dedo, soOEnvio.botaoCoberto) = (lugar.dedo, cobre)
                                #expect(lugar == soOEnvio, "\(nota)")
                            }
                        }
                    }
                }
            }
        }
        #expect(cobertos > 0 && largosLivres > 0 && semEnvioCoberto > 0 && soComOEnvio > 0)
    }

    @Test("Numa grade de monitores e botões, um envio fora do monitor não muda o pedido")
    func gradeComEnvioFora() {
        // Quantos pedidos só com o botão têm o aviso ligado pela etiqueta e pela cabeça, quantos
        // vêm sem a etiqueta inteira e quantos põem ela de cada lado.
        var pelaEtiqueta = 0
        var pelaCabeca = 0
        var semInteira = 0
        var aEsquerda = 0
        var aDireita = 0
        for (largura, alto) in telas + [(800, 600), (1920, 1080), (1440, 560)] {
            let a = area(largura, alto)
            // À direita, encostado à direita, embaixo, à esquerda e em cima.
            let fora = [
                CGRect(x: largura + 60, y: 100, width: 400, height: 300),
                CGRect(x: largura, y: 100, width: 400, height: 300),
                CGRect(x: 200, y: alto, width: 400, height: 300),
                CGRect(x: -400, y: 100, width: 400, height: 300),
                CGRect(x: 200, y: -270, width: 400, height: 300),
            ]
            for fw in [0.08, 0.3, 0.45, 0.62, 0.9] as [CGFloat] {
                for fx in [0, 0.5, 1] as [CGFloat] {
                    for fy in [0.06, 0.3, 0.5, 0.7, 0.92] as [CGFloat] {
                        let larga = (largura * fw).rounded()
                        let botao = CGRect(
                            x: ((largura - larga) * fx).rounded(), y: (alto * fy).rounded(),
                            width: larga, height: 36)
                        let soOBotao = Lugar(
                            .pedindoConfirmacao, em: a, botao: botao, altura: doPedido)
                        let livre = folga(botao, 5)
                        pelaEtiqueta += cruza(soOBotao.etiqueta, livre) ? 1 : 0
                        pelaCabeca += cruza(soOBotao.cabeca, livre) ? 1 : 0
                        semInteira += soOBotao.formato == .inteira ? 0 : 1
                        aEsquerda += soOBotao.etiqueta.midX < a.midX ? 1 : 0
                        aDireita += soOBotao.etiqueta.midX > a.midX ? 1 : 0
                        for envio in fora {
                            #expect(
                                Lugar(
                                    .pedindoConfirmacao, em: a, envio: envio, botao: botao,
                                    altura: doPedido) == soOBotao,
                                "\(largura) por \(alto), envio \(envio), botão \(botao)")
                        }
                    }
                }
            }
        }
        #expect(pelaEtiqueta > 0 && pelaCabeca > 0 && semInteira > 0)
        #expect(aEsquerda > 0 && aDireita > 0)
    }

    @Test(
        "Numa grade de monitores e botões, só conta a parte do envio e do botão que está no monitor"
    )
    func gradeComOQuePassaDaBorda() throws {
        // Quantas vezes o centro do retângulo inteiro e o da parte que está no monitor ficam de
        // lados diferentes do meio do monitor. É onde ela mudaria de lado.
        var ladoDoEnvio = 0
        var ladoDoBotao = 0
        for (largura, alto) in telas + [(800, 600), (1920, 1080), (1440, 560)] {
            let a = area(largura, alto)
            // Passando da borda direita, da esquerda, das duas com mais para a direita, da de
            // cima, da de baixo e das quatro.
            let envios = [
                CGRect(x: largura - 300, y: 200, width: 700, height: 300),
                CGRect(x: -400, y: 200, width: 700, height: 300),
                CGRect(x: -100, y: 300, width: largura + 900, height: 200),
                CGRect(x: 300, y: -200, width: 400, height: 500),
                CGRect(x: 300, y: alto - 150, width: 400, height: 600),
                CGRect(x: -700, y: -50, width: largura + 800, height: alto + 300),
            ]
            var botoes: [CGRect?] = [nil]
            for fw in [0.08, 0.3, 0.45, 0.62, 0.9] as [CGFloat] {
                for fx in [0, 0.5, 1] as [CGFloat] {
                    for fy in [0.06, 0.3, 0.5, 0.7, 0.92] as [CGFloat] {
                        let larga = (largura * fw).rounded()
                        botoes.append(
                            CGRect(
                                x: ((largura - larga) * fx).rounded(), y: (alto * fy).rounded(),
                                width: larga, height: 36))
                    }
                }
            }
            for envio in envios {
                let visivel = try #require(noMonitor(envio, a))
                ladoDoEnvio += (envio.midX > a.midX) != (visivel.midX > a.midX) ? 1 : 0
                for botao in botoes {
                    #expect(
                        Lugar(
                            .pedindoConfirmacao, em: a, envio: envio, botao: botao,
                            altura: doPedido)
                            == Lugar(
                                .pedindoConfirmacao, em: a, envio: visivel, botao: botao,
                                altura: doPedido),
                        "\(largura) por \(alto), envio \(envio), botão \(String(describing: botao))"
                    )
                }
            }
            // Botões passando da borda direita, da esquerda, das duas com mais para a direita e
            // da de baixo. O dedo continua no centro do botão inteiro.
            let passando = [
                CGRect(x: largura - 50, y: 400, width: 200, height: 36),
                CGRect(x: -150, y: 400, width: 200, height: 36),
                CGRect(x: -100, y: 400, width: largura + 900, height: 36),
                CGRect(x: 300, y: alto - 20, width: 120, height: 36),
            ]
            let noMeio = CGRect(
                x: (largura * 0.4).rounded(), y: 150, width: (largura * 0.3).rounded(), height: 200)
            let comEnvio: [CGRect?] = [nil, noMeio] + envios.map(Optional.some)
            for botao in passando {
                let visivel = try #require(noMonitor(botao, a))
                ladoDoBotao += (botao.midX > a.midX) != (visivel.midX > a.midX) ? 1 : 0
                for envio in comEnvio {
                    let inteiro = Lugar(
                        .pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
                    var cortado = Lugar(
                        .pedindoConfirmacao, em: a, envio: envio, botao: visivel, altura: doPedido)
                    let nota =
                        "\(largura) por \(alto), envio \(String(describing: envio)), botão \(botao)"
                    #expect(inteiro.dedo == CGPoint(x: botao.midX, y: botao.midY), "\(nota)")
                    cortado.dedo = inteiro.dedo
                    #expect(inteiro == cortado, "\(nota)")
                }
            }
        }
        #expect(ladoDoEnvio > 0 && ladoDoBotao > 0)
    }
}
