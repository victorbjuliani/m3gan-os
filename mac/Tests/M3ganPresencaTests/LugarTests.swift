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
    // Mais estreito do que o de cima: só toma o canto e o lugar acima da cabeça dela.
    (1000, 480, 300, 360, 798, 372),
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

/// Esta tabela foi calculada à mão, com as duas regras juntas. Num monitor de 1440 por 900,
/// trabalhando, com o Dock de x 420 a 1020 e de y 830 a 892: x, y, largura e altura do alvo do
/// passo e canto da etiqueta.
private let comDockEAlvo: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
    // Longe da etiqueta, que só sobe para cima do Dock.
    (200, 200, 300, 80, 798, 726),
    // Embaixo da etiqueta: ela vai para cima da cabeça.
    (850, 700, 200, 40, 1026, 509),
    // Embaixo da etiqueta e do lugar acima da cabeça: ela vai para cima do alvo.
    (900, 480, 400, 360, 798, 372),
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
        #expect(comAlvo.count == 16)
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
        // Embaixo da etiqueta, embaixo dela e da cabeça com duas larguras, e só encostando nos
        // 10 pt de folga.
        let alvos = [
            CGRect(x: 850, y: 800, width: 200, height: 40),
            CGRect(x: 900, y: 480, width: 400, height: 360),
            CGRect(x: 1000, y: 480, width: 300, height: 360),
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

    @Test("Fora do pedido, o envio e o botão não mudam nada, nem embaixo da etiqueta")
    func envioEBotaoSoNoPedido() {
        let a = area(1440, 900)
        // Os dois ficam embaixo da etiqueta de todos os estados. Se contassem como alvo do passo
        // ou como Dock, ela sairia do lugar.
        let envio = CGRect(x: 930, y: 790, width: 180, height: 60)
        let botao = CGRect(x: 950, y: 800, width: 120, height: 30)
        let doca = CGRect(x: 420, y: 830, width: 600, height: 62)
        let alvo = CGRect(x: 900, y: 480, width: 400, height: 360)
        let pares: [(CGRect?, CGRect?)] = [(envio, nil), (nil, botao), (envio, botao)]
        for expressao in Expressao.allCases where expressao != .pedindoConfirmacao {
            for (comDock, comAlvo) in [(false, false), (true, false), (false, true), (true, true)] {
                let sem = Lugar(
                    expressao, em: a, doca: comDock ? doca : nil, alvo: comAlvo ? alvo : nil,
                    altura: comum)
                if !comDock, !comAlvo {
                    #expect(cruza(sem.etiqueta, envio) && cruza(sem.etiqueta, botao))
                }
                for (oEnvio, oBotao) in pares {
                    let com = Lugar(
                        expressao, em: a, doca: comDock ? doca : nil, alvo: comAlvo ? alvo : nil,
                        envio: oEnvio, botao: oBotao, altura: comum)
                    #expect(com == sem, "\(expressao), Dock \(comDock), alvo \(comAlvo)")
                }
            }
        }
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

    @Test("Trabalhando com o Dock à vista, a etiqueta fica acima dele e sai de cima do alvo")
    func dockEAlvo() {
        let a = area(1440, 900)
        let doca = CGRect(x: 420, y: 830, width: 600, height: 62)
        #expect(comDockEAlvo.count == 3)
        for (x, y, largura, altura, esquerda, cima) in comDockEAlvo {
            let alvo = CGRect(x: x, y: y, width: largura, height: altura)
            let lugar = Lugar(.trabalhando, em: a, doca: doca, alvo: alvo, altura: comum)
            #expect(
                perto(lugar.etiqueta, CGRect(x: esquerda, y: cima, width: 400, height: 96)),
                "\(alvo): \(lugar.etiqueta)")
            #expect(perto(lugar.rosto.x, 1300) && perto(lugar.rosto.y, 714))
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

    @Test("Num monitor estreito, a etiqueta por cima do envio usa a largura que há, até 400 pt")
    func monitorEstreito() {
        // Em 800 pt, a etiqueta inteira tem os 400 pt de sempre, de 372 a 772, e o recorte acaba
        // 12 pt antes dela.
        let lugar = Lugar(
            .pedindoConfirmacao, em: area(800, 600),
            envio: CGRect(x: 20, y: 150, width: 760, height: 350), altura: doPedido)
        #expect(lugar.envioCoberto && lugar.formato == .inteira)
        #expect(lugar.etiqueta == CGRect(x: 372, y: 282, width: 400, height: 300))
        #expect(lugar.recorte == CGRect(x: 15, y: 145, width: 345, height: 360))
        // Numa área de 400 pt, ela fica com 360: a largura da área menos 12 pt de um lado e 28
        // do outro. Com o envio no meio, ela vai para a direita. Com ele mais à direita, para a
        // esquerda.
        let estreita = area(400, 600)
        let aDireita = Lugar(
            .pedindoConfirmacao, em: estreita,
            envio: CGRect(x: 20, y: 150, width: 360, height: 300), altura: comum)
        #expect(aDireita.etiqueta == CGRect(x: 12, y: 486, width: 360, height: 96))
        let aEsquerda = Lugar(
            .pedindoConfirmacao, em: estreita,
            envio: CGRect(x: 100, y: 150, width: 300, height: 300), altura: comum)
        #expect(aEsquerda.etiqueta == CGRect(x: 28, y: 486, width: 360, height: 96))
        for coberto in [aDireita, aEsquerda] {
            #expect(coberto.envioCoberto && coberto.formato == .inteira)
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
        // Com o aviso ligado, a conta ainda devolve o botão com a folga.
        semBotao.aceso = CGRect(x: 255, y: 595, width: 375.5, height: 46)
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

    @Test("O botão aceso é a parte do botão que está no monitor, com a folga de 5 pt")
    func botaoAceso() {
        let a = area(1440, 900)
        let envio = CGRect(x: 300, y: 200, width: 500, height: 300)
        let aceso = { (botao: CGRect?) in
            Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido).aceso
        }
        // No meio do monitor, a folga inteira.
        #expect(
            aceso(CGRect(x: 700, y: 520, width: 80, height: 30))
                == CGRect(x: 695, y: 515, width: 90, height: 40))
        // No canto de cima, à esquerda, a folga não passa da borda do monitor.
        #expect(
            aceso(CGRect(x: 0, y: 30, width: 80, height: 30))
                == CGRect(x: 0, y: 30, width: 85, height: 35))
        // Com parte fora, à direita e embaixo, fica só a parte que está no monitor.
        #expect(
            aceso(CGRect(x: 1400, y: 880, width: 80, height: 40))
                == CGRect(x: 1395, y: 875, width: 45, height: 25))
        // Fora do monitor, encostado nele por fora ou sem botão, nada fica aceso.
        #expect(aceso(CGRect(x: 1440, y: 500, width: 80, height: 30)) == nil)
        #expect(aceso(CGRect(x: 2000, y: 500, width: 80, height: 30)) == nil)
        #expect(aceso(nil) == nil)
        // Sem o que enviar, o botão fica aceso sozinho.
        let botao = CGRect(x: 700, y: 520, width: 80, height: 30)
        let soBotao = Lugar(.pedindoConfirmacao, em: a, botao: botao, altura: doPedido)
        #expect(soBotao.recorte == nil)
        #expect(soBotao.aceso == CGRect(x: 695, y: 515, width: 90, height: 40))
        // Fora do pedido de confirmação, não há botão aceso.
        for expressao in Expressao.allCases where expressao != .pedindoConfirmacao {
            let lugar = Lugar(expressao, em: a, envio: envio, botao: botao, altura: comum)
            #expect(lugar.aceso == nil, "\(expressao)")
        }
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
        // Numa área baixa, o pedido sem envio fica no canto e a cabeça encosta no alto do monitor.
        // Um botão colado nessa borda por fora também não liga o aviso: a folga de 5 pt dele
        // entraria no monitor por cima da cabeça, que vai de x 1145 a 1379.
        let baixa = area(1440, 330)
        var noCantoBaixo = Lugar(.pedindoConfirmacao, em: baixa, altura: comum)
        #expect(perto(noCantoBaixo.cabeca.minY, 30))
        #expect(noCantoBaixo.cabeca.minX < 1200 && noCantoBaixo.cabeca.maxX > 1290)
        noCantoBaixo.dedo = CGPoint(x: 1245, y: 14)
        let emCima = CGRect(x: 1200, y: -2, width: 90, height: 32)
        #expect(
            Lugar(.pedindoConfirmacao, em: baixa, botao: emCima, altura: comum) == noCantoBaixo)
        // Numa área com 100 pt de altura, o menor rosto não cabe e a cabeça passa da borda de
        // baixo. Um botão colado nessa borda por fora também não liga o aviso.
        let rasa = CGRect(x: 0, y: 0, width: 1440, height: 100)
        let aDireita = CGRect(x: 800, y: 20, width: 500, height: 60)
        var naRasa = Lugar(.pedindoConfirmacao, em: rasa, envio: aDireita, altura: comum)
        #expect(naRasa.cabeca.maxY > 100 && naRasa.cabeca.minX < 200 && naRasa.cabeca.maxX > 260)
        naRasa.dedo = CGPoint(x: 230, y: 115)
        let embaixo = CGRect(x: 200, y: 100, width: 60, height: 30)
        #expect(
            Lugar(.pedindoConfirmacao, em: rasa, envio: aDireita, botao: embaixo, altura: comum)
                == naRasa)
        // Um botão fora do monitor, por qualquer lado ou canto, não muda o pedido: ele é o mesmo
        // de quando o botão não é dado, com o dedo no centro do botão. Vale sem envio, com envio
        // que deixa lugar ao lado, com envio largo demais e com envio fora do monitor.
        let largoDemais = CGRect(x: 100, y: 150, width: 1200, height: 500)
        let botoesFora = [
            // À esquerda, encostado à direita, em cima e encostado embaixo.
            CGRect(x: -200, y: 300, width: 90, height: 32),
            CGRect(x: 1440, y: 300, width: 90, height: 32),
            CGRect(x: 200, y: -30, width: 90, height: 32),
            CGRect(x: 200, y: 900, width: 90, height: 32),
            // Nos quatro cantos, longe o bastante para caber um vão até o envio largo demais.
            CGRect(x: -400, y: -40, width: 90, height: 32),
            CGRect(x: 1700, y: -40, width: 90, height: 32),
            CGRect(x: -400, y: 950, width: 90, height: 32),
            CGRect(x: 1700, y: 950, width: 90, height: 32),
        ]
        for envio in [nil, envio, largoDemais] + fora.map(Optional.some) {
            for botao in botoesFora {
                var semEle = Lugar(.pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
                semEle.dedo = CGPoint(x: botao.midX, y: botao.midY)
                #expect(
                    Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: doPedido)
                        == semEle, "envio \(String(describing: envio)), botão \(botao)")
            }
        }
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

    @Test("Sem lugar ao lado, ela fica na metade do monitor em que o botão não está")
    func ladoLongeDoBotao() {
        let a = area(1440, 900)
        // O envio com folga vai de 35 a 1345, com o centro em 690. O centro do botão fica em 700,
        // à esquerda do meio do monitor, que é 720: ela vai para a direita. Se o lado saísse do
        // centro do envio ou do conjunto, ela iria para a esquerda.
        let direita = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 40, y: 160, width: 1300, height: 600),
            botao: CGRect(x: 650, y: 100, width: 100, height: 36), altura: doPedido)
        #expect(direita.etiqueta == CGRect(x: 1012, y: 582, width: 400, height: 300))
        #expect(direita.envioCoberto && !direita.botaoCoberto)
        // O mesmo, espelhado: o envio com folga vai de 95 a 1405, com o centro em 750, e o centro
        // do botão fica em 740, à direita do meio do monitor.
        let esquerda = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 100, y: 160, width: 1300, height: 600),
            botao: CGRect(x: 690, y: 100, width: 100, height: 36), altura: doPedido)
        #expect(esquerda.etiqueta == CGRect(x: 28, y: 582, width: 400, height: 300))
        #expect(esquerda.envioCoberto && !esquerda.botaoCoberto)
    }

    @Test("Por cima do botão sozinho e largo demais, a etiqueta vai até a borda do monitor")
    func bordaComBotaoSozinho() {
        // Num monitor de 640 pt de largura, este botão não deixa 230 pt de nenhum lado. Ela fica
        // na metade em que o centro dele não está, com a etiqueta de 400 pt, e avisa que o
        // cobre. Se a largura fosse medida até a borda do botão, a etiqueta teria 385 pt. Os
        // números são os de hoje e mudam com a #190, que muda o pedido com botão largo demais.
        let a = area(640, 480)
        let naEsquerda = Lugar(
            .pedindoConfirmacao, em: a, botao: CGRect(x: 240, y: 200, width: 180, height: 40),
            altura: doPedido)
        #expect(naEsquerda.etiqueta == CGRect(x: 28, y: 162, width: 400, height: 300))
        #expect(naEsquerda.botaoCoberto && !naEsquerda.envioCoberto)
        #expect(naEsquerda.recorte == nil)
        let naDireita = Lugar(
            .pedindoConfirmacao, em: a, botao: CGRect(x: 220, y: 200, width: 180, height: 40),
            altura: doPedido)
        #expect(naDireita.etiqueta == CGRect(x: 212, y: 162, width: 400, height: 300))
        #expect(naDireita.botaoCoberto && !naDireita.envioCoberto)
        #expect(naDireita.recorte == nil)
    }

    @Test("O lado sai do centro do envio e do botão, os dois já com a folga de 5 pt")
    func ladoComAFolga() {
        let a = area(1440, 900)
        // O envio com folga vai de 295 a 705, e o botão, de 1095 a 1149. O centro do conjunto fica
        // em 722, à direita do meio do monitor, e ela vai para a esquerda. Sem a folga do botão,
        // o centro ficaria em 719,5 e ela iria para a direita.
        let lugar = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 300, y: 200, width: 400, height: 400),
            botao: CGRect(x: 1100, y: 150, width: 44, height: 30), altura: doPedido)
        #expect(lugar.etiqueta == CGRect(x: 28, y: 692, width: 255, height: 190))
        #expect(!lugar.envioCoberto && !lugar.botaoCoberto)
        // O mesmo, espelhado: o centro fica em 718, e ela vai para a direita.
        let espelho = Lugar(
            .pedindoConfirmacao, em: a, envio: CGRect(x: 740, y: 200, width: 400, height: 400),
            botao: CGRect(x: 296, y: 150, width: 44, height: 30), altura: doPedido)
        #expect(espelho.etiqueta == CGRect(x: 1157, y: 692, width: 255, height: 190))
        #expect(!espelho.envioCoberto && !espelho.botaoCoberto)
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
        semBotao.aceso = folga(entre, 5)
        #expect(
            Lugar(.pedindoConfirmacao, em: a, envio: envio, botao: entre, altura: doPedido)
                == semBotao)
        // Atrás da etiqueta, ela não muda de lugar, e o resultado avisa.
        (semBotao.dedo, semBotao.botaoCoberto) = (CGPoint(x: 717, y: 622), true)
        let atras = CGRect(x: 262, y: 600, width: 910, height: 44)
        semBotao.aceso = folga(atras, 5)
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
            livre.aceso = folga(botao, 5)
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
        cobrindo.aceso = folga(noMeio, 5)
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
                            // O botão aceso é a parte dele que está no monitor, com a folga.
                            #expect(lugar.aceso == comFolga(botao, a), "\(nota)")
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
                            // fica onde ficaria só com o envio. Vale até a #190, que muda o pedido
                            // com esse botão.
                            if largo, inteiro != nil {
                                soComOEnvio += 1
                                var soOEnvio = Lugar(
                                    .pedindoConfirmacao, em: a, envio: envio, altura: doPedido)
                                (soOEnvio.dedo, soOEnvio.botaoCoberto) = (lugar.dedo, cobre)
                                soOEnvio.aceso = comFolga(botao, a)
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
        // As três primeiras contagens valem até a #190, que muda o pedido com botão largo demais
        // e a etiqueta do envio que o recorte não mostra inteiro.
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
            // A igualdade do envio vale até a #190, que muda a etiqueta do envio que o recorte
            // não mostra inteiro.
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

    /// Números sorteados com semente fixa: os mesmos casos em toda rodada.
    private struct Sorteio {
        var estado: UInt64

        mutating func proximo() -> UInt64 {
            estado = estado &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            var z = estado
            z ^= z >> 33
            z = z &* 0xff51_afd7_ed55_8ccd
            z ^= z >> 33
            return z
        }

        /// Um número inteiro de `de` a `ate`.
        mutating func entre(_ de: CGFloat, _ ate: CGFloat) -> CGFloat {
            de + CGFloat(proximo() % UInt64(max(ate - de, 0) + 1))
        }
    }

    /// Onde começa um trecho de `tamanho` pt num eixo do monitor, que vai de `de` a `ate`. Na
    /// posição 0 ele fica todo antes do monitor, na 1 passa do começo, na 2 fica dentro, na 3
    /// passa do fim e na 4 fica todo depois. Fora do monitor, um em cada quatro encosta na borda.
    private func comeco(
        _ posicao: Int, _ tamanho: CGFloat, _ de: CGFloat, _ ate: CGFloat, _ s: inout Sorteio
    ) -> CGFloat {
        let longe = s.entre(0, 3) == 0 ? 0 : s.entre(1, 600)
        switch posicao {
        case 0: return de - tamanho - longe
        case 1: return de - s.entre(1, tamanho - 1)
        case 2: return s.entre(de, ate - tamanho)
        case 3: return ate - tamanho + s.entre(1, tamanho - 1)
        default: return ate + longe
        }
    }

    @Test("Em casos sorteados, só conta o que está no monitor, e nada fica coberto sem aviso")
    func sorteados() {
        typealias Forma = (largo: Bool, x: Int, y: Int)
        // O envio e o botão de cada caso: nenhum, ou comum e largo demais em cada uma das 25
        // posições, que são as 5 de `comeco` na horizontal vezes as 5 na vertical. Assim cada um
        // fica dentro, passa de cada borda e fica fora por cada lado e por cada canto.
        var formas: [Forma?] = [nil]
        for largo in [false, true] {
            for x in 0..<5 {
                for y in 0..<5 { formas.append((largo, x, y)) }
            }
        }
        let monitores = telas + [(800, 600), (1920, 1080), (1440, 560)]
        // O monitor principal e vizinhos à esquerda, em cima, à direita e embaixo dele.
        let origens: [(CGFloat, CGFloat)] = [(0, 0), (-1920, 0), (0, -1080), (1440, 0), (0, 900)]
        let alturas: [Lugar.Altura] = [doPedido, comum, alta]
        let vezes = 40
        var s = Sorteio(estado: 136)
        var casos = 0
        var foraDaForma = 0
        var erros = 0
        var primeiro = ""
        // Por onde os casos passam: botão coberto, envio coberto, pedido no canto, ela no vão
        // entre o envio e o botão e os formatos da etiqueta.
        var cobertos = 0
        var enviosCobertos = 0
        var noCanto = 0
        var noVao = 0
        var formatos: Set<FormatoDaEtiqueta> = []
        for doEnvio in formas {
            for doBotao in formas {
                for _ in 0..<vezes {
                    let (largura, alto) = monitores[Int(s.entre(0, CGFloat(monitores.count - 1)))]
                    let origem = origens[Int(s.entre(0, CGFloat(origens.count - 1)))]
                    let a = CGRect(
                        x: origem.0, y: origem.1 + 30, width: largura, height: alto - 30)
                    let altura = alturas[Int(s.entre(0, CGFloat(alturas.count - 1)))]
                    func sorteia(
                        _ forma: Forma?, _ larguras: (CGFloat, CGFloat), _ altos: (CGFloat, CGFloat)
                    ) -> CGRect? {
                        guard let forma else { return nil }
                        // Dentro do monitor, o largo demais deixa menos de 270 pt de cada lado.
                        let larga =
                            forma.largo
                            ? a.width - s.entre(10, 260) : s.entre(larguras.0, larguras.1)
                        let alta = s.entre(altos.0, altos.1)
                        let r = CGRect(
                            x: comeco(forma.x, larga, a.minX, a.maxX, &s),
                            y: comeco(forma.y, alta, a.minY, a.maxY, &s), width: larga,
                            height: alta)
                        // O sorteio deu a forma pedida: fora, dentro ou passando da borda.
                        let fora = forma.x % 4 == 0 || forma.y % 4 == 0
                        let todoDentro = forma.x == 2 && forma.y == 2
                        if (noMonitor(r, a) == nil) != fora || dentro(r, a) != todoDentro {
                            foraDaForma += 1
                        }
                        return r
                    }
                    let envio = sorteia(
                        doEnvio, ((0.2 * largura).rounded(), (0.5 * largura).rounded()),
                        ((0.2 * alto).rounded(), (0.8 * alto).rounded()))
                    let botao = sorteia(doBotao, (60, 200), (24, 60))
                    let lugar = Lugar(
                        .pedindoConfirmacao, em: a, envio: envio, botao: botao, altura: altura)
                    var erro: String? = nil

                    // A regra: o pedido é o mesmo de quando só a parte que está no monitor é
                    // dada, com o dedo no centro do botão inteiro. Para o envio cortado pela borda,
                    // vale até a #190, que muda a etiqueta do envio que o recorte não mostra
                    // inteiro.
                    var soOVisivel = Lugar(
                        .pedindoConfirmacao, em: a, envio: envio.flatMap { noMonitor($0, a) },
                        botao: botao.flatMap { noMonitor($0, a) }, altura: altura)
                    soOVisivel.dedo = botao.map { CGPoint(x: $0.midX, y: $0.midY) }
                    if lugar != soOVisivel {
                        erro = "difere do pedido só com o que está no monitor"
                    }

                    // O resultado: o aviso do botão diz o que ela e a etiqueta cobrem da parte
                    // dele que está no monitor, e só um botão largo demais fica coberto.
                    let livre = botao.flatMap { comFolga($0, a) }
                    let cobre =
                        livre.map { cruza(lugar.etiqueta, $0) || cruza(lugar.cabeca, $0) } ?? false
                    if lugar.botaoCoberto != cobre { erro = "o aviso do botão não diz a verdade" }
                    if let livre, cobre, max(livre.minX - a.minX, a.maxX - livre.maxX) - 40 >= 230 {
                        erro = "um botão que deixa lugar ao lado ficou coberto"
                    }
                    // O recorte fica dentro do monitor e livre. Sem o aviso do envio coberto, ele
                    // é todo o envio que está no monitor. Com o aviso, a etiqueta vai inteira.
                    let inteiro = envio.flatMap { comFolga($0, a) }
                    if let recorte = lugar.recorte,
                        !dentro(recorte, a) || cruza(lugar.etiqueta, recorte)
                            || cruza(lugar.cabeca, recorte)
                    {
                        erro = "o recorte saiu do monitor ou ficou coberto"
                    }
                    if !lugar.envioCoberto, lugar.recorte != inteiro {
                        erro = "sem o aviso, o recorte não é o envio que está no monitor"
                    }
                    if lugar.envioCoberto, lugar.formato != .inteira {
                        erro = "o envio ficou coberto sem a etiqueta inteira"
                    }
                    // O aviso do envio diz se ela ou a etiqueta cobrem o envio que está no
                    // monitor. O recorte que sobra é parte desse envio, com a mesma altura.
                    let cobreOEnvio =
                        inteiro.map { cruza(lugar.etiqueta, $0) || cruza(lugar.cabeca, $0) }
                        ?? false
                    if lugar.envioCoberto != cobreOEnvio {
                        erro = "o aviso do envio não diz a verdade"
                    }
                    if lugar.envioCoberto, let recorte = lugar.recorte, let inteiro,
                        recorte.minX < inteiro.minX - 1e-9 || recorte.maxX > inteiro.maxX + 1e-9
                            || recorte.minY != inteiro.minY || recorte.height != inteiro.height
                    {
                        erro = "o recorte que sobrou não é parte do envio"
                    }
                    if !dentro(lugar.etiqueta, a) || lugar.cabeca.minX < a.minX
                        || lugar.cabeca.maxX > a.maxX || lugar.cabeca.minY < a.minY
                    {
                        erro = "ela ou a etiqueta saíram do monitor"
                    }
                    // O Dock e o alvo do passo não entram no pedido. Aqui eles ficam embaixo da
                    // etiqueta e da cabeça, ao contrário, ou o Dock no pé do monitor com o alvo no
                    // canto de cima. Só quando o pedido vai para o canto, sem nada para deixar
                    // livre, o Dock conta, como nos outros estados.
                    let (doca, alvo): (CGRect, CGRect) =
                        switch casos % 3 {
                        case 0: (lugar.etiqueta, lugar.cabeca)
                        case 1: (lugar.cabeca, lugar.etiqueta)
                        default:
                            (
                                CGRect(x: a.minX, y: a.maxY - 70, width: a.width, height: 62),
                                CGRect(x: a.minX, y: a.minY, width: 300, height: 200)
                            )
                        }
                    let comOsDois = Lugar(
                        .pedindoConfirmacao, em: a, doca: doca, alvo: alvo, envio: envio,
                        botao: botao, altura: altura)
                    var semOsDois = lugar
                    if inteiro == nil, livre == nil {
                        semOsDois = Lugar(.concluido, em: a, doca: doca, altura: altura)
                        semOsDois.dedo = lugar.dedo
                    }
                    if comOsDois != semOsDois {
                        erro = "o Dock ou o alvo do passo mudaram o pedido"
                    }

                    casos += 1
                    cobertos += cobre ? 1 : 0
                    enviosCobertos += lugar.envioCoberto ? 1 : 0
                    noCanto += inteiro == nil && livre == nil ? 1 : 0
                    if let inteiro, let livre {
                        let (de, ate) = (lugar.etiqueta.minX, lugar.etiqueta.maxX)
                        let entre =
                            (livre.maxX <= de && ate <= inteiro.minX)
                            || (inteiro.maxX <= de && ate <= livre.minX)
                        noVao += entre ? 1 : 0
                    }
                    formatos.insert(lugar.formato)
                    if let erro {
                        erros += 1
                        if primeiro.isEmpty {
                            primeiro =
                                "\(erro): monitor \(a), envio \(String(describing: envio)), "
                                + "botão \(String(describing: botao)): \(lugar)"
                        }
                    }
                }
            }
        }
        #expect(casos == formas.count * formas.count * vezes && foraDaForma == 0)
        #expect(erros == 0, "\(erros) de \(casos) casos. O primeiro: \(primeiro)")
        #expect(cobertos > 0 && enviosCobertos > 0 && noCanto > 0 && noVao > 0)
        #expect(formatos.count == 3)
    }
}

