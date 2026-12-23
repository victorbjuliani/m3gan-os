import Testing

import Leitura

private let principal = Monitor(nome: "Tela do Mac", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900))

@Suite("Tipos da leitura")
struct LeituraTests {
    @Test("Um item de senha não guarda texto nenhum")
    func senha() {
        let lugar = Retangulo(x: 1, y: 2, largura: 3, altura: 4)
        let item = ItemLido.senha(lugar: lugar)
        #expect(item.tipo == .senha && item.nome.isEmpty && item.detalhe == nil && item.lugar == lugar)
    }

    @Test("Controle e texto guardam o que se vê")
    func itens() {
        let lugar = Retangulo(x: 1, y: 2, largura: 3, altura: 4)
        let campo = ItemLido.controle("campo", "ana", detalhe: "Usuário", lugar: lugar)
        #expect(campo.lugar == lugar && ItemLido.texto("a", lugar: lugar).lugar == lugar)
        #expect(campo.tipo == .controle(papel: "campo") && campo.nome == "ana" && campo.detalhe == "Usuário")
        let texto = ItemLido.texto("Bem-vinda")
        #expect(texto.tipo == .texto && texto.nome == "Bem-vinda" && texto.detalhe == nil && texto.lugar == nil)
    }

    @Test(
        "A posição conta do canto do monitor em que o item está",
        arguments: [
            (Retangulo(x: 100, y: 50, largura: 20, altura: 10), "Tela do Mac", 110, 55),
            (Retangulo(x: 1500, y: 0, largura: 20, altura: 10), "Direita", 70, 105),
            (Retangulo(x: -1900, y: 30, largura: 20, altura: 10), "Esquerda", 30, 35),
            (Retangulo(x: 10, y: -1000, largura: 20, altura: 10), "Acima", 20, 85),
            // O centro quebrado fica no ponto em que está, sem passar para o seguinte.
            (Retangulo(x: 1429.7, y: 894.6, largura: 20, altura: 10), "Tela do Mac", 1439, 899),
        ])
    func posicao(item: Retangulo, monitor: String, x: Int, y: Int) throws {
        let monitores = [
            principal,
            // Este tem outra escala: 2560 por 1440 pontos, com o dobro de pixels.
            Monitor(nome: "Direita", lugar: Retangulo(x: 1440, y: -100, largura: 2560, altura: 1440)),
            Monitor(nome: "Esquerda", lugar: Retangulo(x: -1920, y: 0, largura: 1920, altura: 1080)),
            Monitor(nome: "Acima", lugar: Retangulo(x: 0, y: -1080, largura: 1440, altura: 980)),
        ]
        let posicao = try #require(Posicao(de: item, em: monitores))
        #expect(posicao.monitor == monitor && posicao.x == x && posicao.y == y)
    }

    @Test("Quem lê entrega o app, o título, os itens em ordem e os monitores")
    func leitor() async throws {
        struct LeitorInventado: LeitorDoMac {
            func janela(de app: AppDoMac) async throws -> JanelaLida {
                let itens = [ItemLido.texto("Oi"), .controle("botão", "Sair"), .senha()]
                return JanelaLida(app: app, titulo: "Entrada", itens: itens, monitores: [principal])
            }
        }
        let leitor: any LeitorDoMac = LeitorInventado()
        let lida = try await leitor.janela(de: AppDoMac(nome: "Correio", identidade: "com.exemplo.correio"))
        #expect(lida.app.nome == "Correio" && lida.app.identidade == "com.exemplo.correio")
        #expect(lida.titulo == "Entrada" && lida.monitores == [principal])
        #expect(lida.itens.map(\.nome) == ["Oi", "Sair", ""])
    }

    @Test("Item sem lugar ou com o centro fora dos monitores não tem posição")
    func semPosicao() {
        #expect(Posicao(de: nil, em: [principal]) == nil)
        for (x, y) in [(1430, 0), (-11, 0), (0, 895), (0, -6)] {
            let fora = Retangulo(x: Double(x), y: Double(y), largura: 20, altura: 10)
            #expect(Posicao(de: fora, em: [principal]) == nil, "\(x), \(y)")
        }
        // A borda de cima e a da esquerda são do monitor.
        let canto = Retangulo(x: -10, y: -5, largura: 20, altura: 10)
        #expect(Posicao(de: canto, em: [principal])?.monitor == "Tela do Mac")
    }
}
