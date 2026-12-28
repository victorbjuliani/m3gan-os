import AppKit
import Carbon
import Foundation
import Leitura
import LeituraNoMac
import M3ganNucleo
import Testing

@testable import Simulacao
@testable import SimulacaoNoMac

/// Um programa que o `swift build` já compilou, com o que ele diz em cada linha.
final class Programa: @unchecked Sendable {
    let processo = Process()
    private let saida = Pipe()

    init(_ programa: URL) throws {
        processo.executableURL = programa
        processo.standardOutput = saida
        try processo.run()
    }

    /// Sem nada por 20 segundos, desiste: uma leitura presa não para com o prazo do teste.
    func linha() -> String {
        var linha = Data()
        var espera = pollfd(fd: saida.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        while true {
            guard poll(&espera, 1, 20_000) > 0 else { return "nada em 20 segundos" }
            let letra = saida.fileHandleForReading.readData(ofLength: 1)
            if letra.isEmpty || letra == Data("\n".utf8) { return String(decoding: linha, as: UTF8.self) }
            linha += letra
        }
    }

    /// Sem ocupar a thread da tela, onde o simulador trabalha.
    func proximaLinha() async -> String { await Task.detached { self.linha() }.value }

    /// Se ele não diz nada por um segundo.
    func calado() -> Bool {
        var espera = pollfd(fd: saida.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        return poll(&espera, 1, 1_000) == 0
    }

    /// Com ele suspenso, como num Mac lento. O que chega nesse tempo ele só recebe depois.
    func parada<T>(_ fazer: () -> T) -> T {
        kill(processo.processIdentifier, SIGSTOP)
        defer { kill(processo.processIdentifier, SIGCONT) }
        return fazer()
    }

    /// Sem o `waitUntilExit`, que já travou a suíte da leitura depois de um `await`.
    func fechar() {
        processo.terminate()
        for _ in 0..<100 where processo.isRunning { usleep(50_000) }
        if processo.isRunning { kill(processo.processIdentifier, SIGKILL) }
    }
}

/// O pacote de cima só tem as janelas de teste compiladas depois do `swift build` dele.
func produto(_ nome: String, em pacote: String) -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("\(pacote).build/debug/\(nome)").standardizedFileURL
}

/// Um app com identidade, aberto a partir da janela inventada da leitura.
final class JanelaAberta {
    let app: AppDoMac
    let programa: Programa
    private let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("sim-\(UUID().uuidString)")

    init(electron: Bool = false) throws {
        let identidade = "com.exemplo.simulada-\(UUID().uuidString.prefix(8))"
        let conteudo = pasta.appendingPathComponent("Simulada.app/Contents")
        let arquivo = conteudo.appendingPathComponent("MacOS/Simulada")
        let arquivos = FileManager.default
        try arquivos.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        if electron {
            try arquivos.createDirectory(
                at: conteudo.appendingPathComponent("Frameworks/Electron Framework.framework"),
                withIntermediateDirectories: true)
        }
        try arquivos.copyItem(at: produto("JanelaDeTeste", em: "../../../"), to: arquivo)
        let dados: [String: Any] = [
            "CFBundleIdentifier": identidade, "CFBundleName": "Simulada", "CFBundleExecutable": "Simulada",
            "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: dados, format: .xml, options: 0)
            .write(to: conteudo.appendingPathComponent("Info.plist"))
        app = AppDoMac(nome: "Simulada", identidade: identidade)
        programa = try Programa(arquivo)
        #expect(programa.linha() == "pronta")
        // O macOS pode levar um instante para dizer que o app está aberto.
        var aberta = false
        for _ in 0..<200 where !aberta {
            aberta = !LeitorPorAcessibilidade.abertos(app).isEmpty
            if !aberta { usleep(50_000) }
        }
        #expect(aberta)
    }

    func fechar() {
        programa.fechar()
        try? FileManager.default.removeItem(at: pasta)
    }
}

@Suite("Simulação no Mac", .serialized, .timeLimit(.minutes(2)))
@MainActor
struct SimulacaoNoMacTests {
    private let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("pasta-\(UUID().uuidString)")

