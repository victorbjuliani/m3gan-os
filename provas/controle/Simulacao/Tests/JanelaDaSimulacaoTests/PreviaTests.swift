import AppKit
import Leitura
import M3ganNucleo
@testable import Simulacao
import SwiftUI
import Testing

@testable import JanelaDaSimulacao

private let mail = AppDoMac(nome: "Mail", identidade: "com.apple.mail")
private func conteudo(_ itens: [(String, String, String?)], texto: String, janela: String, aviso: String? = nil) -> Previa {
    let elementos = itens.enumerated().map { Elemento(numero: UInt32($0 + 1), papel: $1.0, nome: $1.1, detalhe: $1.2) }
    return Previa(
        pedido: "responder o e-mail da Marina confirmando a reunião", app: "Mail", janela: janela, elementos: elementos, texto: texto,
        aviso: aviso)
}
private let comum = conteudo(
    [
        ("botão", "Nova mensagem", nil), ("botão", "Responder", nil), ("campo", "", "Buscar"), ("aba", "Todas", nil),
        ("link", "Marina Duarte", nil), ("link", "mapa-da-sala.pdf", "Anexo, 1 página"), ("link", "[oculto2]", nil),
    ],
    texto: "Reunião de quinta\nOi! Consegui a sala do segundo andar para quinta, às 10h. Serve para você?\nSe você se atrasar, ligue para [oculto1].\nObrigada,\nMarina\nFim da mensagem",
    janela: "Entrada, 3 mensagens não lidas")
private let mudou = conteudo(
    [("botão", "Nova mensagem", nil), ("botão", "Responder", nil), ("link", "Rafael Pires", "Fotos da viagem")],
    texto: comum.texto, janela: "Entrada, 4 mensagens não lidas")
private let senha = conteudo(
    [("botão", "Voltar", nil), ("campo", "[oculto1]", "E-mail de contato"), ("campo", "", "Senha atual"), ("link", "Esqueci a senha", nil)],
    texto: "[oculto3]", janela: "[oculto2]", aviso: "Esta janela fala de senha ou código, então não li o texto dela.")
private let longa = conteudo(
    (1...90).map { ("link", "Trilha \($0)", $0 % 3 == 0 ? "Fácil" : nil) },
    texto: (1...40).map { "A trilha \($0) segue o rio por dentro da mata e tem dois riachos para atravessar na seca." }.joined(separator: "\n"),
    janela: "Guia de trilhas")
private func previa(_ dela: Previa, antes: Previa? = nil) -> Momento { .previa(PreviaDoEnvio(app: mail, conteudo: dela, anterior: antes)) }

/// Os estados do protótipo da prévia, com dados inventados.
let previas: [(String, Momento)] = [
    ("previa-comum", previa(comum)), ("previa-senha", previa(senha)), ("previa-longa", previa(longa)),
    ("previa-mudou", previa(mudou, antes: comum)), ("previa-lendo", .lendo), ("previa-enviada", .enviou(mail)),
    ("previa-cancelada", .naoEnviou(mail, jaFoi: false)),
    ("previa-nada", .nadaVai(motivo: "Parei porque este app guarda senhas, e eu não leio a janela dele. Faça esta parte você.", jaFoi: false)),
    ("previa-segundo-app", .previa(PreviaDoEnvio(app: mail, conteudo: comum, feitos: ["abrir o convite", "ver os horários"], anterior: nil))),
]

extension JanelaTests {
    /// Abre a prévia numa janela à vista e entrega como lê-la e como apertar um botão pelo nome.
    private func comPrevia(
        _ momento: Momento?, aoFazer: ((Quadro.Acao) -> Void)? = nil,
        _ prova: (Modelo, NSWindow, _ ler: () throws -> [String], _ apertar: (String) throws -> Void) throws -> Void
    ) throws {
        let (modelo, janela) = aVista(momento, aoFazer: aoFazer)
        defer { janela.close() }
        try prova(modelo, janela, { LeituraDeTela.textos() }, { nome in
            let botao = try #require(LeituraDeTela.achar(nome), "\(nome)")
            #expect(AXUIElementPerformAction(botao, "AXPress" as CFString) == .success, "\(nome)")
            RunLoop.main.run(until: .now + 0.2)
        })
    }

