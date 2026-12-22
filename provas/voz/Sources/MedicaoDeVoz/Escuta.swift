let ordensDeParar: Set = ["para", "pare", "parar", "chega", "cancela"]

/// Separa a ordem da preposição: só é ordem a frase feita apenas de palavras da lista.
/// "Para" interrompe, e "vai para o slide" não. Mais de 1 segundo sem o texto mudar começa outra frase.
struct Escuta {
    static let pausa = Duration.seconds(1)

    private var finais: [String] = []
    private var ouvidas: [String] = []
    /// Onde começa a frase atual. O que vem antes já foi julgado.
    private var inicio = 0
    private var ultima: ContinuousClock.Instant?

    /// Diz se o trecho completou uma ordem. A mesma ordem não vale de novo quando o provisório vira final.
    mutating func ouvir(_ trecho: String, final: Bool, em agora: ContinuousClock.Instant) -> Bool {
        let todas = finais + palavras(de: trecho)
        if final { finais = todas }
        guard todas != ouvidas else { return false }
        if let ultima, agora - ultima > Self.pausa { inicio = ouvidas.count }
        inicio = min(inicio, todas.count)
        (ouvidas, ultima) = (todas, agora)
        let frase = todas[inicio...]
        guard !frase.isEmpty, frase.allSatisfy(ordensDeParar.contains) else { return false }
        inicio = todas.count
        return true
    }
}