    /// No app da frente, como a pessoa, ou direto em um programa. Fica fora da thread da tela, que
    /// outras suítes usam: esperar a vez nela pode levar mais que os 0,6 s dos dois Esc.
    /// Devolve o tempo entre a primeira tecla e a última.
    @discardableResult
    nonisolated private func apertar(_ teclas: [CGKeyCode], aCada espera: useconds_t = 50_000, em programa: Programa? = nil) -> Duration {
        ContinuousClock().measure {
            for (vez, tecla) in teclas.enumerated() {
                if vez > 0 { usleep(espera) }
                for desce in [true, false] {
                    let evento = CGEvent(keyboardEventSource: nil, virtualKey: tecla, keyDown: desce)
                    if let programa {
                        evento?.postToPid(programa.processo.processIdentifier)
                    } else {
                        evento?.post(tap: .cghidEventTap)
                    }
                }
            }
        }
    }

    /// Repete enquanto o Mac não consegue apertar os dois a tempo: só um par rápido prova a parada.
    nonisolated private func parRapido(_ par: () -> Duration) -> Duration {
        var levou = par()
        for _ in 0..<5 where levou > .seconds(0.6) { levou = par() }
        return levou
    }

    @Test("Dois Esc em outro app param a simulação, e um Esc com outra tecla no meio não")
    nonisolated func esc() throws {
        let escuta = try Programa(produto("EscutaDeTeste", em: "../../"))
        defer { escuta.fechar() }
        #expect(escuta.linha() == "pronta")
        let comOutra = parRapido { apertar([53, 124, 53, 124]) }
        #expect(comOutra <= .seconds(0.6) && escuta.calado(), "\(comOutra) da primeira tecla à última")
        let levou = parRapido { apertar([53, 53]) }
        // A parada vem em até um segundo.
        #expect(!escuta.calado(), "\(levou) entre os dois Esc")
        #expect(escuta.linha() == "parou" && escuta.calado())
    }

    @Test("Dois Esc na janela do próprio app também param")
    nonisolated func escNoProprioApp() throws {
        let escuta = try Programa(produto("EscutaDeTeste", em: "../../"))
        defer { escuta.fechar() }
        #expect(escuta.linha() == "pronta")
        let levou = parRapido { apertar([53, 53], em: escuta) }
        #expect(!escuta.calado(), "\(levou) entre os dois Esc")
        #expect(escuta.linha() == "parou")
    }

    @Test("Dois Esc rápidos param, mesmo que a escuta receba o segundo um segundo depois")
    nonisolated func escAtrasado() throws {
        let escuta = try Programa(produto("EscutaDeTeste", em: "../../"))
        defer { escuta.fechar() }
        #expect(escuta.linha() == "pronta")
        let levou = parRapido {
            // Desfaz o par com o último Esc da vez anterior.
            apertar([124])
            let inicio = ContinuousClock.now
            apertar([53])
            usleep(100_000)
            return escuta.parada {
                apertar([53])
                let fim = ContinuousClock.now
                usleep(1_000_000)
                return fim - inicio
            }
        }
        #expect(escuta.linha() == "parou", "\(levou) entre os dois Esc")
    }

    @Test("Dois Esc com 0,8 s entre eles não param, mesmo que a escuta receba os dois juntos")
    nonisolated func escLento() throws {
        let escuta = try Programa(produto("EscutaDeTeste", em: "../../"))
        defer { escuta.fechar() }
        #expect(escuta.linha() == "pronta")
        let levou = escuta.parada { apertar([53, 53], aCada: 800_000) }
        #expect(escuta.calado(), "\(levou) entre os dois Esc")
        // Ela estava recebendo as teclas: dois rápidos param.
        let rapido = parRapido { apertar([124, 53, 53]) }
        #expect(!escuta.calado(), "\(rapido) da primeira tecla à última")
        #expect(escuta.linha() == "parou")
    }

