import Foundation
import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

@Suite("Peças da simulação")
struct PecasTests {
    @Test("A tela da ponte sai na ordem de leitura, e do campo de senha só vai que ele existe")
    func tela() {
        let lida = JanelaLida(
            app: correio, titulo: "Entrar",
            itens: [
                ItemLido.texto("Bem-vindo"), .controle("campo", "ana", detalhe: "Usuário"),
                .senha(lugar: Retangulo(x: 10, y: 20, largura: 80, altura: 20)), ItemLido.texto("Esqueceu?"), botao("Entrar"),
            ], monitores: [principal])
        let montada = TelaMontada(lida)
        let tela = montada.tela
        #expect(tela.app == "Correio" && tela.identidade == "com.exemplo.correio" && tela.janela == "Entrar")
        #expect(tela.elementos.map(\.nome) == ["ana", "", "Entrar"])
        #expect(tela.elementos.map(\.numero) == [1, 2, 3])
        #expect(tela.elementos.map(\.papel) == ["campo", "campo", "botão"])
        #expect(tela.elementos[0].detalhe == "Usuário" && tela.elementos[1].detalhe == "Campo de senha")
        let naSenha = PassoMostrado(intencao: "x", acao: .clicar(""), alvo: tela.elementos[1])
        #expect(montada.mostrar(naSenha, motivos: []).alvo?.posicao?.x == 50)
        #expect(tela.texto == "Bem-vindo\nEsqueceu?")
        #expect(!"\(tela)".contains("margarida"))
    }

    @Test("De uma leitura incompleta, só os nomes dos botões vão ao modelo")
    func incompleta() async throws {
        let provedor = try ProvedorDeProva(preparo: .responder, decisoes: [])
        let tarefa = try provedor.cerebro(configuracao: .deTeste()).novaTarefa(pedido: "cuida da mensagem")
        for incompleta in [false, true] {
            let itens = [ItemLido.texto("margarida"), botao("Entrar"), .controle("campo", "ana", detalhe: "Apelido")]
            let lida = JanelaLida(app: correio, titulo: "Conta", itens: itens, monitores: [], incompleta: incompleta)
            let previa = try await tarefa.previa(tela: TelaMontada(lida).tela)
            #expect(previa.elementos[0].nome == "Entrar")
            #expect("\(previa)".contains("margarida") != incompleta && "\(previa)".contains("\"ana\"") != incompleta)
        }
    }

    private func na(_ y: Double, _ x: Double, altura: Double = 20) -> Retangulo {
        Retangulo(x: x, y: y, largura: 80, altura: altura)
    }

    private func detalhes(_ itens: [ItemLido]) -> [String?] {
        let lida = JanelaLida(app: correio, titulo: "Entrada", itens: itens, monitores: [principal])
        return TelaMontada(lida).tela.elementos.map(\.detalhe)
    }

