import Foundation
import Leitura
import LeituraNoMac
import Percurso

// Lê a janela da frente de um app e guarda só números. Não usa rede, não clica e não digita.

func avisar(_ texto: String) { FileHandle.standardError.write(Data((texto + "\n").utf8)) }

func sair(_ texto: String) -> Never {
    avisar(texto)
    exit(1)
}

guard CommandLine.arguments.count == 2 else {
    sair("Diga o app: o nome, como \"Microsoft Outlook\", ou a identidade, como com.apple.Safari.")
}
let citado = CommandLine.arguments[1]
let porIdentidade = AppDoMac(nome: citado, identidade: citado)
let app =
    LeitorPorAcessibilidade.abertos(porIdentidade).isEmpty ? AppDoMac(nome: citado, identidade: nil) : porIdentidade
let pasta = URL.applicationSupportDirectory.appendingPathComponent("M3gan OS Contagem")

do {
    let ajustes = try Ajustes(AcessibilidadeDoMac(), arquivo: pasta.appendingPathComponent("ajustes.json"))
    let leitura = Task {
        var ajuste = Ajuste.semNecessidade
        let abertos = LeitorPorAcessibilidade.abertos(app)
        if abertos.count == 1, AcessibilidadeDoMac.precisa(abertos[0]) {
            ajuste = try ajustes.ligar(em: abertos[0].processIdentifier)
        }
        let leitor = LeitorPorAcessibilidade()
        let parou = try await Percurso.esperarParar {
            // Montando a janela, o app pode ficar um instante sem responder.
            do { return try await leitor.percorrer(app).lido.itens.count } catch FaltaParaLer.semResposta { return nil }
        }
        // Dez vezes seguidas, para ver quanto o tempo varia. As contagens são da última.
        var leituras: [(segundos: Double, lido: Percurso)] = []
        for _ in 0..<10 {
            let inicio = ContinuousClock.now
            let lido = try await leitor.percorrer(app).lido
            leituras.append(((ContinuousClock.now - inicio) / .seconds(1), lido))
        }
        var uso = rusage()
        getrusage(RUSAGE_SELF, &uso)
        return Contagem(
            leituras[9].lido, monitores: LeitorPorAcessibilidade.monitores(), segundos: leituras.map(\.segundos),
            picoDeMemoriaMB: uso.ru_maxrss / 1_048_576, parouDeMudar: parou, ajuste: ajuste)
    }
    // Ctrl+C, fechar o Terminal ou encerrar o programa.
    let sinais = [SIGINT, SIGHUP, SIGTERM].map { sinal in
        signal(sinal, SIG_IGN)
        let parar = DispatchSource.makeSignalSource(signal: sinal, queue: .main)
        parar.setEventHandler { leitura.cancel() }
        parar.resume()
        return parar
    }
    let resultado = await leitura.result
    if try !ajustes.desfazer() {
        avisar("O ajuste de acessibilidade pode ter ficado ligado no app. Feche e abra o app, ou rode este programa de novo.")
    }
    let contagem = try resultado.get()
    if leitura.isCancelled { throw CancellationError() }

    let codificador = JSONEncoder()
    codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
    let dados = try codificador.encode(contagem)
    print(String(decoding: dados, as: UTF8.self))
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    let arquivos = (1...).lazy.map { pasta.appendingPathComponent("contagem-\($0).json") }
    let arquivo = arquivos.first { !FileManager.default.fileExists(atPath: $0.path) }!
    try dados.write(to: arquivo, options: .withoutOverwriting)
    avisar("Gravei em \(arquivo.lastPathComponent). Anote de qual app é: o arquivo não diz.")
    if contagem.parada != nil || contagem.semResposta > 0 || !contagem.parouDeMudar || contagem.ajuste == .semResposta {
        avisar("A contagem pode estar incompleta. Veja no README o que cada campo quer dizer.")
    }
    withExtendedLifetime(sinais) {}
} catch is CancellationError {
    sair("Parei. Nada foi gravado.")
} catch {
    sair("\(error)")
}
