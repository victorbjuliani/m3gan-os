import Foundation

/// Os avisos do que aconteceu. A janela trata de dado pessoal, e por isso todos são literais.
enum Textos {
    static let apagouUm = "Pedido apagado."
    static let naoApagouUm = "Não consegui apagar o pedido. Ele continua no arquivo. Tente de novo."
    static let jaNaoEstava = "Este pedido já não estava no registro."
    static let apagouTudo = "Registro apagado."
    static let naoApagouTudo = "Não consegui apagar o registro. Ele continua no arquivo. Tente de novo."
    static let naoExportou = "Não consegui salvar a cópia. O registro não mudou."
    static let pausaSoNaMemoria = "Não consegui gravar a pausa. Ela vale só até você fechar o app."
    static let voltou = "Voltei a guardar. O que você pediu durante a pausa ficou de fora."
    static let naoVoltou = "Não consegui voltar a guardar. O registro continua pausado."
    static let naoMudouOPrazo = "Não consegui mudar o prazo. O de antes continua valendo."
    static let naoGravouAResposta =
        "Não consegui gravar a sua resposta. Nada é guardado até dar certo. Tente de novo."

    static func copia(salvaEm arquivo: String) -> String {
        "Cópia salva como \(arquivo), na pasta que você escolheu."
    }
    // PENDENTE: o texto espera o ok do dono do repositório.
    static func ilegiveis(_ quantos: Int) -> String {
        quantos == 1
            ? "Não consegui ler 1 item do registro. Ele não aparece aqui nem na cópia exportada. “Apagar tudo” apaga esse item também."
            : "Não consegui ler \(quantos) itens do registro. Eles não aparecem aqui nem na cópia exportada. “Apagar tudo” apaga esses itens também."
    }
    static func mudou(oPrazoPara dias: Int) -> String { "Prazo mudado para \(prazo(dias))." }

    static func prazo(_ dias: Int) -> String {
        switch dias {
        case 180: "6 meses"
        case 365: "1 ano"
        default: conta(dias, "dia", "dias")
        }
    }

    static func conta(_ quantos: Int, _ um: String, _ varios: String) -> String {
        "\(quantos) \(quantos == 1 ? um : varios)"
    }
}
