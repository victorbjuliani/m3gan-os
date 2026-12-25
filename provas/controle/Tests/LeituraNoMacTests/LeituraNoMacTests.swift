import AppKit
import Foundation
import Testing

import Leitura
@testable import LeituraNoMac
import Percurso

/// Um app de verdade, com a janela inventada. A pasta do Electron faz a leitura pedir o ajuste.
final class AppDeTeste {
    let identidade: String
    let processo = Process()
    private let saida = Pipe()
    private let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("janela-\(UUID().uuidString)")

    init(electron: Bool = false, identidade: String? = nil, lento: Bool = false) throws {
        self.identidade = identidade ?? "com.exemplo.janela-\(UUID().uuidString.prefix(8))"
        // Um nome só deste app: outro teste pode estar com a mesma janela aberta.
        let nome = "Janela \(UUID().uuidString.prefix(8))"
        let conteudo = pasta.appendingPathComponent("\(nome).app/Contents")
        let programa = conteudo.appendingPathComponent("MacOS/JanelaDeTeste")
        let arquivos = FileManager.default
        try arquivos.createDirectory(at: programa.deletingLastPathComponent(), withIntermediateDirectories: true)
        if electron {
            let framework = conteudo.appendingPathComponent("Frameworks/Electron Framework.framework")
            try arquivos.createDirectory(at: framework, withIntermediateDirectories: true)
        }
        try arquivos.copyItem(at: produto("JanelaDeTeste"), to: programa)
        let dados: [String: Any] = [
            "CFBundleIdentifier": self.identidade, "CFBundleName": nome, "CFBundleExecutable": "JanelaDeTeste",
            "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: dados, format: .xml, options: 0)
            .write(to: conteudo.appendingPathComponent("Info.plist"))
        processo.executableURL = programa
        processo.arguments = lento ? ["lento"] : []
        processo.standardOutput = saida
        try processo.run()
        try esperar("pronta")
        // O macOS pode levar um instante para dizer que o app está aberto. Parado antes disso, ele não entra.
        let (este, pid) = (AppDoMac(nome: "", identidade: self.identidade), processo.processIdentifier)
        var aberto = false
        for _ in 0..<200 where !aberto {
            aberto = LeitorPorAcessibilidade.abertos(este).contains { $0.processIdentifier == pid }
            if !aberto { usleep(50_000) }
        }
        #expect(aberto, "O macOS não disse em 10 segundos que o app de teste está aberto")
    }

    /// Lê o que o app diz, uma linha por vez.
    func esperar(_ linha: String) throws {
        #expect(proximaLinha() == linha)
    }

    func proximaLinha() -> String { ler(saida, ate: "\n") }

    /// Como um app travado: existe, e não responde a nada.
    func travar(_ sim: Bool) { kill(processo.processIdentifier, sim ? SIGSTOP : SIGCONT) }

    func fechar() {
        travar(false)
        processo.terminate()
        for _ in 0..<100 where processo.isRunning { usleep(50_000) }
        if processo.isRunning { kill(processo.processIdentifier, SIGKILL) }
        try? FileManager.default.removeItem(at: pasta)
    }
}

/// O que veio no pipe até o fim ou até `parar`. Sem nada por 20 segundos, desiste: uma leitura presa
/// não para com o prazo do teste, e travaria a suíte.
func ler(_ pipe: Pipe, ate parar: String? = nil) -> String {
    var lido = Data()
    var espera = pollfd(fd: pipe.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
    while true {
        guard poll(&espera, 1, 20_000) > 0 else { return "nada em 20 segundos" }
        let letra = pipe.fileHandleForReading.readData(ofLength: 1)
        if letra.isEmpty || letra == parar.map({ Data($0.utf8) }) { return String(decoding: lido, as: UTF8.self) }
        lido += letra
    }
}

/// Logo depois de abrir, num runner ocupado, o app de teste pode demorar a responder.
func comPaciencia<T>(_ ler: () async throws -> T) async throws -> T {
    for _ in 0..<10 {
        do { return try await ler() } catch FaltaParaLer.semResposta { try await Task.sleep(for: .milliseconds(500)) }
    }
    return try await ler()
}

/// Espera sem prender a thread, e no máximo 60 segundos. O `waitUntilExit` do macOS perdeu o aviso de
/// que o programa tinha acabado e travou a suíte: ele depende da thread, que um `await` pode trocar.
func esperarFim(_ processo: Process) async throws {
    for _ in 0..<1200 where processo.isRunning { try await Task.sleep(for: .milliseconds(50)) }
    if processo.isRunning {
        Issue.record("O programa não acabou em 60 segundos")
        kill(processo.processIdentifier, SIGKILL)
        while processo.isRunning { try await Task.sleep(for: .milliseconds(50)) }
    }
}

/// O programa que o `swift test` compilou junto com os testes.
func produto(_ nome: String) -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../.build/debug/\(nome)").standardizedFileURL
}

@Suite("Leitura no Mac", .serialized, .timeLimit(.minutes(2)))
struct LeituraNoMacTests {
    @Test("Lê só a janela da frente, em ordem, e nunca o conteúdo do campo de senha")
    func janela() async throws {
        let app = try AppDeTeste()
        defer { app.fechar() }
        let lida = try await comPaciencia {
            try await LeitorPorAcessibilidade().janela(de: AppDoMac(nome: "x", identidade: app.identidade))
        }
        #expect(lida.app.identidade == app.identidade && lida.titulo == "Entrar na conta")
        #expect(!lida.monitores.isEmpty && !lida.incompleta)
        let nomes = lida.itens.filter { !$0.nome.isEmpty }.map(\.nome)
        #expect(nomes.filter(["Bem-vinda", "Apelido", "ana-inventada", "Código", "Continuar"].contains)
            == ["Bem-vinda", "Apelido", "ana-inventada", "Código", "Continuar"], "\(lida.itens)")
        #expect(lida.itens.first { $0.nome == "ana-inventada" }?.detalhe == "Apelido")
        // Este rótulo está longe do campo, e só o app sabe que é dele.
        #expect(lida.itens.first { $0.nome == "Lisboa" }?.detalhe == "Cidade")
        #expect(lida.itens.filter { $0.tipo == .senha }.count == 1)
        #expect(!"\(lida)".contains("rosa azul") && !"\(lida)".contains("texto-de-tras"), "\(lida.itens)")
        for item in lida.itens { #expect(Posicao(de: item.lugar, em: lida.monitores) != nil, "\(item)") }
    }

