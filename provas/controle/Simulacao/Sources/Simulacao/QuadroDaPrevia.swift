import Foundation
import M3ganNucleo

/// O que a prévia do envio mostra, já em texto. Só sai do que a ponte devolveu: o original do que foi
/// escondido não passa por aqui.
public struct QuadroDaPrevia: Equatable, Sendable {
    /// Um pedaço de texto. O escondido aparece como "oculto" e o número dele.
    public enum Trecho: Equatable, Sendable {
        case texto(String)
        case oculto(String)
    }

    public struct Item: Equatable, Sendable {
        public let numero: Int
        public let papel, conteudo: [Trecho]
        /// Num campo ou lista, o rótulo. Nos outros, a linha em que o item está.
        public let detalhe: [Trecho]?
        public let temRotulo, novo, oculto, papelOculto: Bool
        let tipo, busca: String
    }

    public enum Filtro: Hashable, Sendable {
        case todos, novos, ocultos
        case tipo(String)
    }

    public struct Opcao: Equatable, Sendable {
        public let filtro: Filtro
        public let texto: String
    }

    public let titulo, explicacao: String
    /// O que o sim vale, e o que acontece por isso.
    public let cobertura, semPausa: String
    public let app, identidade: String
    public let pedido, janela, texto: [Trecho]
    /// Por que o texto da janela não vai.
    public let aviso: String?
    public let itens: [Item]
    /// Como "15 itens" e "55 palavras de texto".
    public let quantosItens, quantasPalavras: String
    /// Como "5 botões, 4 linhas".
    public let tipos: String
    /// `nil` se nada foi escondido.
    public let escondidos: String?
    /// Vão junto com a janela, porque a tarefa começou em outro app.
    public let feitos: [String]
    /// O que mudou desde a prévia que a pessoa aceitou.
    public private(set) var mudancas: [Quadro.Dado]
    public let filtros: [Opcao]
    /// O comprimento de cada linha do texto, em letras, para desenhar o tamanho dele. As compridas se
    /// partem em 80, e as curtas ainda aparecem.
    public let linhasDoTexto: [Int]
    /// Falso se todo o texto ficou escondido, ou se não havia nenhum.
    public let temTexto: Bool

    public static let rodape =
        "Nada desta prévia é gravado no Mac. A imagem da tela não sai daqui, e campo de senha não é lido. O envio usa o crédito da sua conta do Claude."
    public static let tituloDosFeitos = "Vão também os passos já feitos nesta tarefa e o que apareceu depois de cada um"
    public static let semItem = "Nenhum item com esse texto."
    public static let teclas = "Esc cancela. Return não envia. Espaço no botão envia."
}

