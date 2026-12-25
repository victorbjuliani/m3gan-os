import Foundation
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Um monitor à direita de outro, sem a barra de menus. A origem não é zero, para a conta que
/// esquecer de somá-la reprovar.
private let area = CGRect(x: 40, y: 30, width: 1440, height: 870)

private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private func canto(_ inicio: CGPoint, _ quina: CGPoint, _ fim: CGPoint) -> Moldura.Canto {
    Moldura.Canto(inicio: inicio, quina: quina, fim: fim)
}

private func dentro(_ r: CGRect, _ a: CGRect) -> Bool {
    r.minX >= a.minX && r.maxX <= a.maxX && r.minY >= a.minY && r.maxY <= a.maxY
}

/// O quadrado que a fita ocupa em volta de um ponto do meio dela.
private func fita(_ ponto: CGPoint) -> CGRect {
    let meia = Moldura.larguraDaFita / 2
    return CGRect(
        x: ponto.x - meia, y: ponto.y - meia, width: Moldura.larguraDaFita,
        height: Moldura.larguraDaFita)
}

@Suite("Moldura do trabalho")
struct MolduraTests {
    @Test("A linha e os quatro cantos têm as medidas do protótipo")
    func medidas() throws {
        let moldura = try #require(Moldura(em: area))
        // O meio da linha de 2 pt passa a 1 pt da borda.
        #expect(moldura.fio == CGRect(x: 41, y: 31, width: 1438, height: 868))
        // O meio da fita fica a 6 pt da borda, e cada braço vai até 46 pt dela.
        #expect(
            moldura.cantos == [
                canto(p(46, 76), p(46, 36), p(86, 36)),
                canto(p(1434, 36), p(1474, 36), p(1474, 76)),
                canto(p(1474, 854), p(1474, 894), p(1434, 894)),
                canto(p(86, 894), p(46, 894), p(46, 854)),
            ])
    }

    @Test("Em outro monitor, as medidas acompanham a área")
    func outroMonitor() throws {
        let moldura = try #require(Moldura(em: CGRect(x: 0, y: 24, width: 1280, height: 776)))
        #expect(moldura.fio == CGRect(x: 1, y: 25, width: 1278, height: 774))
        #expect(
            moldura.cantos == [
                canto(p(6, 70), p(6, 30), p(46, 30)),
                canto(p(1234, 30), p(1274, 30), p(1274, 70)),
                canto(p(1274, 754), p(1274, 794), p(1234, 794)),
                canto(p(46, 794), p(6, 794), p(6, 754)),
            ])
    }

    @Test("As espessuras e a listra são as do protótipo")
    func espessuras() {
        #expect(Moldura.espessuraDoFio == 2)
        #expect(Moldura.espessuraDaSombra == 4)
        #expect(Moldura.larguraDaFita == 10)
        #expect(Moldura.listra == 16)
    }

    @Test("Numa área com 92 pt ou menos de lado, não há moldura")
    func areaPequena() {
        #expect(Moldura(em: CGRect(x: 40, y: 30, width: 92, height: 500)) == nil)
        #expect(Moldura(em: CGRect(x: 40, y: 30, width: 500, height: 92)) == nil)
        #expect(Moldura(em: CGRect(x: 40, y: 30, width: 92.5, height: 500)) != nil)
        #expect(Moldura(em: CGRect(x: 40, y: 30, width: 500, height: 92.5)) != nil)
        #expect(Moldura(em: .zero) == nil)
    }

    @Test("Em qualquer monitor, a linha e a fita ficam dentro da área e os cantos não se encontram")
    func grade() throws {
        let lados: [CGFloat] = [92.5, 100, 320, 768, 900, 1440, 2560, 5120]
        for largura in lados {
            for altura in lados {
                for origem in [p(0, 0), p(40, 30), p(-1920, 25)] {
                    let a = CGRect(origin: origem, size: CGSize(width: largura, height: altura))
                    let moldura = try #require(Moldura(em: a), "\(a)")
                    // A linha, com a espessura dela, encosta na borda da área sem passar.
                    let meia = Moldura.espessuraDoFio / 2
                    #expect(moldura.fio.minX - meia == a.minX && moldura.fio.maxX + meia == a.maxX)
                    #expect(moldura.fio.minY - meia == a.minY && moldura.fio.maxY + meia == a.maxY)
                    let c = moldura.cantos
                    try #require(c.count == 4)
                    for canto in c {
                        // A fita cabe na área, e cada braço corre reto a partir da quina.
                        #expect(
                            dentro(fita(canto.inicio), a) && dentro(fita(canto.quina), a)
                                && dentro(fita(canto.fim), a), "\(a)")
                        let reto =
                            (canto.inicio.x == canto.quina.x && canto.fim.y == canto.quina.y)
                            || (canto.inicio.y == canto.quina.y && canto.fim.x == canto.quina.x)
                        #expect(reto, "\(a)")
                    }
                    // O braço de um canto acaba antes de o do vizinho começar.
                    #expect(c[0].fim.x < c[1].inicio.x && c[1].fim.y < c[2].inicio.y, "\(a)")
                    #expect(c[2].fim.x > c[3].inicio.x && c[3].fim.y > c[0].inicio.y, "\(a)")
                }
            }
        }
    }
}
