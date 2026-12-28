import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

private let mail = AppDoMac(nome: "Mail", identidade: "com.apple.mail")

private func conteudo(
    _ itens: [(String, String, String?)] = [], texto: String = "Oi, tudo bem?", janela: String = "Entrada",
    pedido: String = "responder a Marina", aviso: String? = nil
) -> Previa {
    let elementos = itens.enumerated().map { Elemento(numero: UInt32($0 + 1), papel: $1.0, nome: $1.1, detalhe: $1.2) }
    return Previa(pedido: pedido, app: "Mail", janela: janela, elementos: elementos, texto: texto, aviso: aviso)
}
private func quadro(_ dela: Previa, antes: Previa? = nil) -> QuadroDaPrevia {
    QuadroDaPrevia(PreviaDoEnvio(app: mail, conteudo: dela, anterior: antes))
}

@Suite("O que a prévia mostra")
struct QuadroDaPreviaTests {
    private let itens: [(String, String, String?)] = [
        ("botão", "Responder", nil), ("botão", "Arquivar", "Marina"), ("campo", "", "Buscar"), ("lista", "Data", nil),
        ("link", "[oculto2]", nil), ("link", "mapa.pdf", nil), ("botão", "", nil),
    ]

    @Test("Uma janela comum mostra para onde vai, o que o sim cobre e o tamanho")
    func comum() {
        let visto = quadro(conteudo(itens, texto: "Ligue para [oculto1] amanhã\ncedo"))
        #expect(visto.titulo == "Posso enviar esta janela ao Claude?")
        #expect(visto.explicacao == "Tudo o que vai desta janela para o Claude, da Anthropic, está nesta prévia.")
        #expect(visto.cobertura == "O sim vale para todas as janelas do Mail, até você fechar a simulação." && visto.semPausa == "As próximas vão ao Claude sem esta pausa.")
        #expect(visto.feitos.isEmpty)
        #expect(QuadroDaPrevia(PreviaDoEnvio(app: mail, conteudo: conteudo(), feitos: ["abrir"], anterior: nil)).feitos == ["abrir"])
        #expect(visto.app == "Mail" && visto.identidade == "com.apple.mail" && visto.aviso == nil && visto.mudancas.isEmpty)
        #expect(visto.pedido == [.texto("responder a Marina")] && visto.janela == [.texto("Entrada")])
        #expect(visto.texto == [.texto("Ligue para "), .oculto("1"), .texto(" amanhã\ncedo")] && visto.temTexto)
        #expect(visto.quantosItens == "7 itens" && visto.quantasPalavras == "4 palavras de texto")
        #expect(visto.tipos == "3 botões, 2 links, 1 campo, 1 lista")
        #expect(visto.quantasPalavras == quadro(conteudo(texto: "a b c d")).quantasPalavras)
        #expect(QuadroDaPrevia(PreviaDoEnvio(app: AppDoMac(nome: "X", identidade: nil), conteudo: conteudo(), anterior: nil)).identidade == "")
    }

    @Test("Um só fica no singular, e o milhar leva ponto")
    func contagens() {
        let um = quadro(conteudo([("controle deslizante", "Volume", nil)], texto: "Oi"))
        #expect(um.quantosItens == "1 item" && um.quantasPalavras == "1 palavra de texto" && um.tipos == "1 controle deslizante")
        #expect(um.filtros.map(\.texto) == ["Todos 1", "Controles deslizantes 1"] && um.temTexto)
        let muitos = quadro(conteudo(Array(repeating: ("item de menu", "Abrir", nil), count: 1_200), texto: ""))
        #expect(muitos.quantosItens == "1.200 itens" && muitos.tipos == "1200 itens de menu")
        #expect(muitos.quantasPalavras == "0 palavras do texto" && !muitos.temTexto && muitos.explicacao.hasPrefix("Tudo o que vai"))
        #expect(!quadro(conteudo(texto: "[oculto1]\n [oculto2]")).temTexto)
        #expect(!quadro(conteudo(texto: "[oculto1]\u{200C} \u{200B}")).temTexto)
        #expect(quadro(conteudo([("opção", "A", nil), ("opção", "B", nil), ("caixa de seleção", "C", nil), ("caixa de seleção", "D", nil)])).tipos == "2 opções, 2 caixas de seleção")
        #expect(quadro(conteudo([("link", "A", nil), ("botão", "B", nil), ("botão", "C", nil), ("link", "D", nil)])).tipos == "2 links, 2 botões")
        #expect(quadro(conteudo(texto: String(repeating: "oi ", count: 1_200))).quantasPalavras == "1.200 palavras de texto")
        let linhas = [String(repeating: "a", count: 80), "", String(repeating: "b", count: 81), "c", String(repeating: "d", count: 30)].joined(separator: "\n")
        #expect(quadro(conteudo(texto: linhas)).linhasDoTexto == [80, 8, 80, 8, 8, 30] && muitos.linhasDoTexto == [8])
    }