extension QuadroDaPrevia {
    public init(_ previa: PreviaDoEnvio) {
        let (dela, antes) = (previa.conteudo, previa.anterior)
        feitos = previa.feitos
        (app, identidade) = (previa.app.nome, previa.app.identidade ?? "")
        (pedido, janela, texto) = (Self.trechos(dela.pedido), Self.trechos(dela.janela), Self.trechos(dela.texto))
        aviso = dela.aviso?.replacingOccurrences(of: "então não li o texto dela", with: "então o texto dela não vai")
        cobertura = "O sim vale para todas as janelas do \(app), até você fechar a simulação."
        semPausa = "As próximas vão ao Claude sem esta pausa."

        var sobram = Dictionary(grouping: antes?.elementos ?? [], by: Self.chave)
        itens = dela.elementos.map { um in
            let havia = sobram[Self.chave(um)]?.popLast() != nil
            return Item(um, novo: antes != nil && !havia)
        }
        // Do mais comum ao menos, e no empate o que aparece antes.
        let primeiros = Dictionary(itens.map { ($0.tipo, $0.numero) }, uniquingKeysWith: min)
        let porTipo = Dictionary(grouping: itens, by: \.tipo).mapValues(\.count)
            .sorted { ($1.value, primeiros[$0.key]!) < ($0.value, primeiros[$1.key]!) }
        tipos = porTipo.map { Self.contar($1, tipo: $0) }.joined(separator: ", ")
        quantosItens = itens.count == 1 ? "1 item" : "\(comMilhar(itens.count)) itens"

        let (novos, ocultos) = (itens.filter(\.novo).count, itens.filter(\.oculto).count)
        var opcoes = [Opcao(filtro: .todos, texto: "Todos \(itens.count)")]
        if novos > 0 { opcoes.append(Opcao(filtro: .novos, texto: "Novos \(novos)")) }
        if ocultos > 0 { opcoes.append(Opcao(filtro: .ocultos, texto: "Com trecho oculto \(ocultos)")) }
        filtros = opcoes + porTipo.filter { $0.key != Self.semTipo }.map { tipo, quantos in
            let nome = Self.plural(tipo)
            return Opcao(filtro: .tipo(tipo), texto: "\(nome.prefix(1).uppercased())\(nome.dropFirst()) \(quantos)")
        }

        let palavras = texto.reduce(0) { soma, um in
            guard case .texto(let solto) = um else { return soma }
            // Um caractere invisível sozinho não é uma palavra.
            return soma + solto.split(whereSeparator: \.isWhitespace).filter { palavra in
                palavra.unicodeScalars.contains { !$0.properties.isDefaultIgnorableCodePoint }
            }.count
        }
        temTexto = palavras > 0
        linhasDoTexto = dela.texto.split(separator: "\n", omittingEmptySubsequences: false).flatMap { linha in
            stride(from: 0, to: max(linha.count, 1), by: 80).map { min(80, max(8, linha.count - $0)) }
        }
        quantasPalavras =
            palavras == 1 ? "1 palavra de texto" : "\(comMilhar(palavras)) palavras \(temTexto ? "de" : "do") texto"

        let marcas = Set(([dela.pedido, dela.janela, dela.texto] + dela.elementos.flatMap { [$0.papel, $0.nome, $0.detalhe ?? ""] })
            .flatMap(Self.trechos).compactMap { if case .oculto(let numero) = $0 { numero } else { nil } }).count
        let quantos = marcas == 1 ? "Escondi 1 trecho." : "Escondi \(marcas) trechos."
        let porque =
            switch (aviso, marcas) {
            case (.some, _): "No lugar de cada um vai só a marca oculto."
            case (nil, 1): "Parece um segredo ou repete o que está num campo de senha, código, chave ou cartão. No lugar vai só a marca oculto."
            case (nil, _):
                "Parecem segredos ou repetem o que está num campo de senha, código, chave ou cartão. No lugar vai só a marca oculto."
            }
        escondidos = marcas == 0 ? nil : "\(quantos) \(porque) Posso deixar passar algum. Se vir um segredo aqui, não envie."

        guard let antes else {
            titulo = "Posso enviar esta janela ao Claude?"
            explicacao =
                aviso != nil && !temTexto
                ? "Vão para o Claude, da Anthropic, o pedido, o app e os nomes que aparecem nesta prévia."
                : "Tudo o que vai desta janela para o Claude, da Anthropic, está nesta prévia."
            mudancas = []
            return
        }
        titulo = "A janela mudou. Posso enviar a nova?"
        explicacao =
            "Li a janela de novo antes de enviar, e ela estava diferente. A prévia agora é da nova, e a anterior foi descartada."
        let entraram = zip(itens, dela.elementos).filter(\.0.novo).map(\.1).map(Self.citar)
        let sairam = sobram.values.joined().sorted { $0.numero < $1.numero }.map(Self.citar)
        mudancas = [
            Quadro.Dado(
                nome: "Título",
                valor: antes.janela == dela.janela
                    ? "igual ao de antes" : "antes, “\(Self.legivel(antes.janela))”. Agora, “\(Self.legivel(dela.janela))”."),
            Quadro.Dado(nome: "Entrou", valor: Self.resumir(entraram)), Quadro.Dado(nome: "Saiu", valor: Self.resumir(sairam)),
            Quadro.Dado(nome: "Texto", valor: antes.texto == dela.texto ? "igual ao de antes" : "diferente do de antes"),
        ]
        // Sem isto, a janela teria mudado e tudo diria que está igual.
        if entraram.isEmpty, sairam.isEmpty, antes.elementos.map(Self.chave) != dela.elementos.map(Self.chave) {
            mudancas.append(Quadro.Dado(nome: "Ordem", valor: "os itens mudaram de lugar"))
        }
        if antes.aviso != dela.aviso { mudancas.append(Quadro.Dado(nome: "Aviso", valor: "diferente do de antes")) }
    }

