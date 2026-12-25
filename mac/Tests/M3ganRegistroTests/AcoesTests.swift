import Foundation
import Testing

@testable import M3ganRegistro

@MainActor
@Suite("O que cada botão da janela do registro faz")
struct AcoesTests {
    @Test("Antes da resposta da primeira vez, só há a pergunta, e nada mais funciona")
    func primeiraVez() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro([], totais: [], respondeu: false))
        #expect(janela.pergunta == .primeiraVez)
        await janela.pede(.apagarTudo)
        await janela.pausa()
        await janela.atualiza()
        #expect(janela.pergunta == .primeiraVez)
        #expect(await guarda.feitos == [])
    }

    @Test("O sim e o não da primeira vez são gravados", arguments: [true, false])
    func resposta(guardar: Bool) async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro([], totais: [], respondeu: false))
        if guardar { await janela.confirma() } else { await janela.desiste() }
        #expect(await guarda.feitos == ["responder \(guardar)"])
        #expect(janela.pergunta == nil && janela.registro.pausado == !guardar)
    }

    @Test("Se a resposta não for gravada, a pergunta continua")
    func respostaPerdida() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro(respondeu: false))
        await guarda.quebra(aoMudar: true)
        await janela.confirma()
        #expect(janela.pergunta == .primeiraVez)
        #expect(janela.aviso == .init(texto: Textos.naoGravouAResposta, falhou: true))
    }

    @Test("Apagar um só acontece depois do sim, e só nele")
    func apagarUm() async {
        let (janela, guarda) = await Exemplo.janela()
        janela.abre(11)
        await janela.pede(.apagar(11))
        #expect(await guarda.feitos == [])
        await janela.desiste()
        #expect(janela.pergunta == nil && janela.aberto == 11)
        await janela.pede(.apagar(11))
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar 11"])
        #expect(janela.registro.pedidos.map(\.id) == [12, 9, 8, 6, 5, 4])
        #expect(janela.aberto == nil)
        #expect(janela.aviso == .init(texto: "Pedido apagado.", falhou: false))
    }

    @Test("Um pedido que já saiu do registro não é perguntado")
    func apagarQuemSumiu() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.naProximaLeitura { $0.pedidos.removeFirst() }
        await janela.pede(.apagar(12))
        #expect(janela.pergunta == nil)
        #expect(janela.aviso?.texto == Textos.jaNaoEstava)
        await janela.pede(.apagar(11))
        #expect(janela.pergunta == .apagar(11) && janela.aviso == nil)
        await guarda.naProximaLeitura { $0.pedidos.removeFirst() }
        await janela.confirma()
        #expect(janela.pergunta == nil && janela.aviso?.texto == Textos.jaNaoEstava)
        #expect(await guarda.feitos == [])
    }

    @Test("Um não que chega enquanto o sim ainda lê o arquivo vale, e nada é apagado")
    func naoDuranteALeitura() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.prendeLeitura()
        let sim = Task { await janela.confirma() }
        while await !guarda.estaPresa { await Task.yield() }
        await janela.desiste()
        await guarda.solta()
        _ = await sim.value
        #expect(janela.pergunta == nil && janela.registro.pedidos.count == 7)
        #expect(await guarda.feitos == [])
    }

    @Test("Se o registro ainda espera a resposta da primeira vez, ela vem antes de tudo")
    func primeiraVezAntes() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.naProximaLeitura { $0.respondeu = false }
        await janela.pede(.exportar)
        #expect(janela.pergunta == .primeiraVez)
    }

    @Test("Se apagar falhar, o pedido continua na lista e o aviso diz isso")
    func apagarFalha() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoMudar: true)
        await janela.pede(.apagar(12))
        await janela.confirma()
        #expect(janela.registro.pedidos.count == 7)
        #expect(janela.aviso == .init(texto: Textos.naoApagouUm, falhou: true))
    }

    @Test("Apagar tudo leva os pedidos e os totais, e limpa a busca")
    func apagarTudo() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro(pausado: true))
        janela.busca = "excel"
        await janela.pede(.apagarTudo)
        #expect(janela.somem == 7)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
        #expect(janela.registro.pedidos.isEmpty && janela.registro.totais.isEmpty)
        #expect(janela.busca == "" && janela.registro.pausado)
        #expect(janela.aviso?.texto == "Registro apagado.")
    }

    @Test("Se entrar um pedido entre a pergunta e o sim, ela volta com o número novo")
    func numeroMudou() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.naProximaLeitura {
            $0.pedidos.append(Exemplo.pedido(13, Exemplo.agora, "abre o Word"))
        }
        await janela.confirma()
        #expect(await guarda.feitos == [])
        #expect(janela.pergunta == .apagarTudo && janela.somem == 8)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
    }

    @Test("Só com totais, apagar tudo também funciona")
    func apagarSoTotais() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro([]))
        await janela.pede(.apagarTudo)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
    }

    @Test("Diminuir o prazo pergunta e conta o pedido que vence agora")
    func prazoMenor() async {
        let trinta = Exemplo.agora.addingTimeInterval(-86400 * 30)
        let (janela, guarda) = await Exemplo.janela(
            Exemplo.registro([
                Exemplo.pedido(3, trinta.addingTimeInterval(1), "um"),
                Exemplo.pedido(2, trinta, "dois"), Exemplo.pedido(1, trinta - 1, "três"),
            ]))
        await janela.pede(.prazo(30))
        #expect(janela.pergunta == .prazo(30) && janela.somem == 2)
        #expect(await guarda.feitos == [])
        await janela.confirma()
        #expect(await guarda.feitos == ["prazo 30"])
        #expect(janela.registro.pedidos.map(\.id) == [3] && janela.registro.prazo == 30)
        #expect(janela.aviso?.texto == "Prazo mudado para 30 dias.")
    }

    @Test("Aumentar o prazo, ou diminuir sem nada vencido, não pergunta", arguments: [365, 70])
    func prazoSemPergunta(dias: Int) async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.prazo(dias))
        #expect(janela.pergunta == nil)
        #expect(await guarda.feitos == ["prazo \(dias)"])
    }

    @Test("Se o prazo não for gravado, o de antes continua")
    func prazoFalha() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoMudar: true)
        await janela.pede(.prazo(365))
        #expect(janela.registro.prazo == 90)
        #expect(janela.aviso == .init(texto: Textos.naoMudouOPrazo, falhou: true))
    }

    @Test("Pausar e voltar a guardar valem na hora")
    func pausar() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pausa()
        #expect(janela.registro.pausado && janela.aviso == nil)
        await janela.voltaAGuardar()
        #expect(!janela.registro.pausado)
        #expect(janela.aviso == .init(texto: Textos.voltou, falhou: false))
        #expect(await guarda.feitos == ["pausar", "voltar"])
    }

    @Test("A pausa e a volta que falham dizem o que ficou valendo")
    func pausarFalha() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoMudar: true)
        await janela.pausa()
        #expect(janela.aviso == .init(texto: Textos.pausaSoNaMemoria, falhou: true))
        await janela.voltaAGuardar()
        #expect(janela.aviso == .init(texto: Textos.naoVoltou, falhou: true))
    }

    @Test("Exportar só entrega a cópia depois do sim")
    func exportar() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.exportar)
        #expect(janela.pergunta == .exportar)
        #expect(await janela.confirma() == "{}")
        janela.salvou("registro.json")
        #expect(janela.aviso?.texto == "Cópia salva como registro.json, na pasta que você escolheu.")
        janela.salvou(nil)
        #expect(janela.aviso == .init(texto: Textos.naoExportou, falhou: true))
        await guarda.quebra(aoMudar: true)
        await janela.pede(.exportar)
        #expect(await janela.confirma() == nil)
        #expect(janela.aviso?.falhou == true)
    }

    @Test("Sem pergunta aberta, confirmar não faz nada")
    func confirmarSemPergunta() async {
        let (janela, guarda) = await Exemplo.janela()
        #expect(await janela.confirma() == nil)
        #expect(await guarda.feitos == [])
    }

    @Test("Com uma pergunta aberta, outra não entra no lugar, e a pausa espera")
    func umaPerguntaPorVez() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.naProximaLeitura { $0.pedidos.removeAll() }
        await janela.pede(.exportar)
        await janela.pausa()
        await janela.atualiza()
        // Nem lê de novo: a lista embaixo da pergunta é a mesma que ela contou.
        #expect(janela.pergunta == .apagarTudo && janela.registro.pedidos.count == 7)
        #expect(await guarda.feitos == [])
    }

    @Test("Enquanto uma ação espera o disco, o segundo clique não faz nada")
    func cliqueDuplo() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagar(12))
        await guarda.prende()
        let primeiro = Task { await janela.confirma() }
        while await !guarda.estaPresa { await Task.yield() }
        #expect(janela.ocupada)
        await janela.confirma()
        await janela.pede(.apagarTudo)
        #expect(janela.pergunta == nil)
        await guarda.solta()
        _ = await primeiro.value
        #expect(await guarda.feitos == ["apagar 12"])
        #expect(!janela.ocupada && janela.aviso?.texto == "Pedido apagado.")
    }

    @Test("O arquivo que não abre e o de versão mais nova são telas diferentes")
    func naoAbre() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoLer: Quebrou())
        await janela.atualiza()
        #expect(janela.tela == .semAcesso)
        await guarda.quebra(aoLer: VersaoMaisNova())
        await janela.atualiza()
        #expect(janela.tela == .versaoMaisNova)
        await janela.pede(.apagarTudo)
        await janela.pausa()
        #expect(janela.pergunta == nil)
        #expect(await guarda.feitos == [])
        await guarda.quebra(aoLer: nil)
        await janela.atualiza()
        #expect(janela.tela == .aberta)
    }

    @Test("Se o arquivo sumir entre a pergunta e o sim, nada é apagado")
    func sumiuNoSim() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.quebra(aoLer: Quebrou())
        await janela.confirma()
        #expect(janela.tela == .semAcesso && janela.pergunta == nil)
        #expect(await guarda.feitos == [])
    }

    @Test("Abrir de novo o mesmo pedido fecha, e buscar fecha o que estava aberto")
    func abreEFecha() async {
        let (janela, _) = await Exemplo.janela()
        janela.abre(12)
        #expect(janela.aberto == 12)
        janela.abre(12)
        #expect(janela.aberto == nil)
        janela.abre(12)
        janela.busca = "word"
        #expect(janela.aberto == nil)
    }

    @Test("Quem desenha é avisado de cada mudança")
    func avisaQuemDesenha() async {
        let (janela, _) = await Exemplo.janela()
        var vezes = 0
        janela.aoMudar = { vezes += 1 }
        janela.abre(12)
        #expect(vezes > 0)
        vezes = 0
        janela.busca = "word"
        #expect(vezes > 0)
        vezes = 0
        await janela.pausa()
        #expect(vezes > 0)
    }
}
