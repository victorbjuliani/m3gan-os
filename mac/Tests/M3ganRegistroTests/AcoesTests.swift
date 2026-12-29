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
        // A mesma falha de novo passa por um instante sem aviso, para ser falada outra vez.
        var sumiu = false
        janela.aoMudar = { sumiu = sumiu || janela.aviso == nil }
        await janela.desiste()
        #expect(sumiu && janela.aviso?.texto == Textos.naoGravouAResposta)
    }

    @Test("Apagar um só acontece depois do sim, e só nele")
    func apagarUm() async {
        let (janela, guarda) = await Exemplo.janela()
        janela.abre(11)
        await janela.pede(.apagar(11))
        #expect(janela.somem == 1)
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

    @Test("Se um pedido entra entre a leitura e a ordem, a pergunta volta com a conta nova")
    func mudouNaHora() async {
        for pergunta in [JanelaDoRegistro.Pergunta.apagarTudo, .prazo(30)] {
            let (janela, guarda) = await Exemplo.janela()
            await janela.pede(pergunta)
            let antes = janela.somem
            await guarda.naProximaOrdem {
                $0.pedidos.append(
                    Exemplo.pedido(3, Exemplo.data(2026, 10, 1, 9, 0), "um pedido que faltava"))
            }
            await janela.confirma()
            #expect(await guarda.feitos == [])
            #expect(janela.pergunta == pergunta && janela.aviso == nil)
            #expect(janela.somem == antes + 1)
            await janela.confirma()
            #expect(await guarda.feitos.count == 1 && janela.pergunta == nil)
        }
    }

    @Test("Se o que ia vencer já saiu, o prazo muda sem perguntar de novo")
    func venceuNaHora() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.prazo(30))
        #expect(janela.pergunta == .prazo(30) && janela.somem == 2)
        await guarda.naProximaOrdem { $0.pedidos.removeAll { [4, 5].contains($0.id) } }
        await janela.confirma()
        #expect(janela.pergunta == nil && janela.registro.prazo == 30)
        #expect(janela.aviso == .init(texto: Textos.mudou(oPrazoPara: 30), falhou: false))
        #expect(await guarda.feitos == ["prazo 30"])
    }

    @Test("Dois pedidos com o mesmo número contam como dois, e saem com o primeiro sim")
    func numeroRepetido() async {
        let velho = Exemplo.data(2026, 10, 1, 9, 0)
        let pedidos = [Exemplo.pedido(3, velho, "um"), Exemplo.pedido(3, velho, "outro")]
        for pergunta in [JanelaDoRegistro.Pergunta.apagarTudo, .prazo(30)] {
            let (janela, guarda) = await Exemplo.janela(Exemplo.registro(pedidos))
            let linhas = janela.dias.flatMap(\.linhas)
            #expect(linhas.map(\.pedido.texto) == ["um", "outro"])
            #expect(linhas.map(\.chave) == ["3 1", "3 2"])
            await janela.pede(pergunta)
            #expect(janela.somem == 2)
            // Se um deles sai sozinho, a conta é outra, e a pergunta volta.
            await guarda.naProximaLeitura { $0.pedidos.removeLast() }
            await janela.confirma()
            #expect(janela.pergunta == pergunta && janela.somem == 1)
            await guarda.naProximaLeitura { $0.pedidos = pedidos }
            await janela.confirma()
            #expect(janela.pergunta == pergunta && janela.somem == 2)
            #expect(await guarda.feitos == [])
            await janela.confirma()
            #expect(await guarda.feitos.count == 1 && janela.pergunta == nil)
        }
    }

    @Test("Encurtar o prazo diz se leva itens que não se leem, e só apaga com o sim")
    func prazoComIlegiveis() async {
        var registro = Exemplo.registro()
        registro.ilegiveis = [Exemplo.agora, Exemplo.data(2026, 11, 24, 9, 0)]
        let tambem = "Os itens que não consegui ler há mais tempo que isso também são apagados."
        let (janela, guarda) = await Exemplo.janela(registro)
        await janela.pede(.prazo(30))
        #expect(janela.quadro?.paragrafos.first?.hasSuffix(tambem) == true)
        #expect(janela.quadro?.sim == "Mudar e apagar 2 pedidos")
        await janela.desiste()
        #expect(janela.registro.ilegiveis.count == 2)
        // Só com os que não se leem, a pergunta é outra.
        let (sos, guardaDeles) = await Exemplo.janela(
            Exemplo.registro([Exemplo.pedidos[0]]).com(ilegiveis: registro.ilegiveis))
        await sos.pede(.prazo(30))
        #expect(
            sos.quadro
                == .init(
                    titulo: "Guardar por 30 dias?",
                    paragrafos: [
                        "Os itens que não consegui ler há mais tempo que isso são apagados agora, e não dá para desfazer."
                    ], nao: "Manter o prazo de hoje", sim: "Mudar o prazo", apaga: true))
        #expect(await guardaDeles.feitos == [])
        await sos.confirma()
        #expect(await guardaDeles.feitos == ["prazo 30"])
        #expect(sos.registro.ilegiveis == [Exemplo.agora] && sos.registro.pedidos.count == 1)
        // Se nenhum deles sai, a pergunta não fala deles, e sem nada vencido não há pergunta.
        await guarda.naProximaLeitura { $0.ilegiveis.removeLast() }
        await janela.pede(.prazo(30))
        #expect(janela.quadro?.paragrafos.first?.contains("não consegui ler") == false)
        await sos.pede(.prazo(7))
        #expect(sos.pergunta == nil && sos.registro.prazo == 7)
    }

    @Test("Se um item que não se lê vence antes do sim, a pergunta volta e fala dele")
    func ilegivelVenceNaHora() async {
        // Os pedidos vencidos podem sair sozinhos na mesma hora, e sobrar só ele.
        for (naOrdem, saem) in [(false, false), (false, true), (true, false), (true, true)] {
            let (janela, guarda) = await Exemplo.janela()
            await janela.pede(.prazo(30))
            #expect(janela.quadro?.paragrafos.first?.contains("não consegui ler") == false)
            let vence: @Sendable (inout Registro) -> Void = {
                $0.ilegiveis = [Exemplo.data(2026, 11, 24, 9, 0)]
                if saem { $0.pedidos.removeAll { [4, 5].contains($0.id) } }
            }
            await naOrdem ? guarda.naProximaOrdem(vence) : guarda.naProximaLeitura(vence)
            await janela.confirma()
            #expect(await guarda.feitos == [])
            #expect(janela.pergunta == .prazo(30))
            #expect(janela.quadro?.paragrafos.first?.contains("não consegui ler") == true)
            await janela.confirma()
            #expect(await guarda.feitos == ["prazo 30"] && janela.registro.ilegiveis == [])
        }
    }

    @Test("Se todos os pedidos já saíram, apagar os totais ainda pede um sim novo")
    func sobramOsTotais() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.naProximaOrdem { $0.pedidos.removeAll() }
        await janela.confirma()
        #expect(janela.pergunta == .apagarTudo && janela.somem == 0 && janela.aviso == nil)
        #expect(await guarda.feitos == [] && !janela.registro.totais.isEmpty)
    }

    @Test("Se os pedidos mudaram e o arquivo não se lê mais, não há o que perguntar")
    func mudouESumiu() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.naProximaOrdem { $0.pedidos.removeAll() }
        await guarda.quebraDepoisDaOrdem()
        await janela.confirma()
        #expect(janela.pergunta == nil && janela.tela == .semAcesso)
        #expect(await guarda.feitos == [])
    }

    @Test("Quem volta com uma pergunta aberta vê a lista nova assim que ela acaba")
    func voltaComPergunta() async {
        for pergunta in [JanelaDoRegistro.Pergunta.apagarTudo, .exportar, .prazo(30), .apagar(12)] {
            let (janela, guarda) = await Exemplo.janela()
            await janela.pede(pergunta)
            let antes = await guarda.leituras
            await guarda.naProximaLeitura {
                $0.pedidos.append(
                    Exemplo.pedido(3, Exemplo.data(2026, 12, 24, 8, 50), "um pedido novo"))
            }
            await janela.atualiza()
            #expect(await guarda.leituras == antes)
            #expect(janela.pergunta == pergunta && janela.registro.pedidos.count == 7)
            await janela.desiste()
            #expect(await guarda.leituras == antes + 1)
            #expect(janela.registro.pedidos.count == 8)
            // Lido uma vez, não falta mais nada.
            await janela.pede(pergunta)
            await janela.desiste()
            #expect(await guarda.leituras == antes + 2)
        }
    }

    @Test("Quem volta e desiste enquanto o sim ainda lê também vê a lista nova")
    func voltaDuranteOSim() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        let antes = await guarda.leituras
        await guarda.prendeLeitura()
        async let sim = janela.confirma()
        #expect(await guarda.ficaPresa())
        await janela.atualiza()
        await janela.desiste()
        await guarda.solta()
        _ = await sim
        #expect(await guarda.leituras == antes + 2 && janela.pergunta == nil)
        #expect(await guarda.feitos == [])
    }

    @Test("Fechar o pedido também é um não, e a lista nova aparece")
    func fechaComPergunta() async throws {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagar(12))
        await janela.atualiza()
        let antes = await guarda.leituras
        janela.abre(12)
        for _ in 0..<1000 where await guarda.leituras == antes {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await guarda.leituras == antes + 1)
    }

    @Test("Um não que chega enquanto o sim ainda lê o arquivo vale, e nada é apagado")
    func naoDuranteALeitura() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.prendeLeitura()
        let sim = Task { await janela.confirma() }
        #expect(await guarda.ficaPresa())
        await janela.desiste()
        await guarda.solta()
        _ = await sim.value
        #expect(janela.pergunta == nil && janela.registro.pedidos.count == 7)
        #expect(await guarda.feitos == [])
    }

    @Test("Depois de um não, a leitura do sim que falha não diz que algo deu errado ao apagar")
    func naoELeituraQueFalha() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.prendeLeitura()
        await guarda.quebra(aoLer: Quebrou())
        let sim = Task { await janela.confirma() }
        #expect(await guarda.ficaPresa())
        await janela.desiste()
        await guarda.solta()
        _ = await sim.value
        #expect(janela.tela == .semAcesso && janela.pergunta == nil && janela.aviso == nil)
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
        // Ele volta a abrir, para a pessoa tentar de novo, a menos que ela já olhe outro.
        #expect(janela.aberto == 12)
        await janela.pede(.apagar(12))
        await guarda.prende()
        let sim = Task { await janela.confirma() }
        #expect(await guarda.ficaPresa())
        janela.abre(9)
        await guarda.solta()
        _ = await sim.value
        #expect(janela.aberto == 9)
    }

    @Test("Se apagar tudo falhar, os pedidos e os totais continuam, e o aviso diz isso")
    func apagarTudoFalha() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoMudar: true)
        await janela.pede(.apagarTudo)
        await janela.confirma()
        #expect(janela.registro.pedidos.count == 7 && janela.registro.totais.count == 3)
        #expect(janela.aviso == .init(texto: Textos.naoApagouTudo, falhou: true))
    }

    @Test("Apagar tudo leva os pedidos e os totais, e limpa a busca")
    func apagarTudo() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro(pausado: true))
        janela.busca = "excel"
        janela.abre(9)
        await janela.pede(.apagarTudo)
        #expect(janela.somem == 7)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
        #expect(janela.registro.pedidos.isEmpty && janela.registro.totais.isEmpty)
        #expect(janela.busca == "" && janela.registro.pausado && janela.aberto == nil)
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
        janela.abre(13)
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"] && janela.aberto == nil)
    }

    @Test("Se sair um pedido, ou sair um e entrar outro, a pergunta também volta")
    func pedidosTrocados() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        await guarda.naProximaLeitura { $0.pedidos.removeLast() }
        await janela.confirma()
        #expect(janela.pergunta == .apagarTudo && janela.somem == 6)
        await guarda.naProximaLeitura {
            $0.pedidos[0] = Exemplo.pedido(13, Exemplo.agora, "abre o Word")
        }
        await janela.confirma()
        #expect(janela.pergunta == .apagarTudo && janela.somem == 6)
        #expect(await guarda.feitos == [])
        await janela.confirma()
        #expect(await guarda.feitos == ["apagar tudo"])
    }

    @Test("Se mais um pedido vencer entre a pergunta do prazo e o sim, ela volta com a conta nova")
    func prazoComRelogio() async {
        let trinta = Exemplo.agora.addingTimeInterval(-86400 * 30)
        let guarda = GuardaDeMentira(
            Exemplo.registro([
                Exemplo.pedido(2, trinta + 60, "um"), Exemplo.pedido(1, trinta, "dois"),
            ]), agora: Exemplo.agora)
        var hora = Exemplo.agora
        let janela = JanelaDoRegistro(guarda: guarda) { hora }
        await janela.pede(.prazo(30))
        #expect(janela.somem == 1)
        hora += 60
        await janela.confirma()
        #expect(janela.pergunta == .prazo(30) && janela.somem == 2)
        #expect(await guarda.feitos == [])
    }

    @Test("Se nada mais vencer na hora do sim, o prazo muda sem perguntar de novo")
    func prazoSemMaisVencidos() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.prazo(30))
        #expect(janela.somem == 2)
        await guarda.naProximaLeitura { $0.pedidos.removeLast(2) }
        await janela.confirma()
        #expect(janela.pergunta == nil && janela.registro.prazo == 30)
        #expect(await guarda.feitos == ["prazo 30"])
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
        #expect(janela.registro.pausado)
        var sumiu = false
        janela.aoMudar = { sumiu = sumiu || janela.aviso == nil }
        await janela.voltaAGuardar()
        #expect(janela.aviso == .init(texto: Textos.naoVoltou, falhou: true))
        // Entre um aviso e outro igual há um instante sem nenhum, e o segundo também é falado.
        #expect(sumiu)
        #expect(janela.registro.pausado)
    }

    @Test("Exportar só entrega a cópia depois do sim")
    func exportar() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.exportar)
        #expect(janela.pergunta == .exportar && janela.somem == 7)
        #expect(await janela.confirma() == "{}")
        janela.salvou("registro.json")
        #expect(janela.aviso?.texto == "Cópia salva como registro.json, na pasta que você escolheu.")
        janela.salvou(nil)
        #expect(janela.aviso == .init(texto: Textos.naoExportou, falhou: true))
        await guarda.quebra(aoMudar: true)
        await janela.pede(.exportar)
        #expect(await janela.confirma() == nil)
        #expect(janela.aviso == .init(texto: Textos.naoExportou, falhou: true))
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
        #expect(await guarda.ficaPresa())
        #expect(janela.ocupada)
        await janela.confirma()
        await janela.pede(.apagarTudo)
        #expect(janela.pergunta == nil)
        await guarda.solta()
        _ = await primeiro.value
        #expect(await guarda.feitos == ["apagar 12"])
        #expect(!janela.ocupada && janela.aviso?.texto == "Pedido apagado.")
    }

    @Test("Com uma ação presa no disco, a volta à janela e a pausa não chegam ao arquivo")
    func nadaPorCima() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagar(12))
        await guarda.prende()
        let sim = Task { await janela.confirma() }
        #expect(await guarda.ficaPresa())
        let antes = await guarda.leituras
        // Se uma delas chegar ao arquivo, a ordem presa se perde: nada mais pode prender.
        await guarda.naoPrendeMais()
        await janela.atualiza()
        await janela.pausa()
        await janela.voltaAGuardar()
        #expect(await guarda.leituras == antes)
        #expect(await guarda.feitos == [])
        await guarda.solta()
        _ = await sim.value
        #expect(await guarda.feitos == ["apagar 12"])
    }

    @Test("Com o sim da primeira vez preso no disco, o não chega tarde")
    func umaRespostaSo() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro([], totais: [], respondeu: false))
        await guarda.prende()
        let sim = Task { await janela.confirma() }
        #expect(await guarda.ficaPresa())
        await guarda.naoPrendeMais()
        await janela.desiste()
        await guarda.solta()
        _ = await sim.value
        #expect(await guarda.feitos == ["responder true"])
    }

    @Test("Se o arquivo sumir com a pergunta da primeira vez aberta, dá para tentar de novo")
    func primeiraVezVolta() async {
        let (janela, guarda) = await Exemplo.janela(Exemplo.registro([], totais: [], respondeu: false))
        await guarda.quebra(aoLer: Quebrou())
        await janela.atualiza()
        #expect(janela.tela == .semAcesso)
        await guarda.quebra(aoLer: nil)
        await janela.atualiza()
        #expect(janela.tela == .aberta && janela.pergunta == .primeiraVez)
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

    @Test(
        "Se o arquivo sumir entre a pergunta e o sim, nada é feito, e o aviso diz o quê",
        arguments: [
            (JanelaDoRegistro.Pergunta.apagar(12), Textos.naoApagouUm),
            (.apagarTudo, Textos.naoApagouTudo), (.exportar, Textos.naoExportou),
            (.prazo(30), Textos.naoMudouOPrazo),
        ])
    func sumiuNoSim(pergunta: JanelaDoRegistro.Pergunta, aviso: String) async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(pergunta)
        #expect(janela.pergunta == pergunta)
        await guarda.quebra(aoLer: Quebrou())
        #expect(await janela.confirma() == nil)
        #expect(janela.tela == .semAcesso && janela.pergunta == nil)
        #expect(await guarda.feitos == [])
        #expect(janela.aviso == .init(texto: aviso, falhou: true))
    }

    @Test("Se o arquivo sumir ao mudar o prazo, o aviso diz que ele não mudou, e só nesse caso")
    func sumiuNoPrazo() async {
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoLer: Quebrou())
        await janela.pede(.apagarTudo)
        #expect(janela.tela == .semAcesso && janela.aviso == nil)
        await janela.pede(.prazo(365))
        #expect(janela.aviso == .init(texto: Textos.naoMudouOPrazo, falhou: true))
        #expect(await guarda.feitos == [])
    }

    @Test(
        "O aviso do prazo novo diz o prazo escolhido",
        arguments: [(365, "1 ano"), (180, "6 meses"), (1, "1 dia"), (120, "120 dias")])
    func nomeDoPrazo(dias: Int, nome: String) async {
        let (janela, _) = await Exemplo.janela(Exemplo.registro([]))
        await janela.pede(.prazo(dias))
        #expect(janela.aviso == .init(texto: "Prazo mudado para \(nome).", falhou: false))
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
        // O campo grava de novo o mesmo texto ao perder o foco.
        janela.abre(4)
        janela.busca = "word"
        #expect(janela.aberto == 4)
        janela.salvou(nil)
        janela.abre(4)
        #expect(janela.aviso == nil)
        janela.salvou(nil)
        janela.busca = ""
        #expect(janela.aviso == nil)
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
