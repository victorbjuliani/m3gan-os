import AppKit
import Leitura
import M3ganNucleo
@testable import Simulacao
import SimulacaoNoMac
import SwiftUI
import Testing

@testable import JanelaDaSimulacao

private let outlook = AppDoMac(nome: "Outlook", identidade: "com.microsoft.Outlook")
private let telas = [
    Leitura.Monitor(nome: "principal", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900)),
    Leitura.Monitor(nome: "monitor 2", lugar: Retangulo(x: 1440, y: -200, largura: 1920, altura: 1080)),
]
private func passo(_ motivos: [String] = []) -> ProximoPasso {
    let lugar = Posicao(de: Retangulo(x: 2400, y: 300, largura: 80, altura: 24), em: telas)
    return ProximoPasso(
        intencao: "Enviar a resposta", acao: .clicar("Enviar"),
        alvo: ElementoMostrado(papel: "botão", nome: "Enviar", detalhe: "Barra da mensagem", posicao: lugar), motivos: motivos)
}

/// Os estados do protótipo, com dados inventados.
private let estados: [(String, Momento)] = [
    ("aviso", .avisoDeEnvio(outlook)), ("pensando", .pensando), ("passo", .passo(passo())), ("esperando", .esperandoOApp),
    ("confirmar", .confirmar(passo(["Clicar em “Enviar” manda a mensagem para a Marina."]))),
    ("comando-simples", .comandoSimples(.rolarPaginas(paginas: 1))),
    ("teclas", .atalho(TeclasMostradas(["cmd", "["], em: TecladoInventado()))), ("limite", .limite),
    ("sem-confirmacao", .semConfirmacao(motivo: nil)), ("parou", .parou(motivo: nil)), ("bloqueado", .appBloqueado(outlook)),
    ("sem-rede", .falhou(motivo: "Não consegui me conectar ao modelo de IA. Confira a internet e tente de novo.")),
]

@MainActor
private func novoModelo(abrir: @escaping Modelo.Abrir = { _ in throw FaltaParaSimular.permissao }) -> Modelo {
    let modelo = Modelo(abertos: { [outlook, AppDoMac(nome: "Agenda", identidade: nil)] }, abrir: abrir)
    (modelo.app, modelo.chave) = (outlook, "chave-inventada")
    modelo.escrito = "responder o e-mail da Marina e enviar"
    return modelo
}

/// Lê sempre a mesma janela inventada, até alguém dizer que ela mudou.
private actor LeitorInventado: LeitorDaSimulacao {
    private var mudancas = 0

    func mudar() { mudancas += 1 }
    func janela(de app: AppDoMac) async throws -> JanelaLida {
        let itens: [ItemLido] = [.controle("botão", "Enviar", detalhe: nil, lugar: nil), .texto("Mudança \(mudancas)")]
        return JanelaLida(app: app, titulo: "Rascunho", itens: itens, monitores: telas)
    }
    func quemAbre(_ citado: String) async -> (app: AppDoMac, nomes: [String])? { nil }
    func soltar() async -> Bool { true }
}

private struct TecladoInventado: Teclado {
    let nome = "Inventado"
    func combinacao(para caractere: String) -> Combinacao? {
        caractere == "[" ? Combinacao(tecla: "5", option: true) : Combinacao(tecla: caractere.uppercased())
    }
}

private func aberta(_ decisoes: String..., leitor: LeitorInventado = LeitorInventado()) throws -> Modelo.Aberta {
    let modelo = "claude-haiku-5-5"
    let configuracao = ConfiguracaoDoCerebro(modeloDaDecisao: modelo, modeloDaConferencia: modelo, limiteDaConferencia: nil)
    let cerebro = try ProvedorDeProva(preparo: .responder, decisoes: decisoes).cerebro(configuracao: configuracao)
    return MainActor.assumeIsolated {
        let simulador = Simulador(
            cerebro: cerebro, leitor: leitor, teclado: TecladoInventado(), envioLiberado: true, intervalo: .milliseconds(5),
            memoriaMB: { 1 })
        return (simulador, { simulador.parar() })
    }
}
private let rolar = #"{"intencao": "ver o fim da mensagem", "acao": {"rolar": 3}}"#
private let enviar = #"{"intencao": "enviar a resposta", "acao": {"clicar": 1}}"#

