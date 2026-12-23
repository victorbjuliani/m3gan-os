import Foundation
import Testing

import Leitura
@testable import Percurso

/// Uma árvore inventada. Conta quando alguém pede o conteúdo.
final class NoDeMentira: No {
    var papel, subpapel, titulo, descricao, dica, rotulo: String
    var lugar: Retangulo?
    var filhos: [NoDeMentira]
    private let texto: String
    private(set) var pedidos = 0

    var conteudo: String {
        pedidos += 1
        return texto
    }

    init(
        _ papel: String, _ conteudo: String = "", subpapel: String = "", titulo: String = "", descricao: String = "",
        dica: String = "", rotulo: String = "", _ x: Double = 0, _ y: Double = 0, _ largura: Double = 80,
        _ altura: Double = 20, lugar: Bool = true, filhos: [NoDeMentira] = []
    ) {
        (self.papel, self.subpapel, self.titulo, self.descricao) = (papel, subpapel, titulo, descricao)
        (self.dica, self.rotulo, self.filhos, texto) = (dica, rotulo, filhos, conteudo)
        self.lugar = lugar ? Retangulo(x: x, y: y, largura: largura, altura: altura) : nil
    }
}

func janela(_ filhos: [NoDeMentira]) -> NoDeMentira {
    NoDeMentira("AXWindow", titulo: "Entrar", 0, 0, 800, 600, filhos: [NoDeMentira("AXGroup", filhos: filhos)])
}

/// O papel que o macOS dá a um campo de senha.
let protegido = "AXSecureTextField"

func texto(_ texto: String, _ x: Double, _ y: Double) -> NoDeMentira { NoDeMentira("AXStaticText", texto, x, y) }

func lidos(_ filhos: [NoDeMentira]) throws -> [ItemLido] { try Percurso.ler(janela(filhos)).itens }

@Suite("Percurso da janela")
struct PercursoTests {
    @Test("Na ordem da tela, com o rótulo do lado ou de cima no detalhe do campo")
    func ordem() throws {
        // A árvore vem fora de ordem, como em muitos apps.
        let itens = try lidos([
            NoDeMentira("AXButton", titulo: "Entrar", 100, 200),
            NoDeMentira("AXTextField", "Lisboa", 300, 52),
            NoDeMentira("AXTextField", "ana", 100, 50),
            texto("Bem-vinda", 10, 10), texto("Usuário", 10, 53), texto("Cidade", 305, 25),
            texto("ou", 10, 200), NoDeMentira("AXTextField", subpapel: protegido, lugar: false),
        ])
        #expect(itens.map(\.nome) == ["Bem-vinda", "Cidade", "Usuário", "ana", "Lisboa", "ou", "Entrar", ""])
        #expect(itens.map(\.detalhe) == [nil, nil, nil, "Usuário", "Cidade", nil, nil, nil])
        #expect(itens[3].tipo == .controle(papel: "campo") && itens[6].tipo == .controle(papel: "botão"))
        #expect(itens[7].tipo == .senha)
    }

    @Test("O rótulo que o app declara vale mais que o texto ao lado")
    func rotuloDeclarado() throws {
        let ao = texto("Ao lado", 10, 50)
        for (campo, esperado) in [
            (NoDeMentira("AXTextField", "x", titulo: "T", descricao: "D", dica: "Dica", rotulo: "R", 100, 50), "R"),
            (NoDeMentira("AXTextField", "x", titulo: "T", descricao: "D", dica: "Dica", 100, 50), "T"),
            (NoDeMentira("AXTextField", "x", descricao: "D", dica: "Dica", 100, 50), "D"),
            (NoDeMentira("AXTextField", "x", dica: "Dica", 100, 50), "Dica"),
            (NoDeMentira("AXPopUpButton", "x", 100, 50), "Ao lado"),
        ] {
            #expect(try lidos([ao, campo]).last?.detalhe == esperado)
        }
    }

