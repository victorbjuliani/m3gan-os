import AppKit
import Leitura
import M3ganNucleo
@testable import Simulacao
import SimulacaoNoMac
import SwiftUI
import Testing

@testable import JanelaDaSimulacao

let outlook = AppDoMac(nome: "Outlook", identidade: "com.microsoft.Outlook")
let agenda = AppDoMac(nome: "Agenda", identidade: "com.exemplo.agenda")
func passo(_ motivos: [String] = []) -> ProximoPasso {
    let lugar = Posicao(de: Retangulo(x: 2400, y: 300, largura: 80, altura: 24), em: telas)
    return ProximoPasso(
        intencao: "Enviar a resposta", acao: .clicar("Enviar"),
        alvo: ElementoMostrado(papel: "botão", nome: "Enviar", detalhe: "Barra da mensagem", posicao: lugar), motivos: motivos)
}

/// Os estados do protótipo, com dados inventados.
private let estados: [(String, Momento)] = [
    ("pensando", .pensando), ("passo", .passo(passo())), ("esperando", .esperandoOApp),
    ("confirmar", .confirmar(passo(["Clicar em “Enviar” manda a mensagem para a Marina."]))),
    ("comando-simples", .comandoSimples(.rolarPaginas(paginas: 1))),
    ("teclas", .atalho(TeclasMostradas(["cmd", "["], em: TecladoInventado()))), ("limite", .limite),
    ("sem-confirmacao", .semConfirmacao(motivo: nil)), ("parou", .parou(motivo: nil)), ("bloqueado", .appBloqueado(outlook)),
    ("sem-rede", .falhou(motivo: "Não consegui me conectar ao modelo de IA. Confira a internet e tente de novo.")),
]

@MainActor
func novoModelo(abrir: @escaping Modelo.Abrir = { _ in throw FaltaParaSimular.permissao }) -> Modelo {
    let modelo = Modelo(abertos: { [outlook, AppDoMac(nome: "Agenda", identidade: nil)] }, abrir: abrir)
    (modelo.app, modelo.chave) = (outlook, "chave-inventada")
    modelo.escrito = "responder o e-mail da Marina e enviar"
    return modelo
}

/// Lê sempre a mesma janela inventada, até alguém dizer que ela mudou.
private actor LeitorInventado: LeitorDaSimulacao {
    private var mudancas = 0
    private var falha = false
    private var incompleta = false
    private var demora = Duration.zero

    func mudar() { mudancas += 1 }
    func falhar(_ sim: Bool) { falha = sim }
    func incompletar() { incompleta = true }
    func demorar(_ quanto: Duration) { demora = quanto }
    func janela(de app: AppDoMac) async throws -> JanelaLida {
        try await Task.sleep(for: demora)
        if falha { throw FaltaParaSimular.encerrada }
        let itens: [ItemLido] = [.controle("botão", "Enviar", detalhe: nil, lugar: nil), .texto("Mudança \(mudancas)")]
        return JanelaLida(app: app, titulo: "Rascunho", itens: itens, monitores: telas, incompleta: incompleta)
    }
    func quemAbre(_ citado: String) async -> (app: AppDoMac, nomes: [String])? { (agenda, ["Agenda"]) }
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
            cerebro: cerebro, leitor: leitor, teclado: TecladoInventado(), intervalo: .milliseconds(5),
            memoriaMB: { 1 })
        return (simulador, { simulador.parar() })
    }
}
private let rolar = #"{"intencao": "ver o fim da mensagem", "acao": {"rolar": 3}}"#
private let abrirAgenda = #"{"intencao": "ver os compromissos", "acao": {"abrir": "Agenda"}}"#
private let enviar = #"{"intencao": "enviar a resposta", "acao": {"clicar": 1}}"#

@MainActor
final class Contas {
    private(set) weak var simulador: Simulador?
    var chaves: [String] = []
    var encerradas = 0
    var aoFechar: Int?
    /// Quantas aberturas falham antes de dar certo.
    var falhas = 0

