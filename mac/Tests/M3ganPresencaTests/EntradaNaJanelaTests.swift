import Foundation
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Um controle inventado, de 100 por 40 pontos.
private let botao = CGRect(x: 300, y: 200, width: 100, height: 40)

private func aceita(_ x: CGFloat, _ y: CGFloat, _ controles: [CGRect] = [botao]) -> Bool {
    EntradaNaJanela.aceitaMouse(ponteiro: CGPoint(x: x, y: y), controles: controles)
}

@Suite("Quem recebe o clique na janela transparente")
struct QuemRecebeOCliqueTests {
    @Test("Com o ponteiro dentro de um controle, a janela aceita o mouse")
    func dentroDoControle() {
        #expect(aceita(350, 220))
    }

    @Test("Nas quatro bordas do controle, a janela aceita o mouse")
    func nasBordas() {
        #expect(aceita(300, 220))
        #expect(aceita(400, 220))
        #expect(aceita(350, 200))
        #expect(aceita(350, 240))
    }

    @Test("A folga de 2 pontos em volta do controle conta, nos quatro lados")
    func naFolga() {
        #expect(aceita(298, 220))
        #expect(aceita(402, 220))
        #expect(aceita(350, 198))
        #expect(aceita(350, 242))
    }

    @Test("Passando da folga, o clique vai para o app de baixo")
    func foraDaFolga() {
        #expect(!aceita(297.5, 220))
        #expect(!aceita(402.5, 220))
        #expect(!aceita(350, 197.5))
        #expect(!aceita(350, 242.5))
    }

    @Test("Estar na faixa do controle num eixo só não basta")
    func umEixoSo() {
        #expect(!aceita(350, 500))
        #expect(!aceita(900, 220))
    }

    @Test("Sem controle nenhum, a janela nunca aceita o mouse")
    func semControles() {
        #expect(!aceita(350, 220, []))
    }

    @Test("Com mais de um controle, basta o ponteiro estar em cima de um deles")
    func variosControles() {
        let outro = CGRect(x: 600, y: 200, width: 100, height: 40)
        #expect(aceita(350, 220, [botao, outro]))
        #expect(aceita(650, 220, [botao, outro]))
        #expect(!aceita(500, 220, [botao, outro]))
    }

    @Test("Um controle sem largura ou sem altura não aceita o mouse nem na folga")
    func semTamanho() {
        #expect(!aceita(300, 220, [CGRect(x: 300, y: 200, width: 0, height: 40)]))
        #expect(!aceita(350, 200, [CGRect(x: 300, y: 200, width: 100, height: 0)]))
    }

    @Test("Um ponteiro sem posição válida não liga o mouse da janela")
    func ponteiroInvalido() {
        #expect(!aceita(.nan, 220))
        #expect(!aceita(350, .infinity))
    }
}

@Suite("Clique e tecla que o próprio app enviou")
struct EntradaDoProprioAppTests {
    @Test("O que chega com a marca do app é do próprio app")
    func comAMarca() {
        #expect(EntradaNaJanela.doProprioApp(marca: EntradaNaJanela.marca))
    }

    @Test("O que a pessoa faz chega sem marca e não é do app")
    func daPessoa() {
        #expect(!EntradaNaJanela.doProprioApp(marca: 0))
        #expect(EntradaNaJanela.marca != 0)
    }

    @Test("A marca de outro programa não é a do app")
    func deOutroPrograma() {
        #expect(!EntradaNaJanela.doProprioApp(marca: EntradaNaJanela.marca + 1))
        #expect(!EntradaNaJanela.doProprioApp(marca: 1))
    }
}
