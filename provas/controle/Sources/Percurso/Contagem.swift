import Leitura

/// O que se guarda de uma leitura: só números. Não há campo para texto, título nem nome do app.
public struct Contagem: Codable, Equatable, Sendable {
    /// Pelos nomes de papel da nossa lista, mais "texto" e "senha".
    public private(set) var itensPorPapel: [String: Int] = [:]
    public private(set) var camposSemRotulo = 0
    public private(set) var itensForaDosMonitores = 0
    /// Sem nada escrito nem rótulo. Campo de senha não entra.
    public private(set) var itensSemNome = 0
    /// Os que dividem o papel e o nome com outro da mesma janela, e que só a posição separa.
    public private(set) var itensDeNomeRepetido = 0
    /// Os controles que ficariam fora de uma lista cortada em `corte`.
    public private(set) var controlesAlemDoCorte = 0
    /// O que o app não respondeu a tempo. Com muitos, a contagem está incompleta.
    public let semResposta: Int
    /// `false` se a janela ainda mudava quando foi contada.
    public let parouDeMudar: Bool
    public let ajuste: Ajuste
    public let monitores: Int
    public let parada: Percurso.Parada?
    /// De cada leitura seguida da mesma janela.
    public let segundos: [Double]
    public let picoDeMemoriaMB: Int

    static let corte = 150

    public init(
        _ lido: Percurso, monitores: [Monitor], segundos: [Double], picoDeMemoriaMB: Int, parouDeMudar: Bool,
        ajuste: Ajuste
    ) {
        (self.monitores, parada, semResposta) = (monitores.count, lido.parada, lido.semResposta)
        (self.segundos, self.picoDeMemoriaMB, self.parouDeMudar) = (segundos, picoDeMemoriaMB, parouDeMudar)
        self.ajuste = ajuste
        var iguais: [ItemLido: Int] = [:]
        for item in lido.itens {
            let papel =
                switch item.tipo {
                case .senha: "senha"
                case .texto: "texto"
                case .controle(let papel): Percurso.nomes.contains(papel) ? papel : "outro"
                }
            itensPorPapel[papel, default: 0] += 1
            if papel == "campo" && item.detalhe == nil { camposSemRotulo += 1 }
            if Posicao(de: item.lugar, em: monitores) == nil { itensForaDosMonitores += 1 }
            guard case .controle(let papel) = item.tipo else { continue }
            if item.nome.isEmpty && item.detalhe == nil { itensSemNome += 1 }
            iguais[.controle(papel, item.nome), default: 0] += 1
        }
        itensDeNomeRepetido = iguais.values.filter { $0 > 1 }.reduce(0, +)
        controlesAlemDoCorte = max(0, iguais.values.reduce(0, +) - Self.corte)
    }
}