    @Test("Sem a permissão, não há escuta")
    func semPermissao() {
        #expect(EscDuasVezes(permitido: false) {} == nil)
        #expect(FaltaParaSimular.permissao.description.contains("Privacidade e Segurança"))
    }

    @Test("Cada teclado diz como sair com uma tecla")
    func teclado() throws {
        for (layout, colchete) in [
            ("com.apple.keylayout.US", Combinacao(tecla: "[")),
            ("com.apple.keylayout.German", Combinacao(tecla: "5", option: true)),
        ] {
            let filtro = [kTISPropertyInputSourceID as String: layout] as CFDictionary
            let fontes = TISCreateInputSourceList(filtro, true).takeRetainedValue() as? [TISInputSource]
            let fonte = try #require(fontes?.first)
            let teclado = try #require(TecladoDoMac(fonte))
            #expect(teclado.combinacao(para: "[") == colchete, "\(layout)")
            #expect(teclado.combinacao(para: "T") == Combinacao(tecla: "T") && !teclado.nome.isEmpty)
            #expect(teclado.combinacao(para: "漢") == nil)
        }
        // No teclado francês, os algarismos pedem Shift. O bloco numérico não conta.
        let frances = try #require(try teclados("com.apple.keylayout.French").first)
        #expect(frances.combinacao(para: "1") == Combinacao(tecla: "&", shift: true))
        #expect(TecladoDoMac() != nil)
    }

    private func teclados(_ layout: String? = nil) throws -> [TecladoDoMac] {
        let tipo = [kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as Any]
        let filtro = layout.map { [kTISPropertyInputSourceID as String: $0 as Any] } ?? tipo
        let fontes = TISCreateInputSourceList(filtro as CFDictionary, true).takeRetainedValue() as? [TISInputSource]
        return (fontes ?? []).compactMap { TecladoDoMac($0) }
    }

    @Test("Em nenhum teclado do macOS a tecla que já escreve o caractere pede Shift ou Option")
    func maisSimples() throws {
        let todos = try teclados()
        #expect(todos.count > 50)
        for teclado in todos {
            for tecla in "abcdefghijklmnopqrstuvwxyz0123456789-=[];',./`" {
                guard let achada = teclado.combinacao(para: String(tecla)), achada.shift || achada.option else { continue }
                // A tecla que a combinação cita, sozinha, escreve outra coisa.
                #expect(achada.tecla != String(tecla).uppercased(), "\(teclado.nome) \(tecla)")
            }
        }
    }

    @Test("Diz quem o macOS abriria, sem abrir")
    func quemAbre() async throws {
        let leitor = try LeitorDaJanela(pasta: pasta, bloqueio: Bloqueio())
        let safari = await leitor.quemAbre("Safari")
        #expect(safari?.app.identidade == "com.apple.Safari" && safari?.nomes.isEmpty == false)
        let navegador = await leitor.quemAbre("https://example.com")
        #expect(navegador?.app.identidade != nil && navegador?.app.nome.contains("example") == false, "\(String(describing: navegador))")
        #expect(await leitor.quemAbre("Programa que não existe") == nil)
        #expect(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty)
    }

    @Test("Um app bloqueado não é lido, mesmo quando só o macOS sabe qual é ele")
    func bloqueado() async throws {
        let janela = try JanelaAberta(electron: true)
        defer { janela.fechar() }
        let daPessoa = AppDoMac(nome: "Outro nome", identidade: janela.app.identidade)
        let leitor = try LeitorDaJanela(pasta: pasta, bloqueio: Bloqueio(daPessoa: [daPessoa]))
        let lida = try await leitor.janela(de: AppDoMac(nome: "Simulada", identidade: nil))
        #expect(lida.app.identidade == janela.app.identidade && lida.itens.isEmpty && lida.titulo.isEmpty)
        janela.programa.fechar()
        #expect(janela.programa.linha() == "", "O ajuste foi ligado num app bloqueado")
    }