    @Test("Só um texto perto serve de rótulo, e o mais perto ganha")
    func rotuloPerto() throws {
        let campo = { NoDeMentira("AXTextField", "ana", 400, 100) }
        for (textos, esperado) in [
            ([texto("Longe", 70, 100)], nil), ([texto("Perto", 90, 100)], "Perto"),
            ([texto("Mais longe", 200, 100), texto("Mais perto", 310, 100)], "Mais perto"),
            ([texto("Alto demais", 400, 30)], nil), ([texto("Em cima", 400, 45)], "Em cima"),
            ([texto("Em cima", 400, 75), texto("Mais acima", 400, 50)], "Em cima"),
            ([texto("Em cima", 400, 75), texto("Esquerda", 200, 100)], "Esquerda"),
            ([texto("Outra coluna", 500, 75)], nil), ([texto("Coluna da esquerda", 310, 75)], nil),
            ([texto("À direita", 490, 100)], nil), ([texto("Embaixo", 400, 125)], nil),
            ([texto("Outra linha", 310, 85)], nil), ([texto("Outra linha", 310, 115)], nil),
            // O texto é do campo que está no meio.
            ([texto("Do outro", 200, 100), NoDeMentira("AXButton", titulo: "Buscar", 310, 100)], nil),
            ([texto("Do outro", 400, 60), NoDeMentira("AXButton", titulo: "Buscar", 400, 79)], nil),
        ] as [([NoDeMentira], String?)] {
            let lido = try lidos(textos + [campo()]).first { $0.tipo == .controle(papel: "campo") }
            #expect(lido?.detalhe == esperado, "\(textos.map(\.papel)) \(esperado ?? "nenhum")")
        }
    }

    @Test("Nada é pedido a um campo de senha nem ao que está dentro dele")
    func senha() throws {
        let flor = "margarida"
        for (papel, subpapel) in [("AXTextField", protegido), (protegido, "")] {
            let dentro = texto(flor, 100, 50)
            let campo = NoDeMentira(papel, flor, subpapel: subpapel, titulo: flor, 100, 50, filhos: [dentro])
            let itens = try lidos([texto("Senha", 10, 50), campo])
            #expect(itens.map(\.tipo) == [.texto, .senha])
            #expect(campo.pedidos == 0 && dentro.pedidos == 0)
            #expect(!"\(itens)".contains(flor))
        }
    }

    @Test("Cada papel tem um nome nosso, e o resto da árvore só é atravessado")
    func papeis() throws {
        let itens = try lidos([
            NoDeMentira("AXLink", titulo: "Ajuda", 0, 0, filhos: [texto("Ajuda", 0, 0)]),
            NoDeMentira("AXCheckBox", descricao: "Lembrar", 0, 40),
            NoDeMentira("AXHeading", titulo: "Título", 0, 80),
            NoDeMentira("AXPapelDoApp", titulo: "Estranho", 0, 120, filhos: [NoDeMentira("AXTab", titulo: "Aba", 0, 160)]),
            texto("", 0, 200), NoDeMentira("AXButton", titulo: "Sem tamanho", 0, 240, 1, 20),
            NoDeMentira("AXButton", titulo: "Sem lugar", lugar: false), NoDeMentira("AXButton", titulo: "Fino", 0, 240, 20, 1),
        ])
        #expect(itens.map(\.nome) == ["Ajuda", "Lembrar", "Título", "Aba"])
        #expect(itens[0].tipo == .controle(papel: "link") && itens[1].tipo == .controle(papel: "caixa de seleção"))
        #expect(itens[2].tipo == .texto && itens[3].tipo == .controle(papel: "aba"))
    }

