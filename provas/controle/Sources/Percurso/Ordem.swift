import Leitura

/// Um item antes de ganhar o rótulo que está ao lado dele.
struct Achado {
    var tipo: ItemLido.Tipo
    var nome: String
    var rotulo = ""
    var lugar: Retangulo?

    var item: ItemLido {
        switch tipo {
        case .senha: .senha(lugar: lugar)
        case .texto: .texto(nome, lugar: lugar)
        case .controle(let papel):
            .controle(papel, nome, detalhe: rotulo.isEmpty ? nil : rotulo, lugar: lugar)
        }
    }

    /// Lista também guarda um valor, e o rótulo dela fica do lado de fora.
    var temValor: Bool { tipo == .controle(papel: "campo") || tipo == .controle(papel: "lista") }
}

/// Linha por linha, de cima para baixo, e da esquerda para a direita em cada uma. Um item é da
/// linha se o meio dele está na altura do primeiro. Sem lugar, vai para o fim.
func emOrdem(_ achados: [Achado]) -> [Achado] {
    let (comLugar, semLugar) = (achados.filter { $0.lugar != nil }, achados.filter { $0.lugar == nil })
    var linhas: [[Achado]] = []
    for achado in comLugar.sorted(by: { $0.lugar!.y < $1.lugar!.y }) {
        if let primeiro = linhas.last?[0].lugar, achado.lugar!.meioY < primeiro.y + primeiro.altura {
            linhas[linhas.count - 1].append(achado)
        } else {
            linhas.append([achado])
        }
    }
    return linhas.flatMap { $0.sorted { $0.lugar!.x < $1.lugar!.x } } + semLugar
}

/// Dá a cada campo sem rótulo o vizinho mais perto à esquerda, se for um texto, ou então o de
/// cima. Com outro campo no meio, o texto é o rótulo dele, e não deste.
func rotular(_ achados: [Achado]) -> [Achado] {
    achados.map { achado in
        guard achado.temValor, achado.rotulo.isEmpty, let campo = achado.lugar else { return achado }
        /// `espaco` diz a distância até o campo, ou `nil` se não está desse lado.
        func rotulo(ate limite: Double, _ espaco: (Retangulo) -> Double?) -> String? {
            let vizinhos = achados.compactMap { outro in
                outro.lugar.flatMap(espaco).flatMap { $0 >= -1 ? ($0, outro) : nil }
            }
            guard let (distancia, vizinho) = vizinhos.min(by: { $0.0 < $1.0 }) else { return nil }
            return vizinho.tipo == .texto && distancia <= limite ? vizinho.nome : nil
        }
        let aEsquerda = rotulo(ate: 240) { lugar in
            let naLinha = lugar.meioY >= campo.y && lugar.meioY < campo.y + campo.altura
            return naLinha ? campo.x - (lugar.x + lugar.largura) : nil
        }
        let acima = rotulo(ate: 40) { lugar in
            let naColuna = lugar.x < campo.x + campo.largura && campo.x < lugar.x + lugar.largura
            return naColuna ? campo.y - (lugar.y + lugar.altura) : nil
        }
        var rotulado = achado
        rotulado.rotulo = aEsquerda ?? acima ?? ""
        return rotulado
    }
}

extension Retangulo {
    var meioY: Double { y + altura / 2 }
}