@Suite("Lugar num monitor fora da origem")
struct LugarForaDaOrigemTests {
    /// Verdadeiro se `la` é `aqui` deslocado de `dx` e `dy`.
    private func deslocado(_ la: Lugar, _ aqui: Lugar, _ dx: CGFloat, _ dy: CGFloat) -> Bool {
        func ponto(_ p: CGPoint?, _ q: CGPoint?) -> Bool {
            guard let p, let q else { return p == nil && q == nil }
            return perto(p.x, q.x + dx) && perto(p.y, q.y + dy)
        }
        func caixa(_ r: CGRect?, _ s: CGRect?) -> Bool {
            guard let r, let s else { return r == nil && s == nil }
            return perto(
                r, CGRect(x: s.minX + dx, y: s.minY + dy, width: s.width, height: s.height))
        }
        return ponto(la.rosto, aqui.rosto) && perto(la.tamanho, aqui.tamanho)
            && caixa(la.etiqueta, aqui.etiqueta) && la.formato == aqui.formato
            && caixa(la.recorte, aqui.recorte) && ponto(la.dedo, aqui.dedo)
            && la.envioCoberto == aqui.envioCoberto && la.botaoCoberto == aqui.botaoCoberto
    }

    @Test("Num monitor vizinho, o lugar é o mesmo do monitor principal, deslocado junto com ele")
    func monitorVizinho() {
        // Monitores à direita, à esquerda, embaixo e em cima do principal, e dois na diagonal.
        let vizinhos: [(CGFloat, CGFloat)] = [
            (1440, 0), (-1280, 0), (0, 900), (0, -1080), (-1920, -180), (1440, 330),
        ]
        typealias Caso = (doca: CGRect?, alvo: CGRect?, envio: CGRect?, botao: CGRect?)
        var casos: [Caso] = [(nil, nil, nil, nil)]
        // O Dock de `comDock` e os alvos de `comAlvo`, sem Dock e com ele.
        for (_, x, largura, _, _) in comDock {
            casos.append((CGRect(x: x, y: 830, width: largura, height: 62), nil, nil, nil))
        }
        let noMeio = CGRect(x: 420, y: 830, width: 600, height: 62)
        for (x, y, largura, altura, _, _) in comAlvo {
            let alvo = CGRect(x: x, y: y, width: largura, height: altura)
            casos.append((nil, alvo, nil, nil))
            casos.append((noMeio, alvo, nil, nil))
        }
        let pedidos: [(CGRect?, CGRect?)] = [
            // Ao lado do envio, de cada lado, e com a cabeça encolhida.
            (CGRect(x: 634, y: 140, width: 749, height: 450), nil),
            (CGRect(x: 58, y: 140, width: 749, height: 450), nil),
            (CGRect(x: 300, y: 140, width: 1100, height: 500), nil),
            // Por cima do envio, à direita e à esquerda.
            (CGRect(x: 40, y: 160, width: 1360, height: 600), nil),
            (CGRect(x: 100, y: 160, width: 1340, height: 600), nil),
            // Com botão: ao lado dos dois, no vão, por cima do envio longe do botão, de cada
            // lado, e com o botão largo demais.
            (
                CGRect(x: 700, y: 200, width: 600, height: 400),
                CGRect(x: 300, y: 150, width: 90, height: 30)
            ),
            (
                CGRect(x: 700, y: 200, width: 600, height: 500),
                CGRect(x: 40, y: 60, width: 90, height: 32)
            ),
            (
                CGRect(x: 40, y: 160, width: 1360, height: 600),
                CGRect(x: 1280, y: 700, width: 100, height: 36)
            ),
            (
                CGRect(x: 40, y: 160, width: 1360, height: 600),
                CGRect(x: 60, y: 100, width: 90, height: 32)
            ),
            (
                CGRect(x: 1000, y: 100, width: 400, height: 350),
                CGRect(x: 262, y: 600, width: 910, height: 44)
            ),
            // Só com o botão, comum e largo demais.
            (nil, CGRect(x: 800, y: 500, width: 90, height: 32)),
            (nil, CGRect(x: 262, y: 600, width: 910, height: 36)),
            // Com parte fora do monitor e com um dos dois todo fora.
            (
                CGRect(x: -400, y: 200, width: 700, height: 300),
                CGRect(x: 1390, y: 400, width: 200, height: 36)
            ),
            (
                CGRect(x: 700, y: 200, width: 600, height: 400),
                CGRect(x: -200, y: 300, width: 90, height: 32)
            ),
            (
                CGRect(x: 1500, y: 100, width: 400, height: 300),
                CGRect(x: 800, y: 500, width: 90, height: 32)
            ),
        ]
        for (envio, botao) in pedidos { casos.append((nil, nil, envio, botao)) }
        var vistos = 0
        var erros = 0
        var primeiro = ""
        for (largura, alto) in telas {
            let a = area(largura, alto)
            // Os casos são escritos para 1440 por 900. Nos outros monitores, encolhem na mesma
            // proporção, em múltiplos de meio ponto.
            func naTela(_ r: CGRect) -> CGRect {
                func meio(_ v: CGFloat, _ f: CGFloat) -> CGFloat { (2 * v * f).rounded() / 2 }
                let (fx, fy) = (largura / 1440, alto / 900)
                return CGRect(
                    x: meio(r.minX, fx), y: meio(r.minY, fy), width: meio(r.width, fx),
                    height: meio(r.height, fy))
            }
            for expressao in Expressao.allCases {
                for caso in casos {
                    let (doca, alvo) = (caso.doca.map(naTela), caso.alvo.map(naTela))
                    let (envio, botao) = (caso.envio.map(naTela), caso.botao.map(naTela))
                    for altura in [comum, doPedido] as [Lugar.Altura] {
                        let aqui = Lugar(
                            expressao, em: a, doca: doca, alvo: alvo, envio: envio, botao: botao,
                            altura: altura)
                        for (dx, dy) in vizinhos {
                            func anda(_ r: CGRect) -> CGRect {
                                CGRect(
                                    x: r.minX + dx, y: r.minY + dy, width: r.width,
                                    height: r.height)
                            }
                            let la = Lugar(
                                expressao, em: anda(a), doca: doca.map(anda), alvo: alvo.map(anda),
                                envio: envio.map(anda), botao: botao.map(anda), altura: altura)
                            vistos += 1
                            if !deslocado(la, aqui, dx, dy) {
                                erros += 1
                                if primeiro.isEmpty {
                                    let dados = [doca, alvo, envio, botao].map {
                                        String(describing: $0)
                                    }
                                    primeiro =
                                        "\(expressao) em \(anda(a)), Dock, alvo, envio e botão "
                                        + "\(dados): \(la). No principal: \(aqui)"
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(casos.count == 58 && vistos == 5 * 12 * 58 * 2 * 6)
        #expect(erros == 0, "\(erros) de \(vistos) casos. O primeiro: \(primeiro)")
    }
}