    @Test("Um app comum é lido sem ajuste")
    func comum() async throws {
        let janela = try JanelaAberta()
        defer { janela.fechar() }
        let lida = try await LeitorDaJanela(pasta: pasta, bloqueio: Bloqueio()).janela(de: janela.app)
        #expect(lida.itens.contains { $0.nome == "Continuar" } && lida.titulo == "Entrar na conta")
        janela.programa.fechar()
        #expect(janela.programa.linha() == "", "O ajuste foi ligado sem precisar")
    }

    @Test("Do comando ao passo numa janela de verdade, com o ajuste desfeito ao encerrar")
    func sessao() async throws {
        let janela = try JanelaAberta(electron: true)
        defer { janela.fechar() }
        let modelo = "claude-haiku-5-5"
        // O modelo de mentira escolhe pelo número do item, que depende do que o macOS mostra.
        let antes = try LeitorDaJanela(pasta: pasta, bloqueio: Bloqueio())
        let itens = try await antes.janela(de: janela.app).itens.filter { $0.tipo != .texto }
        let numero = try #require(itens.firstIndex { $0.nome == "Continuar" }) + 1
        #expect(await antes.soltar())
        #expect(janela.programa.linha() == "ligado" && janela.programa.linha() == "desligado")
        let decisao = #"{"intencao": "seguir", "acao": {"clicar": \#(numero)}}"#
        let provedor = try ProvedorDeProva(preparo: .responder, decisoes: [decisao])
        let cerebro = try provedor.cerebro(
            configuracao: ConfiguracaoDoCerebro(
                modeloDaDecisao: modelo, modeloDaConferencia: modelo, limiteDaConferencia: nil))
        let sessao = try Sessao(cerebro, bloqueio: Bloqueio(), pasta: pasta)
        sessao.simulador.comecar("cuida desta janela", em: janela.app)
        while [.pensando, .lendo].contains(sessao.simulador.estado) { try await Task.sleep(for: .milliseconds(20)) }
        guard case .previa(let vista) = sessao.simulador.estado else {
            Issue.record("Não parou na prévia: \(sessao.simulador.estado)")
            return
        }
        #expect(vista.app == janela.app && vista.conteudo.elementos.contains { $0.nome == "Continuar" })
        #expect(sessao.simulador.relatorio.chamadas.isEmpty)
        sessao.simulador.aceitarEnvio()
        while [.pensando, .esperandoOApp, .lendo, .enviou(janela.app)].contains(sessao.simulador.estado) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let mostrado: ProximoPasso
        switch sessao.simulador.estado {
        case .passo(let passo), .confirmar(let passo): mostrado = passo
        default:
            Issue.record("\(sessao.simulador.estado)")
            return
        }
        #expect(mostrado.alvo?.nome == "Continuar" && mostrado.alvo?.posicao != nil)
        #expect(sessao.simulador.aviso?.contains("não li o texto") == true)
        #expect(janela.programa.linha() == "ligado")
        // Parar já desfaz o ajuste, e o comando seguinte o liga de novo.
        sessao.simulador.parar()
        #expect(await janela.programa.proximaLinha() == "desligado")
        sessao.simulador.comecar("cuida desta janela", em: janela.app)
        #expect(await janela.programa.proximaLinha() == "ligado")
        #expect(await sessao.encerrar())
        #expect(janela.programa.linha() == "desligado")
        #expect(sessao.simulador.estado == .parou(motivo: nil) && sessao.esc == nil, "O Esc ainda é escutado")
        sessao.simulador.comecar("cuida desta janela", em: janela.app)
        while [.pensando, .lendo].contains(sessao.simulador.estado) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(sessao.simulador.estado == .falhou(motivo: FaltaParaSimular.encerrada.description))
    }

    @Test("Num app feito com Electron, espera a janela acabar de se montar")
    func montagem() async throws {
        let janela = try JanelaAberta(electron: true)
        defer { janela.fechar() }
        let leitor = try LeitorDaJanela(pasta: pasta, bloqueio: Bloqueio())
        #expect(try await leitor.janela(de: janela.app).itens.contains { $0.nome == "Chegou depois" })
        #expect(await leitor.soltar())
    }