    @Test("Sem a permissão, diz o que falta e não lê")
    func semPermissao() async throws {
        let app = try AppDeTeste()
        defer { app.fechar() }
        await #expect(throws: FaltaParaLer.permissao) {
            try await LeitorPorAcessibilidade(permitido: { false }).janela(de: AppDoMac(nome: "x", identidade: app.identidade))
        }
        #expect(FaltaParaLer.permissao.description.contains("Privacidade e Segurança"))
        #expect(FaltaParaLer.quemLigar(URL(filePath: "/Applications/ContarJanela.app")) == "ligue só o ContarJanela.")
        #expect(FaltaParaLer.quemLigar(URL(filePath: "/tmp/.build/debug")).contains("Terminal"))
    }

    @Test("O teto para a leitura de um app de verdade")
    func teto() async throws {
        let app = try AppDeTeste()
        defer { app.fechar() }
        let leitor = LeitorPorAcessibilidade(teto: Teto(itens: 2))
        let este = AppDoMac(nome: "x", identidade: app.identidade)
        let lido = try await comPaciencia {
            try await leitor.percorrer(AppAberto.achar(este)).lido
        }
        #expect(lido.itens.count == 2 && lido.parada == .itens)
        #expect(try await comPaciencia { try await leitor.janela(de: este) }.incompleta)
    }

