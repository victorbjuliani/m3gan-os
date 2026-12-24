import Foundation
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// O monitor principal inventado: 1440 por 900 pontos, com a barra de menus de 25. As medidas de
/// entrada têm a origem embaixo, como o macOS as informa.
private let principal = CGRect(x: 0, y: 0, width: 1440, height: 900)
/// Um segundo monitor à esquerda, mais alto, com a borda de baixo 300 pontos abaixo da do
/// principal.
private let segundo = CGRect(x: -1920, y: -300, width: 1920, height: 1080)

private func r(_ x: CGFloat, _ y: CGFloat, _ largura: CGFloat, _ altura: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: largura, height: altura)
}

private func monitor(_ tela: CGRect, _ visivel: CGRect) -> AreaDoMonitor {
    AreaDoMonitor(tela: tela, visivel: visivel, principal: principal.height)
}

@Suite("Área de cada monitor")
struct AreaDoMonitorTests {
    @Test("Com o Dock embaixo, a área vai inteira e a faixa do Dock vai à parte")
    func dockEmbaixo() {
        let m = monitor(principal, r(0, 70, 1440, 805))
        #expect(m.area == r(0, 25, 1440, 875))
        #expect(m.doca == r(0, 830, 1440, 70))
    }

    @Test("Com o Dock à esquerda, a área vai sem a faixa dele")
    func dockAEsquerda() {
        let m = monitor(principal, r(64, 0, 1376, 875))
        #expect(m.area == r(64, 25, 1376, 875))
        #expect(m.doca == nil)
    }

    @Test("Com o Dock à direita, a área vai sem a faixa dele")
    func dockADireita() {
        let m = monitor(principal, r(0, 0, 1376, 875))
        #expect(m.area == r(0, 25, 1376, 875))
        #expect(m.doca == nil)
    }

    @Test(
        "Com o Dock fora da vista, a faixa fina que sobra na borda não conta",
        arguments: [r(0, 4, 1440, 871), r(4, 0, 1436, 875), r(0, 0, 1436, 875)])
    func dockForaDaVista(_ visivel: CGRect) {
        let m = monitor(principal, visivel)
        #expect(m.area == r(0, 25, 1440, 875))
        #expect(m.doca == nil)
    }

    @Test("Sem Dock e sem barra de menus, a área é o monitor inteiro")
    func semNada() {
        let m = monitor(principal, principal)
        #expect(m.area == r(0, 0, 1440, 900))
        #expect(m.doca == nil)
    }

    @Test("A faixa conta como Dock a partir de 12 pontos")
    func limite() {
        // Embaixo.
        #expect(monitor(principal, r(0, 12, 1440, 863)).doca == r(0, 888, 1440, 12))
        #expect(monitor(principal, r(0, 11.5, 1440, 863.5)).doca == nil)
        // À esquerda.
        #expect(monitor(principal, r(12, 0, 1428, 875)).area == r(12, 25, 1428, 875))
        #expect(monitor(principal, r(11.5, 0, 1428.5, 875)).area == r(0, 25, 1440, 875))
        // À direita.
        #expect(monitor(principal, r(0, 0, 1428, 875)).area == r(0, 25, 1428, 875))
        #expect(monitor(principal, r(0, 0, 1428.5, 875)).area == r(0, 25, 1440, 875))
    }

    @Test("Num segundo monitor, as medidas saem a partir do alto do principal")
    func segundoMonitor() {
        // Barra de menus de 25 e Dock de 70 embaixo.
        let embaixo = monitor(segundo, r(-1920, -230, 1920, 985))
        #expect(embaixo.area == r(-1920, 145, 1920, 1055))
        #expect(embaixo.doca == r(-1920, 1130, 1920, 70))
        // Dock de 64 à esquerda e, depois, à direita.
        #expect(monitor(segundo, r(-1856, -300, 1856, 1055)).area == r(-1856, 145, 1856, 1055))
        #expect(monitor(segundo, r(-1920, -300, 1856, 1055)).area == r(-1920, 145, 1856, 1055))
    }

    @Test("Num monitor acima do principal, o y sai negativo")
    func monitorAcima() {
        let m = monitor(r(200, 900, 1280, 720), r(200, 900, 1280, 695))
        #expect(m.area == r(200, -695, 1280, 695))
        #expect(m.doca == nil)
    }
}