@MainActor
private final class Contas {
    var chaves: [String] = []
    var encerradas = 0

    func abrir(_ chave: String) throws -> Modelo.Aberta {
        chaves.append(chave)
        return (try aberta(rolar).simulador, { await self.encerrar() })
    }
    private func encerrar() async { encerradas += 1 }
}

@Suite("Janela da simulação", .serialized)
@MainActor
struct JanelaTests {
    @Test("A fonte do visual vem dentro do app, com a licença")
    func fonte() throws {
        #expect(Visual.carregada)
        #expect(NSFontManager.shared.availableMembers(ofFontFamily: "Big Shoulders")?.isEmpty == false)
        let licenca = try #require(Visual.recurso("OFL.txt"))
        #expect(try String(contentsOf: licenca, encoding: .utf8).contains("Copyright 2019 The Big Shoulders Project Authors"))
    }

    @Test("Só começa com chave, app e comando, e diz o que falta")
    func comeco() {
        let modelo = Modelo(abrir: { _ in throw FaltaParaSimular.permissao })
        #expect(modelo.motivoParaEsperar == "Cole a chave para começar.")
        modelo.chave = "x"
        #expect(modelo.motivoParaEsperar == "Escolha um app para começar.")
        modelo.app = outlook
        modelo.escrito = "  \n"
        #expect(modelo.motivoParaEsperar == "Escreva um comando para começar.")
        modelo.caso = 0
        #expect(modelo.motivoParaEsperar == nil && modelo.pedido == "abrir o Outlook")
    }

    @Test("Sem comando não abre nada, e dois começos juntos abrem uma vez só")
    func umaVez() async {
        let contas = Contas()
        let modelo = novoModelo {
            await Task.yield()
            return try contas.abrir($0)
        }
        modelo.escrito = ""
        await modelo.fazer(.comecar)
        #expect(contas.chaves.isEmpty)
        modelo.escrito = "cuida da mensagem"
        let (um, outro) = (Task { await modelo.fazer(.comecar) }, Task { await modelo.fazer(.comecar) })
        _ = await (um.value, outro.value)
        #expect(contas.chaves.count == 1)
    }

    @Test("O que falta aparece com o que fazer, e voltar leva ao começo")
    func falta() async {
        let modelo = novoModelo()
        await modelo.fazer(.comecar)
        #expect(modelo.quadro == Quadro(.permissao))
        await modelo.fazer(.novoComando)
        #expect(modelo.quadro == nil && modelo.chave == "chave-inventada")
    }

    @Test("Um erro do macOS ao abrir não aparece em inglês")
    func erro() async {
        let modelo = novoModelo { _ in throw CocoaError(.fileWriteOutOfSpace) }
        await modelo.fazer(.comecar)
        #expect(modelo.quadro?.textos[0].hasPrefix("Não consegui usar o arquivo") == true)
    }

    @Test("Fechar o app encerra a simulação e apaga a chave")
    func chave() async throws {
        let contas = Contas()
        let modelo = novoModelo { try contas.abrir($0) }
        await modelo.fazer(.comecar)
        #expect(contas.encerradas == 0 && !modelo.chave.isEmpty)
        await modelo.encerrar()
        #expect(contas.encerradas == 1 && modelo.chave.isEmpty)
    }

    /// Espera a vez da pessoa ou o fim, por até 10 segundos.
    private func parada(_ modelo: Modelo) async throws -> Quadro {
        for _ in 0..<2000 where modelo.quadro?.sinal == .amarelo { try await Task.sleep(for: .milliseconds(5)) }
        return try #require(modelo.quadro)
    }

