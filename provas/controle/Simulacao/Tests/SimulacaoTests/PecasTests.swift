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
        #expect(montada.mostrar(tela.elementos[1])?.posicao?.x == 50)
        #expect(tela.texto == "Bem-vindo\nEsqueceu?")
        #expect(!"\(tela)".contains("margarida"))
    }

    @Test("De uma leitura incompleta, só os nomes dos botões vão ao modelo")
    func incompleta() async throws {
        let provedor = try ProvedorDeProva(preparo: .responder, plano: [])
        let tarefa = try provedor.cerebro(configuracao: .deTeste()).novaTarefa(pedido: "cuida da mensagem")
        for incompleta in [false, true] {
            let itens = [ItemLido.texto("margarida"), botao("Entrar"), .controle("campo", "ana", detalhe: "Apelido")]
            let lida = JanelaLida(app: correio, titulo: "Conta", itens: itens, monitores: [], incompleta: incompleta)
            let previa = try await tarefa.previa(tela: TelaMontada(lida).tela)
            #expect(previa.elementos[0].nome == "Entrar")
            #expect("\(previa)".contains("margarida") != incompleta && "\(previa)".contains("\"ana\"") != incompleta)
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
        let cena = try Cena([abrirMensagem], itens)
        cena.comecar("cuida da mensagem da Ana")
        guard case .passo = try await cena.parada() else { throw Inesperado(cena.simulador.estado) }
        #expect(try await cena.fazer(itens + [ItemLido.texto("Lida")]) == .semConfirmacao(motivo: nil))
        let relatorio = cena.simulador.relatorio
        #expect(relatorio.chamadas.map(\.papel) == [.plano, .conferencia])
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
                papel: .escolha, modelo: "m", desfecho: .falhou(texto: "texto"), entrada: 1, cacheGravado: 2,
                cacheLido: 3, saida: 4, atePrimeiroTexto: 0.5, total: 1.5, custo: custo)
        }
        var relatorio = Relatorio()
        relatorio.chamadas = [uso(1_500_000), uso(nil), uso(500_000)].map(Relatorio.Chamada.init)
        #expect(abs(relatorio.dolares - 0.002) < 1e-12)
        let chamada = relatorio.chamadas[0]
        #expect(chamada.papel == .escolha && chamada.desfecho == .falhou)
        #expect([chamada.entrada, chamada.cacheGravado, chamada.cacheLido, chamada.saida] == [1, 2, 3, 4])
        #expect(chamada.segundosAtePrimeiroTexto == 0.5 && chamada.segundos == 1.5)
    }
}
