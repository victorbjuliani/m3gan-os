import Foundation
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private func perto(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-9 }

private func perto(_ a: CGPoint, _ b: CGPoint) -> Bool { perto(a.x, b.x) && perto(a.y, b.y) }

private func distancia(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
}

/// O braço de um rosto de 100 pt com o centro em (5, -33). O ombro dele cai na origem: 0,05 de
/// 100 à esquerda do centro e 0,33 de 100 abaixo. Assim os casos de limite têm contas exatas.
private func doOmbroNaOrigem(_ ponto: CGPoint, _ gesto: Braco.Gesto) -> Braco? {
    Braco(rosto: p(5, -33), tamanho: 100, ponto: ponto, gesto: gesto)
}

/// O que a conta do protótipo aprovado dá para um rosto e um ponto inventados, com a escala 1.
private struct Caso: Sendable, CustomTestStringConvertible {
    var nota: String
    var rosto: CGPoint
    var tamanho: CGFloat
    var ponto: CGPoint
    var gesto: Braco.Gesto
    var ombro: CGPoint
    var cotovelo: CGPoint
    var punho: CGPoint
    var dedo: CGPoint
    var direcao: CGPoint
    var virada: Bool

    var testDescription: String { nota }
}

/// Os cinco primeiros saíram da função `braco` da versão 4 do protótipo. Os dois últimos, da
/// mesma função no quadro do botão largo, com o rosto e o botão de dois quadros dele em que ela
/// fica abaixo do botão.
private let casos = [
    Caso(
        nota: "trabalhando, alvo à esquerda do rosto", rosto: p(1300, 714), tamanho: 300,
        ponto: p(400, 500), gesto: .noAlvo, ombro: p(1285, 813),
        cotovelo: p(872.5, 234.707358309), punho: p(483.708213628, 453.0006918),
        dedo: p(400, 500), direcao: p(-0.871960559, 0.489576127), virada: true),
    Caso(
        nota: "trabalhando, alvo à direita do rosto", rosto: p(300, 400), tamanho: 300,
        ponto: p(1100, 380), gesto: .noAlvo, ombro: p(285, 499),
        cotovelo: p(722.5, 142.325941004), punho: p(1018.760567773, 328.851640774),
        dedo: p(1100, 380), direcao: p(0.846244086, 0.532795409), virada: false),
    Caso(
        nota: "trabalhando, alvo acima do rosto", rosto: p(1300, 714), tamanho: 300,
        ponto: p(1250, 120), gesto: .noAlvo, ombro: p(1285, 813),
        cotovelo: p(1297.5, -86.531986117), punho: p(1271.517164542, 26.442468876),
        dedo: p(1250, 120), direcao: p(-0.224137131, 0.974557616), virada: true),
    Caso(
        nota: "trabalhando, alvo abaixo do rosto", rosto: p(700, 300), tamanho: 300,
        ponto: p(760, 820), gesto: .noAlvo, ombro: p(685, 399),
        cotovelo: p(752.5, 256.369197606), punho: p(758.72268112, 724.008497999),
        dedo: p(760, 820), direcao: p(0.013305405, 0.999911479), virada: false),
    Caso(
        nota: "no pedido, com o dedo no ar por cima", rosto: p(228, 250), tamanho: 400,
        ponto: p(980, 600), gesto: .noAr(porBaixo: false), ombro: p(208, 382),
        cotovelo: p(624, 150.237146454), punho: p(919.430556609, 513.519515796),
        dedo: p(980, 588), direcao: p(0.630931702, 0.775838377), virada: false),
    Caso(
        nota: "no pedido, por baixo, num monitor de 900 por 720", rosto: p(672, 314.5),
        tamanho: 390, ponto: p(432, 134.5), gesto: .noAr(porBaixo: true),
        ombro: p(652.5, 443.2), cotovelo: p(512.25, 257.399064919),
        punho: p(488.279074817, 224.273168495), dedo: p(432, 146.5),
        direcao: p(-0.586240363, -0.810137172), virada: true),
    Caso(
        nota: "no pedido, por baixo, num monitor de 1280 por 800", rosto: p(1051.9, 361.05),
        tamanho: 523, ponto: p(614.4, 134.5), gesto: .noAr(porBaixo: true),
        ombro: p(1025.75, 533.64), cotovelo: p(790.075, 315.963146994),
        punho: p(683.49281704, 213.149700926), dedo: p(614.4, 146.5),
        direcao: p(-0.719716844, -0.694267718), virada: true),
]

