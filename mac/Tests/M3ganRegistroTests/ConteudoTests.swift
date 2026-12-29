import Foundation
import Testing

@testable import M3ganRegistro

@MainActor
@Suite("O que a janela do registro mostra")
struct ConteudoTests {
    /// Escrito aqui, e não lido do código, para uma troca lá reprovar.
    static let oQueFica = [
        "**O que fica guardado:** o texto do pedido, a hora, os apps usados, o número de passos, o resultado, o tempo e o custo.",
        "**O que não fica:** áudio, imagem, o que estava na tela, o que eu escrevi por você, nem e-mail ou documento.",
        "**Senha, código e número de cartão:** quando reconheço um deles no pedido, guardo só uma marca no lugar.",
    ]

    @Test("A lista sai por dia, do mais novo para o mais antigo, com hoje e ontem")
    func dias() async {
        let embaralhados = Exemplo.pedidos.reversed().map { $0 }
        let (janela, _) = await Exemplo.janela(Exemplo.registro(embaralhados))
        #expect(janela.quadro == nil && janela.recado == nil && janela.pausa == nil)
        #expect(
            janela.faixa
                == .init(sinal: .osso, titulo: "Registro ligado", resumo: "7 pedidos guardados"))
        #expect(
            janela.dias.map(\.titulo) == [
                "Hoje, quinta-feira, 24 de dezembro", "Ontem, quarta-feira, 23 de dezembro",
                "Quarta-feira, 18 de novembro", "Terça-feira, 20 de outubro",
            ])
        #expect(janela.dias.map { $0.pedidos.map(\.id) } == [[12, 11], [9, 8, 6], [5], [4]])
        #expect(JanelaDoRegistro.soNesteMac == "O registro fica só neste Mac.")
    }

    @Test("O dia vira à meia-noite da pessoa, e outro ano aparece na data")
    func viradaDoDia() async {
        let pedidos = [
            Exemplo.pedido(3, Exemplo.data(2026, 12, 24, 0, 0), "um"),
            Exemplo.pedido(2, Exemplo.data(2026, 12, 23, 23, 59), "dois"),
            Exemplo.pedido(1, Exemplo.data(2025, 12, 31, 12, 0), "três"),
        ]
        let (janela, _) = await Exemplo.janela(Exemplo.registro(pedidos))
        #expect(
            janela.dias.map(\.titulo) == [
                "Hoje, quinta-feira, 24 de dezembro", "Ontem, quarta-feira, 23 de dezembro",
                "Quarta-feira, 31 de dezembro de 2025",
            ])
        #expect(janela.hora(pedidos[0]) == "00:00" && janela.hora(pedidos[1]) == "23:59")
    }

    @Test("No mesmo instante, o que entrou por último vem antes")
    func empate() async {
        let pedidos = [1, 3, 2].map { Exemplo.pedido($0, Exemplo.agora, "abre o Word") }
        let (janela, _) = await Exemplo.janela(Exemplo.registro(pedidos))
        #expect(janela.dias.map { $0.pedidos.map(\.id) } == [[3, 2, 1]])
    }

    @Test(
        "A busca olha o texto e o app, sem diferença de maiúscula ou acento",
        arguments: [
            ("OUTLOOK", [12, 5]), (" paragrafo ", [4]), ("Não,", [9]), ("excel", [9, 8]),
            ("word\n", [4]), ("", [12, 11, 9, 8, 6, 5, 4]), ("  ", [12, 11, 9, 8, 6, 5, 4]),
        ] as [(String, [Int64])])
    func busca(texto: String, ids: [Int64]) async {
        let (janela, _) = await Exemplo.janela()
        janela.busca = texto
        #expect(janela.dias.flatMap(\.pedidos).map(\.id) == ids)
        #expect(janela.faixa.resumo == "7 pedidos guardados")
        #expect(!janela.buscaVazia && janela.quadro == nil)
        // Só espaços não é busca, e os totais continuam à vista.
        #expect(janela.meses.isEmpty == (texto.contains { !$0.isWhitespace }))
    }

    @Test("Um registro com pedidos e ainda sem totais mostra a lista")
    func semTotais() async {
        let (janela, _) = await Exemplo.janela(Exemplo.registro(totais: []))
        #expect(!janela.vazia && janela.quadro == nil && janela.dias.count == 4)
        #expect(janela.meses.isEmpty)
    }

    @Test("A busca sem resultado diz o que procurou e oferece limpar")
    func buscaVazia() async {
        let (janela, _) = await Exemplo.janela()
        janela.busca = " contrato "
        #expect(janela.buscaVazia)
        #expect(
            janela.quadro
                == .init(
                    titulo: "Nenhum pedido com “contrato”",
                    paragrafos: ["A busca olha o texto do pedido e o nome do app."],
                    sim: "Limpar a busca"))
        #expect(janela.meses.isEmpty)
        // Com outra coisa no lugar da lista, a busca não oferece saída.
        await janela.pede(.exportar)
        #expect(!janela.buscaVazia)
    }

    @Test("Com o registro vazio ou fora do ar, a busca que ficou no campo não aparece")
    func buscaSemLista() async {
        let (vazia, _) = await Exemplo.janela(Exemplo.registro([], totais: []))
        vazia.busca = "contrato"
        #expect(!vazia.buscaVazia && vazia.quadro?.titulo == "Ainda não há pedidos aqui")
        let (fora, guarda) = await Exemplo.janela()
        fora.busca = "contrato"
        await guarda.quebra(aoLer: Quebrou())
        await fora.atualiza()
        #expect(!fora.buscaVazia && fora.quadro?.titulo == "Não consegui abrir o registro")
    }

    @Test("Buscar, ou abrir outro pedido, vale como não para a pergunta de apagar um")
    func perguntaQueFecha() async {
        let (janela, guarda) = await Exemplo.janela()
        let saidas: [@MainActor () -> Void] = [
            { janela.busca = "contrato" }, { janela.busca = "" }, { janela.abre(9) },
        ]
        for sai in saidas {
            janela.busca = "outlook"
            await janela.pede(.apagar(12))
            #expect(janela.pergunta == .apagar(12))
            sai()
            #expect(janela.pergunta == nil)
            await janela.confirma()
            #expect(await guarda.feitos == [])
        }
        await janela.pede(.apagarTudo)
        janela.abre(9)
        #expect(janela.pergunta == .apagarTudo)
    }

    @Test("Se o pedido fecha enquanto a pergunta dele ainda lê o arquivo, ela não abre")
    func perguntaQueFechaAntes() async {
        let saidas: [@MainActor (JanelaDoRegistro) -> Void] = [
            { $0.abre(9) }, { $0.abre(12) }, { $0.busca = "excel" }, { $0.busca = "contrato" },
        ]
        for sai in saidas {
            let (janela, guarda) = await Exemplo.janela()
            janela.abre(12)
            await guarda.prendeLeitura()
            let pede = Task { await janela.pede(.apagar(12)) }
            #expect(await guarda.ficaPresa())
            sai(janela)
            await guarda.solta()
            await pede.value
            #expect(janela.pergunta == nil && janela.aviso == nil)
        }
        // O pedido que a busca esconde não tem onde mostrar a pergunta.
        for busca in ["excel", "contrato"] {
            let (janela, _) = await Exemplo.janela()
            janela.busca = busca
            await janela.pede(.apagar(12))
            #expect(janela.pergunta == nil && janela.buscaVazia == (busca == "contrato"))
        }
        // Quem pede com o pedido fechado o vê aberto, com a pergunta dentro.
        let (janela, _) = await Exemplo.janela()
        await janela.pede(.apagar(12))
        #expect(janela.pergunta == .apagar(12) && janela.aberto == 12)
    }

    @Test("Os detalhes de um pedido")
    func detalhes() async {
        var pedido = Exemplo.pedidos[0]
        (pedido.nota, pedido.trabalho) = (.boa, "Proposta Farol")
        let (janela, _) = await Exemplo.janela()
        #expect(janela.resumo(pedido) == "Microsoft Outlook. Sem confirmação.")
        #expect(
            janela.detalhes(pedido).map { "\($0.nome): \($0.valor)" } == [
                "Como chegou: Você falou",
                "Resultado: Sem confirmação. Os passos acabaram, e eu não confirmei se a tarefa terminou.",
                "Passos: 4", "Tempo: 56,6 s", "Custo: US$ 0,0073",
                "Conteúdo lido: Para fazer isto, mandei o texto de uma ou mais janelas ao modelo de IA. Ele não foi guardado aqui.",
                "Sua avaliação: Boa", "Trabalho: Proposta Farol",
            ])
        pedido.nota = .ruim
        #expect(janela.detalhes(pedido).contains(.init(nome: "Sua avaliação", valor: "Ruim")))
        pedido.leuDeFora = false
        #expect(
            janela.detalhes(pedido).contains(
                .init(nome: "Conteúdo lido", valor: "Nenhum texto de janela foi ao modelo de IA.")))
        pedido.apps = []
        #expect(janela.resumo(pedido) == "Sem confirmação.")
        pedido.apps = ["Safari", "Notas"]
        #expect(janela.resumo(pedido) == "Safari, Notas. Sem confirmação.")
    }

    @Test("Uma correção mostra o pedido corrigido enquanto ele existir")
    func correcao() async {
        let (janela, _) = await Exemplo.janela()
        let ultima = { janela.detalhes(Exemplo.pedidos[2]).last }
        #expect(ultima() == .init(nome: "Corrige", valor: "“somar a coluna de despesas”"))
        await janela.pede(.apagar(8))
        await janela.confirma()
        #expect(ultima()?.nome == "Conteúdo lido")
        #expect(janela.detalhes(Exemplo.pedidos[0]).last?.nome == "Conteúdo lido")
    }

    @Test("Como o pedido chegou e como terminou")
    func origemEResultado() async {
        let (janela, _) = await Exemplo.janela()
        let linhas = Exemplo.pedidos.map { janela.detalhes($0) }
        #expect(linhas[1][0].valor == "Você escreveu")
        #expect(linhas[1][1].valor == "Recusado. Eu não fiz este pedido.")
        #expect(linhas[3][1].valor == "Parado. A tarefa parou antes do fim.")
        #expect(linhas[4][0].valor == "Outro programa do Mac pediu")
        #expect(linhas[4][1].valor == "Travou. Não achei um caminho e parei.")
        #expect(
            Textos.resultado(.concluido) == ("Concluído", "Conferi na tela que a tarefa terminou."))
    }

    @Test("Só o pedido com a marca explica a marca")
    func marca() async {
        let (janela, _) = await Exemplo.janela()
        #expect(janela.explicacaoDaMarca(Exemplo.pedidos[0]) == nil)
        #expect(
            janela.explicacaoDaMarca(Exemplo.pedidos[1])
                == "Este pedido parecia ter uma senha, um código ou um número de cartão, e guardei esta marca no lugar. Às vezes ela cobre o pedido inteiro."
        )
    }

    @Test("Os totais somam o mês inteiro, e custo desconhecido não vira zero")
    func totais() async {
        let semCusto = Total(mes: "2025-12", pedidos: 1, passos: 2, duracao: 3725, custo: nil, semCusto: 1)
        let (janela, _) = await Exemplo.janela(
            Exemplo.registro(totais: Exemplo.totais + [semCusto]))
        #expect(
            janela.meses == [
                .init(
                    nome: "Set. de 2026", pedidos: "41", passos: "118", tempo: "18 min",
                    custo: "US$ 0,21 ou mais"),
                .init(
                    nome: "Ago. de 2026", pedidos: "26", passos: "73", tempo: "11 min",
                    custo: "US$ 0,14"),
                .init(
                    nome: "Dez. de 2025", pedidos: "1", passos: "2", tempo: "1 h 2 min",
                    custo: "Não sei"),
            ])
        #expect(
            janela.explicacaoDosTotais
                == "Passado o prazo de 90 dias, o pedido é apagado e ficam só estes totais.")
        await janela.pede(.prazo(180))
        #expect(janela.explicacaoDosTotais.hasPrefix("Passado o prazo de 6 meses, "))
    }

    @Test("Sem o custo de algum pedido do mês, o total diz que é pelo menos aquilo")
    func custoDeParte() async {
        for (semCusto, custo) in [(0, "US$ 0,21"), (2, "US$ 0,21 ou mais"), (nil, "US$ 0,21 ou mais")]
            as [(Int?, String)]
        {
            let total = Total(
                mes: "2026-09", pedidos: 30, passos: 100, duracao: 1000, custo: 210_000,
                semCusto: semCusto)
            let (janela, _) = await Exemplo.janela(Exemplo.registro(totais: [total]))
            #expect(janela.meses.map(\.custo) == [custo])
        }
    }

    @Test("A janela conta os itens que não conseguiu ler, e a falha de gravação vem antes")
    func ilegiveis() async {
        var registro = Exemplo.registro()
        registro.ilegiveis = [Exemplo.agora]
        let (um, _) = await Exemplo.janela(registro)
        #expect(um.recado?.falhou == true)
        #expect(
            um.recado?.texto
                == "Não consegui ler 1 item do registro. Ele não aparece aqui nem na cópia exportada. “Apagar tudo” apaga esse item também."
        )
        registro.ilegiveis = [Exemplo.agora, Exemplo.agora]
        let (dois, _) = await Exemplo.janela(registro)
        #expect(
            dois.recado?.texto
                == "Não consegui ler 2 itens do registro. Eles não aparecem aqui nem na cópia exportada. “Apagar tudo” apaga esses itens também."
        )
        registro.falhas = 1
        let (falha, _) = await Exemplo.janela(registro)
        #expect(falha.recado?.texto.hasPrefix("Não consegui gravar") == true)
    }

    @Test("Se só sobram itens que não se leem, dá para apagar tudo, e a pergunta não inventa conta")
    func soIlegiveis() async {
        var registro = Exemplo.registro([], totais: [])
        #expect(await !Exemplo.janela(registro).0.temOQueApagar)
        registro.ilegiveis = [Exemplo.agora]
        let (janela, _) = await Exemplo.janela(registro)
        #expect(janela.vazia && janela.temOQueApagar && janela.faixa.resumo.isEmpty)
        #expect(janela.quadro?.titulo == "Nenhum pedido para mostrar")
        #expect(
            janela.quadro?.paragrafos == [
                "Só sobraram itens que não consegui ler. O próximo pedido que você fizer aparece nesta lista quando a tarefa acabar."
            ])
        await janela.pausa()
        #expect(janela.quadro?.titulo == "Não estou guardando nada")
        #expect(
            janela.quadro?.paragrafos == [
                "O registro está pausado, e só sobraram itens que não consegui ler. Ele continua pausado até você voltar a guardar, mesmo depois de reabrir o app."
            ])
        let (soAteFechar, _) = await Exemplo.janela(
            Registro(
                pedidos: [], totais: [], pausado: true, pausaSoAteFechar: true, prazo: 90,
                respondeu: true, falhas: 0, ilegiveis: [Exemplo.agora]))
        #expect(
            soAteFechar.quadro?.paragrafos == [
                "O registro está pausado, e só sobraram itens que não consegui ler. Não consegui gravar a pausa, e ela vale só até você fechar o app."
            ])
        await janela.pede(.apagarTudo)
        #expect(janela.quadro?.paragrafos
                == ["O arquivo do registro começa de novo, vazio. Não dá para desfazer."])
        await janela.confirma()
        #expect(!janela.temOQueApagar && janela.faixa.resumo == "Nenhum pedido guardado")
        #expect(await Exemplo.janela(Exemplo.registro([])).0.temOQueApagar)
    }

    @Test("O registro pausado diz o que a pausa faz")
    func pausado() async {
        let (janela, _) = await Exemplo.janela(Exemplo.registro(pausado: true))
        #expect(
            janela.faixa
                == .init(sinal: .pausa, titulo: "Registro pausado", resumo: "7 pedidos guardados"))
        #expect(
            janela.pausa
                == "Nada do que você pedir agora entra aqui, nem depois de reabrir o app. O que já estava guardado continua."
        )
        await janela.pede(.apagarTudo)
        #expect(janela.pausa == nil)
        #expect(
            janela.quadro?.pontos.first == "O registro continua pausado, e o prazo não muda.")
    }

    @Test("A pausa que não foi gravada não promete valer depois de reabrir o app")
    func pausaSoNaMemoria() async {
        let frase = "Não consegui gravar a pausa, e ela vale só até você fechar o app."
        let (janela, guarda) = await Exemplo.janela()
        await guarda.quebra(aoMudar: true)
        await janela.pausa()
        janela.abre(12)
        #expect(janela.aviso == nil)
        #expect(janela.pausa == "\(frase) O que já estava guardado continua.")
        // A volta que falha não muda a pausa, e a que vale acaba com ela.
        await janela.voltaAGuardar()
        #expect(janela.registro.pausaSoAteFechar)
        await guarda.quebra(aoMudar: false)
        await janela.voltaAGuardar()
        #expect(!janela.registro.pausaSoAteFechar && janela.pausa == nil)
        await janela.pausa()
        #expect(janela.pausa?.contains("nem depois de reabrir o app") == true)
        // Depois de gravada, uma volta que falha também não a muda.
        await guarda.quebra(aoMudar: true)
        await janela.voltaAGuardar()
        #expect(!janela.registro.pausaSoAteFechar)

        let (vazia, quebrada) = await Exemplo.janela(Exemplo.registro([], totais: []))
        await quebrada.quebra(aoMudar: true)
        await vazia.pausa()
        #expect(vazia.quadro?.paragrafos == ["O registro está vazio e pausado. \(frase)"])
    }

    @Test("A pausa e a volta que nem saíram não mudam o que a janela diz da pausa")
    func pausaQueNemSaiu() async {
        let (janela, guarda) = await Exemplo.janela()
        await janela.pede(.apagar(12))
        await janela.pausa()
        #expect(!janela.registro.pausaSoAteFechar)
        await janela.desiste()
        await guarda.quebra(aoMudar: true)
        await janela.pausa()
        await guarda.quebra(aoMudar: false)
        await janela.pede(.apagar(12))
        await janela.pausa()
        #expect(janela.registro.pausaSoAteFechar)
        await janela.voltaAGuardar()
        #expect(janela.registro.pausaSoAteFechar)
        #expect(await guarda.feitos == [])
    }

    @Test("Vazio, ligado ou pausado, a janela diz o que fica guardado")
    func vazio() async {
        let (ligada, _) = await Exemplo.janela(Exemplo.registro([], totais: []))
        #expect(ligada.vazia && ligada.faixa.resumo == "Nenhum pedido guardado")
        #expect(
            ligada.quadro
                == .init(
                    titulo: "Ainda não há pedidos aqui",
                    paragrafos: [
                        "O próximo pedido que você fizer aparece nesta lista quando a tarefa acabar."
                    ], pontos: Self.oQueFica))
        let (pausada, _) = await Exemplo.janela(Exemplo.registro([], totais: [], pausado: true))
        #expect(pausada.pausa == nil)
        #expect(
            pausada.quadro
                == .init(
                    titulo: "Não estou guardando nada",
                    paragrafos: [
                        "O registro está vazio e pausado. Ele continua pausado até você voltar a guardar, mesmo depois de reabrir o app."
                    ], pontos: Self.oQueFica))
        let (soTotais, _) = await Exemplo.janela(Exemplo.registro([]))
        #expect(!soTotais.vazia && soTotais.quadro == nil && soTotais.meses.count == 2)
    }

    @Test("A primeira vez pergunta, diz o prazo e não guarda nada antes da resposta")
    func primeiraVez() async {
        var registro = Exemplo.registro([], totais: [], respondeu: false)
        registro.prazo = 30
        let (janela, _) = await Exemplo.janela(registro)
        #expect(janela.faixa == .init(sinal: .vermelho, titulo: "Esperando a sua resposta", resumo: ""))
        #expect(
            janela.quadro
                == .init(
                    titulo: "Posso guardar o que você me pede?",
                    paragrafos: [
                        "Serve para você rever o que pediu, quanto demorou e quanto custou. O registro fica só neste Mac, e cada pedido é apagado depois de 30 dias. Você pode ver, apagar, exportar ou pausar quando quiser. Até você responder, não guardo nada."
                    ], pontos: Self.oQueFica, nao: "Não guardar", sim: "Guardar meus pedidos"))
    }

    @Test("Apagar tudo diz quantos pedidos somem e o que não some")
    func apagarTudo() async {
        let (janela, _) = await Exemplo.janela()
        await janela.pede(.apagarTudo)
        #expect(janela.faixa == .init(sinal: .vermelho, titulo: "Esperando a sua resposta", resumo: ""))
        #expect(
            janela.quadro
                == .init(
                    titulo: "Apagar o registro inteiro?",
                    paragrafos: [
                        "Saem do arquivo 7 pedidos e os totais dos meses antigos. Não dá para desfazer."
                    ],
                    pontos: [
                        "O registro continua ligado, e o prazo não muda.",
                        "As cópias que você exportou e os backups deste Mac não são apagados.",
                    ], nao: "Não apagar", sim: "Apagar tudo", apaga: true))
    }

    @Test("Apagar tudo com um pedido só, sem totais, e só com totais")
    func apagarPouco() async {
        let (um, _) = await Exemplo.janela(Exemplo.registro([Exemplo.pedidos[0]], totais: []))
        await um.pede(.apagarTudo)
        #expect(um.quadro?.paragrafos == ["Sai do arquivo 1 pedido. Não dá para desfazer."])
        let (nenhum, _) = await Exemplo.janela(Exemplo.registro([]))
        await nenhum.pede(.apagarTudo)
        #expect(
            nenhum.quadro?.paragrafos == [
                "Saem do arquivo os totais dos meses antigos. Não dá para desfazer."
            ])
    }

    @Test("Apagar um pedido pergunta dentro dele, com a lista à vista")
    func apagarUm() async {
        let (janela, _) = await Exemplo.janela()
        await janela.pede(.apagar(12))
        #expect(janela.quadro == nil && janela.faixa.titulo == "Registro ligado")
        #expect(
            JanelaDoRegistro.perguntaDeApagarUm
                == "**Apagar este pedido?** Ele sai do arquivo, e não dá para desfazer.")
    }

    @Test("Exportar diz o que a cópia leva e avisa que o arquivo pode ser lido")
    func exportar() async {
        let (janela, _) = await Exemplo.janela()
        await janela.pede(.exportar)
        #expect(
            janela.quadro
                == .init(
                    titulo: "Exportar uma cópia do registro?",
                    paragrafos: [
                        "A cópia leva o texto de 7 pedidos, os totais dos meses antigos e os seus ajustes, num arquivo JSON.",
                        "**Quem abrir esse arquivo consegue ler os seus pedidos.** Apagar o registro aqui não apaga a cópia.",
                    ], nao: "Cancelar", sim: "Escolher onde salvar…"))
        let (semTotais, _) = await Exemplo.janela(
            Exemplo.registro([Exemplo.pedidos[0]], totais: []))
        await semTotais.pede(.exportar)
        #expect(
            semTotais.quadro?.paragrafos.first
                == "A cópia leva o texto de 1 pedido e os seus ajustes, num arquivo JSON.")
        let (soTotais, _) = await Exemplo.janela(Exemplo.registro([]))
        await soTotais.pede(.exportar)
        #expect(
            soTotais.quadro?.paragrafos == [
                "A cópia leva os totais dos meses antigos e os seus ajustes, num arquivo JSON.",
                "Apagar o registro aqui não apaga a cópia.",
            ])
    }

    @Test("O prazo menor diz quantos pedidos somem, no singular e no plural")
    func prazo() async throws {
        let (janela, _) = await Exemplo.janela()
        await janela.pede(.prazo(30))
        let dois = try #require(janela.quadro)
        #expect(dois.titulo == "Guardar por 30 dias?" && dois.apaga)
        #expect(
            dois.paragrafos == [
                "2 pedidos são mais antigos que isso e são apagados agora. Ficam só os totais do mês, e não dá para desfazer."
            ])
        #expect(dois.nao == "Manter o prazo de hoje" && dois.sim == "Mudar e apagar 2 pedidos")
        await janela.desiste()
        await janela.pede(.prazo(60))
        #expect(
            janela.quadro?.paragrafos == [
                "1 pedido é mais antigo que isso e é apagado agora. Ficam só os totais do mês, e não dá para desfazer."
            ])
        #expect(janela.quadro?.sim == "Mudar e apagar 1 pedido")
    }

    @Test("Os prazos da lista incluem o de hoje, mesmo fora do comum")
    func prazos() async {
        var registro = Exemplo.registro()
        registro.prazo = 45
        let (janela, _) = await Exemplo.janela(registro)
        #expect(janela.prazos.map(\.dias) == [7, 30, 45, 90, 180, 365])
        #expect(
            janela.prazos.map(\.nome) == [
                "7 dias", "30 dias", "45 dias", "90 dias", "6 meses", "1 ano",
            ])
    }

    @Test("Abrindo, sem acesso e de versão mais nova têm texto próprio e saída")
    func foraDoAr() async {
        let guarda = GuardaDeMentira(Exemplo.registro(), agora: Exemplo.agora)
        let janela = JanelaDoRegistro(guarda: guarda, calendario: Exemplo.calendario)
        #expect(janela.faixa == .init(sinal: .amarelo, titulo: "Abrindo o registro", resumo: ""))
        #expect(janela.quadro == .init(titulo: "", paragrafos: ["Lendo o arquivo neste Mac."]))
        await guarda.quebra(aoLer: Quebrou())
        await janela.atualiza()
        #expect(janela.faixa == .init(sinal: .vermelho, titulo: "Registro fora do ar", resumo: ""))
        let semGuardar = "Eu continuo funcionando, mas nada do que você pedir agora é guardado."
        #expect(
            janela.quadro
                == .init(
                    titulo: "Não consegui abrir o registro",
                    paragrafos: [
                        "O arquivo pode estar aberto em outra cópia do app. Feche a outra cópia e tente de novo.",
                        semGuardar,
                    ], sim: "Tentar de novo"))
        await guarda.quebra(aoLer: VersaoMaisNova())
        await janela.atualiza()
        #expect(janela.faixa == .init(sinal: .vermelho, titulo: "Registro fora do ar", resumo: ""))
        #expect(
            janela.quadro
                == .init(
                    titulo: "Este registro é de uma versão mais nova",
                    paragrafos: [
                        "Atualize o app para ver os seus pedidos. Não mexi no arquivo.", semGuardar,
                    ], sim: "Tentar de novo"))
    }

    @Test("A falha de gravação aparece até outro aviso, no singular e no plural")
    func naoGravou() async {
        let (duas, _) = await Exemplo.janela(Exemplo.registro(falhas: 2))
        #expect(
            duas.recado
                == .init(
                    texto:
                        "Não consegui gravar no registro 2 vezes desde que o app abriu. Algum pedido pode ter ficado de fora, ou continuar aqui depois do prazo. Veja se há espaço livre neste Mac.",
                    falhou: true))
        await duas.pede(.apagar(12))
        await duas.confirma()
        #expect(duas.recado?.texto == "Pedido apagado.")
        let (uma, quebrada) = await Exemplo.janela(Exemplo.registro(falhas: 1))
        #expect(uma.recado?.texto.contains("1 vez desde") == true)
        await uma.atualiza()
        #expect(uma.recado != nil)
        await quebrada.quebra(aoLer: Quebrou())
        await uma.atualiza()
        #expect(uma.recado == nil)
    }

    @Test(
        "O tempo",
        arguments: [
            (0, "0,0 s"), (0.44, "0,4 s"), (56.6, "56,6 s"), (59.94, "59,9 s"), (59.96, "1 min"),
            (72, "1 min 12 s"), (1080, "18 min"), (3599.6, "1 h"), (3725, "1 h 2 min"),
            (-3, "0,0 s"),
        ])
    func tempo(segundos: Double, texto: String) { #expect(Textos.tempo(segundos) == texto) }

    @Test(
        "O custo",
        arguments: [
            (nil, "Não sei"), (0, "US$ 0"), (49, "menos de US$ 0,0001"), (50, "US$ 0,0001"),
            (7_300, "US$ 0,0073"), (99_949, "US$ 0,0999"), (99_950, "US$ 0,10"),
            (1_204_999, "US$ 1,20"), (12_055_000, "US$ 12,06"),
        ] as [(Int?, String)])
    func custo(micros: Int?, texto: String) { #expect(Textos.custo(micros) == texto) }

    @Test("Um mês que não dá para ler aparece como veio", arguments: ["2026-13", "2026", "x-y", "2026-12-24"])
    func mesEstranho(mes: String) { #expect(Textos.mes(mes) == mes) }
}