    /// Uma janela à vista, com o teclado nela.
    private func aVista(_ momento: Momento?, aoFazer: ((Quadro.Acao) -> Void)?) -> (Modelo, NSWindow) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.finishLaunching()
        let modelo = novoModelo()
        if let momento { modelo.mostrar(momento, em: telas) }
        let (janela, _) = abrir(Janela(modelo: modelo, aoFazer: aoFazer))
        janela.makeKeyAndOrderFront(nil)
        return (modelo, janela)
    }

    /// O que os botões fizeram, e o que acontece depois de cada um.
    private final class Feitas {
        var acoes: [Quadro.Acao] = []
        var depois: () -> Void = {}
        func anotar(_ acao: Quadro.Acao) {
            acoes.append(acao)
            depois()
        }
    }

    /// Fora do laço, para o segundo da espera poder passar.
    private func esperarOBotao(_ modelo: Modelo) async throws {
        while modelo.segurandoOEnvio { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// Aperta ou segura uma tecla.
    private func teclar(_ letra: String, _ codigo: UInt16, em janela: NSWindow, repete: Bool = false, solta: Bool = true) throws {
        for tipo in solta ? [NSEvent.EventType.keyDown, .keyUp] : [.keyDown] {
            let tecla = try #require(
                NSEvent.keyEvent(
                    with: tipo, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: janela.windowNumber, context: nil, characters: letra, charactersIgnoringModifiers: letra,
                    isARepeat: repete, keyCode: codigo))
            if tipo == .keyUp || !janela.performKeyEquivalent(with: tecla) { janela.sendEvent(tecla) }
        }
        RunLoop.main.run(until: .now + 0.1)
    }

    private func soltar(_ letra: String, _ codigo: UInt16, em janela: NSWindow) throws {
        let tecla = try #require(
            NSEvent.keyEvent(
                with: .keyUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: janela.windowNumber, context: nil, characters: letra, charactersIgnoringModifiers: letra,
                isARepeat: false, keyCode: codigo))
        janela.sendEvent(tecla)
        RunLoop.main.run(until: .now + 0.05)
    }

    /// Clica onde fica o botão principal, no mesmo lugar em toda a janela.
    private func clicar(_ janela: NSWindow, vez: Int) throws {
        for tipo in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let mouse = try #require(
                NSEvent.mouseEvent(
                    with: tipo, location: NSPoint(x: 800, y: 33), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: janela.windowNumber, context: nil, eventNumber: vez, clickCount: vez, pressure: 1))
            NSApplication.shared.postEvent(mouse, atStart: false)
        }
        // Quem recebe o primeiro pode buscar o segundo sozinho.
        while let evento = NSApplication.shared.nextEvent(
            matching: [.leftMouseDown, .leftMouseUp], until: .now + 0.2, inMode: .default, dequeue: true)
        { NSApplication.shared.sendEvent(evento) }
        RunLoop.main.run(until: .now + 0.1)
    }

    /// A altura do conteúdo da janela e até onde ela rolou.
    private func rolagem(_ janela: NSWindow) throws -> (altura: CGFloat, ate: CGFloat) {
        let vista = try #require(janela.contentView)
        let area = try #require(achar(NSScrollView.self, em: vista).first)
        return (try #require(area.documentView).frame.height, area.contentView.bounds.minY)
    }

    /// Rola até o fim. A lista só monta os itens que estão à vista, e só eles podem ser lidos.
    private func irAoFim(_ janela: NSWindow) throws {
        let vista = try #require(janela.contentView)
        let area = try #require(achar(NSScrollView.self, em: vista).first)
        let altura = try #require(area.documentView).frame.height
        area.contentView.scroll(to: NSPoint(x: 0, y: max(0, altura - area.contentView.bounds.height)))
        area.reflectScrolledClipView(area.contentView)
        RunLoop.main.run(until: .now + 0.3)
    }

    private func busca(_ janela: NSWindow) throws -> NSTextField? {
        achar(NSTextField.self, em: try #require(janela.contentView)).first { $0.isEditable }
    }

    /// A janela como está agora. Grava a captura, se pedida.
    private func imagem(_ janela: NSWindow, _ nome: String) throws -> Pixels {
        let vista = try #require(janela.contentView)
        let imagem = try #require(vista.bitmapImageRepForCachingDisplay(in: vista.bounds))
        vista.cacheDisplay(in: vista.bounds, to: imagem)
        if let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map({ URL(fileURLWithPath: $0) }) {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            try imagem.representation(using: .png, properties: [:])?.write(to: pasta.appendingPathComponent("\(nome).png"))
        }
        return Pixels(imagem: imagem, escala: imagem.pixelsWide / Int(vista.bounds.width))
    }

    /// Quantos botões cheios há lado a lado, na parte da janela que rola.
    private func cheios(_ pixels: Pixels) -> Int {
        (60..<530).map { pixels.areas($0, escura: true).filter { (80..<400).contains($0) }.count }.max() ?? 0
    }

    @Test("A prévia mostra o pedido, o app, a janela, o tamanho e o que foi escondido, com a lista fechada")
    func previaFechada() throws { try noLaco(aProvaDaPreviaFechada) }
    private func aProvaDaPreviaFechada() throws {
        try comPrevia(previa(comum)) { _, _, ler, _ in
            let visto = try ler()
            for parte in [
                "Ainda não enviei", "Posso enviar esta janela ao Claude?", "Tudo o que vai desta janela", "responder o e-mail da Marina",
                "com.apple.mail", "Entrada, 3 mensagens não lidas", "7 itens", "palavras de texto", "Escondi 2 trechos.", "Texto da janela",
                "3 links, 2 botões, 1 campo, 1 aba", "Nada desta prévia é gravado", "O sim vale para todas as janelas do Mail", "As próximas vão ao Claude sem esta pausa.",
                "Esc cancela. Return não envia.",
            ] { #expect(visto.contains { $0.contains(parte) }, "\(parte)") }
            for fora in ["O que mudou", "Vão também os passos", "mapa-da-sala.pdf", "Todos 7", "novo", "Procurar nos itens"] {
                #expect(!visto.contains { $0.contains(fora) }, "\(fora)")
            }
        }
        // Sem texto que vá, não há o que ler inteiro, e o aviso diz por quê.
        try comPrevia(previa(senha)) { _, _, ler, _ in
            let visto = try ler()
            #expect(visto.contains("Esta janela fala de senha ou código, então o texto dela não vai."))
            #expect(!visto.contains { $0.contains("Texto da janela") } && visto.contains { $0.contains("Vão para o Claude") })
        }
        try comPrevia(previa(mudou, antes: comum)) { _, _, ler, _ in
            let visto = try ler()
            #expect(visto.contains("O que mudou") && visto.contains { $0.contains("Agora, “Entrada, 4 mensagens não lidas”.") })
        }
        try comPrevia(.previa(PreviaDoEnvio(app: mail, conteudo: comum, feitos: ["abrir o convite"], anterior: nil))) { _, _, ler, _ in
            let visto = try ler()
            #expect(visto.contains { $0.contains("Vão também os passos já feitos nesta tarefa") } && visto.contains { $0.contains("abrir o convite") })
        }
        try comPrevia(.enviou(mail)) { _, _, ler, _ in
            let visto = try ler()
            for (fase, foi, agora) in [("Ler a janela", true, false), ("Mostrar a prévia e receber o seu sim", true, false), ("Decidir o próximo passo com o Claude", false, true), ("Checar o risco", false, false)] {
                let linha = try #require(visto.first { $0.contains(fase) })
                #expect(linha.contains("✓") == foi && linha.contains("agora") == agora, "\(linha)")
            }
        }
    }

    @Test("A primeira frase sai em negrito, e a marca citada sai em destaque")
    func comecoForte() {
        let trechos = Text.comecoForte("Escondi 1 trecho. No lugar vai só a marca oculto. Se vir um segredo, não envie.")
        let vistos = trechos.runs.map { (String(trechos.characters[$0.range]), $0.font != nil, $0.backgroundColor != nil) }
        #expect(vistos.map(\.0) == ["Escondi 1 trecho. ", "No lugar vai só a marca ", " oculto ", ". Se vir um segredo, não envie."])
        #expect(vistos.map(\.1) == [true, false, true, false] && vistos.map(\.2) == [false, false, true, false])
        #expect(Text.comecoForte("Uma frase só").runs.count == 1)
    }

    @Test("A lista abre, filtra, procura e volta a fechar quando a janela muda")
    func previaAberta() throws { try noLaco(aProvaDaPreviaAberta) }
    private func aProvaDaPreviaAberta() throws {
        try comPrevia(previa(comum)) { modelo, janela, ler, apertar in
            let fechada = try rolagem(janela).altura
            try apertar("Ler o texto inteiro")
            let comTexto = try rolagem(janela).altura
            #expect(comTexto > fechada, "O texto não abriu")
            try apertar("Recolher")
            #expect(try rolagem(janela).altura == fechada)
            #expect(cheios(try imagem(janela, "previa-fechada")) == 0)
            try apertar("Ver os 7 itens")
            #expect(try rolagem(janela).altura > fechada, "A lista já estava aberta")
            try irAoFim(janela)
            let abertos = try ler()
            #expect(abertos.contains { $0.contains("mapa-da-sala.pdf") } && abertos.contains("Todos 7"))
            #expect(try busca(janela) == nil, "A busca só vale para uma lista comprida")
            // Num campo, o rótulo vem antes do conteúdo. Nos outros, a linha em que o item está vem depois.
            #expect(abertos.contains { $0.contains("Buscar: sem conteúdo") } && abertos.contains { $0.contains("Anexo, 1 página") })
            for fora in ["Anexo, 1 página: ", "Nenhum item", "tipo ", "novo"] { #expect(!abertos.contains { $0.contains(fora) }, "\(fora)") }
            try apertar("Botões 2")
            try irAoFim(janela)
            let botoes = try ler()
            #expect(!botoes.contains { $0.contains("mapa-da-sala.pdf") } && botoes.contains { $0.contains("Nova mensagem") })
            try apertar("Ver onde")
            RunLoop.main.run(until: .now + 0.3)
            let onde = try ler()
            // A janela vai até o texto, e o filtro escolhido é o único botão cheio.
            #expect(try rolagem(janela).ate > 0, "Não foi até a parte escondida")
            let aberta = try imagem(janela, "previa-aberta")
            #expect(cheios(aberta) == 1 && (60..<530).contains { aberta.temMarca($0, escura: true) })
            // Quem usa leitor de tela sabe qual filtro vale.
            for (nome, vale) in [("Com trecho oculto 1", true), ("Todos 7", false)] {
                let filtro = try #require(LeituraDeTela.achar(nome))
                #expect((LeituraDeTela.valor("AXSelected", de: filtro) as? Bool ?? false) == vale, "\(nome)")
            }
            #expect(onde.contains { $0.contains("oculto 2") } && !onde.contains { $0.contains("Nova mensagem") })
            #expect(onde.filter { $0 == "Recolher" }.count == 2)
            modelo.mostrar(previa(mudou, antes: comum), em: telas)
            RunLoop.main.run(until: .now + 0.3)
            #expect(try !ler().contains("Recolher"), "A janela nova começou aberta")
            // Dos três itens, só o novo é cheio, com contorno preto.
            try irAoFim(janela)
            let nova = try imagem(janela, "previa-mudou-fim")
            #expect(
                (50..<540).contains { y in
                    nova.amarelo(51, y) && nova.areas(y, escura: true).first == 1 && [24, 37].allSatisfy { nova.cor($0, y) == nova.cor(8, y) }
                })
            try apertar("Ver os 3 itens")
            try irAoFim(janela)
            let depois = try ler()
            #expect(depois.contains("Novos 1") && depois.contains { $0.contains("Nova mensagem") }, "O filtro de antes ficou")
            try apertar("Novos 1")
            try irAoFim(janela)
            #expect(try ler().contains { $0.contains("novo") && $0.contains("Rafael Pires") })
        }
        try comPrevia(previa(longa)) { modelo, janela, ler, apertar in
            try apertar("Ver os 90 itens")
            RunLoop.main.run(until: .now + 0.3)
            let campo = try #require(try busca(janela))
            #expect(campo.placeholderString == "Procurar nos itens")
            janela.makeFirstResponder(campo)
            let editor = try #require(campo.currentEditor() as? NSTextView)
            editor.insertText("trilha 88", replacementRange: NSRange(location: NSNotFound, length: 0))
            try irAoFim(janela)
            let achados = try ler()
            #expect(achados.contains { $0.contains("Trilha 88") } && !achados.contains { $0.contains("Trilha 87") })
            editor.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            try irAoFim(janela)
            #expect(try ler().contains("Nenhum item com esse texto."))
            // Outra janela não herda a busca, nem quando não mostra o campo dela.
            modelo.mostrar(previa(comum), em: telas)
            RunLoop.main.run(until: .now + 0.3)
            try apertar("Ver os 7 itens")
            try irAoFim(janela)
            #expect(try ler().contains { $0.contains("mapa-da-sala.pdf") }, "A busca de antes ficou")
        }
        // "Ver onde" mostra os trechos escondidos mesmo com uma busca de antes.
        let comOculto = conteudo((1...50).map { ("link", $0 == 50 ? "[oculto1]" : "Trilha \($0)", nil) }, texto: "Guia", janela: "Guia")
        try comPrevia(previa(comOculto)) { _, janela, ler, apertar in
            try apertar("Ver os 50 itens")
            RunLoop.main.run(until: .now + 0.3)
            let campo = try #require(try busca(janela))
            janela.makeFirstResponder(campo)
            try #require(campo.currentEditor() as? NSTextView).insertText("trilha 8", replacementRange: NSRange(location: NSNotFound, length: 0))
            RunLoop.main.run(until: .now + 0.3)
            try apertar("Ver onde")
            try irAoFim(janela)
            #expect(try ler().contains { $0.contains("oculto 1") && $0.contains("link") }, "A busca de antes ficou")
        }
        // Sem texto que vá, "Ver onde" leva aos itens.
        try comPrevia(previa(senha)) { _, janela, ler, apertar in
            try apertar("Ver onde")
            #expect(try !ler().contains { $0.contains("Esqueci a senha") })
            RunLoop.main.run(until: .now + 0.3)
            #expect(try rolagem(janela).ate > 0, "Não foi até os itens")
        }
        // Com texto, "Ver onde" para no texto, mesmo que ele seja comprido.
        let comprida = conteudo([("[oculto2]", "Abrir", nil)], texto: longa.texto + "\n[oculto1]", janela: "")
        try comPrevia(previa(comprida)) { _, janela, ler, apertar in
            #expect(try !ler().contains("Janela"), "O título vazio não tem linha")
            try apertar("Ver onde")
            RunLoop.main.run(until: .now + 0.3)
            #expect((1..<500).contains(try rolagem(janela).ate))
            try irAoFim(janela)
            // A marca tem um espaço de cada lado, dentro do destaque.
            #expect(try ler().contains { $0.contains("tipo  oculto 2 ") })
        }
        // Sem nada escondido nos itens, "Ver onde" mostra todos.
        let soNoTexto = conteudo([("botão", "Responder", nil)], texto: "Ligue para [oculto1]", janela: "Entrada")
        try comPrevia(previa(soNoTexto)) { _, janela, ler, apertar in
            #expect(LeituraDeTela.achar("Ver o item") != nil)
            try apertar("Ver onde")
            try irAoFim(janela)
            #expect(try ler().contains { $0.contains("Responder") })
        }
    }

    @Test("Return não envia nem com o foco no botão. Espaço envia, e Esc cancela")
    func teclasDaPrevia() async throws {
        let feitas = Feitas()
        let (modelo, janela) = try noLaco { aVista(previa(comum), aoFazer: feitas.anotar) }
        defer { janela.close() }
        // Cancelar não espera o segundo do botão de enviar.
        try noLaco { try teclar("\u{1B}", 53, em: janela) }
        #expect(modelo.segurandoOEnvio && feitas.acoes == [.parar])
        try await esperarOBotao(modelo)
        try noLaco {
            // Return em cada foco da janela, inclusive no de enviar, que o espaço acha.
            var enviou = false
            for _ in 0..<20 where !enviou {
                janela.selectNextKeyView(nil)
                RunLoop.main.run(until: .now + 0.05)
                feitas.acoes = []
                try teclar("\r", 36, em: janela)
                #expect(!feitas.acoes.contains(.aceitarEnvio), "Return enviou")
                feitas.acoes = []
                try teclar(" ", 49, em: janela)
                enviou = feitas.acoes == [.aceitarEnvio]
            }
            #expect(enviou, "O espaço não achou o botão de enviar")
            feitas.acoes = []
            try teclar("\u{1B}", 53, em: janela)
            #expect(feitas.acoes == [.parar])
            // Fora da prévia, um Esc só não para.
            modelo.mostrar(.pensando, em: telas)
            RunLoop.main.run(until: .now + 0.3)
            feitas.acoes = []
            try teclar("\u{1B}", 53, em: janela)
            #expect(feitas.acoes == [])
        }
    }

    @Test("No primeiro segundo de cada prévia, um clique dado antes não envia")
    func segura() async throws {
        let contas = Contas()
        let modelo = novoModelo { try contas.abrir($0) }
        await modelo.fazer(.comecar)
        _ = try await parada(modelo)
        guard case .previa(let vista)? = contas.simulador?.estado else { return #expect(Bool(false), "Sem prévia") }
        #expect(modelo.segurandoOEnvio)
        await modelo.fazer(.aceitarEnvio)
        #expect(contas.simulador?.estado == .previa(vista), "O clique de antes valeu")
        for _ in 0..<300 where modelo.segurandoOEnvio { try await Task.sleep(for: .milliseconds(10)) }
        await modelo.fazer(.aceitarEnvio)
        #expect(contas.simulador?.estado != .previa(vista))
    }

    @Test("O segundo de um clique duplo não envia")
    func cliqueDuplo() async throws {
        for (antes, acao) in [(Momento?.none, Quadro.Acao.comecar), (.passo(passo()), .fizOPasso)] {
            let feitas = Feitas()
            let (modelo, janela) = try noLaco { aVista(antes, aoFazer: feitas.anotar) }
            defer { janela.close() }
            feitas.depois = { modelo.mostrar(previa(comum), em: telas) }
            try noLaco {
                try clicar(janela, vez: 1)
                #expect(feitas.acoes == [acao], "O primeiro clique não achou o botão")
                try clicar(janela, vez: 2)
                #expect(feitas.acoes == [acao], "O segundo clique enviou")
            }
            // Passado o segundo, o mesmo clique envia: o lugar é mesmo o do botão.
            feitas.depois = {}
            try await esperarOBotao(modelo)
            try noLaco {
                RunLoop.main.run(until: .now + 0.1)
                try clicar(janela, vez: 1)
                #expect(feitas.acoes == [acao, .aceitarEnvio])
            }
        }
    }

    @Test("Return segurado em Começar e espaço segurado em Fiz o passo não enviam, nem depois do primeiro segundo")
    func teclaSegurada() async throws {
        let teclas: [(Momento?, Quadro.Acao, String, UInt16)] = [(nil, .comecar, "\r", 36), (.passo(passo()), .fizOPasso, " ", 49)]
        for (antes, acao, letra, codigo) in teclas {
            let feitas = Feitas()
            let (modelo, janela) = try noLaco { aVista(antes, aoFazer: feitas.anotar) }
            defer { janela.close() }
            feitas.depois = { modelo.mostrar(previa(comum), em: telas) }
            try noLaco {
                for _ in 0..<20 where feitas.acoes.isEmpty {
                    janela.selectNextKeyView(nil)
                    RunLoop.main.run(until: .now + 0.05)
                    try teclar(letra, codigo, em: janela, solta: false)
                }
                #expect(feitas.acoes == [acao], "A tecla não achou o botão")
            }
            feitas.depois = {}
            // Com o botão desligado, e depois com ele ligado, em cada foco da prévia.
            try noLaco { for _ in 0..<5 { try teclar(letra, codigo, em: janela, repete: true, solta: false) } }
            try await esperarOBotao(modelo)
            try noLaco {
                for _ in 0..<12 {
                    try teclar(letra, codigo, em: janela, repete: true, solta: false)
                    // Soltar com o foco em outro botão também não envia.
                    try soltar(letra, codigo, em: janela)
                    janela.selectNextKeyView(nil)
                }
            }
            #expect(!modelo.segurandoOEnvio && feitas.acoes == [acao], "A tecla segurada enviou")
        }
    }

    @Test("Se a janela muda de novo dentro do segundo, a espera recomeça")
    func seguraDeNovo() async throws {
        let modelo = novoModelo()
        modelo.mostrar(previa(mudou, antes: comum), em: telas)
        try await Task.sleep(for: .milliseconds(700))
        let segunda = ContinuousClock.now
        modelo.mostrar(previa(comum, antes: mudou), em: telas)
        while modelo.segurandoOEnvio { try await Task.sleep(for: .milliseconds(5)) }
        #expect(ContinuousClock.now - segunda >= .milliseconds(990))
    }
}