    @Test("Diz quantos trechos escondeu, uma vez cada, e por quê")
    func escondidos() {
        let fim = " Posso deixar passar algum. Se vir um segredo aqui, não envie."
        #expect(quadro(conteudo()).escondidos == nil)
        #expect(
            quadro(conteudo([("link", "[oculto1]", nil)], texto: "[oculto1] e [oculto1]")).escondidos
                == "Escondi 1 trecho. Parece um segredo ou repete o que está num campo de senha, código, chave ou cartão. No lugar vai só a marca oculto."
                + fim)
        let varios = conteudo([("campo", "[oculto3]", "[oculto4]")], texto: "Oi", janela: "[oculto2]", pedido: "abrir [oculto1]")
        #expect(
            quadro(varios).escondidos
                == "Escondi 4 trechos. Parecem segredos ou repetem o que está num campo de senha, código, chave ou cartão. No lugar vai só a marca oculto."
                + fim)
        let senha = "Esta janela fala de senha ou código, então não li o texto dela."
        #expect(
            quadro(conteudo(texto: "[oculto2]", janela: "[oculto1]", aviso: senha)).escondidos
                == "Escondi 2 trechos. No lugar de cada um vai só a marca oculto." + fim)
        #expect(quadro(conteudo(texto: "[oculto1]", aviso: senha)).escondidos == "Escondi 1 trecho. No lugar de cada um vai só a marca oculto." + fim)
        // Também no tipo do item, que a máscara esconde quando não o conhece.
        #expect(quadro(conteudo([("[oculto1]", "Sair", nil)])).escondidos?.hasPrefix("Escondi 1 trecho.") == true)
    }

    @Test("Se o texto não vai, diz que vão só os nomes, sem prometer o título")
    func semTexto() {
        let nomes = "Vão para o Claude, da Anthropic, o pedido, o app e os nomes que aparecem nesta prévia."
        for (aviso, esperado) in [
            ("Esta janela fala de senha ou código, então não li o texto dela.", "Esta janela fala de senha ou código, então o texto dela não vai."),
            ("Não consegui ler esta janela até o fim, então não enviei o texto dela.", "Não consegui ler esta janela até o fim, então não enviei o texto dela."),
            ("Esta janela tem texto demais, então só li os nomes de botões e campos.", "Esta janela tem texto demais, então só li os nomes de botões e campos."),
        ] {
            let visto = quadro(conteudo(texto: "[oculto2]", janela: "[oculto1]", aviso: aviso))
            #expect(visto.explicacao == nomes && visto.aviso == esperado && !visto.temTexto)
        }
        // No correio, o texto das outras mensagens vai.
        let correio = quadro(conteudo(texto: "[oculto1]\nOi", aviso: "Uma mensagem fala de senha ou código, então não li o texto dela."))
        #expect(correio.explicacao.hasPrefix("Tudo o que vai") && correio.temTexto)
        #expect(correio.aviso == "Uma mensagem fala de senha ou código, então o texto dela não vai.")
    }

    @Test("A lista mostra o rótulo, o que falta e o que foi escondido, e filtra por tipo e por busca")
    func lista() {
        let visto = quadro(conteudo(itens + [("[oculto3]", "Fim", "[oculto4]")]))
        #expect(visto.itens.map(\.numero) == Array(1...8))
        #expect(visto.itens.map(\.temRotulo) == [false, false, true, true, false, false, false, false])
        #expect(visto.itens[1].detalhe == [.texto("Marina")] && visto.itens[0].detalhe == nil)
        #expect(visto.itens[2].conteudo == [.texto("sem conteúdo")] && visto.itens[2].detalhe == [.texto("Buscar")])
        #expect(visto.itens[3].detalhe == [.texto("sem rótulo")] && visto.itens[7].papel == [.oculto("3")])
        #expect(visto.itens.map(\.papelOculto) == Array(repeating: false, count: 7) + [true])
        #expect(visto.tipos == "3 botões, 2 links, 1 campo, 1 lista, 1 de tipo oculto")
        let soNoTipo = quadro(conteudo([("[oculto1]", "Sair", nil), ("botão", "Entrar", nil)]))
        #expect(soNoTipo.itens.map(\.oculto) == [true, false] && soNoTipo.itens(.ocultos, com: "").map(\.numero) == [1])
        #expect(soNoTipo.itens(.todos, com: "botão").map(\.numero) == [2])
        #expect(visto.filtros.map(\.texto) == ["Todos 8", "Com trecho oculto 2", "Botões 3", "Links 2", "Campos 1", "Listas 1"])
        func numeros(_ filtro: QuadroDaPrevia.Filtro, _ busca: String = "") -> [Int] { visto.itens(filtro, com: busca).map(\.numero) }
        #expect(numeros(.todos) == Array(1...8) && numeros(.ocultos) == [5, 8] && numeros(.tipo("link")) == [5, 6])
        #expect(numeros(.novos).isEmpty && numeros(.todos, " MARINA ") == [2] && numeros(.todos, "buscar") == [3])
        #expect(numeros(.tipo("botão"), "arq") == [2] && numeros(.todos, "oculto 4") == [8] && numeros(.todos, "nada disso").isEmpty)
    }

    @Test("Se a janela mudou, diz o que mudou no título, nos itens e no texto")
    func mudou() {
        let antes = conteudo([("botão", "Abrir", nil), ("linha", "Obra", "Condomínio"), ("botão", "Abrir", nil)])
        let depois = conteudo([("linha", "Fotos", "[oculto1]"), ("botão", "Abrir", nil), ("botão", "", nil)], janela: "Entrada [oculto2]")
        let visto = quadro(depois, antes: antes)
        #expect(visto.titulo == "A janela mudou. Posso enviar a nova?")
        #expect(
            visto.explicacao
                == "Li a janela de novo antes de enviar, e ela estava diferente. A prévia agora é da nova, e a anterior foi descartada.")
        #expect(visto.mudancas.map(\.nome) == ["Título", "Entrou", "Saiu", "Texto"])
        #expect(
            visto.mudancas.map(\.valor) == [
                "antes, “Entrada”. Agora, “Entrada oculto 2”.", "linha “Fotos, oculto 1”, botão", "botão “Abrir”, linha “Obra, Condomínio”",
                "igual ao de antes",
            ])
        #expect(visto.itens.map(\.novo) == [true, false, true])
        #expect(visto.filtros.map(\.texto).prefix(3) == ["Todos 3", "Novos 2", "Com trecho oculto 1"])
        #expect(visto.itens(.novos, com: "").map(\.numero) == [1, 3])

        let cinco = quadro(conteudo((1...5).map { ("link", "L\($0)", nil) }), antes: conteudo())
        #expect(cinco.mudancas[1].valor.hasSuffix("link “L5”"))
        let muitos = quadro(conteudo((1...8).map { ("link", "L\($0)", nil) }, texto: "Outro"), antes: conteudo())
        #expect(
            muitos.mudancas.map(\.valor) == [
                "igual ao de antes", "link “L1”, link “L2”, link “L3”, link “L4”, link “L5” e mais 3", "nenhum item", "diferente do de antes",
            ])
    }

    @Test("Um item em que só o tipo ou só o detalhe mudou conta como outro")
    func itemQueMudou() {
        let antes = conteudo([("botão", "Marina", "Convite")])
        for (papel, detalhe, entrou) in [("link", "Convite", "link “Marina, Convite”"), ("botão", "Recado", "botão “Marina, Recado”"), ("[oculto1]", "Convite", "oculto 1 “Marina, Convite”")] {
            let visto = quadro(conteudo([(papel, "Marina", detalhe)]), antes: antes)
            #expect(visto.itens.map(\.novo) == [true] && visto.mudancas.map(\.valor)[1...2] == [entrou, "botão “Marina, Convite”"])
        }
    }

    @Test("Uma mudança só na ordem ou só no aviso também é dita")
    func mudancaPequena() {
        let itens: [(String, String, String?)] = [("botão", "Abrir", nil), ("botão", "Fechar", nil)]
        let ordem = quadro(conteudo(itens.reversed()), antes: conteudo(itens))
        #expect(ordem.mudancas.map(\.nome) == ["Título", "Entrou", "Saiu", "Texto", "Ordem"])
        #expect(ordem.mudancas.last?.valor == "os itens mudaram de lugar" && !ordem.itens.contains(where: \.novo))
        let saiu = quadro(conteudo([itens[0]]), antes: conteudo(itens))
        #expect(saiu.mudancas.map(\.valor) == ["igual ao de antes", "nenhum item", "botão “Fechar”", "igual ao de antes"])
        let aviso = quadro(conteudo(itens, aviso: "Não consegui ler esta janela até o fim."), antes: conteudo(itens))
        #expect(aviso.mudancas.map(\.nome) == ["Título", "Entrou", "Saiu", "Texto", "Aviso"])
        #expect(aviso.mudancas.last?.valor == "diferente do de antes")
    }

    @Test("A marca é achada mesmo com um caractere invisível colado")
    func marcaColada() {
        for colado in ["\u{200C}", "\u{200D}", "\u{301}", "\u{FE0F}", "\u{20E3}"] {
            let trechos = QuadroDaPrevia.trechos("a [oculto1]\(colado) b[oculto23]")
            #expect(trechos.count == 4 && trechos[1] == .oculto("1") && trechos[3] == .oculto("23"), "\(trechos)")
            #expect(quadro(conteudo(texto: "Rastreio [oculto1]\(colado) amanhã")).escondidos != nil)
        }
        #expect(QuadroDaPrevia.trechos("").isEmpty && QuadroDaPrevia.trechos("[oculto]") == [.texto("[oculto]")])
    }

    @Test("Os textos fixos são os aprovados")
    func fixos() {
        #expect(
            QuadroDaPrevia.rodape
                == "Nada desta prévia é gravado no Mac. A imagem da tela não sai daqui, e campo de senha não é lido. O envio usa o crédito da sua conta do Claude.")
        #expect(QuadroDaPrevia.teclas == "Esc cancela. Return não envia. Espaço no botão envia.")
        #expect(QuadroDaPrevia.tituloDosFeitos == "Vão também os passos já feitos nesta tarefa e o que apareceu depois de cada um")
        #expect(QuadroDaPrevia.semItem == "Nenhum item com esse texto.")
    }
}