    @Test("Dois itens de mesmo nome chegam com a linha de cada um, para a ponte ver a lista andar")
    func linhas() {
        let itens: [ItemLido] = [
            .texto("Ana", lugar: na(0, 0)), .texto("10h", lugar: na(4, 40)), botao("Abrir", em: na(0, 100)),
            .texto("Bia", lugar: na(30, 0)), botao("Abrir", em: na(30, 100)), botao("Nova", em: na(60, 100)),
            .texto("Sozinho", lugar: na(60, 0)), botao("Ler", detalhe: "um", em: na(90, 100)), botao("Ler", em: na(90, 200)),
            .texto("Fim", lugar: na(90, 0)), botao("Ler"), botao("Igual"), botao("Igual", em: na(120, 0)),
            // O detalhe do outro já separa os dois.
            botao("Ver", detalhe: "dois"), .texto("Bruno", lugar: na(150, 0)), botao("Ver", em: na(150, 100)),
        ]
        #expect(detalhes(itens) == ["Ana, 10h", "Bia", nil, "um", "Fim", nil, nil, nil, "dois", nil])

        // O texto é da linha em que está o meio dele. Um botão e um link de mesmo nome já são diferentes.
        let outros: [ItemLido] = [
            .texto("Ana", lugar: na(-8, 0)), botao("Abrir", em: na(0, 100)), .texto("Bia", lugar: na(22, 0)),
            botao("Abrir", em: na(30, 100)), botao("Ler", em: na(0, 200)), .controle("link", "Ler", lugar: na(30, 200)),
        ]
        #expect(detalhes(outros) == ["Ana", "Bia", nil, nil])

        // O meio bem no começo da linha é dela, e bem no fim já é da seguinte.
        let borda: [ItemLido] = [
            .texto("Ana", lugar: na(-10, 0)), botao("Abrir", em: na(0, 100)), .texto("Bia", lugar: na(10, 0)), botao("Abrir", em: na(20, 100)),
        ]
        #expect(detalhes(borda) == ["Ana", "Bia"])

        // Um item alto não repete a janela toda, e nenhum texto é cortado: a máscara não reconheceria um pedaço.
        let altos = [botao("", em: na(0, 0, altura: 800)), botao("", em: na(0, 0, altura: 800))]
        let longo = String(repeating: "abacate ", count: 20) + "482913"
        let curto = String(repeating: "a", count: 40), justo = String(repeating: "b", count: 38)
        for (textos, detalhe) in [
            ([longo, "Bia"], longo), (["Bia", longo, "c"], "Bia, " + longo), ([curto, justo, "c"], curto + ", " + justo),
            ([curto, String(justo.dropLast()), "c"], curto + ", " + justo.dropLast() + ", c"),
        ] {
            let lidos = textos.map { ItemLido.texto($0, lugar: na(0, 100)) }
            #expect(detalhes(altos + lidos) == [detalhe, detalhe])
        }
    }

