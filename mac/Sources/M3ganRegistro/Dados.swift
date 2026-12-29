import Foundation

/// Um pedido guardado, já com a marca no lugar de senha, código e número de cartão.
public struct Pedido: Equatable, Identifiable, Sendable {
    public enum Origem: Sendable { case voz, texto, outroPrograma }
    public enum Resultado: Sendable { case concluido, semConfirmacao, parado, recusado, travou }
    public enum Nota: Sendable { case boa, ruim }

    public let id: Int64
    public var quando: Date
    public var origem: Origem
    public var texto: String
    /// O nome que o macOS mostra ou, sem o app instalado, o identificador.
    public var apps: [String]
    public var passos: Int
    public var resultado: Resultado
    public var duracao: TimeInterval
    /// Em milionésimos de dólar. `nil` quando não se sabe.
    public var custo: Int?
    public var leuDeFora: Bool
    public var corrige: Int64?
    public var nota: Nota?
    public var trabalho: String?

    public init(
        id: Int64, quando: Date, origem: Origem, texto: String, apps: [String], passos: Int,
        resultado: Resultado, duracao: TimeInterval, custo: Int?, leuDeFora: Bool,
        corrige: Int64? = nil, nota: Nota? = nil, trabalho: String? = nil
    ) {
        (self.id, self.quando, self.origem, self.texto) = (id, quando, origem, texto)
        (self.apps, self.passos, self.resultado) = (apps, passos, resultado)
        (self.duracao, self.custo, self.leuDeFora) = (duracao, custo, leuDeFora)
        (self.corrige, self.nota, self.trabalho) = (corrige, nota, trabalho)
    }
}

/// O que sobra dos pedidos vencidos de um mês. O registro guarda um por origem e resultado.
public struct Total: Equatable, Sendable {
    /// `AAAA-MM`.
    public var mes: String
    public var pedidos: Int
    public var passos: Int
    public var duracao: TimeInterval
    public var custo: Int?
    /// Quantos pedidos estão sem custo conhecido. `nil` quando nem isso se sabe.
    public var semCusto: Int?

    public init(
        mes: String, pedidos: Int, passos: Int, duracao: TimeInterval, custo: Int?, semCusto: Int?
    ) {
        (self.mes, self.pedidos, self.passos) = (mes, pedidos, passos)
        (self.duracao, self.custo, self.semCusto) = (duracao, custo, semCusto)
    }
}

/// Tudo o que está guardado, lido de uma vez.
public struct Registro: Equatable, Sendable {
    public var pedidos: [Pedido]
    public var totais: [Total]
    public var pausado: Bool
    /// A pausa que não foi gravada acaba quando o app fecha.
    public var pausaSoAteFechar: Bool
    /// Em dias.
    public var prazo: Int
    /// Falso até a pessoa dizer, na primeira vez, se quer guardar os pedidos.
    public var respondeu: Bool
    /// Quantas gravações falharam desde que o app abriu.
    public var falhas: Int
    /// Quando foi achado cada pedido ou total do arquivo que não deu para ler. O prazo conta daí.
    public var ilegiveis: [Date]

    public init(
        pedidos: [Pedido], totais: [Total], pausado: Bool, pausaSoAteFechar: Bool = false,
        prazo: Int, respondeu: Bool, falhas: Int, ilegiveis: [Date] = []
    ) {
        (self.pedidos, self.totais, self.pausado) = (pedidos, totais, pausado)
        (self.pausaSoAteFechar, self.prazo, self.respondeu) = (pausaSoAteFechar, prazo, respondeu)
        (self.falhas, self.ilegiveis) = (falhas, ilegiveis)
    }
}

public struct VersaoMaisNova: Error {
    public init() {}
}

/// O arquivo está danificado e não abre ou não se lê inteiro. Traz o que ainda se sabe dele.
public struct Danificado: Error, Equatable {
    /// `nil` se a lista não se lê.
    public var pedidos: [Int64]?
    /// Verdadeiro também quando não dá para saber.
    public var temTotais: Bool
    public var pausado: Bool
    public var respondeu: Bool
    /// Em dias. `nil` se o que a pessoa escolheu não se lê mais.
    public var prazo: Int?

    public init(
        pedidos: [Int64]?, temTotais: Bool, pausado: Bool, respondeu: Bool, prazo: Int?
    ) {
        (self.pedidos, self.temTotais, self.pausado) = (pedidos, temTotais, pausado)
        (self.respondeu, self.prazo) = (respondeu, prazo)
    }
}

/// Os pedidos não são mais os que a pessoa viu, e nada foi apagado.
public struct Mudou: Error {
    public init() {}
}

/// Quem fala com o disco. Toda função espera a gravação e lança erro se ela falhar. `ler` lança
/// `VersaoMaisNova` se o arquivo for de um app mais novo, e `Danificado` se ele não se lê inteiro.
public protocol GuardaDoRegistro: Sendable {
    func ler() async throws -> Registro
    /// A resposta da primeira vez. Antes dela, nenhum pedido é guardado.
    func responder(guardar: Bool) async throws
    /// Apagar um pedido que já não existe não é erro.
    func apagar(_ id: Int64) async throws
    /// `vistos` são todos os pedidos que a pessoa viu. Lança `Mudou` se não forem mais os mesmos.
    func apagarTudo(vistos: [Int64]) async throws
    /// Para quando a lista não se lê. Lança `Mudou` se ela se ler.
    func apagarSemVer() async throws
    /// O registro inteiro, em JSON.
    func exportar() async throws -> String
    /// Mesmo se a gravação falhar, o registro fica pausado até o app fechar.
    func pausar() async throws
    /// Se a gravação falhar, o registro continua pausado.
    func voltarAGuardar() async throws
    /// Os pedidos vencidos com o prazo novo são apagados na hora. `vistos` são eles, como em
    /// `apagarTudo`, e `ilegiveis`, quantos dos que não se leem saem junto.
    func mudarPrazo(dias: Int, vistos: [Int64], ilegiveis: Int) async throws
}