    @Test("Do aviso ao fim, com o relatório, e de volta ao começo")
    func fluxo() async throws {
        let leitor = LeitorInventado()
        let modelo = novoModelo { _ in try aberta(rolar, #"{"fim": "pronto"}"#, leitor: leitor) }
        await modelo.fazer(.comecar)
        #expect(modelo.quadro?.botoes.first?.acao == .aceitarEnvio)
        await modelo.fazer(.aceitarEnvio)
        #expect(try await parada(modelo).passo?.intencao == "ver o fim da mensagem")
        await leitor.mudar()
        await modelo.fazer(.fizOPasso)
        #expect(try await parada(modelo).status == "Sem confirmação" && modelo.feitos.count == 1)
        await modelo.fazer(.verRelatorio)
        #expect(modelo.vendoRelatorio && modelo.relatorio.passosFeitos == 1)
        await modelo.fazer(.novoComando)
        #expect(!modelo.vendoRelatorio && modelo.quadro == nil)
        await modelo.fazer(.comecar)
        #expect(!modelo.vendoRelatorio && modelo.quadro != nil)
    }

    @Test("Com o envio travado, a janela não oferece enviar")
    func travado() async throws {
        let simulador = try aberta(rolar).simulador
        let travado = Simulador(
            cerebro: try ProvedorDeProva(preparo: .responder, decisoes: []).cerebro(
                configuracao: ConfiguracaoDoCerebro(modeloDaDecisao: "claude-haiku-5-5", modeloDaConferencia: "claude-haiku-5-5", limiteDaConferencia: nil)),
            leitor: LeitorInventado(), teclado: TecladoInventado(), memoriaMB: { 1 })
        for (um, primeira) in [(simulador, Quadro.Acao.aceitarEnvio), (travado, .novoComando)] {
            let modelo = novoModelo { _ in (um, {}) }
            await modelo.fazer(.comecar)
            #expect(modelo.quadro?.botoes.first?.acao == primeira)
        }
    }

    @Test("O sim vale só para o passo em que foi dado, e o não diz qual ficou sem fazer")
    func respostas() async throws {
        let leitor = LeitorInventado()
        let modelo = novoModelo { _ in try aberta(enviar, rolar, leitor: leitor) }
        await modelo.fazer(.comecar)
        await modelo.fazer(.aceitarEnvio)
        #expect(try await parada(modelo).pergunta == "Posso clicar em “Enviar”?")
        await modelo.fazer(.dizerSim)
        #expect(try await parada(modelo).textos[0].contains("acontece de verdade"))
        await leitor.mudar()
        await modelo.fazer(.fizOPasso)
        #expect(try await parada(modelo).textos[0].hasPrefix("Faça este passo"))
        await modelo.fazer(.parar)
        #expect(modelo.quadro?.titulo == "Parei a pedido seu")

        let outro = novoModelo { _ in try aberta(enviar) }
        await outro.fazer(.comecar)
        await outro.fazer(.aceitarEnvio)
        _ = try await parada(outro)
        await outro.fazer(.dizerNao)
        #expect(outro.quadro?.textos[0].hasPrefix("O passo “enviar a resposta” ficou") == true)
        await outro.fazer(.novoComando)
        await outro.fazer(.comecar)
        await outro.fazer(.parar)
        #expect(outro.quadro?.titulo == "Parei a pedido seu", "O não de antes ficou")
    }

    @Test("Uma chave nova abre outra simulação e encerra a anterior. A mesma chave, não")
    func trocarAChave() async {
        let contas = Contas()
        let modelo = novoModelo { try contas.abrir($0) }
        await modelo.fazer(.comecar)
        await modelo.fazer(.novoComando)
        await modelo.fazer(.comecar)
        #expect(contas.chaves == ["chave-inventada"] && contas.encerradas == 0)
        modelo.chave = "outra"
        await modelo.fazer(.comecar)
        #expect(contas.chaves == ["chave-inventada", "outra"] && contas.encerradas == 1)
    }

    private func abrir(_ conteudo: Janela, _ aparencia: NSAppearance.Name = .aqua) -> (NSWindow, NSHostingView<Janela>) {
        let janela = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        janela.isReleasedWhenClosed = false
        janela.appearance = NSAppearance(named: aparencia)
        let vista = NSHostingView(rootView: conteudo)
        janela.contentView = vista
        vista.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.2)
        return (janela, vista)
    }

    @Test("O Return começa e continua, e não envia nem diz sim")
    func teclaReturn() throws {
        for (nome, momento) in [("comeco", nil), ("sem-chave", nil)] + estados.map({ ($0.0, Optional($0.1)) }) {
            let modelo = novoModelo()
            if nome == "sem-chave" { modelo.chave = "" }
            if let momento { modelo.mostrar(momento, em: telas, envioLiberado: true) }
            var feitas: [Quadro.Acao] = []
            let (janela, vista) = abrir(Janela(modelo: modelo) { feitas.append($0) })
            let tecla = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: janela.windowNumber, context: nil,
                    characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            _ = vista.performKeyEquivalent(with: tecla)
            RunLoop.main.run(until: .now + 0.1)
            let esperada = modelo.quadro.map { $0.aceitaReturn ? $0.botoes.first.map { [$0.acao] } ?? [] : [] } ?? (modelo.motivoParaEsperar == nil ? [.comecar] : [])
            #expect(feitas == esperada, "\(nome)")
        }
    }

    @Test("Todo botão responde ao espaço, com o foco nele")
    func teclaEspaco() throws {
        let modelo = novoModelo()
        modelo.mostrar(.confirmar(passo(["Envia."])), em: telas, envioLiberado: true)
        var feitas: Set<Quadro.Acao> = []
        let (janela, _) = abrir(Janela(modelo: modelo) { feitas.insert($0) })
        NSApplication.shared.setActivationPolicy(.regular)
        janela.makeKeyAndOrderFront(nil)
        defer { janela.close() }
        for _ in 0..<12 where feitas.count < 2 {
            janela.selectNextKeyView(nil)
            RunLoop.main.run(until: .now + 0.1)
            for tipo in [NSEvent.EventType.keyDown, .keyUp] {
                let tecla = try #require(
                    NSEvent.keyEvent(
                        with: tipo, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: janela.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                        isARepeat: false, keyCode: 49))
                janela.sendEvent(tecla)
            }
            RunLoop.main.run(until: .now + 0.1)
        }
        #expect(feitas == [.dizerSim, .dizerNao])
    }