    @Test("O rótulo de um campo é só o que o leitor achou, e não muda quando se escreve", arguments: ["campo", "lista"])
    func rotuloFica(papel: String) {
        func grade(_ escrito: String) -> [ItemLido] {
            [
                .texto("Ana", lugar: na(0, 0)), .controle(papel, "1", detalhe: "Ana", lugar: na(0, 100)),
                .controle(papel, escrito, lugar: na(0, 200)), .texto("Bia", lugar: na(30, 0)),
                .controle(papel, "2", detalhe: "Bia", lugar: na(30, 100)), .controle(papel, "", lugar: na(30, 200)),
            ]
        }
        for escrito in ["", "1500"] { #expect(detalhes(grade(escrito)) == ["Ana", nil, "Bia", nil]) }
    }

    @Test("Numa janela que fala de senha, ou cortada, o texto da linha não sai como detalhe", arguments: [false, true])
    func linhaEscondida(cortada: Bool) async throws {
        let provedor = try ProvedorDeProva(preparo: .responder, decisoes: [])
        let tarefa = try provedor.cerebro(configuracao: .deTeste()).novaTarefa(pedido: "cuida da mensagem")
        for papel in ["campo", "lista", "botão", "link"] {
            let dois = [0.0, 30].map { ItemLido.controle(papel, "", lugar: na($0, 0)) }
            let itens = dois + [.texto("margarida", lugar: na(0, 100))] + (cortada ? [] : [.senha(lugar: na(60, 0))])
            let lida = JanelaLida(app: correio, titulo: "Conta", itens: itens, monitores: [], incompleta: cortada)
            let previa = try await tarefa.previa(tela: TelaMontada(lida).tela)
            #expect(!"\(previa)".contains("margarida"), "\(papel)")
        }
    }

    @Test("Dois Esc seguidos param, e um só ou com outra tecla no meio não")
    func doisToques() {
        // Cada toque: se é Esc, se é repetição e quando foi.
        for (toques, vezes) in [
            ([(true, false, 1.0), (true, false, 1.4)], 1), ([(true, false, 1.0), (true, false, 1.59)], 1),
            ([(true, false, 1.0), (true, false, 1.7)], 0), ([(true, false, 1.0)], 0),
            ([(true, false, 1.0), (false, false, 1.1), (true, false, 1.2)], 0),
            ([(true, false, 1.0), (true, true, 1.1), (true, true, 1.2)], 0),
            ([(true, false, 1.0), (true, false, 1.7), (true, false, 2.0)], 1),
            ([(true, false, 1.0), (true, false, 1.2), (true, false, 1.4)], 1),
        ] as [([(Bool, Bool, Double)], Int)] {
            var dois = DoisToques()
            let respostas = toques.map { dois.tocou(esc: $0.0, repetida: $0.1, em: $0.2) }
            #expect(respostas.filter { $0 }.count == vezes, "\(toques)")
        }
    }

    @Test("Um app é o mesmo pela identidade, e pelo nome só se faltar uma")
    func mesmoApp() {
        let ical = AppDoMac(nome: "Calendário", identidade: "com.apple.iCal")
        #expect(ical.eOMesmo(que: AppDoMac(nome: "Calendar", identidade: "COM.apple.ical")))
        #expect(!ical.eOMesmo(que: AppDoMac(nome: "Calendário", identidade: "com.exemplo.falso")))
        #expect(ical.eOMesmo(que: AppDoMac(nome: "calendário", identidade: nil)))
        #expect(!AppDoMac(nome: "Agenda", identidade: nil).eOMesmo(que: ical))
    }

    @Test("As teclas saem com o que o teclado acrescenta, uma vez só")
    func teclas() throws {
        let teclado = TecladoDeMentira()
        for (atalho, teclas, acrescentadas) in [
            (["cmd", "t"], ["Command", "T"], []),
            (["control", "shift", "tab"], ["Control", "Shift", "Tab"], []),
            (["cmd", "="], ["Shift", "Command", "0"], ["Shift"]),
            (["cmd", "shift", "="], ["Shift", "Command", "0"], []),
            (["cmd", "["], ["Option", "Command", "5"], ["Option"]),
        ] {
            let mostradas = try #require(TeclasMostradas(atalho, em: teclado))
            #expect(mostradas.teclas == teclas && mostradas.acrescentadas == acrescentadas, "\(atalho)")
        }
        #expect(TeclasMostradas(["cmd", "ß"], em: teclado) == nil)
    }

    @Test("O relatório traz os números de cada chamada e nenhum texto")
    @MainActor
    func relatorio() async throws {
        let itens = [botao("Abrir"), ItemLido.texto("Assunto secreto")]
        let cena = try Cena([abrirMensagem, fim], itens)
        cena.comecar("cuida da mensagem da Ana")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(try await cena.fazer(itens + [ItemLido.texto("Lida")]) == .semConfirmacao(motivo: nil))
        let relatorio = cena.simulador.relatorio
        #expect(relatorio.chamadas.map(\.papel) == [.decisao, .decisao, .conferencia])
        #expect(relatorio.chamadas.allSatisfy { $0.desfecho == .concluida && $0.modelo == "claude-haiku-5-5" })
        #expect(relatorio.passosFeitos == 1 && relatorio.picoDeMemoriaMB == 42)
        #expect(relatorio.segundosLendo > 0 && relatorio.segundosEsperandoAPessoa > 0)
        #expect(relatorio.segundosNoTotal > relatorio.segundosLendo)
        let json = String(decoding: try relatorio.json(), as: UTF8.self)
        for texto in ["Ana", "secreto", "Abrir", "Correio", "Entrada", "mensagem", "Lida"] {
            #expect(!json.contains(texto), "\(texto)")
        }
        // Outra execução começa do zero.
        cena.simulador.comecar("desce", em: correio)
        #expect(cena.simulador.relatorio.chamadas.isEmpty && cena.simulador.relatorio.passosFeitos == 0)
    }

    @Test("O custo soma as chamadas que o têm, em dólares")
    func custo() {
        func uso(_ custo: UInt64?) -> UsoDaChamada {
            UsoDaChamada(
                papel: .decisao, modelo: "m", desfecho: .falhou(texto: "texto"), entrada: 1, cacheGravado: 2,
                cacheLido: 3, saida: 4, atePrimeiroTexto: 0.5, total: 1.5, custo: custo)
        }
        var relatorio = Relatorio()
        relatorio.chamadas = [uso(1_500_000), uso(nil), uso(500_000)].map(Relatorio.Chamada.init)
        #expect(abs(relatorio.dolares - 0.002) < 1e-12)
        let chamada = relatorio.chamadas[0]
        #expect(chamada.papel == .decisao && chamada.desfecho == .falhou)
        #expect([chamada.entrada, chamada.cacheGravado, chamada.cacheLido, chamada.saida] == [1, 2, 3, 4])
        #expect(chamada.segundosAtePrimeiroTexto == 0.5 && chamada.segundos == 1.5)
    }
}