@Suite("Braço")
struct BracoTests {
    @Test("Os pontos são os do protótipo aprovado", arguments: casos)
    fileprivate func doPrototipo(_ caso: Caso) throws {
        let braco = try #require(
            Braco(rosto: caso.rosto, tamanho: caso.tamanho, ponto: caso.ponto, gesto: caso.gesto))
        #expect(perto(braco.ombro, caso.ombro), "ombro em \(braco.ombro)")
        #expect(perto(braco.cotovelo, caso.cotovelo), "cotovelo em \(braco.cotovelo)")
        #expect(perto(braco.punho, caso.punho), "punho em \(braco.punho)")
        #expect(perto(braco.dedo, caso.dedo), "dedo em \(braco.dedo)")
        #expect(perto(braco.direcao, caso.direcao), "direção \(braco.direcao)")
        #expect(braco.virada == caso.virada)
    }

    @Test("Trabalhando, a ponta do dedo fica no ponto. No pedido, fica a 12 pt dele, no ar")
    func dedoDeCadaGesto() throws {
        let (rosto, ponto) = (p(228, 650), p(980, 300))
        let dedo = { (gesto: Braco.Gesto) throws -> CGPoint in
            try #require(Braco(rosto: rosto, tamanho: 400, ponto: ponto, gesto: gesto)).dedo
        }
        #expect(try dedo(.noAlvo) == p(980, 300))
        #expect(try dedo(.noAr(porBaixo: false)) == p(980, 288))
        #expect(try dedo(.noAr(porBaixo: true)) == p(980, 312))
    }

    @Test("O punho fica na linha do cotovelo ao dedo, 96 pt antes da ponta")
    func punhoNaLinha() throws {
        // Do ombro na origem ao dedo em (-240, 80), por baixo, a distância é 400. O cotovelo
        // fica em (-150, 200), a 150 pt do dedo, e a direção é 3, 4 e 5.
        let braco = try #require(doOmbroNaOrigemEm(400, p(-240, 68), .noAr(porBaixo: true)))
        #expect(braco.cotovelo == p(-150, 200))
        #expect(braco.dedo == p(-240, 80))
        #expect(perto(braco.direcao, p(-0.6, -0.8)))
        #expect(perto(braco.punho, p(-182.4, 156.8)))
        #expect(perto(distancia(braco.punho, braco.dedo), 96))
    }

    @Test("Com o dedo à esquerda do cotovelo, a mão é desenhada virada")
    func maoVirada() throws {
        // O cotovelo fica 30 pt à direita do meio do caminho. Com o dedo 60 pt à direita do
        // ombro, os dois ficam no mesmo x, e a mão aponta para cima sem virar.
        let esquerda = try #require(doOmbroNaOrigem(p(59, -400), .noAlvo))
        let emCima = try #require(doOmbroNaOrigem(p(60, -400), .noAlvo))
        let direita = try #require(doOmbroNaOrigem(p(61, -400), .noAlvo))
        #expect(esquerda.cotovelo.x == 59.5 && esquerda.virada)
        #expect(emCima.cotovelo.x == 60 && !emCima.virada)
        #expect(emCima.direcao == p(0, 1))
        #expect(direita.cotovelo.x == 60.5 && !direita.virada)
    }

    @Test("Por cima, o cotovelo sobe a partir do mais alto entre o ombro e o dedo")
    func subidaDoCotovelo() throws {
        // O dedo 150 pt à direita do ombro e 200 acima ou abaixo dele: a distância é 250, e o
        // cotovelo sobe 40 pt mais 0,24 de 250, que dão 100. O meio do caminho fica em 75, e o
        // cotovelo, 30 pt à direita.
        let acima = try #require(doOmbroNaOrigem(p(150, -200), .noAlvo))
        let abaixo = try #require(doOmbroNaOrigem(p(150, 200), .noAlvo))
        #expect(acima.cotovelo == p(105, -300))
        #expect(abaixo.cotovelo == p(105, -100))
    }

    @Test("Por baixo, o cotovelo e o punho ficam abaixo da ponta do dedo", arguments: casos)
    fileprivate func porBaixo(_ caso: Caso) throws {
        guard caso.gesto == .noAr(porBaixo: true) else { return }
        let braco = try #require(
            Braco(rosto: caso.rosto, tamanho: caso.tamanho, ponto: caso.ponto, gesto: caso.gesto))
        #expect(braco.cotovelo.y > braco.dedo.y)
        #expect(braco.punho.y > braco.dedo.y)
        // Por cima, com os mesmos pontos, o cotovelo fica acima do dedo.
        let porCima = try #require(
            Braco(
                rosto: caso.rosto, tamanho: caso.tamanho, ponto: caso.ponto,
                gesto: .noAr(porBaixo: false)))
        #expect(porCima.cotovelo.y < porCima.dedo.y)
    }

    @Test("Por baixo, o cotovelo fica 30 pt para o lado em que o dedo está")
    func ladoDoCotoveloPorBaixo() throws {
        let esquerda = try #require(doOmbroNaOrigem(p(-204, -97), .noAr(porBaixo: true)))
        let direita = try #require(doOmbroNaOrigem(p(204, -97), .noAr(porBaixo: true)))
        // Com o dedo no x do ombro, o cotovelo vai para a direita, como no protótipo.
        let noMeio = try #require(doOmbroNaOrigem(p(0, -400), .noAr(porBaixo: true)))
        #expect(esquerda.cotovelo.x == -132 && esquerda.virada)
        #expect(direita.cotovelo.x == 132 && !direita.virada)
        #expect(noMeio.cotovelo.x == 30 && noMeio.virada)
    }

    @Test("Por baixo, o cotovelo desce o maior entre 70 pt e 0,3 da distância")
    func descidaDoCotovelo() throws {
        // Do ombro em (0, 400) ao dedo em (-200, 300), a distância é menor do que 233,3, e
        // 0,3 dela dá menos de 70.
        let curta = try #require(doOmbroNaOrigemEm(400, p(-200, 288), .noAr(porBaixo: true)))
        #expect(curta.dedo == p(-200, 300))
        #expect(curta.cotovelo == p(-130, 370))
        // Ao dedo em (-240, 80), a distância é 400, e 0,3 dela dá 120.
        let longa = try #require(doOmbroNaOrigemEm(400, p(-240, 68), .noAr(porBaixo: true)))
        #expect(longa.cotovelo == p(-150, 200))
    }

    @Test("Por baixo, o cotovelo não desce além de 20 pt acima do ombro")
    func tetoDoCotoveloPorBaixo() throws {
        // O dedo fica 85 pt acima do ombro. Os 70 pt de descida levariam o cotovelo a 15 pt do
        // ombro, e ele para a 20.
        let braco = try #require(doOmbroNaOrigem(p(-204, -97), .noAr(porBaixo: true)))
        #expect(braco.dedo == p(-204, -85))
        #expect(braco.cotovelo == p(-132, -20))
    }

    @Test("Por baixo, se o cotovelo não ficaria abaixo do dedo, não há braço")
    func cotoveloQueNaoFicaAbaixo() throws {
        // Com o dedo 20 pt acima do ombro, o cotovelo ficaria na altura dele.
        #expect(doOmbroNaOrigem(p(-400, -32), .noAr(porBaixo: true)) == nil)
        #expect(doOmbroNaOrigem(p(-400, 300), .noAr(porBaixo: true)) == nil)
        // Meio ponto mais acima, o cotovelo já fica abaixo do dedo.
        let braco = try #require(doOmbroNaOrigem(p(-400, -32.5), .noAr(porBaixo: true)))
        #expect(braco.dedo == p(-400, -20.5))
        #expect(braco.cotovelo == p(-230, -20))
        // Por cima, os mesmos pontos têm braço.
        #expect(doOmbroNaOrigem(p(-400, -32), .noAr(porBaixo: false)) != nil)
        #expect(doOmbroNaOrigem(p(-400, 300), .noAr(porBaixo: false)) != nil)
    }

    @Test("Sem lugar para os 96 pt da mão entre o cotovelo e o dedo, não há braço")
    func maoQueNaoCabe() throws {
        // Por baixo, com o cotovelo em (-136, -20) e o dedo em (-212, -77): 76 e 57 dão 95.
        #expect(doOmbroNaOrigem(p(-212, -89), .noAr(porBaixo: true)) == nil)
        // Com o cotovelo em (-132, -20) e o dedo em (-204, -85): 72 e 65 dão 97.
        let folgado = try #require(doOmbroNaOrigem(p(-204, -97), .noAr(porBaixo: true)))
        #expect(perto(distancia(folgado.cotovelo, folgado.punho), 1))
        // Por cima, com o dedo 60 pt à direita do ombro, o cotovelo fica bem acima do dedo. A
        // esta altura a distância entre os dois dá 96 sem resto: a mão cabe, e o punho fica no
        // cotovelo.
        let justo = try #require(doOmbroNaOrigem(p(60, -225.4871270038367), .noAlvo))
        #expect(justo.cotovelo == p(60, -321.4871270038367))
        #expect(justo.punho == justo.cotovelo)
        // No número seguinte para baixo, o dedo fica mais perto do ombro e a mão deixa de caber.
        #expect(doOmbroNaOrigem(p(60, -225.48712700383666), .noAlvo) == nil)
        #expect(doOmbroNaOrigem(p(60, -80), .noAr(porBaixo: false)) == nil)
    }

    @Test("Com número que não é finito ou com o rosto sem tamanho, não há braço")
    func entradaInvalida() {
        let (rosto, ponto) = (p(1300, 714), p(400, 500))
        // Cada número vem bom ou de um dos três jeitos ruins. Só com os cinco bons há braço.
        let jeitos: [CGFloat?] = [nil, .nan, .infinity, -.infinity]
        for gesto in [Braco.Gesto.noAlvo, .noAr(porBaixo: false), .noAr(porBaixo: true)] {
            for combinacao in 0..<1024 {
                let n = (0..<5).map { jeitos[(combinacao >> (2 * $0)) & 3] }
                let braco = Braco(
                    rosto: p(n[0] ?? rosto.x, n[1] ?? rosto.y), tamanho: n[2] ?? 300,
                    ponto: p(n[3] ?? ponto.x, n[4] ?? ponto.y), gesto: gesto)
                #expect((braco != nil) == (combinacao == 0), Comment(rawValue: "\(n), \(gesto)"))
            }
        }
        #expect(Braco(rosto: rosto, tamanho: 0, ponto: ponto, gesto: .noAlvo) == nil)
        #expect(Braco(rosto: rosto, tamanho: -300, ponto: ponto, gesto: .noAlvo) == nil)
        #expect(Braco(rosto: rosto, tamanho: 0.5, ponto: ponto, gesto: .noAlvo) != nil)
        // Números finitos tão grandes que a distância deixa de ser finita.
        let enorme = CGFloat.greatestFiniteMagnitude
        #expect(Braco(rosto: rosto, tamanho: 300, ponto: p(enorme, 500), gesto: .noAlvo) == nil)
        #expect(Braco(rosto: p(-enorme, 714), tamanho: 300, ponto: ponto, gesto: .noAlvo) == nil)
        #expect(
            Braco(rosto: rosto, tamanho: 300, ponto: p(400, -enorme), gesto: .noAr(porBaixo: true))
                == nil)
    }

    @Test("Com números finitos enormes, o braço que sai só traz números finitos")
    func numerosEnormes() throws {
        let finito = { (braco: Braco) in
            [braco.ombro, braco.cotovelo, braco.punho, braco.dedo, braco.direcao]
                .allSatisfy { $0.x.isFinite && $0.y.isFinite }
        }
        // Por baixo, com o dedo a 2e154 pt do ombro, a distância entre os dois estoura, e o
        // teto do cotovelo a descarta: o braço sai, com o cotovelo no teto e a conta certa.
        let longe = try #require(doOmbroNaOrigem(p(-2e154, -100), .noAr(porBaixo: true)))
        #expect(longe.cotovelo == p(-1e154, -20))
        #expect(longe.dedo == p(-2e154, -88))
        #expect(longe.virada && finito(longe))
        // Por cima, a mesma distância estoura e não há braço.
        #expect(doOmbroNaOrigem(p(-2e154, -100), .noAr(porBaixo: false)) == nil)
        // Cada número, sozinho, com cada tamanho e cada sinal, nos três gestos.
        let (rosto, ponto) = (p(1300, 714), p(400, 500))
        let enormes: [CGFloat] = [1e150, 1e153, 2e154, 1e200, 1e300, .greatestFiniteMagnitude]
        let trocas = (0..<5).flatMap { qual in enormes.flatMap { [(qual, $0), (qual, -$0)] } }
        var (com, sem) = (0, 0)
        for gesto in [Braco.Gesto.noAlvo, .noAr(porBaixo: false), .noAr(porBaixo: true)] {
            for (qual, enorme) in trocas {
                var n: [CGFloat] = [rosto.x, rosto.y, 300, ponto.x, ponto.y]
                n[qual] = enorme
                guard
                    let braco = Braco(
                        rosto: p(n[0], n[1]), tamanho: n[2], ponto: p(n[3], n[4]), gesto: gesto)
                else {
                    sem += 1
                    continue
                }
                com += 1
                #expect(finito(braco), Comment(rawValue: "\(n), \(gesto)"))
            }
        }
        #expect(com > 0 && sem > 0, "\(com) com braço e \(sem) sem")
    }

    @Test("Em qualquer ponto, o braço que existe fecha as contas")
    func varredura() {
        let rosto = p(700, 450)
        // Quantos pontos da grade têm braço e quantos não têm, em cada gesto.
        let esperados: [(Braco.Gesto, com: Int, sem: Int)] = [
            (.noAlvo, 1483, 36), (.noAr(porBaixo: false), 1483, 36),
            (.noAr(porBaixo: true), 762, 757),
        ]
        for (gesto, comBraco, semBraco) in esperados {
            var (com, sem) = (0, 0)
            for x in stride(from: CGFloat(-200), through: 1600, by: 37) {
                for y in stride(from: CGFloat(-150), through: 1100, by: 41) {
                    let nota = Comment(rawValue: "\(gesto), ponto em (\(x), \(y))")
                    guard
                        let braco = Braco(rosto: rosto, tamanho: 300, ponto: p(x, y), gesto: gesto)
                    else {
                        sem += 1
                        continue
                    }
                    com += 1
                    let afastado: CGFloat =
                        switch gesto {
                        case .noAlvo: 0
                        case .noAr(let baixo): baixo ? 12 : -12
                        }
                    #expect(braco.ombro == p(685, 549), nota)
                    #expect(braco.dedo == p(x, y + afastado), nota)
                    #expect(
                        perto(distancia(p(0, 0), braco.direcao), 1), nota)
                    #expect(
                        perto(
                            braco.punho,
                            p(
                                braco.dedo.x - 96 * braco.direcao.x,
                                braco.dedo.y - 96 * braco.direcao.y)),
                        nota)
                    // A mão cabe: o punho fica entre o cotovelo e o dedo.
                    let ate = distancia(braco.cotovelo, braco.dedo)
                    #expect(ate >= 96, nota)
                    #expect(perto(distancia(braco.cotovelo, braco.punho), ate - 96), nota)
                    #expect(braco.virada == (braco.dedo.x < braco.cotovelo.x), nota)
                    if gesto == .noAr(porBaixo: true) {
                        #expect(
                            braco.cotovelo.y > braco.dedo.y && braco.punho.y > braco.dedo.y, nota)
                        #expect(braco.cotovelo.y <= braco.ombro.y - 20, nota)
                    } else {
                        #expect(braco.cotovelo.y < min(braco.ombro.y, braco.dedo.y) - 40, nota)
                    }
                }
            }
            #expect(com == comBraco && sem == semBraco, "\(gesto): \(com) com braço e \(sem) sem")
        }
    }
}

/// Como `doOmbroNaOrigem`, com o ombro em (0, `y`).
private func doOmbroNaOrigemEm(_ y: CGFloat, _ ponto: CGPoint, _ gesto: Braco.Gesto) -> Braco? {
    Braco(rosto: p(5, y - 33), tamanho: 100, ponto: ponto, gesto: gesto)
}
