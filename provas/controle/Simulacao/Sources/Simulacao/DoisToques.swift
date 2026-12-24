/// Diz quando o Esc foi apertado duas vezes seguidas, sem outra tecla no meio.
public struct DoisToques: Sendable {
    /// O maior tempo entre os dois, em segundos.
    static let intervalo = 0.6
    private var anterior: Double?

    public init() {}

    /// `em` é o relógio do evento. A repetição de uma tecla presa não é um toque novo.
    public mutating func tocou(esc: Bool, repetida: Bool, em agora: Double) -> Bool {
        guard !repetida else { return false }
        let segundo = esc && anterior.map { agora - $0 <= Self.intervalo } ?? false
        anterior = esc && !segundo ? agora : nil
        return segundo
    }
}
