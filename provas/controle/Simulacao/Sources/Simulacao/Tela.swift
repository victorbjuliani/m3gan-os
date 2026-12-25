import Leitura
import M3ganNucleo

/// O elemento de verdade, para a pessoa conferir na tela. O nome não passa pela máscara e não
/// vai a lugar nenhum.
public struct ElementoMostrado: Hashable, Sendable {
    public let papel, nome: String
    public let detalhe: String?
    public let posicao: Posicao?
}

/// Uma leitura: o que vai para a ponte e o que fica para mostrar.
struct TelaMontada {
    let tela: Tela
    private let mostrados: [UInt32: ElementoMostrado]

    /// De um campo de senha, só vai que ele existe. Isso liga a regra da senha na ponte.
    init(_ lida: JanelaLida) {
        var (elementos, textos, mostrados) = ([Elemento](), [String](), [UInt32: ElementoMostrado]())
        for item in lida.itens {
            switch item.tipo {
            case .senha:
                let numero = UInt32(elementos.count + 1)
                elementos.append(Elemento(numero: numero, papel: "campo", nome: "", detalhe: "Campo de senha"))
                mostrados[numero] = ElementoMostrado(
                    papel: "campo", nome: "", detalhe: "Campo de senha",
                    posicao: Posicao(de: item.lugar, em: lida.monitores))
            case .texto: textos.append(item.nome)
            case .controle(let papel):
                let numero = UInt32(elementos.count + 1)
                elementos.append(
                    Elemento(numero: numero, papel: papel, nome: item.nome, detalhe: item.detalhe ?? lida.linha(de: item)))
                mostrados[numero] = ElementoMostrado(
                    papel: papel, nome: item.nome, detalhe: item.detalhe,
                    posicao: Posicao(de: item.lugar, em: lida.monitores))
            }
        }
        tela = Tela(
            app: lida.app.nome, identidade: lida.app.identidade, janela: lida.titulo,
            elementos: elementos, texto: textos.joined(separator: "\n"), incompleta: lida.incompleta)
        self.mostrados = mostrados
    }

    func mostrar(_ passo: PassoMostrado, motivos: [String]) -> ProximoPasso {
        ProximoPasso(
            intencao: passo.intencao, acao: passo.acao, alvo: passo.alvo.flatMap { mostrados[$0.numero] },
            motivos: motivos)
    }
}

extension JanelaLida {
    /// O texto na linha de um item que tem outro igual na janela. Sem ele, a ponte não vê a lista andar.
    fileprivate func linha(de item: ItemLido) -> String? {
        // O detalhe de um campo é o rótulo que o leitor achou. Ele vai ao modelo mesmo com a regra da
        // senha ligada, e não pode mudar quando se escreve.
        if [.controle(papel: "campo"), .controle(papel: "lista")].contains(item.tipo) { return nil }
        let iguais = itens.filter { $0.tipo == item.tipo && $0.nome == item.nome && $0.detalhe == nil }
        guard iguais.count > 1, let lugar = item.lugar else { return nil }
        let textos = itens.filter { outro in
            guard outro.tipo == .texto, let dele = outro.lugar else { return false }
            let meio = dele.y + dele.altura / 2
            return meio >= lugar.y && meio < lugar.y + lugar.altura
        }
        guard var linha = textos.first?.nome else { return nil }
        // Um item alto não repete a janela inteira. Cada texto entra inteiro, porque a máscara não
        // reconheceria um pedaço de um código.
        for outro in textos.dropFirst() where linha.count + outro.nome.count < 80 { linha += ", " + outro.nome }
        return linha
    }
}
