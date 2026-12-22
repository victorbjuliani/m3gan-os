public let roteiro = [
    "Abre o Excel",
    "Abre o Claude e cola a tabela",
    "Fecha a janela do Word",
    "Procura o último e-mail da Ana no Outlook",
    "Vai para o slide catorze do PowerPoint",
    "Aumenta o volume para setenta e cinco por cento",
    "Rola a página para baixo",
    "Responde que a reunião ficou para terça-feira",
    "Apaga a linha vinte e três da planilha",
    "Não salva o documento",
]

private let numerais: [String: Int] = [
    "zero": 0, "um": 1, "uma": 1, "dois": 2, "duas": 2, "três": 3, "quatro": 4, "cinco": 5, "seis": 6,
    "sete": 7, "oito": 8, "nove": 9, "dez": 10, "onze": 11, "doze": 12, "treze": 13, "catorze": 14,
    "quatorze": 14, "quinze": 15, "dezesseis": 16, "dezessete": 17, "dezoito": 18, "dezenove": 19,
    "vinte": 20, "trinta": 30, "quarenta": 40, "cinquenta": 50, "sessenta": 60, "setenta": 70,
    "oitenta": 80, "noventa": 90, "cem": 100,
]
/// Palavras do roteiro que o reconhecedor pode escrever separadas.
private let compostas = ["e mail": "email", "power point": "powerpoint"]

/// Palavras em minúscula, sem pontuação e com os numerais de 0 a 100 em algarismo.
public func palavras(de texto: String) -> [String] {
    let separadas = texto.lowercased().replacing("%", with: " por cento ")
        .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    var saida: [String] = []
    var resto = separadas[...]
    while let palavra = resto.popFirst() {
        if let seguinte = resto.first, let composta = compostas["\(palavra) \(seguinte)"] {
            resto.removeFirst()
            saida.append(composta)
        } else if let dezena = numerais[palavra], (20...90).contains(dezena), resto.first == "e",
            let unidade = resto.dropFirst().first.flatMap({ numerais[$0] }), (1...9).contains(unidade)
        {
            resto.removeFirst(2)
            saida.append(String(dezena + unidade))
        } else {
            saida.append((numerais[palavra] ?? Int(palavra)).map(String.init) ?? palavra)
        }
    }
    return saida
}

private let semSentido: Set = [
    "a", "o", "as", "os", "à", "às", "ao", "aos", "e", "de", "da", "do", "das", "dos", "no", "na", "em",
]
private let mesmaOrdem = [
    "abra": "abre", "cole": "cola", "feche": "fecha", "procure": "procura", "vá": "vai", "pra": "para", "pro": "para",
    "aumente": "aumenta", "role": "rola", "responda": "responde", "apague": "apaga", "salve": "salva",
]

/// Erro por palavra entre a frase do roteiro e o que o reconhecedor escreveu.
public struct Comparacao: Sendable {
    public let palavras: Int
    public let erros: Int
    /// Palavras do roteiro trocadas ou omitidas. O que foi dito a mais só entra na contagem.
    public let palavrasErradas: [String]
    /// O erro trocou, tirou ou acrescentou uma palavra que não é artigo nem preposição curta.
    public let mudaOComando: Bool
    public var erroPorPalavra: Double { Double(erros) / Double(palavras) }

    public init(roteiro: String, ouvido: String) {
        let esperadas = MedicaoDeVoz.palavras(de: roteiro)
        let ouvidas = MedicaoDeVoz.palavras(de: ouvido)
        // Distância de edição, linha a linha, levando junto as palavras erradas.
        var linha = (0...ouvidas.count).map { (erros: $0, erradas: [String]()) }
        for esperada in esperadas {
            func errar(_ celula: (erros: Int, erradas: [String])) -> (erros: Int, erradas: [String]) {
                (celula.erros + 1, celula.erradas + [esperada])
            }
            var nova = [errar(linha[0])]
            for (coluna, ouvida) in ouvidas.enumerated() {
                let par = ouvida == esperada ? linha[coluna] : errar(linha[coluna])
                let sobra = (erros: nova[coluna].erros + 1, erradas: nova[coluna].erradas)
                nova.append([par, errar(linha[coluna + 1]), sobra].min { $0.erros < $1.erros }!)
            }
            linha = nova
        }
        palavras = esperadas.count
        (erros, palavrasErradas) = linha.last!
        func ordem(_ palavras: [String]) -> [String] {
            palavras.filter { !semSentido.contains($0) }.map { mesmaOrdem[$0] ?? $0 }
        }
        mudaOComando = ordem(esperadas) != ordem(ouvidas)
    }
}
