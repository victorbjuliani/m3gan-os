import Foundation
import Leitura
import LeituraNoMac
import Percurso

// Lê a janela da frente de um app e guarda só números. Não usa rede, não clica e não digita.

func sair(_ texto: String) -> Never {
    FileHandle.standardError.write(Data((texto + "\n").utf8))
    exit(1)
}

guard CommandLine.arguments.count == 2 else {
    sair("Diga o app: o nome, como Safari, ou a identidade, como com.apple.Safari.")
}
let citado = CommandLine.arguments[1]
let app = AppDoMac(nome: citado, identidade: citado.contains(".") ? citado : nil)
let pasta = URL.applicationSupportDirectory.appendingPathComponent("M3gan OS Contagem")

do {
    let ajustes = try Ajustes(AcessibilidadeDoMac(), arquivo: pasta.appendingPathComponent("ajustes.json"))
    let leitura = Task {
        guard let aberto = LeitorPorAcessibilidade.aberto(app) else { throw FaltaParaLer.appFechado }
        if AcessibilidadeDoMac.precisa(aberto), try ajustes.ligar(em: aberto.processIdentifier) {
            // O app monta a árvore depois do ajuste.
            try await Task.sleep(for: .seconds(2))
        }
        // Dez vezes seguidas, para ver quanto o tempo varia. As contagens são da última.
        var leituras: [(segundos: Double, lido: Percurso)] = []
        for _ in 0..<10 {
            let inicio = ContinuousClock.now
            let lido = try await LeitorPorAcessibilidade().percorrer(app).lido
            leituras.append(((ContinuousClock.now - inicio) / .seconds(1), lido))
        }
        var uso = rusage()
        getrusage(RUSAGE_SELF, &uso)
        return Contagem(
            leituras[9].lido, monitores: LeitorPorAcessibilidade.monitores(), segundos: leituras.map(\.segundos),
            picoDeMemoriaMB: uso.ru_maxrss / 1_048_576)
    }
    // Ctrl+C para a leitura, desfaz o ajuste e não grava nada.
    signal(SIGINT, SIG_IGN)
    let parar = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    parar.setEventHandler { leitura.cancel() }
    parar.resume()
    let resultado = await leitura.result
    try ajustes.desfazer()
    let contagem = try resultado.get()
    if leitura.isCancelled { throw CancellationError() }

    let codificador = JSONEncoder()
    codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
    let dados = try codificador.encode(contagem)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    let quantas = try FileManager.default.contentsOfDirectory(atPath: pasta.path).filter { $0.hasPrefix("contagem-") }.count
    try dados.write(to: pasta.appendingPathComponent("contagem-\(quantas + 1).json"), options: .withoutOverwriting)
    print(String(decoding: dados, as: UTF8.self))
} catch is CancellationError {
    sair("Parei. Nada foi gravado.")
} catch {
    sair("\(error)")
}
