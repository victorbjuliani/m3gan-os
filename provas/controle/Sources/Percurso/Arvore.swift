import Leitura

/// O app não disse se tem o valor. É diferente de não ter: pode ser um campo de senha.
public struct SemResposta: Error {
    public init() {}
}

private struct SemTempo: Error {}

/// Um pedaço da janela, como a API de Acessibilidade o descreve. Quem implementa só busca cada
/// valor quando ele é pedido, vazio se o app não o tem, e lança `SemResposta` se o app não disse.
public protocol No {
    var papel: String { get throws }
    var subpapel: String { get throws }
    var titulo: String { get throws }
    var descricao: String { get throws }
    /// O texto que mostra o que pôr num campo vazio.
    var dica: String { get throws }
    /// O que está escrito. Nunca é pedido a um campo de senha.
    var conteudo: String { get throws }
    /// O texto que o app diz ser o rótulo deste item.
    var rotulo: String { get throws }
    var lugar: Retangulo? { get throws }
    var filhos: [Self] { get throws }
}

/// Quanto uma leitura pode custar. Um app travado não pode prender a nossa.
public struct Teto: Sendable {
    public var itens: Int
    public var nos: Int
    public var tempo: Duration

    public init(itens: Int = 1000, nos: Int = 6000, tempo: Duration = .seconds(3)) {
        (self.itens, self.nos, self.tempo) = (itens, nos, tempo)
    }
}

public struct Percurso: Sendable {
    public enum Parada: String, Codable, Sendable { case itens, nos, tempo }

    /// Em ordem de leitura da tela.
    public let itens: [ItemLido]
    /// `nil` se a janela foi lida até o fim.
    public let parada: Parada?
    /// Os pedaços que o app não deixou ler a tempo. Eles e o que está dentro ficam de fora.
    public var semResposta = 0
    public var incompleto: Bool { parada != nil || semResposta > 0 }

    /// O nome de cada papel é nosso, de uma lista fechada: o texto do app não chega ao papel.
    static let papeis = [
        "AXButton": "botão", "AXMenuButton": "botão", "AXDisclosureTriangle": "botão",
        "AXMenuItem": "item de menu", "AXMenuBarItem": "item de menu", "AXLink": "link",
        "AXTextField": "campo", "AXSearchField": "campo", "AXComboBox": "campo", "AXTextArea": "campo",
        "AXCheckBox": "caixa de seleção", "AXSwitch": "caixa de seleção", "AXRadioButton": "opção",
        "AXPopUpButton": "lista", "AXTab": "aba", "AXSlider": "controle deslizante",
    ]
    static let nomes = Set(papeis.values)
    private static let comTexto: Set = ["AXStaticText", "AXHeading"]
}

extension Percurso {
    /// Lê a árvore de cima para baixo. Lança `CancellationError` se a `Task` for cancelada.
    public static func ler<N: No>(_ janela: N, teto: Teto = Teto()) throws -> Percurso {
        let fim = ContinuousClock.now + teto.tempo
        /// Confere entre uma pergunta e outra. Um app travado só prende a que está em andamento.
        func pedir<T>(_ valor: @autoclosure () throws -> T) throws -> T {
            try Task.checkCancellation()
            guard ContinuousClock.now < fim else { throw SemTempo() }
            return try valor()
        }
        var (pilha, achados, vistos, semResposta) = ([janela], [Achado](), 0, 0)
        var parada: Parada?
        while parada == nil, let no = pilha.popLast() {
            if vistos == teto.nos { parada = .nos }
            if achados.count == teto.itens { parada = .itens }
            if parada != nil { break }
            vistos += 1
            do {
                let papel = try pedir(no.papel)
                // Nada é lido de um campo de senha nem do que está dentro dele.
                let protegido = "AXSecureTextField"
                if try papel == protegido || pedir(no.subpapel) == protegido {
                    // Sem o lugar, ele ainda conta: é ele que diz que a janela tem uma senha.
                    achados.append(Achado(tipo: .senha, nome: "", lugar: try? pedir(no.lugar)))
                    continue
                }
                // A tabela da web dá cada célula pela linha e de novo pela coluna.
                if papel == "AXColumn" { continue }
                // O texto de um botão se repete dentro dele. O de um título, nos filhos.
                let filhos = papeis[papel] == nil && papel != "AXStaticText" ? try pedir(no.filhos) : []
                if papeis[papel] != nil || papel == "AXStaticText" || papel == "AXHeading" && filhos.isEmpty {
                    let lugar = try pedir(no.lugar)
                    let temTamanho = lugar.map { $0.largura > 1 && $0.altura > 1 } ?? false
                    if comTexto.contains(papel), temTamanho {
                        let textos = [try pedir(no.conteudo), try pedir(no.titulo), try pedir(no.descricao)]
                        let texto = textos.first { !$0.isEmpty }
                        achados += texto.map { [Achado(tipo: .texto, nome: $0, lugar: lugar)] } ?? []
                    } else if let nosso = papeis[papel], temTamanho {
                        let nomes = [try pedir(no.rotulo), try pedir(no.titulo), try pedir(no.descricao)]
                        let rotulo = try nomes.first { !$0.isEmpty } ?? pedir(no.dica)
                        var achado = Achado(tipo: .controle(papel: nosso), nome: rotulo, lugar: lugar)
                        if achado.temValor { (achado.nome, achado.rotulo) = (try pedir(no.conteudo), rotulo) }
                        achados.append(achado)
                    }
                }
                pilha += filhos.reversed()
            } catch is SemResposta { semResposta += 1 } catch is SemTempo { parada = .tempo }
        }
        return Percurso(itens: rotular(emOrdem(achados)).map(\.item), parada: parada, semResposta: semResposta)
    }

    /// Espera a janela parar de mudar: a mesma contagem duas vezes seguidas, depois do `minimo`. Sem
    /// resposta (`nil`), a espera continua. Devolve se ela parou antes do `limite`. Um app feito com
    /// Chromium só começa a montar a árvore 2 segundos depois do primeiro pedido.
    public static func esperarParar(
        minimo: Duration = .seconds(3), limite: Duration = .seconds(15), passo: Duration = .milliseconds(500),
        isolation: isolated (any Actor)? = #isolation, contar: () async throws -> Int?
    ) async throws -> Bool {
        let inicio = ContinuousClock.now
        var anterior: Int?
        while ContinuousClock.now - inicio < limite {
            let agora = try await contar()
            try Task.checkCancellation()
            if let agora, agora == anterior, ContinuousClock.now - inicio >= minimo { return true }
            anterior = agora
            try await Task.sleep(for: passo)
        }
        return false
    }
}
