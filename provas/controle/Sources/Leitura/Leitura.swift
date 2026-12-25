/// Um app do Mac, como a pessoa o vê e como o macOS o identifica.
public struct AppDoMac: Hashable, Sendable {
    public var nome: String
    /// Como `com.apple.iCal`. `nil` se não se sabe.
    public var identidade: String?

    public init(nome: String, identidade: String?) {
        self.nome = nome
        self.identidade = identidade
    }
}

/// Um item da janela.
public struct ItemLido: Hashable, Sendable {
    public enum Tipo: Hashable, Sendable {
        /// Algo em que se clica ou se escreve: "botão", "campo", "link".
        case controle(papel: String)
        case texto
        /// Um campo de senha, ou algo dentro de um.
        case senha
    }

    public let tipo: Tipo
    public let nome: String
    /// O que separa dois itens de mesmo nome. Num campo, o rótulo dele.
    public let detalhe: String?
    public let lugar: Retangulo?

    public static func controle(
        _ papel: String, _ nome: String, detalhe: String? = nil, lugar: Retangulo? = nil
    ) -> Self {
        Self(tipo: .controle(papel: papel), nome: nome, detalhe: detalhe, lugar: lugar)
    }

    public static func texto(_ texto: String, lugar: Retangulo? = nil) -> Self {
        Self(tipo: .texto, nome: texto, detalhe: nil, lugar: lugar)
    }

    /// Não há onde pôr o conteúdo do campo, e quem lê não precisa pedi-lo ao macOS.
    public static func senha(lugar: Retangulo? = nil) -> Self {
        Self(tipo: .senha, nome: "", detalhe: nil, lugar: lugar)
    }

    private init(tipo: Tipo, nome: String, detalhe: String?, lugar: Retangulo?) {
        (self.tipo, self.nome, self.detalhe, self.lugar) = (tipo, nome, detalhe, lugar)
    }
}

/// A janela da frente do app escolhido. Os itens vêm na ordem de leitura da tela, e não com os
/// botões antes dos textos.
public struct JanelaLida: Hashable, Sendable {
    public var app: AppDoMac
    public var titulo: String
    public var itens: [ItemLido]
    public var monitores: [Monitor]
    /// Se a leitura parou antes do fim ou se o app não disse o que é um pedaço dela. O que faltou
    /// pode ser um campo de senha.
    public var incompleta: Bool

    public init(app: AppDoMac, titulo: String, itens: [ItemLido], monitores: [Monitor], incompleta: Bool = false) {
        (self.app, self.titulo, self.itens, self.monitores) = (app, titulo, itens, monitores)
        self.incompleta = incompleta
    }
}

/// Quem lê o Mac. Nada aqui abre, clica ou muda um app.
public protocol LeitorDoMac: Sendable {
    /// A janela da frente deste app, e nunca a tela inteira.
    func janela(de app: AppDoMac) async throws -> JanelaLida
}
