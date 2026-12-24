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

    /// De um campo de senha, só vai que ele existe. Isso liga a regra da senha na ponte. O que
    /// faltou numa leitura incompleta pode ser um deles, e a palavra "senha" no texto também a liga.
    /// Com a regra ligada, o texto inteiro não sai do Mac.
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
                    Elemento(numero: numero, papel: papel, nome: item.nome, detalhe: item.detalhe))
                mostrados[numero] = ElementoMostrado(
                    papel: papel, nome: item.nome, detalhe: item.detalhe,
                    posicao: Posicao(de: item.lugar, em: lida.monitores))
            }
        }
        if lida.incompleta { textos.append("senha") }
        tela = Tela(
            app: lida.app.nome, identidade: lida.app.identidade, janela: lida.titulo,
            elementos: elementos, texto: textos.joined(separator: "\n"))
        self.mostrados = mostrados
    }

    func mostrar(_ elemento: Elemento?) -> ElementoMostrado? {
        elemento.flatMap { mostrados[$0.numero] }
    }
}
