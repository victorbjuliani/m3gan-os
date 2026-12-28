import Foundation
import Testing

@testable import M3ganRegistro

@MainActor
@Suite("O arquivo do registro danificado")
struct DanificadoTests {
    private func janela(
        pedidos: [Int64]? = nil, temTotais: Bool = true, pausado: Bool = false,
        respondeu: Bool = true, perdeuOPrazo: Bool = false
    ) async -> (JanelaDoRegistro, GuardaDeMentira) {
        let guarda = GuardaDeMentira(Exemplo.registro(), agora: Exemplo.agora)
        await guarda.quebra(
            aoLer: Danificado(
                pedidos: pedidos, temTotais: temTotais, pausado: pausado, respondeu: respondeu,
                perdeuOPrazo: perdeuOPrazo))
        let janela = JanelaDoRegistro(
            guarda: guarda, calendario: Exemplo.calendario, agora: { Exemplo.agora })
        await janela.atualiza()
        return (janela, guarda)
    }

    private static let copias =
        "As cópias que você exportou e os backups deste Mac não são apagados."

    @Test("A tela diz o que houve e oferece apagar tudo")
    func tela() async {
        let (janela, _) = await janela()
        #expect(janela.tela == .danificado && !janela.esperaResposta && janela.recado == nil)
        #expect(
            janela.faixa == .init(sinal: .vermelho, titulo: "Registro fora do ar", resumo: ""))
        #expect(
            janela.quadro
                == .init(
                    titulo: "Não consegui ler o registro",
                    paragrafos: [
                        "O arquivo do registro está danificado. Eu continuo funcionando, mas nada do que você pedir agora é guardado.",
                        "Se tentar de novo não resolver, você pode apagar tudo e começar com o registro vazio.",
                    ], sim: "Tentar de novo", apagarTudo: "Apagar tudo…"))
    }

    @Test("Sem a lista, a pergunta diz que não sabe quantos pedidos saem, e o sim apaga")
    func semVer() async {
        let (janela, guarda) = await janela()
        await janela.pede(.apagarTudo)
        #expect(janela.esperaResposta)
        #expect(
            janela.faixa == .init(sinal: .vermelho, titulo: "Esperando a sua resposta", resumo: ""))
        #expect(
            janela.quadro
                == .init(
                    titulo: "Apagar o registro sem ver a lista?",
                    paragrafos: [
                        "Não sei dizer quantos pedidos estão no arquivo. Todos saem, com os totais dos meses antigos. Não dá para desfazer."
                    ], pontos: ["O registro continua ligado, e o prazo não muda.", Self.copias],
                    nao: "Não apagar", sim: "Apagar tudo", apaga: true))
        await janela.desiste()
        #expect(janela.quadro?.titulo == "Não consegui ler o registro")
        #expect(await guarda.feitos == [])
        await janela.pede(.apagarTudo)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar sem ver"])
        #expect(janela.tela == .aberta && janela.vazia && janela.dano == nil)
        #expect(janela.recado?.texto == "Registro apagado.")
    }

    @Test("Só com os ajustes perdidos, a pergunta conta os pedidos e diz o que muda no prazo")
    func semAjustes() async {
        let ids = Exemplo.pedidos.map(\.id)
        let (janela, guarda) = await janela(pedidos: ids, pausado: true, perdeuOPrazo: true)
        await janela.pede(.apagarTudo)
        #expect(
            janela.quadro
                == .init(
                    titulo: "Apagar o registro inteiro?",
                    paragrafos: [
                        "Saem do arquivo \(ids.count) pedidos e os totais dos meses antigos. Não dá para desfazer."
                    ],
                    pontos: [
                        "O registro continua pausado. Não consegui ler o prazo que você escolheu, e ele volta para 90 dias.",
                        Self.copias,
                    ], nao: "Não apagar", sim: "Apagar tudo", apaga: true))
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
        #expect(janela.tela == .aberta && janela.vazia)
    }

    @Test("Sem pedidos nem totais, e sem a primeira resposta, a pergunta não diz o que não é")
    func semNada() async {
        let (janela, _) = await janela(pedidos: [], temTotais: false, respondeu: false)
        await janela.pede(.apagarTudo)
        #expect(
            janela.quadro?.paragrafos
                == ["O arquivo do registro começa de novo, vazio. Não dá para desfazer."])
        #expect(
            janela.quadro?.pontos
                == [
                    "Falta a sua resposta sobre guardar os seus pedidos, e nada é guardado até lá.",
                    Self.copias,
                ])
    }

    @Test("Sem a resposta e sem o prazo, a pergunta diz os dois, e só cita totais se eles existirem")
    func semResposta() async {
        let (janela, _) = await janela(temTotais: false, respondeu: false, perdeuOPrazo: true)
        await janela.pede(.apagarTudo)
        #expect(
            janela.quadro?.paragrafos == [
                "Não sei dizer quantos pedidos estão no arquivo. Todos saem. Não dá para desfazer."
            ])
        #expect(
            janela.quadro?.pontos.first
                == "Falta a sua resposta sobre guardar os seus pedidos, e nada é guardado até lá. O prazo fica em 90 dias."
        )
    }

    @Test("Com dois números iguais no que se sabe, a pergunta conta os dois, e o primeiro sim apaga")
    func numeroRepetido() async {
        let um = Exemplo.pedido(3, Exemplo.agora, "um")
        let guarda = GuardaDeMentira(Exemplo.registro([um, um], totais: []), agora: Exemplo.agora)
        await guarda.quebra(
            aoLer: Danificado(
                pedidos: [3, 3], temTotais: false, pausado: false, respondeu: true,
                perdeuOPrazo: false))
        let janela = JanelaDoRegistro(
            guarda: guarda, calendario: Exemplo.calendario, agora: { Exemplo.agora })
        await janela.atualiza()
        await janela.pede(.apagarTudo)
        #expect(
            janela.quadro?.paragrafos == ["Saem do arquivo 2 pedidos. Não dá para desfazer."])
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"] && janela.pergunta == nil)
    }

    @Test("Nenhuma outra pergunta abre com o arquivo danificado")
    func outras() async {
        let (janela, guarda) = await janela()
        for pergunta in [JanelaDoRegistro.Pergunta.exportar, .prazo(30), .apagar(12)] {
            await janela.pede(pergunta)
            #expect(janela.pergunta == nil && janela.tela == .danificado)
        }
        #expect(await guarda.feitos == [])
    }

    @Test("Se a lista volta a se ler antes do sim, a pergunta volta com a conta")
    func voltou() async {
        let (janela, guarda) = await janela()
        await janela.pede(.apagarTudo)
        await guarda.quebra(aoLer: nil)
        await janela.confirma()
        #expect(await guarda.feitos == [])
        #expect(janela.pergunta == .apagarTudo && janela.quadro?.titulo == "Apagar o registro inteiro?")
        #expect(janela.somem == Exemplo.pedidos.count)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
    }

    @Test("Se o que se sabe do arquivo muda, a pergunta volta, mesmo sem mudar a conta")
    func mudouOQueSeSabe() async {
        let (janela, guarda) = await janela(pedidos: [], perdeuOPrazo: true)
        await janela.pede(.apagarTudo)
        await guarda.quebra(
            aoLer: Danificado(
                pedidos: nil, temTotais: true, pausado: false, respondeu: true, perdeuOPrazo: false))
        await janela.confirma()
        #expect(await guarda.feitos == [])
        #expect(janela.quadro?.titulo == "Apagar o registro sem ver a lista?")
    }

    @Test("Se a lista volta a se ler na hora de apagar, nada sai sem a pessoa ver")
    func voltouNaHora() async {
        let (janela, guarda) = await janela()
        await janela.pede(.apagarTudo)
        await guarda.consertaNaOrdem()
        await janela.confirma()
        #expect(await guarda.feitos == [])
        #expect(janela.pergunta == .apagarTudo && janela.somem == Exemplo.pedidos.count)
    }

    @Test("Se não apagou, a tela continua, com o aviso, e dá para tentar de novo")
    func falhou() async {
        let (janela, guarda) = await janela()
        await guarda.quebra(aoMudar: true)
        await janela.pede(.apagarTudo)
        await janela.confirma()
        #expect(janela.tela == .danificado && janela.pergunta == nil)
        #expect(janela.recado == .init(texto: Textos.naoApagouTudo, falhou: true))
        await janela.pede(.apagarTudo)
        #expect(janela.esperaResposta)
    }

    @Test("A pergunta da primeira vez sai da frente e volta quando o arquivo se ler")
    func primeiraVez() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro(respondeu: false))
        #expect(janela.pergunta == .primeiraVez)
        await guarda.quebra(aoLer: Quebrou())
        await janela.atualiza()
        #expect(janela.pergunta == .primeiraVez && janela.tela == .semAcesso)
        await guarda.quebra(
            aoLer: Danificado(
                pedidos: nil, temTotais: true, pausado: false, respondeu: false,
                perdeuOPrazo: false))
        await janela.atualiza()
        #expect(janela.pergunta == nil && janela.tela == .danificado)
        await janela.pede(.apagarTudo)
        await janela.confirma()
        #expect(janela.tela == .aberta && janela.pergunta == .primeiraVez)
    }
}
