import Testing

@testable import MedicaoDeVoz

@Suite("Erro por palavra")
struct ComparacaoTests {
    @Test("Maiúscula, pontuação e numeral por extenso não contam como erro", arguments: [
        ("Abre o Excel", "abre o EXCEL"),
        ("Abre o Excel", "Abre, o Excel."),
        ("terça-feira", "terça feira"),
        ("linha vinte e três", "linha 23"),
        ("linha vinte", "linha 20"),
        ("slide catorze", "slide 14"),
        ("slide quatorze", "slide catorze"),
        ("linha sete", "linha 07"),
        ("cem linhas", "100 linhas"),
        ("setenta e cinco por cento", "75%"),
        ("e-mail no PowerPoint", "email no Power Point"),
    ])
    func semErro(roteiro: String, ouvido: String) {
        #expect(Comparacao(roteiro: roteiro, ouvido: ouvido).erros == 0)
    }

    @Test("Numerais vizinhos que não formam um número só continuam separados", arguments: [
        ("dois e três", ["2", "e", "3"]),
        ("vinte e trinta", ["20", "e", "30"]),
        ("vinte e zero", ["20", "e", "0"]),
        ("vinte e dez", ["20", "e", "10"]),
        ("vinte e", ["20", "e"]),
        ("cem e um", ["100", "e", "1"]),
        ("vinte cinco", ["20", "5"]),
        ("vinte ou cinco", ["20", "ou", "5"]),
    ])
    func numeraisSeparados(texto: String, esperado: [String]) {
        #expect(palavras(de: texto) == esperado)
    }

    @Test("Todo numeral de 0 a 100 vira algarismo")
    func numerais() {
        let unidades = [
            "zero", "um", "dois", "três", "quatro", "cinco", "seis", "sete", "oito", "nove", "dez", "onze",
            "doze", "treze", "catorze", "quinze", "dezesseis", "dezessete", "dezoito", "dezenove",
        ]
        let dezenas = ["vinte", "trinta", "quarenta", "cinquenta", "sessenta", "setenta", "oitenta", "noventa"]
        for (valor, nome) in unidades.enumerated() { #expect(palavras(de: nome) == ["\(valor)"]) }
        for (posicao, dezena) in dezenas.enumerated() {
            let valor = (posicao + 2) * 10
            #expect(palavras(de: dezena) == ["\(valor)"])
            for unidade in 1...9 {
                #expect(palavras(de: "\(dezena) e \(unidades[unidade])") == ["\(valor + unidade)"])
            }
        }
        #expect(palavras(de: "cem") == ["100"])
        #expect(palavras(de: "uma duas") == ["1", "2"])
    }

    @Test("Troca, falta e sobra contam um erro cada", arguments: [
        ("fecha a janela", "fecha a panela", 1, ["janela"]),
        ("fecha a janela", "fecha janela", 1, ["a"]),
        ("fecha a janela", "fecha a janela agora", 1, []),
        ("fecha a janela", "abre a porta já", 3, ["fecha", "janela"]),
        ("fecha a janela", "", 3, ["fecha", "a", "janela"]),
        ("linha vinte e três", "linha 33", 1, ["23"]),
    ])
    func contagem(roteiro: String, ouvido: String, erros: Int, erradas: [String]) {
        let comparacao = Comparacao(roteiro: roteiro, ouvido: ouvido)
        #expect(comparacao.erros == erros)
        #expect(comparacao.palavrasErradas == erradas)
    }

    @Test("A taxa divide pelas palavras do roteiro")
    func taxa() {
        let comparacao = Comparacao(roteiro: "fecha a janela do Word", ouvido: "fecha a panela do Word")
        #expect(comparacao.palavras == 5)
        #expect(comparacao.erroPorPalavra == 0.2)
    }

    @Test("Só muda o comando o erro que troca, tira ou põe palavra de sentido", arguments: [
        ("Abre o Excel", "abre Excel", false),
        ("Abre o Excel", "abra o Excel", false),
        ("Rola a página para baixo", "rola a página pra baixo", false),
        ("Vai para o slide catorze", "vai pro slide 14", false),
        ("Abre o Excel", "fecha o Excel", true),
        ("Abre o Excel", "não abre o Excel", true),
        ("Abre o Excel", "abre", true),
        ("Apaga a linha vinte e três", "apaga a linha 33", true),
        ("Copia a tabela e cola", "cola a tabela e copia", true),
    ])
    func mudaOComando(roteiro: String, ouvido: String, muda: Bool) {
        #expect(Comparacao(roteiro: roteiro, ouvido: ouvido).mudaOComando == muda)
    }

    @Test("Outra forma do mesmo verbo não muda o comando, e outro verbo muda", arguments: [
        ("abre", "abra"), ("cola", "cole"), ("fecha", "feche"), ("procura", "procure"), ("vai", "vá"),
        ("aumenta", "aumente"), ("rola", "role"), ("responde", "responda"), ("apaga", "apague"),
        ("salva", "salve"),
    ])
    func mesmoVerbo(roteiro: String, ouvido: String) {
        #expect(!Comparacao(roteiro: roteiro, ouvido: ouvido).mudaOComando)
        #expect(Comparacao(roteiro: roteiro, ouvido: "copia").mudaOComando)
    }

    @Test("O roteiro tem dez frases diferentes")
    func roteiroCompleto() {
        #expect(roteiro.count == 10)
        #expect(Set(roteiro).count == 10)
    }
}