    @Test("Os tetos param a leitura e dizem por quê")
    func tetos() throws {
        let filhos = (0..<20).map { texto("t\($0)", 0, Double($0) * 30) }
        let inteira = try Percurso.ler(janela(filhos))
        #expect(inteira.itens.count == 20 && inteira.parada == nil)
        // A janela e o grupo também são nós.
        #expect(try Percurso.ler(janela(filhos), teto: Teto(itens: 20, nos: 22)).parada == nil)
        let porItens = try Percurso.ler(janela(filhos), teto: Teto(itens: 5))
        #expect(porItens.itens.count == 5 && porItens.parada == .itens)
        let porNos = try Percurso.ler(janela(filhos), teto: Teto(nos: 7))
        #expect(porNos.itens.count == 5 && porNos.parada == .nos)
        let porTempo = try Percurso.ler(janela(filhos), teto: Teto(tempo: .zero))
        #expect(porTempo.itens.isEmpty && porTempo.parada == .tempo)
    }

    @Test("Cancelar interrompe a leitura")
    func cancelar() async {
        let leitura = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try Percurso.ler(janela([texto("a", 0, 0)]))
        }
        await #expect(throws: CancellationError.self) { try await leitura.value }
    }

    @Test("A contagem tem os números e nenhum texto da janela")
    func contagem() throws {
        let filhos = [
            texto("Usuário", 10, 50), NoDeMentira("AXTextField", "ana", 100, 50), NoDeMentira("AXTextField", "solto", 600, 300),
            NoDeMentira("AXTextField", "margarida", subpapel: protegido, 100, 90),
            NoDeMentira("AXButton", titulo: "Entrar", 5000, 200),
        ]
        let monitor = Monitor(nome: "Tela da Ana", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900))
        let lido = try Percurso.ler(janela(filhos), teto: Teto(itens: 5))
        let contagem = Contagem(lido, monitores: [monitor], segundos: [0.5, 0.4], picoDeMemoriaMB: 42)
        #expect(contagem.itensPorPapel == ["texto": 1, "campo": 2, "senha": 1, "botão": 1])
        #expect(contagem.camposSemRotulo == 1 && contagem.itensForaDosMonitores == 1 && contagem.monitores == 1)
        #expect(contagem.segundos == [0.5, 0.4] && contagem.picoDeMemoriaMB == 42)
        let gravado = String(decoding: try JSONEncoder().encode(contagem), as: UTF8.self)
        for segredo in ["Usuário", "ana", "solto", "margarida", "Entrar", "Tela da Ana"] {
            #expect(!gravado.localizedCaseInsensitiveContains(segredo), "\(segredo): \(gravado)")
        }
        // Um papel que não é da lista não leva o texto dele.
        let estranho = Percurso(itens: [.controle("papel da Ana", "x")], parada: nil)
        #expect(Contagem(estranho, monitores: [], segundos: [], picoDeMemoriaMB: 0).itensPorPapel == ["outro": 1])
    }

    @Test("Conta os sem nome, os de nome repetido e os que passam do corte")
    func paraPlanejar() {
        func contar(_ itens: [ItemLido]) -> Contagem {
            Contagem(Percurso(itens: itens, parada: nil), monitores: [], segundos: [], picoDeMemoriaMB: 0)
        }
        let contagem = contar([
            .controle("botão", ""), .controle("campo", "", detalhe: "Nome"), .controle("campo", "ana"), .senha(), .texto("Abrir"),
            .controle("botão", "Abrir"), .controle("botão", "Abrir"), .controle("botão", "Abrir", detalhe: "da Bia"),
            .controle("link", "Abrir"), .controle("link", "Sair"), .controle("link", "Sair"),
        ])
        #expect(contagem.itensSemNome == 1 && contagem.itensDeNomeRepetido == 5 && contagem.controlesAlemDoCorte == 0)
        let muitos = (0..<153).map { ItemLido.controle("botão", "b\($0)") }
        #expect(contar(muitos + [.texto("a"), .senha()]).controlesAlemDoCorte == 3)
        #expect(contar(Array(muitos.prefix(150))).controlesAlemDoCorte == 0)
    }
}