    @Test("Um app travado não prende a leitura")
    func travado() async throws {
        let app = try AppDeTeste()
        defer { app.fechar() }
        app.travar(true)
        let inicio = ContinuousClock.now
        await #expect(throws: FaltaParaLer.semResposta) {
            try await LeitorPorAcessibilidade().janela(de: AppDoMac(nome: "x", identidade: app.identidade))
        }
        #expect(ContinuousClock.now - inicio < .seconds(5))
    }

    @Test("A lista de apps vazia por um instante não é app fechado, e quem já foi achado não é procurado de novo")
    func listaVazia() async throws {
        let app = try AppDeTeste()
        defer { app.fechar() }
        let (este, nenhum) = (AppDoMac(nome: "x", identidade: app.identidade), AppDoMac(nome: "nenhum", identidade: nil))
        var vezes = 0
        let aberto = try await AppAberto.achar(nenhum, este) { um in
            vezes += 1
            return vezes < 5 ? [] : LeitorPorAcessibilidade.abertos(um)
        }
        #expect(aberto.pid == app.processo.processIdentifier && aberto.app.identidade == app.identidade)
        #expect(try await comPaciencia { try await LeitorPorAcessibilidade().percorrer(aberto).titulo } == "Entrar na conta")
        app.fechar()
        await #expect(throws: FaltaParaLer.semResposta) { try await LeitorPorAcessibilidade().percorrer(aberto) }
    }

    @Test("A pasta do app já achado diz se ele precisa do ajuste, e sem ela a contagem pode estar incompleta", arguments: [true, false])
    func precisaDoAjuste(electron: Bool) async throws {
        let app = try AppDeTeste(electron: electron)
        defer { app.fechar() }
        let aberto = try await AppAberto.achar(AppDoMac(nome: "x", identidade: app.identidade))
        _ = try await comPaciencia { try await LeitorPorAcessibilidade().percorrer(aberto).titulo }
        #expect(AcessibilidadeDoMac.precisa(aberto) == electron)
        // Um processo que o macOS não acha não muda a resposta.
        #expect(AcessibilidadeDoMac.precisa(AppAberto(pid: -1, app: aberto.app, pasta: aberto.pasta)) == electron)
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("ajustes-\(UUID().uuidString)")
        let ajustes = try Ajustes(AcessibilidadeDoMac(), arquivo: pasta.appendingPathComponent("ajustes.json"))
        let semPasta = AppAberto(pid: aberto.pid, app: aberto.app, pasta: nil)
        #expect(try AcessibilidadeDoMac.ligar(semPasta, com: ajustes) == .semResposta)
        let ligado = try AcessibilidadeDoMac.ligar(aberto, com: ajustes)
        #expect(ligado == (electron ? .ligado : .semNecessidade))
        #expect(try ajustes.desfazer())
    }

    @Test("Com dois apps iguais abertos, não escolhe um")
    func doisIguais() async throws {
        let app = try AppDeTeste()
        defer { app.fechar() }
        let outro = try AppDeTeste(identidade: app.identidade)
        defer { outro.fechar() }
        await #expect(throws: FaltaParaLer.doisAbertos) {
            try await LeitorPorAcessibilidade().janela(de: AppDoMac(nome: "x", identidade: app.identidade))
        }
    }

    @Test("Um app que não está aberto é dito, e nada é lido")
    func fechado() async throws {
        await #expect(throws: FaltaParaLer.appFechado) {
            try await LeitorPorAcessibilidade().janela(de: AppDoMac(nome: "x", identidade: "com.exemplo.nenhum"))
        }
    }
}

@Suite("Programa de contagem", .serialized, .timeLimit(.minutes(2)))
struct ContarJanelaTests {
    private let casa = FileManager.default.temporaryDirectory.appendingPathComponent("casa-\(UUID().uuidString)")
    private var pasta: URL { casa.appendingPathComponent("Library/Application Support/M3gan OS Contagem") }

