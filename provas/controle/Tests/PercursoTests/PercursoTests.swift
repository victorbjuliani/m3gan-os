import Foundation
import Testing

import Leitura
@testable import Percurso

/// Uma árvore inventada. Conta quando alguém pede o conteúdo.
final class NoDeMentira: No, @unchecked Sendable {
    private let valores: [String: String]
    private let onde: Retangulo?
    private let dentro: [NoDeMentira]
    /// As perguntas a que o app não responde.
    var mudo: Set<String> = []
    /// Roda antes de cada resposta.
    var aoPedir: (String) -> Void = { _ in }
    private(set) var pedidos: [String] = []

    init(
        _ papel: String, _ conteudo: String = "", subpapel: String = "", titulo: String = "", descricao: String = "",
        dica: String = "", rotulo: String = "", _ x: Double = 0, _ y: Double = 0, _ largura: Double = 80,
        _ altura: Double = 20, lugar: Bool = true, filhos: [NoDeMentira] = []
    ) {
        valores = [
            "papel": papel, "conteudo": conteudo, "subpapel": subpapel, "titulo": titulo, "descricao": descricao,
            "dica": dica, "rotulo": rotulo,
        ]
        dentro = filhos
        onde = lugar ? Retangulo(x: x, y: y, largura: largura, altura: altura) : nil
    }

    private func pedir<T>(_ nome: String, _ valor: T) throws -> T {
        pedidos.append(nome)
        aoPedir(nome)
        if mudo.contains(nome) { throw SemResposta() }
        return valor
    }
    private func texto(_ nome: String) throws -> String { try pedir(nome, valores[nome] ?? "") }

