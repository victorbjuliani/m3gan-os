import Leitura

/// Um pedaço da janela, como a API de Acessibilidade o descreve. Quem implementa só busca cada
/// valor quando ele é pedido.
public protocol No {
    var papel: String { get }
    var subpapel: String { get }
    var titulo: String { get }
    var descricao: String { get }
    /// O texto que mostra o que pôr num campo vazio.
    var dica: String { get }
    /// O que está escrito. Nunca é pedido a um campo de senha.
    var conteudo: String { get }
    /// O texto que o app diz ser o rótulo deste item.
    var rotulo: String { get }
    var lugar: Retangulo? { get }
    var filhos: [Self] { get }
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
        var (pilha, achados, vistos) = ([janela], [Achado](), 0)
        var parada: Parada?
        while let no = pilha.popLast() {
            try Task.checkCancellation()
            if vistos == teto.nos { parada = .nos }
            if achados.count == teto.itens { parada = .itens }
            if ContinuousClock.now >= fim { parada = .tempo }
            if parada != nil { break }
            vistos += 1
            let papel = no.papel
            // Nada é lido de um campo de senha nem do que está dentro dele.
            if papel == "AXSecureTextField" || no.subpapel == "AXSecureTextField" {
                achados.append(Achado(tipo: .senha, nome: "", lugar: no.lugar))
                continue
            }
            if let achado = achado(no, papel) { achados.append(achado) }
            // O texto de um botão se repete dentro dele.
            if papeis[papel] == nil && !comTexto.contains(papel) { pilha += no.filhos.reversed() }
        }
        return Percurso(itens: rotular(emOrdem(achados)).map(\.item), parada: parada)
    }

    private static func achado<N: No>(_ no: N, _ papel: String) -> Achado? {
        guard let lugar = no.lugar, lugar.largura > 1, lugar.altura > 1 else { return nil }
        if comTexto.contains(papel) {
            let texto = [no.conteudo, no.titulo, no.descricao].first { !$0.isEmpty }
            return texto.map { Achado(tipo: .texto, nome: $0, lugar: lugar) }
        }
        guard let nosso = papeis[papel] else { return nil }
        let rotulos = [no.rotulo, no.titulo, no.descricao, no.dica]
        let rotulo = rotulos.first { !$0.isEmpty } ?? ""
        let achado = Achado(tipo: .controle(papel: nosso), nome: rotulo, lugar: lugar)
        guard achado.temValor else { return achado }
        return Achado(tipo: achado.tipo, nome: no.conteudo, rotulo: rotulo, lugar: lugar)
    }
}
