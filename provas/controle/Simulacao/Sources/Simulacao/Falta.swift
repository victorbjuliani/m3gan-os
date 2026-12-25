import Foundation

/// O que falta para começar, com o que fazer.
public enum FaltaParaSimular: Error, Equatable, CustomStringConvertible {
    case permissao, esc, chave, teclado, encerrada

    public var titulo: String {
        switch self {
        case .permissao: "Preciso da permissão de Acessibilidade"
        case .esc: "O Esc duas vezes não está funcionando"
        case .chave: "Falta a chave do Claude"
        case .teclado: "Não reconheci o seu teclado"
        case .encerrada: "Esta simulação já acabou"
        }
    }

    public var textos: [String] {
        switch self {
        case .permissao:
            [
                "Sem ela, o macOS não me deixa ler a janela do outro app. Nada foi lido.",
                "Abra os Ajustes do Sistema, entre em Privacidade e Segurança e depois em Acessibilidade. Ligue o M3gan OS Simulação na lista.",
                "A permissão do macOS também permitiria clicar, mas este app não tem código para isso. Ele não pede microfone nem gravação de tela.",
            ]
        case .esc:
            [
                "O macOS não me deixou escutar a tecla Esc. Não começo sem esse jeito de parar.",
                "Feche este app. Abra de novo e tente começar outra vez.",
                "Ao fechar o app, a chave some da memória. Você vai colar de novo.",
            ]
        case .chave: ["Cole a chave da API do Claude para começar. Ela fica só na memória."]
        case .teclado: ["O macOS não descreveu o teclado em uso. Troque o teclado na barra de menus e tente de novo."]
        case .encerrada: ["Comece outra."]
        }
    }

    public var description: String { ([titulo + "."] + textos).joined(separator: " ") }
}

/// O que dizer à pessoa. Os erros do macOS vêm em inglês, e o único arquivo que a simulação usa é o
/// que anota o ajuste feito em outro app.
public func emTexto(_ erro: any Error) -> String {
    if erro is DecodingError {
        return """
            O arquivo em que anoto o que mudo em outros apps está estragado. Apague o ajustes.json da pasta \
            M3gan OS Simulação, que fica em Application Support, na sua Biblioteca. Depois, feche e abra os apps \
            que você usou aqui e tente de novo.
            """
    }
    guard !(erro as NSError).domain.hasPrefix("NS") else {
        return "Não consegui usar o arquivo em que anoto o que mudo em outros apps. Veja se o disco tem espaço e tente de novo."
    }
    return "\(erro)"
}