    @Test("Cada estado cabe na janela, em claro e escuro")
    func capturas() async throws {
        let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map { URL(fileURLWithPath: $0) }
        let semMomento: [(String, Momento?)] = [
            ("comeco", nil), ("sem-chave", nil), ("sem-permissao", nil), ("relatorio", nil), ("muitos-passos", .passo(passo())),
        ]
        for (nome, momento) in semMomento + [("envio-travado", .avisoDeEnvio(outlook))] + estados.map({ ($0.0, Optional($0.1)) }) {
            for (tema, aparencia) in [("claro", NSAppearance.Name.aqua), ("escuro", .darkAqua)] {
                let modelo = novoModelo()
                modelo.feitos = ["Abrir o e-mail da Marina", "Escrever a confirmação"]
                if nome == "sem-chave" { modelo.chave = "" }
                if nome == "muitos-passos" { modelo.feitos = (1...12).map { "Passo inventado \($0)" } }
                if nome == "sem-permissao" { await modelo.fazer(.comecar) }
                if let momento { modelo.mostrar(momento, em: telas, envioLiberado: nome != "envio-travado") }
                if nome == "relatorio" {
                    modelo.mostrar(.limite, em: telas, envioLiberado: true)
                    await modelo.fazer(.verRelatorio)
                }
                let (_, vista) = abrir(Janela(modelo: modelo), aparencia)
                let imagem = try #require(vista.bitmapImageRepForCachingDisplay(in: vista.bounds))
                vista.cacheDisplay(in: vista.bounds, to: imagem)
                conferir(Pixels(imagem: imagem, escala: imagem.pixelsWide / Int(vista.bounds.width)), modelo, nome, noClaro: tema == "claro")
                guard let pasta else { continue }
                try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
                let png = try #require(imagem.representation(using: .png, properties: [:]))
                try png.write(to: pasta.appendingPathComponent("\(nome)-\(tema).png"))
            }
        }
    }