    func abrir(_ chave: String) throws -> Modelo.Aberta {
        if falhas > 0 {
            falhas -= 1
            throw CocoaError(.fileWriteOutOfSpace)
        }
        chaves.append(chave)
        let nova = try aberta(rolar, rolar).simulador
        simulador = nova
        return (nova, { await self.encerrar() })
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

    @Test("Se a abertura falha, tentar de novo abre de novo")
    func reabrir() async throws {
        let contas = Contas()
        contas.falhas = 2
        let modelo = novoModelo { try contas.abrir($0) }
        (modelo.feitos, modelo.aviso) = (["Passo do comando anterior"], "Aviso anterior")
        await modelo.fazer(.comecar)
        #expect(modelo.feitos.isEmpty && modelo.aviso == nil && modelo.appEmUso == outlook)
        #expect(modelo.quadro?.botoes.first?.acao == .tentarDeNovo && contas.falhas == 1)
        await modelo.fazer(.tentarDeNovo)
        #expect(modelo.quadro?.botoes.first?.acao == .tentarDeNovo && contas.falhas == 0)
        await modelo.fazer(.tentarDeNovo)
        #expect(try await parada(modelo).botoes.first?.acao == .aceitarEnvio && contas.chaves.count == 1)
    }

    @Test("Enquanto abre, nada do que a pessoa faz se perde nem conta duas vezes")
    func durante() async throws {
        let contas = Contas()
        let (espera, abrir) = AsyncStream.makeStream(of: Void.self)
        let modelo = novoModelo {
            for await _ in espera {}
            return try contas.abrir($0)
        }
        let comeco = Task { await modelo.fazer(.comecar) }
        while !modelo.abrindo { await Task.yield() }
        await modelo.fazer(.novoComando)
        let outro = Task { await modelo.fazer(.comecar) }
        for _ in 0..<20 { await Task.yield() }
        abrir.finish()
        _ = await (comeco.value, outro.value)
        #expect(!modelo.abrindo && contas.chaves.count == 1)
        #expect(try await parada(modelo).botoes.first?.acao == .aceitarEnvio)
    }

    @Test("A janela de verdade abre, e sem uma janela lida não há o que enviar")
    func deVerdade() async throws {
        let ausente = AppDoMac(nome: "Ausente", identidade: "com.exemplo.ausente")
        let modelo = Modelo(abertos: { [ausente] })
        (modelo.app, modelo.chave, modelo.escrito) = (ausente, "chave-inventada", "cuida da mensagem")
        await modelo.fazer(.comecar)
        #expect(try await parada(modelo).botoes.first?.acao == .tentarDeNovo)
        for acao in [Quadro.Acao.aceitarEnvio, .continuar, .dizerSim, .fizOPasso] {
            await modelo.fazer(acao)
            #expect(modelo.quadro?.titulo == "Não consegui seguir")
        }
        #expect(modelo.relatorio.chamadas.isEmpty)
        await modelo.encerrar()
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
    func parada(_ modelo: Modelo) async throws -> Quadro {
        for _ in 0..<2000 where modelo.quadro?.sinal == .amarelo { try await Task.sleep(for: .milliseconds(5)) }
        return try #require(modelo.quadro)
    }

    /// Espera a prévia e diz que sim.
    private func aceitar(_ modelo: Modelo) async throws {
        #expect(try await parada(modelo).botoes.first?.acao == .aceitarEnvio)
        while modelo.segurandoOEnvio { try await Task.sleep(for: .milliseconds(10)) }
        await modelo.fazer(.aceitarEnvio)
    }

    @Test("Do aviso ao fim, com o relatório, e de volta ao começo")
    func fluxo() async throws {
        let leitor = LeitorInventado()
        let modelo = novoModelo { _ in try aberta(rolar, #"{"fim": "pronto"}"#, leitor: leitor) }
        await modelo.fazer(.comecar)
        try await aceitar(modelo)
        #expect(try await parada(modelo).passo?.intencao == "ver o fim da mensagem")
        await leitor.mudar()
        await modelo.fazer(.fizOPasso)
        #expect(try await parada(modelo).status == "Sem confirmação" && modelo.feitos.count == 1 && modelo.aviso == nil)
        await modelo.fazer(.verRelatorio)
        #expect(modelo.vendoRelatorio && modelo.relatorio.passosFeitos == 1)
        await modelo.fazer(.novoComando)
        #expect(!modelo.vendoRelatorio && modelo.quadro == nil)
        await modelo.fazer(.comecar)
        #expect(!modelo.vendoRelatorio && modelo.quadro != nil)
    }

    @Test("Falha, leitura cortada, continuar e novo comando chegam ao simulador")
    func acoes() async throws {
        let leitor = LeitorInventado()
        let simulacao = try aberta(rolar, enviar, leitor: leitor)
        let modelo = novoModelo { _ in simulacao }
        await modelo.fazer(.comecar)
        try await aceitar(modelo)
        _ = try await parada(modelo)
        await leitor.mudar()
        await leitor.falhar(true)
        await modelo.fazer(.fizOPasso)
        #expect(try await parada(modelo).botoes.first?.acao == .tentarDeNovo)
        await leitor.falhar(false)
        await modelo.fazer(.tentarDeNovo)
        // Segue de onde estava, com o passo já feito.
        #expect(try await parada(modelo).pergunta != nil && modelo.feitos.count == 1)
        // O teto usa a mesma resposta da pergunta.
        await modelo.fazer(.continuar)
        #expect(try await parada(modelo).status == "Sua vez")
        await modelo.fazer(.novoComando)
        #expect(simulacao.simulador.estado == .parou(motivo: nil) && modelo.quadro == nil)

        let cortado = LeitorInventado()
        await cortado.incompletar()
        let outro = novoModelo { _ in try aberta(rolar, leitor: cortado) }
        await outro.fazer(.comecar)
        try await aceitar(outro)
        _ = try await parada(outro)
        #expect(outro.aviso?.hasPrefix("Não consegui ler esta janela até o fim") == true)
    }

    @Test("No teto, a janela mostra o tempo e o custo desta tarefa")
    func gasto() async throws {
        let leitor = LeitorInventado()
        await leitor.demorar(.milliseconds(300))
        let modelo = novoModelo { _ in try aberta(rolar, leitor: leitor) }
        await modelo.fazer(.comecar)
        try await aceitar(modelo)
        _ = try await parada(modelo)
        modelo.mostrar(.limite, em: telas)
        let aVista = try noLaco { try textos(modelo) }
        for dado in modelo.relatorio.gasto {
            let nome = try #require(aVista.firstIndex(of: dado.nome))
            #expect(aVista[nome + 1] == dado.valor && dado.valor != "0,0 s")
        }
    }

    @Test("Depois que um passo abre outro app, a janela fala dele")
    func outroApp() async throws {
        let modelo = novoModelo { _ in try aberta(abrirAgenda, rolar) }
        modelo.escrito = "abre a Agenda"
        await modelo.fazer(.comecar)
        try await aceitar(modelo)
        #expect(try await parada(modelo).textos[0].contains("no Outlook") && modelo.appEmUso == outlook)
        await modelo.fazer(.fizOPasso)
        #expect(try await parada(modelo).botoes.first?.acao == .aceitarEnvio && modelo.appEmUso == agenda)
        // O segundo clique em "Fiz o passo" não envia a janela do outro app.
        await modelo.fazer(.aceitarEnvio)
        #expect(modelo.segurandoOEnvio && modelo.quadro?.previa != nil && modelo.relatorio.chamadas.count == 1)
        try await aceitar(modelo)
        #expect(modelo.quadro?.textos[0].contains("janela do Agenda") == true)
        #expect(try await parada(modelo).textos[0].contains("no Agenda") && modelo.app == outlook)
        let aVista = try noLaco { try textos(modelo) }
        #expect(aVista.contains("Agenda") && !aVista.contains("Outlook"))
        await modelo.fazer(.parar)
        await modelo.fazer(.verRelatorio)
        let relatorio = try noLaco { try textos(modelo) }
        let linha = try #require(relatorio.firstIndex(of: "Enviado ao Claude"))
        #expect(relatorio[linha - 2] == "Modelo" && relatorio[linha + 1] == "Outlook, 1 vez. Agenda, 1 vez.")
        #expect(relatorio.contains { $0.hasPrefix("A conta de envios inclui") })
        await modelo.fazer(.parar)
        await modelo.fazer(.novoComando)
        await modelo.fazer(.comecar)
        #expect(modelo.appEmUso == modelo.app)
        // Um comando resolvido no Mac não envia nada.
        modelo.escrito = "desce"
        await modelo.fazer(.novoComando)
        await modelo.fazer(.comecar)
        await modelo.fazer(.verRelatorio)
        #expect(try noLaco { try textos(modelo) }.contains("Nenhuma janela"))
    }

    @Test("Uma lista longa de envios quebra a linha, sem cortar")
    func enviosLongos() {
        func altura(_ quantos: Int) -> CGFloat {
            let envios = (1...quantos).map { Envio(app: AppDoMac(nome: "Aplicativo inventado \($0)", identidade: "com.exemplo.\($0)"), vezes: $0) }
            return NSHostingView(rootView: VistaDoRelatorio(relatorio: Relatorio(), envios: envios, aviso: nil).frame(width: 812)).fittingSize.height
        }
        #expect(altura(12) > altura(1) + 20 && altura(24) > altura(12) + 20)
    }

    @Test("O relatório salvo é o de agora, e a falha diz o que fazer")
    func salvar() async throws {
        let modelo = novoModelo { _ in try aberta(rolar) }
        await modelo.fazer(.comecar)
        try await aceitar(modelo)
        _ = try await parada(modelo)
        await modelo.fazer(.parar)
        await modelo.fazer(.verRelatorio)
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        modelo.salvarRelatorio(em: pasta.appendingPathComponent("a.json"))
        #expect(try noLaco { try textos(modelo) }.suffix(2) == ["Novo comando", "Salvar relatório…"])
        #expect(modelo.salvamento?.certo == false && modelo.salvamento?.texto.hasPrefix("Não consegui salvar") == true)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        modelo.salvarRelatorio(em: pasta.appendingPathComponent("a.json"))
        #expect(modelo.salvamento?.certo == true && modelo.salvamento?.texto.contains("a.json") == true)
        let salvo = try JSONDecoder().decode(Relatorio.self, from: Data(contentsOf: pasta.appendingPathComponent("a.json")))
        #expect(salvo.chamadas.count == 1)
        let arquivo = try String(contentsOf: pasta.appendingPathComponent("a.json"), encoding: .utf8)
        let depois = try noLaco { try textos(modelo) }
        #expect(depois.contains("Outlook, 1 vez.") && !arquivo.contains("Outlook"))
        #expect(depois.suffix(2) == ["Salvar outra cópia…", "Novo comando"] && depois.contains { $0.hasPrefix("Relatório salvo como a.json") })
        await modelo.fazer(.novoComando)
        #expect(modelo.salvamento == nil)
    }

    @Test("O sim vale só para o passo em que foi dado, e o não diz qual ficou sem fazer")
    func respostas() async throws {
        let leitor = LeitorInventado()
        let modelo = novoModelo { _ in try aberta(enviar, rolar, leitor: leitor) }
        await modelo.fazer(.comecar)
        try await aceitar(modelo)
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
        try await aceitar(outro)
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

    @Test("Trocar a chave não faz esquecer o que já foi. Fechar o app faz")
    func chaveNovaLembra() async throws {
        let contas = Contas()
        let modelo = novoModelo { try contas.abrir($0) }
        await modelo.fazer(.comecar)
        #expect(modelo.quadro != nil)
        try await aceitar(modelo)
        #expect(try await parada(modelo).passo != nil)
        contas.falhas = 1
        await modelo.fazer(.novoComando)
        modelo.chave = "outra"
        await modelo.fazer(.comecar)
        #expect(modelo.quadro?.botoes.first?.acao == .tentarDeNovo && contas.chaves.count == 1)
        await modelo.fazer(.tentarDeNovo)
        // O sim dado com a chave anterior não vale, e a prévia não diz que nada foi.
        let previa = try await parada(modelo)
        #expect(contas.chaves == ["chave-inventada", "outra"] && previa.previa != nil && previa.lado == nil)
        // De outro app, nada foi.
        await modelo.fazer(.novoComando)
        modelo.app = agenda
        await modelo.fazer(.comecar)
        #expect(try await parada(modelo).lado == "Ainda não enviei")
        // Fechar o app esquece tudo.
        await modelo.encerrar()
        (modelo.app, modelo.chave) = (outlook, "outra")
        await modelo.fazer(.comecar)
        #expect(try await parada(modelo).lado == "Ainda não enviei")
    }

    @Test("Depois de uma troca que falhou, de voltar à primeira chave e de outra troca, lembra todos os apps e solta o simulador antigo")
    func trocasSeguidas() async throws {
        let contas = Contas()
        let modelo = novoModelo { try contas.abrir($0) }
        func comecar(_ app: AppDoMac, _ chave: String) async throws -> Quadro {
            await modelo.fazer(.novoComando)
            (modelo.app, modelo.chave) = (app, chave)
            await modelo.fazer(.comecar)
            return try await parada(modelo)
        }
        for app in [outlook, agenda] {
            #expect(try await comecar(app, "primeira").lado == "Ainda não enviei")
            try await aceitar(modelo)
            #expect(try await parada(modelo).passo != nil)
        }
        // O simulador segura a ponte, e a ponte, a chave.
        weak var antigo = contas.simulador
        #expect(antigo != nil)
        contas.falhas = 1
        #expect(try await comecar(outlook, "segunda").botoes.first?.acao == .tentarDeNovo)
        for _ in 0..<400 where antigo != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(antigo == nil)
        weak var daVolta: Simulador?
        for chave in ["primeira", "terceira"] {
            for app in [outlook, agenda] {
                let previa = try await comecar(app, chave)
                #expect(previa.previa != nil && previa.lado == nil, "\(chave) \(app.nome)")
            }
            let notas = AppDoMac(nome: "Notas", identidade: "com.exemplo.notas")
            #expect(try await comecar(notas, chave).lado == "Ainda não enviei")
            if chave == "primeira" {
                daVolta = contas.simulador
                #expect(daVolta != nil)
            }
        }
        // A troca que dá certo também solta o anterior, e fica só o novo.
        for _ in 0..<400 where daVolta != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(daVolta == nil && contas.simulador != nil)
        #expect(contas.chaves == ["primeira", "primeira", "terceira"])
    }

    /// O AppKit às vezes para o laço em que está. Se for o principal, que o Swift Testing usa, o processo sai
    /// no meio da suíte, com sucesso. Por isso, o que abre janela ou manda tecla roda num laço de dentro.
    func noLaco<Valor>(_ fazer: @escaping () throws -> Valor) throws -> Valor {
        var feito: Result<Valor, any Error>?
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) {
            feito = Result(catching: fazer)
            // Um laço de dentro pode ter gasto o aviso de que o tempo deste acabou, e ele dormiria para sempre.
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        while feito == nil { RunLoop.main.run(until: .now + 0.01) }
        // O pedido de parada pode vir depois do fim. Que ache este laço, e não o principal.
        RunLoop.main.run(until: .now + 0.1)
        return try feito!.get()
    }

    func abrir(_ conteudo: Janela, _ aparencia: NSAppearance.Name = .aqua) -> (NSWindow, NSHostingView<Janela>) {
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
    func teclaReturn() throws { try noLaco(aProvaDoReturn) }
    private func aProvaDoReturn() throws {
        for (nome, momento) in [("comeco", nil), ("sem-chave", nil)] + (previas + estados).map({ ($0.0, Optional($0.1)) }) {
            let modelo = novoModelo()
            if nome == "sem-chave" { modelo.chave = "" }
            if let momento { modelo.mostrar(momento, em: telas) }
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

    @Test("Return segurado continua uma vez só")
    func teclaSegurada() throws { try noLaco(aProvaDaTeclaSegurada) }
    private func aProvaDaTeclaSegurada() throws {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.finishLaunching()
        let modelo = novoModelo()
        modelo.mostrar(.passo(passo()), em: telas)
        var feitas: [Quadro.Acao] = []
        let (janela, _) = abrir(Janela(modelo: modelo) { feitas.append($0) })
        janela.makeKeyAndOrderFront(nil)
        defer { janela.close() }
        for repete in [false, true, true] {
            let tecla = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: janela.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                    isARepeat: repete, keyCode: 36))
            // Pela fila, como a tecla de verdade: é ela que diz ao app que evento está em curso.
            NSApplication.shared.postEvent(tecla, atStart: true)
            let daFila = try #require(NSApplication.shared.nextEvent(matching: .keyDown, until: .now + 2, inMode: .default, dequeue: true))
            #expect(daFila.isARepeat == repete)
            janela.sendEvent(daFila)
            RunLoop.main.run(until: .now + 0.1)
        }
        #expect(feitas == [.fizOPasso])
    }

    @Test("Um clique no botão conta uma vez")
    func clique() throws { try noLaco(aProvaDoClique) }
    private func aProvaDoClique() throws {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.finishLaunching()
        let modelo = novoModelo()
        modelo.mostrar(.passo(passo()), em: telas)
        var feitas: [Quadro.Acao] = []
        let (janela, _) = abrir(Janela(modelo: modelo) { feitas.append($0) })
        janela.makeKeyAndOrderFront(nil)
        defer { janela.close() }
        // O botão principal fica no canto de baixo, à direita. Aqui, a altura conta de baixo para cima.
        for tipo in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let mouse = try #require(
                NSEvent.mouseEvent(
                    with: tipo, location: NSPoint(x: 740, y: 33), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: janela.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            NSApplication.shared.postEvent(mouse, atStart: false)
        }
        // Quem recebe o primeiro pode buscar o segundo sozinho.
        while let evento = NSApplication.shared.nextEvent(
            matching: [.leftMouseDown, .leftMouseUp], until: .now + 0.5, inMode: .default, dequeue: true)
        { NSApplication.shared.sendEvent(evento) }
        RunLoop.main.run(until: .now + 0.1)
        #expect(feitas == [.fizOPasso])
    }

    @Test("Com muitos passos feitos, só o próximo passo rola a janela. O resto começa pelo título")
    func rolagem() throws { try noLaco(aProvaDaRolagem) }
    private func aProvaDaRolagem() throws {
        let modelo = novoModelo()
        modelo.feitos = (1...12).map { "Passo inventado \($0)" }
        let (_, vista) = abrir(Janela(modelo: modelo))
        func altura() throws -> CGFloat { try #require(achar(NSScrollView.self, em: vista).first).documentVisibleRect.minY }
        for momento in [Momento.limite, .pensando, .parou(motivo: nil), .falhou(motivo: "Este app não está aberto.")] {
            modelo.mostrar(.passo(passo()), em: telas)
            RunLoop.main.run(until: .now + 0.4)
            #expect(try altura() > 100)
            modelo.mostrar(momento, em: telas)
            RunLoop.main.run(until: .now + 0.4)
            #expect(try altura() < 1, "\(momento)")
        }
        // Com poucos passos feitos, o pedido continua à vista.
        modelo.feitos = ["Um", "Dois"]
        modelo.mostrar(.confirmar(passo(["Envia."])), em: telas)
        RunLoop.main.run(until: .now + 0.4)
        #expect(try altura() < 1)
    }

    @Test("Todo botão responde ao espaço, com o foco nele")
    func teclaEspaco() throws { try noLaco(aProvaDoEspaco) }
    private func aProvaDoEspaco() throws {
        let modelo = novoModelo()
        modelo.mostrar(.confirmar(passo(["Envia."])), em: telas)
        var vezes = 0
        var feitas: Set<Quadro.Acao> = []
        let (janela, _) = abrir(Janela(modelo: modelo) {
            vezes += 1
            feitas.insert($0)
        })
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
        // O foco continua no último botão. Segurar o espaço nele não repete a ação.
        let antes = vezes
        for repete in [false, true, true, true] {
            let tecla = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: janela.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                    isARepeat: repete, keyCode: 49))
            janela.sendEvent(tecla)
            RunLoop.main.run(until: .now + 0.05)
        }
        #expect(vezes == antes + 1)
    }

    @Test("Cada estado sai desenhado, em claro e escuro")
    func capturas() async throws {
        let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map { URL(fileURLWithPath: $0) }
        let semMomento: [(String, Momento?)] = [
            ("comeco", nil), ("sem-chave", nil), ("sem-permissao", nil), ("relatorio", nil), ("relatorio-salvo", nil), ("relatorio-envios", nil), ("abrindo", nil), ("muitos-passos", .passo(passo())),
        ]
        // Cada prévia segura o botão de enviar por um instante, e a captura mostra o botão pronto. Todas
        // esperam juntas, antes de abrir janela: uma espera com janela aberta pode acabar com o processo.
        var prontas: [String: Modelo] = [:]
        for (nome, momento) in previas {
            for tema in ["claro", "escuro"] {
                let modelo = novoModelo()
                modelo.mostrar(momento, em: telas)
                prontas[nome + tema] = modelo
            }
        }
        for tema in ["claro", "escuro"] {
            let modelo = novoModelo { _ in try aberta(abrirAgenda, rolar) }
            modelo.escrito = "abre a Agenda"
            await modelo.fazer(.comecar)
            try await aceitar(modelo)
            _ = try await parada(modelo)
            await modelo.fazer(.fizOPasso)
            _ = try await parada(modelo)
            try await aceitar(modelo)
            _ = try await parada(modelo)
            prontas["relatorio-envios" + tema] = modelo
        }
        for modelo in prontas.values { while modelo.segurandoOEnvio { try await Task.sleep(for: .milliseconds(10)) } }
        for (nome, momento) in semMomento + previas.map({ ($0.0, nil) }) + estados.map({ ($0.0, Optional($0.1)) }) {
            for (tema, aparencia) in [("claro", NSAppearance.Name.aqua), ("escuro", .darkAqua)] {
                var modelo = prontas[nome + tema] ?? novoModelo()
                modelo.feitos = ["Abrir o e-mail da Marina", "Escrever a confirmação"]
                if nome == "sem-chave" { modelo.chave = "" }
                if nome == "muitos-passos" { modelo.feitos = (1...12).map { "Passo inventado \($0)" } }
                if nome == "sem-permissao" { await modelo.fazer(.comecar) }
                if let momento { modelo.mostrar(momento, em: telas) }
                if nome.hasPrefix("relatorio") {
                    modelo.mostrar(.limite, em: telas)
                    await modelo.fazer(.verRelatorio)
                }
                let salvo = FileManager.default.temporaryDirectory.appendingPathComponent("simulacao-inventada.json")
                if nome == "relatorio-salvo" { modelo.salvarRelatorio(em: salvo) }
                defer { try? FileManager.default.removeItem(at: salvo) }
                let (espera, abriu) = AsyncStream.makeStream(of: Void.self)
                defer { abriu.finish() }
                if nome == "abrindo" {
                    modelo = novoModelo { _ in
                        for await _ in espera {}
                        throw FaltaParaSimular.permissao
                    }
                    let lento = modelo
                    Task { await lento.fazer(.comecar) }
                    while !modelo.abrindo { await Task.yield() }
                }
                let desenhar = Janela(modelo: modelo)
                let (_, vista) = try noLaco { abrir(desenhar, aparencia) }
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
        if noClaro { conferirDesenho(pixels, nome) } else { conferirNoEscuro(pixels, nome) }
        // O mapa marca o item só no monitor dele.
        if nome == "passo" { #expect(pixels.marca(655..<805) && !pixels.marca(540..<650)) }
        // Option é a tecla que o teclado acrescenta. Command vem depois.
        if nome == "teclas" { #expect(pixels.marca(24..<60) && !pixels.marca(125..<170)) }
        // No canto de baixo, a dica do Esc aparece só onde há o que parar.
        let escrito = (22..<180).contains { pixels.cor($0, 607) != pixels.cor(4, 607) }
        let esperado = modelo.vendoRelatorio ? false : modelo.quadro.map { $0.dicaDoEsc != nil } ?? (modelo.motivoParaEsperar != nil)
        #expect(escrito == esperado, "\(nome)")
        // O botão principal é cheio. Parar nunca é, nem o de começar enquanto falta algo ou a simulação abre.
        let cheio = modelo.vendoRelatorio ? true : modelo.abrindo ? false : modelo.quadro.map { $0.botoes.first?.acao != .parar } ?? (modelo.motivoParaEsperar == nil)
        if noClaro { #expect(((pixels.cor(832, 607)?.redComponent ?? 1) < 0.3) == cheio, "\(nome)") }
    }

    /// O desenho da prévia, procurado de cima a baixo na parte que rola, no tema claro.
    private func conferirDesenho(_ pixels: Pixels, _ nome: String) {
        func ha(_ linha: (Int) -> Bool) -> Bool { (50..<540).contains(where: linha) }
        func fundo(_ x: Int, _ y: Int) -> Bool { pixels.cor(x, y) == pixels.cor(8, y) }
        func cheio(_ colunas: Range<Int>, _ y: Int) -> Bool { colunas.allSatisfy { !fundo($0, y) } }
        func vazio(_ colunas: Range<Int>, _ y: Int) -> Bool { colunas.allSatisfy { fundo($0, y) } }
        func escuro(_ colunas: Range<Int>, _ y: Int) -> Bool { colunas.allSatisfy { (pixels.cor($0, y)?.redComponent ?? 1) < 0.2 } }
        /// Onde começa a primeira seção, com a linha grossa de ponta a ponta.
        let secao = (50..<540).first { y in escuro(24..<820, y) } ?? 640
        switch nome {
        case "previa-comum":
            // Sete itens, com o último escondido. O comum é só contorno, e o escondido, cheio.
            #expect(ha { y in (0..<6).allSatisfy { !fundo(20 + 13 * $0, y) && vazio((22 + 13 * $0)..<(28 + 13 * $0), y) } && escuro(98..<108, y) && fundo(110, y) })
            // A linha de 17 letras em cima da de 75, cada uma com o seu comprimento, até a sexta.
            #expect(
                ha {
                    cheio(393..<401, $0 - 6) && fundo(404, $0 - 6) && fundo(430, $0 - 6) && cheio(393..<436, $0) && fundo(439, $0)
                        && cheio(393..<400, $0 + 24) && fundo(403, $0 + 24)
                })
            #expect(ha { pixels.temMarca($0, escura: true) }, "A marca oculto some no claro")
            // Com pouco texto, a seção dele vem logo abaixo.
            #expect(secao < 480, "\(secao)")
        case "previa-senha":
            // Texto todo escondido: uma barra escura. O aviso tem moldura, em cima do cartão.
            #expect(ha { escuro(394..<454, $0) && fundo(460, $0) } && secao < 200, "\(secao)")
        case "previa-mudou": #expect(ha { escuro(24..<820, $0) })
        // Com muitos itens e muito texto, as marcas e as barras ficam menores, em colunas.
        case "previa-longa":
            #expect(ha { y in (0..<37).allSatisfy { !fundo(20 + 9 * $0, y) && vazio((22 + 9 * $0)..<(25 + 9 * $0), y) && fundo(28 + 9 * $0, y) } })
            #expect(ha { cheio(393..<415, $0) && fundo(418, $0) && fundo(420, $0) && cheio(423..<445, $0) && fundo(448, $0) })
            #expect(secao < 530, "\(secao)")
        case "previa-enviada":
            // A fase de agora tem a marca amarela, a letra escura e o negrito, e só ela.
            let marcas = (50..<540).filter { pixels.amarelo(26, $0) }
            #expect(marcas.count == 8)
            let agora = marcas[4]
            func letra(_ y: Int) -> (tinta: CGFloat, fim: Int) {
                let area = (44..<700).flatMap { x in ((y - 6)...(y + 6)).map { (x, $0) } }.map { (pixels.cor($0.0, $0.1)?.redComponent ?? 1, $0.0) }
                return (area.map(\.0).min() ?? 1, area.filter { $0.0 < 0.6 }.map(\.1).max() ?? 0)
            }
            #expect(letra(agora).tinta < 0.2 && letra(agora).fim > 312 && letra(agora + 38).tinta > 0.25 && letra(agora + 38).fim < 145, "\(letra(agora)) \(letra(agora + 38))")
            // O contorno: preto na de agora, cinza na que falta.
            #expect(escuro(20..<22, agora) && !fundo(20, agora + 38) && !escuro(20..<21, agora + 38) && vazio(23..<29, agora + 38))
        default: break
        }
    }

    /// A marca "oculto" é clara no escuro, e escura no cartão, que é claro nos dois temas.
    private func conferirNoEscuro(_ pixels: Pixels, _ nome: String) {
        func vermelho(_ x: Int, _ y: Int) -> CGFloat { pixels.cor(x, y)?.redComponent ?? 0.5 }
        switch nome {
        case "previa-comum":
            // Fora do cartão, que é claro e cortado pelas letras.
            #expect((50..<540).contains { vermelho(24, $0) < 0.5 && pixels.temMarca($0, escura: false) }, "A marca oculto some no escuro")
        case "previa-senha":
            #expect((200..<340).contains { y in (101..<150).allSatisfy { vermelho($0, y) < 0.2 } && vermelho(175, y) > 0.8 })
        default: break
        }
    }

    func achar<Vista: NSView>(_ tipo: Vista.Type, em vista: NSView) -> [Vista] {
        [vista as? Vista].compactMap { $0 } + vista.subviews.flatMap { achar(tipo, em: $0) }
    }

    /// Os textos da janela, como um leitor de tela os recebe.
    func textos(_ modelo: Modelo) throws -> [String] {
        NSApplication.shared.setActivationPolicy(.regular)
        // Sem isto, o macOS não entrega as janelas dos testes a quem lê.
        NSApplication.shared.finishLaunching()
        let (janela, _) = abrir(Janela(modelo: modelo))
        janela.makeKeyAndOrderFront(nil)
        defer { janela.close() }
        return LeituraDeTela.textos()
    }

    @Test("Cada parte aparece no seu momento, uma vez só")
    func partes() throws { try noLaco(aProvaDasPartes) }
    private func aProvaDasPartes() throws {
        func quantas(_ parte: String, em textos: [String]) -> Int { textos.filter { $0.contains(parte) }.count }
        func depois(de momento: Momento) throws -> [String] {
            let modelo = novoModelo()
            (modelo.feitos, modelo.aviso) = (["Abrir o e-mail da Marina"], "Aviso inventado.")
            modelo.mostrar(momento, em: telas)
            return try textos(modelo)
        }
        let naVez = try depois(de: .passo(passo()))
        for parte in ["Faça este passo no Outlook", "Pedido", "Abrir o e-mail da Marina", "Próximo passo", "Aviso inventado.", "Eu iria", "Eu clicaria na marca amarela."] {
            #expect(quantas(parte, em: naVez) == 1, "\(parte)")
        }
        #expect(quantas("Eu perguntaria", em: naVez) == 0)
        let escrever = ProximoPasso(intencao: "Escrever", acao: .escrever(alvo: "Mensagem", texto: "Oi"), alvo: passo().alvo, motivos: [])
        #expect(quantas("Eu escreveria na marca amarela.", em: try depois(de: .passo(escrever))) == 1)
        let pergunta = try depois(de: .confirmar(passo(["Clicar em “Enviar” manda a mensagem."])))
        for parte in ["Eu perguntaria", "Posso clicar em", "manda a mensagem.", "Isto é simulação."] { #expect(quantas(parte, em: pergunta) == 1, "\(parte)") }
        // O que fazer, e o aviso de que o passo é de verdade, vêm antes dos dados.
        for (textos, frase) in [(naVez, "Outlook e volte aqui"), (pergunta, "Isto é simulação.")] {
            let (antes, dados) = (textos.firstIndex { $0.contains(frase) }, textos.firstIndex(of: "Eu iria"))
            #expect(try #require(antes) < #require(dados))
        }
        let teclas = try depois(de: .atalho(TeclasMostradas(["cmd", "["], em: TecladoInventado())))
        for parte in ["resolvido no Mac", "Pedido", "Command + ["] { #expect(quantas(parte, em: teclas) == 1, "\(parte)") }
        // Quem decide se continua vê o que a tarefa já gastou.
        let teto = try depois(de: .limite)
        for parte in ["Pedido", "Tempo", "Custo"] { #expect(teto.filter { $0 == parte }.count == 1, "\(parte)") }
        #expect(!naVez.contains("Custo"))
    }

    @Test("O começo mostra o comando escolhido ou escrito, e o que falta")
    func formulario() throws { try noLaco(aProvaDoComeco) }
    private func aProvaDoComeco() throws {
        let modelo = novoModelo()
        let escrevendo = try textos(modelo)
        #expect(escrevendo.filter { $0 == "Escrever outro" }.count == 1 && escrevendo.contains(modelo.escrito))
        #expect(!escrevendo.contains("chave-inventada"))
        (modelo.caso, modelo.chave) = (0, "")
        let daLista = try textos(modelo)
        // O da lista não se edita.
        for (caso, editavel) in [(Int?.none, true), (0, false)] {
            modelo.caso = caso
            let (_, vista) = abrir(Janela(modelo: modelo))
            let campos = achar(NSTextField.self, em: vista).filter { !($0 is NSSecureTextField) }
            #expect(campos.map(\.isEnabled) == [editavel], "\(campos)")
        }
        #expect(!daLista.contains(modelo.escrito) && daLista.contains("abrir o Outlook") && daLista.contains("Cole a chave para começar."))
    }

    @Test("A lista tem os apps abertos, em ordem, sem a própria simulação, e guarda o escolhido")
    func apps() throws { try noLaco(aProvaDosApps) }
    private func aProvaDosApps() throws {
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
        // Voltar para a simulação atualiza a lista, porque a pessoa pode ter aberto um app.
        modelo.app = AppDoMac(nome: "Fechado", identidade: nil)
        let (janela, _) = abrir(Janela(modelo: modelo))
        defer { janela.close() }
        modelo.app = AppDoMac(nome: "Fechado", identidade: nil)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.main.run(until: .now + 0.1)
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
        // Quantas simulações já tinham encerrado quando o app deixou fechar.
        ajudante.responder = { _ in contas.aoFechar = contas.encerradas }
        #expect(ajudante.applicationShouldTerminate(.shared) == .terminateLater)
        for _ in 0..<200 where contas.aoFechar == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(contas.aoFechar == 1)
    }
}

struct Pixels {
    let imagem: NSBitmapImageRep
    let escala: Int

    func cor(_ x: Int, _ y: Int) -> NSColor? { imagem.colorAt(x: x * escala, y: y * escala)?.usingColorSpace(.sRGB) }
    /// Quantos pontos seguidos cada área escura, ou clara, tem nesta linha.
    func areas(_ y: Int, escura: Bool) -> [Int] {
        (20..<840).map { x in cor(x, y).map { escura ? $0.redComponent < 0.2 : $0.redComponent > 0.8 } ?? false }
            .split(separator: false).map(\.count)
    }
    /// A marca "oculto" é maior que qualquer traço de letra e menor que um botão ou um cartão.
    func temMarca(_ y: Int, escura: Bool) -> Bool { areas(y, escura: escura).contains { (40..<80).contains($0) } }
    func amarelo(_ x: Int, _ y: Int) -> Bool {
        cor(x, y).map { $0.redComponent > 0.9 && $0.greenComponent > 0.7 && $0.blueComponent < 0.4 } ?? false
    }
    func vermelho(_ x: Int, _ y: Int) -> Bool { cor(x, y).map { $0.redComponent > 0.8 && $0.greenComponent < 0.3 } ?? false }
    /// Uma área amarela mais alta que a moldura, que tem três pontos.
    func marca(_ colunas: Range<Int>) -> Bool {
        colunas.contains { x in (60..<555).contains { y in (0..<6).allSatisfy { amarelo(x, y + $0) } } }
    }
}

/// Lê e aperta como um leitor de tela. Dentro do próprio app, a resposta roda na linha de quem pede, e
/// a da tela é a principal: noutra, a leitura corre junto com o desenho e pode derrubar o app.
@MainActor
enum LeituraDeTela {
    static func textos() -> [String] { janelas.flatMap(textos) }
    static func achar(_ nome: String) -> AXUIElement? { janelas.lazy.compactMap { botao(nome, em: $0) }.first }

    private static var janelas: [AXUIElement] {
        valor("AXWindows", de: AXUIElementCreateApplication(getpid())) as? [AXUIElement] ?? []
    }

    static func valor(_ nome: String, de um: AXUIElement) -> CFTypeRef? {
        var valor: CFTypeRef?
        return AXUIElementCopyAttributeValue(um, nome as CFString, &valor) == .success ? valor : nil
    }

    private static func botao(_ nome: String, em um: AXUIElement) -> AXUIElement? {
        let nomes = ["AXTitle", "AXDescription"].compactMap { valor($0, de: um) as? String }
        if valor("AXRole", de: um) as? String == "AXButton", nomes.contains(nome) { return um }
        return (valor("AXChildren", de: um) as? [AXUIElement] ?? []).lazy.compactMap { botao(nome, em: $0) }.first
    }

    private static func textos(_ um: AXUIElement) -> [String] {
        let dele = ["AXValue", "AXTitle", "AXDescription"].lazy.compactMap { valor($0, de: um) as? String }.first { !$0.isEmpty }
        let filhos = valor("AXChildren", de: um) as? [AXUIElement] ?? []
        return [dele].compactMap { $0 } + filhos.flatMap(textos)
    }
}
