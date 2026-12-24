import Foundation
import M3ganNucleo

/// Só números. Não tem campo para texto do pedido, do plano ou da tela, nem para o nome do app.
public struct Relatorio: Codable, Equatable, Sendable {
    public enum Resultado: String, Codable, Sendable {
        case comandoSimples, semConfirmacao, parou, falhou
    }

    public struct Chamada: Codable, Equatable, Sendable {
        public enum Papel: String, Codable, Sendable { case plano, escolha, conferencia }
        public enum Desfecho: String, Codable, Sendable { case concluida, falhou, cancelada }

        public let papel: Papel
        public let modelo: String
        public let desfecho: Desfecho
        public let entrada, cacheGravado, cacheLido, saida: UInt64?
        public let segundosAtePrimeiroTexto: Double?
        public let segundos: Double
        public let dolares: Double?
    }

    public internal(set) var resultado = Resultado.parou
    public internal(set) var segundosLendo = 0.0
    public internal(set) var segundosEsperandoOApp = 0.0
    public internal(set) var segundosEsperandoAPessoa = 0.0
    public internal(set) var segundosNoTotal = 0.0
    public internal(set) var passosFeitos = 0
    public internal(set) var chamadas: [Chamada] = []
    public internal(set) var picoDeMemoriaMB = 0

    public var dolares: Double { chamadas.compactMap(\.dolares).reduce(0, +) }

    public func json() throws -> Data {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try codificador.encode(self)
    }
}

extension Relatorio.Chamada {
    init(_ uso: UsoDaChamada) {
        switch uso.papel {
        case .plano: papel = .plano
        case .escolha: papel = .escolha
        case .conferencia: papel = .conferencia
        }
        switch uso.desfecho {
        case .concluida: desfecho = .concluida
        case .falhou: desfecho = .falhou
        case .cancelada: desfecho = .cancelada
        }
        modelo = uso.modelo
        (entrada, cacheGravado) = (uso.entrada, uso.cacheGravado)
        (cacheLido, saida) = (uso.cacheLido, uso.saida)
        (segundosAtePrimeiroTexto, segundos) = (uso.atePrimeiroTexto, uso.total)
        dolares = uso.custo.map { Double($0) / 1e9 }
    }
}