    /// O que só se vê na cor. As posições são em pontos, numa janela de 860 por 640.
    private func conferir(_ pixels: Pixels, _ modelo: Modelo, _ nome: String, noClaro: Bool) {
        // O canto de cima é a faixa do status: a cor diz se a janela foi desenhada.
        let sinal = modelo.vendoRelatorio ? .osso : modelo.quadro?.sinal ?? .osso
        #expect(pixels.vermelho(4, 4) == (sinal == .vermelho) && pixels.amarelo(4, 4) == (sinal == .amarelo), "\(nome)")
        // A moldura do próximo passo, que precisa estar à vista mesmo com muitos passos feitos.
        let moldura = 60..<560
        #expect(moldura.contains { pixels.amarelo(21, $0) } == ["passo", "muitos-passos", "teclas"].contains(nome), "\(nome)")
        #expect(moldura.contains { pixels.vermelho(21, $0) } == (nome == "confirmar"), "\(nome)")
        // O mapa marca o item só no monitor dele.
        if nome == "passo" { #expect(pixels.marca(655..<805) && !pixels.marca(540..<650)) }
        // Option é a tecla que o teclado acrescenta. Command vem depois.
        if nome == "teclas" { #expect(pixels.marca(24..<60) && !pixels.marca(125..<170)) }
        // No canto de baixo, a dica do Esc aparece só onde há o que parar.
        let escrito = (22..<180).contains { pixels.cor($0, 607) != pixels.cor(4, 607) }
        let esperado = modelo.vendoRelatorio ? false : modelo.quadro.map { $0.dicaDoEsc != nil } ?? (modelo.motivoParaEsperar != nil)
        #expect(escrito == esperado, "\(nome)")
        // O botão principal é cheio. Parar nunca é, nem o de começar enquanto falta algo.
        let cheio = modelo.vendoRelatorio ? false : modelo.quadro.map { $0.botoes.first?.acao != .parar } ?? (modelo.motivoParaEsperar == nil)
        if noClaro { #expect(((pixels.cor(832, 607)?.redComponent ?? 1) < 0.3) == cheio, "\(nome)") }
    }

    /// Os textos da janela, como um leitor de tela os recebe.
    private func textos(_ modelo: Modelo) throws -> [String] {
        NSApplication.shared.setActivationPolicy(.regular)
        // Sem isto, o macOS não entrega as janelas dos testes a quem lê.
        NSApplication.shared.finishLaunching()
        let (janela, _) = abrir(Janela(modelo: modelo))
        janela.makeKeyAndOrderFront(nil)
        defer { janela.close() }
        let leitura = LeituraDeTela()
        leitura.ler(getpid())
        let limite = Date.now + 20
        while leitura.textos == nil, .now < limite { RunLoop.main.run(until: .now + 0.05) }
        return try #require(leitura.textos)
    }

    @Test("Cada parte aparece no seu momento, uma vez só")
    func partes() throws {
        func quantas(_ parte: String, em textos: [String]) -> Int { textos.filter { $0.contains(parte) }.count }
        func depois(de momento: Momento) throws -> [String] {
            let modelo = novoModelo()
            (modelo.feitos, modelo.aviso) = (["Abrir o e-mail da Marina"], "Aviso inventado.")
            modelo.mostrar(momento, em: telas, envioLiberado: true)
            return try textos(modelo)
        }
        let naVez = try depois(de: .passo(passo()))
        for parte in ["Faça este passo no Outlook", "Pedido", "Abrir o e-mail da Marina", "Próximo passo", "Aviso inventado.", "Eu iria", "A marca amarela"] {
            #expect(quantas(parte, em: naVez) == 1, "\(parte)")
        }
        #expect(quantas("Eu perguntaria", em: naVez) == 0)
        let pergunta = try depois(de: .confirmar(passo(["Clicar em “Enviar” manda a mensagem."])))
        for parte in ["Eu perguntaria", "Posso clicar em", "manda a mensagem."] { #expect(quantas(parte, em: pergunta) == 1, "\(parte)") }
        let teclas = try depois(de: .atalho(TeclasMostradas(["cmd", "["], em: TecladoInventado())))
        for parte in ["resolvido no Mac", "Pedido", "Command + ["] { #expect(quantas(parte, em: teclas) == 1, "\(parte)") }
        let envio = try depois(de: .avisoDeEnvio(outlook))
        #expect(quantas("A imagem da tela não sai do Mac.", em: envio) == 1)
        for parte in ["Pedido", "Abrir o e-mail da Marina", "Aviso inventado."] { #expect(quantas(parte, em: envio) == 0, "\(parte)") }
        #expect(quantas("Pedido", em: try depois(de: .limite)) == 1)
    }

    @Test("O começo mostra o campo do comando só para escrever outro, e o que falta")
    func formulario() throws {
        let modelo = novoModelo()
        let escrevendo = try textos(modelo)
        #expect(escrevendo.filter { $0 == "Escrever outro" }.count == 1 && escrevendo.contains(modelo.escrito))
        #expect(!escrevendo.contains("chave-inventada"))
        (modelo.caso, modelo.chave) = (0, "")
        let daLista = try textos(modelo)
        #expect(!daLista.contains(modelo.escrito) && daLista.contains("Cole a chave para começar."))
    }

    @Test("A lista tem os apps abertos, em ordem, sem a própria simulação, e guarda o escolhido")
    func apps() {
        NSApplication.shared.setActivationPolicy(.regular)
        let abertos = Modelo.appsDoMac()
        #expect(abertos.contains { $0.identidade == "com.apple.finder" } && !abertos.contains { $0.identidade == "com.apple.dock" })
        #expect(!abertos.contains { $0.nome == NSRunningApplication.current.localizedName })
        let modelo = novoModelo()
        modelo.atualizarApps()
        #expect(modelo.apps.map(\.nome) == ["Agenda", "Outlook"] && modelo.app == outlook)
        modelo.app = AppDoMac(nome: "Fechado", identidade: nil)
        modelo.atualizarApps()
        #expect(modelo.app?.nome == "Agenda")
    }

    @Test("Fechar o app espera a simulação encerrar")
    func fechamento() async throws {
        let ajudante = Ajudante()
        #expect(ajudante.applicationShouldTerminateAfterLastWindowClosed(.shared))
        #expect(ajudante.applicationShouldTerminate(.shared) == .terminateNow)
        let contas = Contas()
        let modelo = novoModelo(abrir: contas.abrir)
        await modelo.fazer(.comecar)
        ajudante.modelo = modelo
        #expect(ajudante.applicationShouldTerminate(.shared) == .terminateLater)
        for _ in 0..<200 where contas.encerradas == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(contas.encerradas == 1)
    }
}

private struct Pixels {
    let imagem: NSBitmapImageRep
    let escala: Int

    func cor(_ x: Int, _ y: Int) -> NSColor? { imagem.colorAt(x: x * escala, y: y * escala)?.usingColorSpace(.sRGB) }
    func amarelo(_ x: Int, _ y: Int) -> Bool {
        cor(x, y).map { $0.redComponent > 0.9 && $0.greenComponent > 0.7 && $0.blueComponent < 0.4 } ?? false
    }
    func vermelho(_ x: Int, _ y: Int) -> Bool { cor(x, y).map { $0.redComponent > 0.8 && $0.greenComponent < 0.3 } ?? false }
    /// Uma área amarela mais alta que a moldura, que tem três pontos.
    func marca(_ colunas: Range<Int>) -> Bool {
        colunas.contains { x in (60..<555).contains { y in (0..<6).allSatisfy { amarelo(x, y + $0) } } }
    }
}

/// Lê fora da linha principal, que precisa ficar livre para responder.
private final class LeituraDeTela: @unchecked Sendable {
    private let trava = NSLock()
    private var lidos: [String]?
    var textos: [String]? { trava.withLock { lidos } }

    func ler(_ processo: pid_t) {
        Thread.detachNewThread { [self] in
            let janelas = Self.valor("AXWindows", de: AXUIElementCreateApplication(processo)) as? [AXUIElement] ?? []
            let achados = janelas.flatMap(Self.textos)
            trava.withLock { lidos = achados }
        }
    }

    private static func valor(_ nome: String, de um: AXUIElement) -> CFTypeRef? {
        var valor: CFTypeRef?
        return AXUIElementCopyAttributeValue(um, nome as CFString, &valor) == .success ? valor : nil
    }

    private static func textos(_ um: AXUIElement) -> [String] {
        let dele = ["AXValue", "AXTitle", "AXDescription"].lazy.compactMap { valor($0, de: um) as? String }.first { !$0.isEmpty }
        let filhos = valor("AXChildren", de: um) as? [AXUIElement] ?? []
        return [dele].compactMap { $0 } + filhos.flatMap(textos)
    }
}
