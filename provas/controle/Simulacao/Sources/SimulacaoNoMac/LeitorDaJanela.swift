import AppKit
import Foundation
import Leitura
import LeituraNoMac
import M3ganApps
import Percurso
import Simulacao

/// Lê a janela do app escolhido para a simulação. Só olha, e o único ajuste que faz em outro app é
/// desfeito por `soltar()`, a cada fim, parada ou falha. Depois de uma queda, na abertura seguinte.
public actor LeitorDaJanela: LeitorDaSimulacao {
    private let apps = AppsDoMac()
    private let leitor = LeitorPorAcessibilidade()
    private let ajustes: Ajustes<AcessibilidadeDoMac>
    private let bloqueio: Bloqueio
    /// Os processos cuja janela já parou de se montar uma vez.
    private var prontos: Set<Int32> = []
    private var encerrado = false

    public init(pasta: URL, bloqueio: Bloqueio) throws {
        self.bloqueio = bloqueio
        ajustes = try Ajustes(AcessibilidadeDoMac(), arquivo: pasta.appendingPathComponent("ajustes.json"))
    }

    public func janela(de app: AppDoMac) async throws -> JanelaLida {
        guard !encerrado else { throw FaltaParaSimular.encerrada }
        let aberto = try await AppAberto.achar(app)
        // O simulador bloqueia pelo que a pessoa citou. Aqui, pelo app que o macOS achou. Ele não é lido.
        guard !bloqueio.impede(aberto.app) else {
            return JanelaLida(app: aberto.app, titulo: "", itens: [], monitores: [])
        }
        if !prontos.contains(aberto.pid) {
            // Quem para cancela e depois solta. Sem esta linha, o ajuste seria ligado depois disso.
            try Task.checkCancellation()
            guard try AcessibilidadeDoMac.ligar(aberto, com: ajustes) != .semResposta else { throw FaltaParaLer.semResposta }
            _ = try await Percurso.esperarParar {
                do { return try await leitor.percorrer(aberto).lido.itens.count } catch FaltaParaLer.semResposta { return nil }
            }
            prontos.insert(aberto.pid)
        }
        return try await leitor.janela(de: aberto)
    }

    public func quemAbre(_ citado: String) async -> (app: AppDoMac, nomes: [String])? {
        var identidade = await apps.identidade(doEndereco: citado)
        if identidade == nil { identidade = await apps.identidade(doApp: citado) }
        guard let identidade else { return nil }
        // Aberto, ele tem o nome que a pessoa vê. Fechado, o do arquivo: o citado pode ser um endereço.
        let aberto = LeitorPorAcessibilidade.abertos(AppDoMac(nome: citado, identidade: identidade)).first
        let arquivo = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identidade)
        let nome = aberto?.localizedName ?? arquivo?.deletingPathExtension().lastPathComponent ?? citado
        return (AppDoMac(nome: nome, identidade: identidade), await apps.nomes(daIdentidade: identidade))
    }

    /// Devolve se todos os apps confirmaram que voltaram ao normal.
    public func soltar() -> Bool {
        prontos = []
        return (try? ajustes.desfazer()) ?? false
    }

    /// Depois disto, nada mais é lido.
    func encerrar() -> Bool {
        encerrado = true
        return soltar()
    }
}