    /// Os itens que o filtro e a busca deixam na lista.
    public func itens(_ filtro: Filtro, com busca: String) -> [Item] {
        let busca = busca.trimmingCharacters(in: .whitespaces).lowercased()
        return itens.filter { um in
            let passa =
                switch filtro {
                case .todos: true
                case .novos: um.novo
                case .ocultos: um.oculto
                case .tipo(let tipo): um.tipo == tipo
                }
            return passa && (busca.isEmpty || um.busca.contains(busca))
        }
    }
}

extension QuadroDaPrevia {
    fileprivate static let semTipo = "de tipo oculto"
    private static let plurais = [
        "botão": "botões", "opção": "opções", "item de menu": "itens de menu", "caixa de seleção": "caixas de seleção",
        "controle deslizante": "controles deslizantes", semTipo: semTipo,
    ]

    private static func plural(_ tipo: String) -> String { plurais[tipo] ?? tipo + "s" }
    private static func contar(_ quantos: Int, tipo: String) -> String { "\(quantos) \(quantos == 1 ? tipo : plural(tipo))" }

    /// A ponte escreve "[oculto3]" no lugar de um trecho.
    static func trechos(_ texto: String) -> [Trecho] {
        guard texto.contains("[oculto") else { return texto.isEmpty ? [] : [.texto(texto)] }
        var (trechos, resto) = ([Trecho](), texto[...])
        // Letra a letra: um caractere invisível colado à marca não pode fazê-la passar por texto.
        for marca in texto.matches(of: /\[oculto(\d+)\]/.matchingSemantics(.unicodeScalar)) {
            let antes = resto[..<marca.range.lowerBound]
            if !antes.isEmpty { trechos.append(.texto(String(antes))) }
            trechos.append(.oculto(String(marca.1)))
            resto = texto[marca.range.upperBound...]
        }
        return resto.isEmpty ? trechos : trechos + [.texto(String(resto))]
    }

    fileprivate static func legivel(_ texto: String) -> String {
        trechos(texto).map { um in
            switch um {
            case .texto(let solto): solto
            case .oculto(let numero): "oculto \(numero)"
            }
        }.joined()
    }

    /// O número de um item muda quando outro entra antes dele.
    private static func chave(_ um: Elemento) -> [String] { [um.papel, um.nome, um.detalhe ?? ""] }

    private static func citar(_ um: Elemento) -> String {
        let nomes = [um.nome, um.detalhe ?? ""].filter { !$0.isEmpty }.map(legivel).joined(separator: ", ")
        return nomes.isEmpty ? legivel(um.papel) : "\(legivel(um.papel)) “\(nomes)”"
    }

    private static func resumir(_ nomes: [String]) -> String {
        guard !nomes.isEmpty else { return "nenhum item" }
        let resto = nomes.count - 5
        return nomes.prefix(5).joined(separator: ", ") + (resto > 0 ? " e mais \(resto)" : "")
    }
}

extension QuadroDaPrevia.Item {
    fileprivate init(_ um: Elemento, novo: Bool) {
        numero = Int(um.numero)
        temRotulo = ["campo", "lista"].contains(um.papel)
        papel = QuadroDaPrevia.trechos(um.papel)
        conteudo = um.nome.isEmpty ? [.texto("sem conteúdo")] : QuadroDaPrevia.trechos(um.nome)
        let detalhe = um.detalhe ?? ""
        self.detalhe = detalhe.isEmpty ? (temRotulo ? [.texto("sem rótulo")] : nil) : QuadroDaPrevia.trechos(detalhe)
        self.novo = novo
        let todos = [um.papel, um.nome, detalhe].map(QuadroDaPrevia.trechos)
        let temOculto = { (trechos: [QuadroDaPrevia.Trecho]) in trechos.contains { if case .oculto = $0 { true } else { false } } }
        oculto = todos.contains(where: temOculto)
        papelOculto = temOculto(papel)
        tipo = papelOculto ? QuadroDaPrevia.semTipo : um.papel
        busca = [um.papel, um.nome, detalhe].map(QuadroDaPrevia.legivel).joined(separator: " ").lowercased()
    }
}