    var papel: String { get throws { try texto("papel") } }
    var subpapel: String { get throws { try texto("subpapel") } }
    var titulo: String { get throws { try texto("titulo") } }
    var descricao: String { get throws { try texto("descricao") } }
    var dica: String { get throws { try texto("dica") } }
    var rotulo: String { get throws { try texto("rotulo") } }
    var conteudo: String { get throws { try texto("conteudo") } }
    var lugar: Retangulo? { get throws { try pedir("lugar", onde) } }
    var filhos: [NoDeMentira] { get throws { try pedir("filhos", dentro) } }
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
            #expect(lido?.detalhe == esperado, "\(esperado ?? "nenhum")")
        }
    }

    @Test("Um campo de senha conta mesmo quando o app não diz onde ele está ou o tempo acaba ali")
    func senhaSemLugar() throws {
        let mudo = NoDeMentira("AXTextField", subpapel: protegido)
        mudo.mudo = ["lugar"]
        let lento = NoDeMentira("AXTextField", subpapel: protegido)
        lento.aoPedir = { if $0 == "subpapel" { Thread.sleep(forTimeInterval: 0.3) } }
        for campo in [mudo, lento] {
            let lido = try Percurso.ler(janela([texto("Bem-vinda", 10, 10), campo]), teto: Teto(tempo: .milliseconds(200)))
            #expect(lido.itens.map(\.tipo) == [.texto, .senha])
            #expect(lido.itens.last?.lugar == nil)
        }
    }

    @Test("A leitura cortada e a que ficou sem uma resposta são incompletas")
    func incompleto() throws {
        let mudo = texto("Cidade", 10, 40)
        mudo.mudo = ["conteudo"]
        let itens = [texto("Bem-vinda", 10, 10), texto("Apelido", 10, 70)]
        #expect(try !Percurso.ler(janela(itens)).incompleto)
        #expect(try Percurso.ler(janela(itens), teto: Teto(itens: 1)).incompleto)
        #expect(try Percurso.ler(janela(itens + [mudo])).incompleto)
    }

    @Test("Nada é pedido a um campo de senha nem ao que está dentro dele")
    func senha() throws {
        let flor = "margarida"
        for (papel, subpapel) in [("AXTextField", protegido), (protegido, "")] {
            let dentro = texto(flor, 100, 50)
            let campo = NoDeMentira(papel, flor, subpapel: subpapel, titulo: flor, 100, 50, filhos: [dentro])
            let itens = try lidos([texto("Senha", 10, 50), campo])
            #expect(itens.map(\.tipo) == [.texto, .senha])
            // O papel já basta. Sem ele, só mais o subpapel.
            #expect(campo.pedidos == (papel == protegido ? ["papel", "lugar"] : ["papel", "subpapel", "lugar"]))
            #expect(dentro.pedidos.isEmpty)
            #expect(!"\(itens)".contains(flor))
        }
    }

    @Test("Sem resposta sobre o tipo do item, nada mais é pedido a ele, e a leitura conta a falta")
    func semResposta() throws {
        for (mudo, pedidos) in [("papel", ["papel"]), ("subpapel", ["papel", "subpapel"])] {
            let campo = NoDeMentira("AXTextField", "margarida", subpapel: protegido, titulo: "margarida", 100, 50)
            campo.mudo = [mudo]
            let lido = try Percurso.ler(janela([texto("Senha", 10, 50), campo]))
            #expect(lido.itens.map(\.nome) == ["Senha"] && lido.semResposta == 1)
            #expect(campo.pedidos == pedidos)
        }
        // Um pedaço que não respondeu some, e o resto da janela continua.
        for mudo in ["filhos", "lugar", "titulo"] {
            let grupo = NoDeMentira(mudo == "filhos" ? "AXGroup" : "AXButton", titulo: "Um", filhos: [texto("a", 0, 0)])
            grupo.mudo = [mudo]
            let lido = try Percurso.ler(janela([grupo, texto("b", 0, 40)]))
            #expect(lido.itens.map(\.nome) == ["b"] && lido.semResposta == 1 && lido.parada == nil, "\(mudo)")
        }
        // O lugar de um grupo não interessa, e o que está dentro dele fica.
        let grupo = NoDeMentira("AXGroup", filhos: [texto("a", 0, 0)])
        grupo.mudo = ["lugar"]
        #expect(try Percurso.ler(janela([grupo])).itens.map(\.nome) == ["a"])
    }

    @Test("O tempo e o cancelamento valem entre uma pergunta e outra do mesmo item")
    func entrePerguntas() async throws {
        let campo = NoDeMentira("AXTextField", "ana", 100, 50)
        campo.aoPedir = { if $0 == "titulo" { Thread.sleep(forTimeInterval: 1.2) } }
        let lido = try Percurso.ler(janela([texto("a", 0, 0), campo, texto("b", 0, 90)]), teto: Teto(tempo: .seconds(1)))
        #expect(lido.itens.map(\.nome) == ["a"] && lido.parada == .tempo && lido.semResposta == 0)
        #expect(campo.pedidos.last == "titulo")

        let outro = NoDeMentira("AXTextField", "ana", 100, 50)
        let leitura = Task { [outro] in
            outro.aoPedir = { nome in if nome == "titulo" { withUnsafeCurrentTask { $0?.cancel() } } }
            return try Percurso.ler(janela([outro]))
        }
        await #expect(throws: CancellationError.self) { try await leitura.value }
        #expect(outro.pedidos.last == "titulo")
    }

    @Test("O link de um título e a célula de uma tabela aparecem uma vez")
    func titulosETabelas() throws {
        let link = NoDeMentira("AXLink", titulo: "Notícia", 0, 0)
        let botao = NoDeMentira("AXButton", titulo: "Abrir", 0, 40)
        let celula = NoDeMentira("AXCell", filhos: [botao])
        let itens = try lidos([
            NoDeMentira("AXHeading", titulo: "Notícia", filhos: [link]),
            NoDeMentira("AXTable", filhos: [NoDeMentira("AXRow", filhos: [celula]), NoDeMentira("AXColumn", filhos: [celula])]),
            NoDeMentira("AXHeading", titulo: "Fim", 0, 80, filhos: [texto("Fim", 0, 80)]),
        ])
        #expect(itens.map(\.nome) == ["Notícia", "Abrir", "Fim"])
        #expect(itens.map(\.tipo) == [.controle(papel: "link"), .controle(papel: "botão"), .texto])
    }

    @Test("Cancelada na última contagem, a espera não diz que a janela está pronta")
    func pararCancelada() async throws {
        var vezes = 0
        await #expect(throws: CancellationError.self) {
            _ = try await Percurso.esperarParar(minimo: .zero, passo: .milliseconds(1)) {
                vezes += 1
                if vezes == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                return 5
            }
        }
    }

    @Test("Espera a janela parar de mudar, com um mínimo e um limite")
    func parar() async throws {
        func esperar(_ contagens: [Int?], minimo: Int = 0, limite: Int = 20_000) async throws -> (Bool, Int) {
            var vezes = 0
            let parou = try await Percurso.esperarParar(
                minimo: .milliseconds(minimo), limite: .milliseconds(limite), passo: .milliseconds(10)
            ) {
                vezes += 1
                return vezes <= contagens.count ? contagens[vezes - 1] : contagens.last!.map { $0 + (limite < 1000 ? vezes : 0) }
            }
            return (parou, vezes)
        }
        #expect(try await esperar([1, 5, 5]) == (true, 3))
        // Um app mudo não parou de mudar.
        #expect(try await esperar([nil, nil, 5, nil, 5, 5]) == (true, 6))
        #expect(try await esperar([nil, nil], limite: 200).0 == false)
        // Vazia no começo não é parada: o app ainda não montou nada.
        let vazia = ContinuousClock.now
        #expect(try await esperar([0, 0], minimo: 100).0)
        #expect(ContinuousClock.now - vazia >= .milliseconds(100))
        let inicio = ContinuousClock.now
        #expect(try await esperar([1, 2, 3, 4], limite: 200).0 == false)
        #expect(ContinuousClock.now - inicio < .seconds(15))
    }

    @Test("Cada papel tem um nome nosso, e o resto da árvore só é atravessado")
    func papeis() throws {
        let itens = try lidos([
            NoDeMentira("AXLink", titulo: "Ajuda", 0, 0, filhos: [texto("Ajuda", 0, 0)]),
            NoDeMentira("AXCheckBox", descricao: "Lembrar", 0, 40),
            NoDeMentira("AXHeading", "Título", titulo: "Outro nome", 0, 80),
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
        let mudo = NoDeMentira("AXButton", titulo: "Mudo")
        mudo.mudo = ["papel"]
        let filhos = [
            mudo, texto("Usuário", 10, 50), NoDeMentira("AXTextField", "ana", 100, 50), NoDeMentira("AXTextField", "solto", 600, 300),
            NoDeMentira("AXTextField", "margarida", subpapel: protegido, 100, 90),
            NoDeMentira("AXButton", titulo: "Entrar", 5000, 200),
        ]
        let monitor = Monitor(nome: "Tela da Ana", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900))
        let lido = try Percurso.ler(janela(filhos), teto: Teto(itens: 5))
        let contagem = Contagem(lido, monitores: [monitor], segundos: [0.5, 0.4], picoDeMemoriaMB: 42, parouDeMudar: false, ajuste: .ligado)
        #expect(contagem.itensPorPapel == ["texto": 1, "campo": 2, "senha": 1, "botão": 1])
        #expect(contagem.camposSemRotulo == 1 && contagem.itensForaDosMonitores == 1 && contagem.monitores == 1)
        #expect(contagem.semResposta == 1 && !contagem.parouDeMudar && contagem.ajuste == .ligado)
        #expect(contagem.segundos == [0.5, 0.4] && contagem.picoDeMemoriaMB == 42)
        let gravado = String(decoding: try JSONEncoder().encode(contagem), as: UTF8.self)
        for segredo in ["Usuário", "ana", "solto", "margarida", "Entrar", "Tela da Ana"] {
            #expect(!gravado.localizedCaseInsensitiveContains(segredo), "\(segredo): \(gravado)")
        }
        // Um papel que não é da lista não leva o texto dele.
        let estranho = Percurso(itens: [.controle("papel da Ana", "x")], parada: nil)
        #expect(Contagem(estranho, monitores: [], segundos: [], picoDeMemoriaMB: 0, parouDeMudar: true,
                ajuste: .semNecessidade).itensPorPapel == ["outro": 1])
    }

    @Test("Conta os sem nome, os de nome repetido e os que passam do corte")
    func paraPlanejar() {
        func contar(_ itens: [ItemLido]) -> Contagem {
            Contagem(Percurso(itens: itens, parada: nil), monitores: [], segundos: [], picoDeMemoriaMB: 0, parouDeMudar: true,
                ajuste: .semNecessidade)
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