    private func gravados() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []).sorted()
    }

    /// Numa pasta de usuário só do teste.
    private func contar(_ identidade: String) throws -> Process {
        try FileManager.default.createDirectory(at: casa, withIntermediateDirectories: true)
        let processo = Process()
        processo.executableURL = produto("ContarJanela")
        processo.arguments = [identidade]
        processo.environment = ProcessInfo.processInfo.environment.merging(["CFFIXED_USER_HOME": casa.path]) { $1 }
        processo.standardOutput = FileHandle.nullDevice
        processo.standardError = Pipe()
        try processo.run()
        return processo
    }

    /// O que o programa disse à pessoa, depois de acabar.
    private func avisos(_ processo: Process) -> String {
        (processo.standardError as? Pipe).map { ler($0) } ?? ""
    }

    @Test("Grava só números, e desfaz o ajuste ao sair")
    func grava() async throws {
        let app = try AppDeTeste(electron: true)
        defer { app.fechar() }
        let contagem = try contar(app.identidade)
        try app.esperar("ligado")
        try app.esperar("desligado")
        try await esperarFim(contagem)
        #expect(contagem.terminationStatus == 0 && gravados() == ["contagem-1.json"])
        let dito = avisos(contagem)
        #expect(dito.contains("contagem-1.json. Anote de qual app é") && !dito.contains("incompleta"), "\(dito)")
        #expect(!dito.contains("pode ter ficado ligado"), "\(dito)")
        let gravado = try String(contentsOf: pasta.appendingPathComponent("contagem-1.json"), encoding: .utf8)
        let contado = try JSONDecoder().decode(Contagem.self, from: Data(gravado.utf8))
        #expect(contado.itensPorPapel["senha"] == 1 && contado.itensPorPapel["campo"] == 2, "\(gravado)")
        // O botão que só apareceu 2 segundos depois do ajuste também entra.
        #expect(contado.itensPorPapel["botão"] == 5, "\(gravado)")
        #expect(contado.parouDeMudar && contado.ajuste == .ligado && contado.semResposta == 0, "\(gravado)")
        #expect(contado.segundos.count == 10 && contado.picoDeMemoriaMB > 0 && contado.monitores > 0)
        for texto in ["ana-inventada", "rosa azul", "Apelido", "Código", "Bem-vinda", "Continuar", "Lisboa", "Entrar na conta", app.identidade] {
            #expect(!gravado.contains(texto), "\(texto): \(gravado)")
        }
    }

    @Test("Ctrl+C, fechar o Terminal e encerrar param na hora, desfazem o ajuste e não gravam", arguments: [SIGINT, SIGHUP, SIGTERM])
    func cancelar(sinal: Int32) async throws {
        let app = try AppDeTeste(electron: true)
        defer { app.fechar() }
        // Pelo nome que o macOS mostra, como a pessoa escreveria.
        let nome = NSRunningApplication(processIdentifier: app.processo.processIdentifier)?.localizedName
        let contagem = try contar(sinal == SIGHUP ? try #require(nome) : app.identidade)
        try app.esperar("ligado")
        kill(contagem.processIdentifier, sinal)
        try app.esperar("desligado")
        try await esperarFim(contagem)
        #expect(contagem.terminationStatus == 1 && gravados().isEmpty, "\(gravados())")
    }

    @Test("Ctrl+C enquanto o ajuste é desfeito também não grava")
    func cancelarNoFim() async throws {
        let app = try AppDeTeste(electron: true, lento: true)
        defer { app.fechar() }
        let contagem = try contar(app.identidade)
        try app.esperar("ligado")
        // A leitura já acabou, e o programa espera a resposta do app.
        try app.esperar("desligado")
        contagem.interrupt()
        try await esperarFim(contagem)
        #expect(contagem.terminationStatus == 1 && gravados().isEmpty, "\(gravados())")
    }

    @Test("Sem resposta sobre o ajuste, ele não é ligado, e a pessoa sabe que a contagem pode estar incompleta")
    func mudoNoComeco() async throws {
        let app = try AppDeTeste(electron: true)
        defer { app.fechar() }
        app.travar(true)
        let contagem = try contar(app.identidade)
        // Passa do mínimo de 3 segundos da espera, com folga para abrir o programa e para o prazo de
        // cada pergunta: um app mudo não conta como janela parada.
        try await Task.sleep(for: .seconds(10))
        app.travar(false)
        try await esperarFim(contagem)
        let dito = avisos(contagem)
        #expect(contagem.terminationStatus == 0 && dito.contains("incompleta"), "\(dito)")
        let gravado = try Data(contentsOf: pasta.appendingPathComponent("contagem-1.json"))
        #expect(try JSONDecoder().decode(Contagem.self, from: gravado).ajuste == .semResposta)
        app.fechar()
        #expect(app.proximaLinha() == "")
    }

    @Test("Com dois apps iguais abertos, o ajuste não é ligado em nenhum")
    func doisIguais() async throws {
        let app = try AppDeTeste(electron: true)
        defer { app.fechar() }
        let outro = try AppDeTeste(electron: true, identidade: app.identidade)
        defer { outro.fechar() }
        let contagem = try contar(app.identidade)
        try await esperarFim(contagem)
        #expect(contagem.terminationStatus == 1 && avisos(contagem).contains("mais de um app aberto"))
        app.fechar()
        outro.fechar()
        #expect(app.proximaLinha() == "" && outro.proximaLinha() == "")
    }

    @Test("Com o app travado, Ctrl+C ainda para, e o ajuste é desfeito quando ele volta")
    func travadoNoMeio() async throws {
        let app = try AppDeTeste(electron: true)
        defer { app.fechar() }
        let contagem = try contar(app.identidade)
        try app.esperar("ligado")
        app.travar(true)
        try await Task.sleep(for: .milliseconds(300))
        let inicio = ContinuousClock.now
        contagem.interrupt()
        try await esperarFim(contagem)
        #expect(ContinuousClock.now - inicio < .seconds(8))
        #expect(avisos(contagem).contains("pode ter ficado ligado"))
        #expect(gravados() == ["ajustes.json"])
        app.travar(false)
        let proxima = try contar("com.exemplo.nenhum")
        try app.esperar("desligado")
        try await esperarFim(proxima)
        #expect(gravados().isEmpty, "\(gravados())")
    }

    @Test("Depois de uma queda, a próxima abertura desfaz o ajuste")
    func queda() async throws {
        let app = try AppDeTeste(electron: true)
        defer { app.fechar() }
        let caiu = try contar(app.identidade)
        try app.esperar("ligado")
        kill(caiu.processIdentifier, SIGKILL)
        try await esperarFim(caiu)
        #expect(gravados() == ["ajustes.json"])
        // Mesmo que o app pedido agora seja outro.
        let proxima = try contar("com.exemplo.nenhum")
        try app.esperar("desligado")
        try await esperarFim(proxima)
        #expect(gravados().isEmpty, "\(gravados())")
    }
}
