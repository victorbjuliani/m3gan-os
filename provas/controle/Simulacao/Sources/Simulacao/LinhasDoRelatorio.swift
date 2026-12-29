import Foundation
import Leitura

/// Quantas janelas de um app foram ao modelo num comando. Só a tela mostra: o `Relatorio` não o guarda,
/// porque a pessoa pode salvá-lo e mandar a alguém.
public struct Envio: Equatable, Sendable {
    public let app: AppDoMac
    public internal(set) var vezes: Int
}

/// O relatório como a janela o mostra. Só números, como ele, e o nome dos apps nos envios.
extension Relatorio {
    public struct Etapa: Equatable, Sendable {
        public let nome: String
        public let chamadas: Int
        public let tempo, custo: String
    }

    public func resumo(_ envios: [Envio]) -> [Quadro.Dado] {
        let modelos = Set(chamadas.map(\.modelo)).sorted().joined(separator: ", ")
        return [
            .init(nome: "Resultado", valor: resultado.emTexto), .init(nome: "Passos feitos", valor: "\(passosFeitos)"),
            .init(nome: "Modelo", valor: modelos.isEmpty ? "Nenhum" : modelos),
            .init(nome: "Enviado ao Claude", valor: Self.emTexto(envios)),
            .init(nome: "Memória", valor: "Pico de \(picoDeMemoriaMB) MB"),
            .init(nome: "Esperando você", valor: Self.segundos(segundosEsperandoAPessoa)),
        ]
    }

    /// A última é o total, sem o tempo em que a pessoa fazia os passos.
    public var etapas: [Etapa] {
        [
            Etapa(nome: "Ler a janela", chamadas: 0, tempo: Self.segundos(segundosLendo), custo: Self.dolares(0)),
            etapa("Escolher os passos", chamadas.filter { $0.papel == .decisao }),
            Etapa(nome: "Esperar o app reagir", chamadas: 0, tempo: Self.segundos(segundosEsperandoOApp), custo: Self.dolares(0)),
            etapa("Conferir o fim", chamadas.filter { $0.papel == .conferencia }),
            Etapa(
                nome: "Total", chamadas: chamadas.count,
                tempo: Self.segundos(segundosNoTotal - segundosEsperandoAPessoa), custo: Self.dolares(dolares)),
        ]
    }

    /// O total, para quem decide se continua.
    public var gasto: [Quadro.Dado] { etapas.suffix(1).flatMap { [.init(nome: "Tempo", valor: $0.tempo), .init(nome: "Custo", valor: $0.custo)] } }

    public func notas(_ envios: [Envio]) -> [String] {
        let semPreco = chamadas.filter { $0.dolares == nil }.count
        let faltou = semPreco == 0 ? "" : " Chamadas sem preço, fora da conta: \(semPreco) de \(chamadas.count)."
        let doCusto = "O custo é uma estimativa.\(faltou) Se você não salvar, estes números somem no próximo comando."
        guard !envios.isEmpty else { return [doCusto] }
        return [doCusto, "A conta de envios inclui pedidos que pararam ou falharam. O arquivo salvo não traz o nome dos apps."]
    }

    private static func emTexto(_ envios: [Envio]) -> String {
        guard !envios.isEmpty else { return "Nenhuma janela" }
        return envios.map { envio in
            let xaras = envios.filter { $0.app.nome.lowercased() == envio.app.nome.lowercased() }
            return "\(xaras.count > 1 ? envio.app.comIdentidade : envio.app.nome), \(envio.vezes) \(envio.vezes == 1 ? "vez" : "vezes")."
        }.joined(separator: " ")
    }

    private func etapa(_ nome: String, _ dela: [Chamada]) -> Etapa {
        let (tempo, custo) = (dela.map(\.segundos).reduce(0, +), dela.compactMap(\.dolares).reduce(0, +))
        return Etapa(nome: nome, chamadas: dela.count, tempo: Self.segundos(tempo), custo: Self.dolares(custo))
    }

    private static func segundos(_ s: Double) -> String { s < 60 ? numero(s, casas: 1) + " s" : "\(Int(s) / 60) min \(Int(s) % 60) s" }
    private static func dolares(_ quantos: Double) -> String { "US$ " + numero(quantos, casas: 4) }
    private static func numero(_ quanto: Double, casas: Int) -> String {
        String(format: "%.\(casas)f", quanto).replacingOccurrences(of: ".", with: ",")
    }
}

extension Relatorio.Resultado {
    var emTexto: String {
        switch self {
        case .comandoSimples: "Comando simples"
        case .semConfirmacao: "Sem confirmação"
        case .parou: "Parou"
        case .falhou: "Falhou"
        }
    }
}