    @Test("Uma leitura cancelada durante a busca do app não liga o ajuste")
    func cancelada() async throws {
        let janela = try JanelaAberta(electron: true)
        defer { janela.fechar() }
        let leitor = try LeitorDaJanela(pasta: pasta, bloqueio: Bloqueio())
        let leitura = Task { try await leitor.janela(de: janela.app) }
        leitura.cancel()
        await #expect(throws: CancellationError.self) { _ = try await leitura.value }
        janela.programa.fechar()
        #expect(janela.programa.linha() == "", "O ajuste foi ligado depois da parada")
    }

    @Test("Sem a permissão, sem o teclado ou sem a escuta do Esc, a sessão não começa")
    func naoComeca() async throws {
        func abrir(permitido: Bool = true, teclado: TecladoDoMac? = TecladoDoMac(), esc: Bool = true) async throws {
            _ = try await Sessao.abrir(
                chave: "sk-inventada", bloqueio: Bloqueio(), pasta: pasta, permitido: permitido, teclado: teclado,
                escutar: { esc ? EscDuasVezes(parar: $0) : nil })
        }
        try await abrir()
        await #expect(throws: FaltaParaSimular.permissao) { try await abrir(permitido: false) }
        await #expect(throws: FaltaParaSimular.teclado) { try await abrir(teclado: nil) }
        await #expect(throws: FaltaParaSimular.esc) { try await abrir(esc: false) }
    }

    @Test("A sessão que o app abre, com chave, para na prévia e não envia sem o sim")
    func paraNaPrevia() async throws {
        let janela = try JanelaAberta(electron: true)
        defer { janela.fechar() }
        let sessao = try await Sessao.abrir(chave: "sk-inventada", bloqueio: Bloqueio(), pasta: pasta)
        sessao.simulador.comecar("cuida desta janela", em: janela.app)
        while sessao.simulador.estado == .lendo { try await Task.sleep(for: .milliseconds(20)) }
        guard case .previa(let vista) = sessao.simulador.estado else {
            Issue.record("Não parou na prévia: \(sessao.simulador.estado)")
            return
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(sessao.simulador.estado == .previa(vista) && sessao.simulador.relatorio.chamadas.isEmpty)
        #expect(janela.programa.linha() == "ligado")
        // Não aceitar desfaz o ajuste no outro app.
        sessao.simulador.parar()
        #expect(sessao.simulador.estado == .naoEnviou(janela.app, jaFoi: false) && sessao.simulador.relatorio.chamadas.isEmpty)
        #expect(await janela.programa.proximaLinha() == "desligado")
        await sessao.encerrar()
    }

    @Test("Soltar a sessão sem encerrar também para")
    func semEncerrar() async throws {
        let provedor = try ProvedorDeProva(preparo: .responder, decisoes: [])
        let modelo = "claude-haiku-5-5"
        let cerebro = try provedor.cerebro(
            configuracao: ConfiguracaoDoCerebro(
                modeloDaDecisao: modelo, modeloDaConferencia: modelo, limiteDaConferencia: nil))
        var sessao: Sessao? = try Sessao(cerebro, bloqueio: Bloqueio(), pasta: pasta)
        let simulador = try #require(sessao?.simulador)
        simulador.comecar("cuida desta janela", em: AppDoMac(nome: "Inventado", identidade: "com.exemplo.inventado"))
        sessao = nil
        #expect(simulador.estado == .parou(motivo: nil))
    }

    @Test("Sem a chave, diz o que falta")
    func semChave() async throws {
        await #expect(throws: FaltaParaSimular.chave) {
            _ = try await Sessao.abrir(chave: " \n", bloqueio: Bloqueio(), pasta: pasta)
        }
        #expect(FaltaParaSimular.chave.description.contains("só na memória"))
    }
}
