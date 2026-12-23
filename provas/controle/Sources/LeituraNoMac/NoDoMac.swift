import ApplicationServices
import Leitura
import Percurso

/// Um elemento da API de Acessibilidade. Cada propriedade é uma pergunta ao outro app, e a que
/// falha volta vazia.
struct NoDoMac: No {
    let elemento: AXUIElement

    var papel: String { texto(kAXRoleAttribute) }
    var subpapel: String { texto(kAXSubroleAttribute) }
    var titulo: String { texto(kAXTitleAttribute) }
    var descricao: String { texto(kAXDescriptionAttribute) }
    var dica: String { texto(kAXPlaceholderValueAttribute) }
    var conteudo: String { texto(kAXValueAttribute) }

    var rotulo: String {
        guard let no = no(kAXTitleUIElementAttribute), no.papel == kAXStaticTextRole else { return "" }
        return no.conteudo.isEmpty ? no.titulo : no.conteudo
    }

    var lugar: Retangulo? {
        var (ponto, tamanho) = (CGPoint.zero, CGSize.zero)
        guard let onde = valor(kAXPositionAttribute), CFGetTypeID(onde) == AXValueGetTypeID(),
            let quanto = valor(kAXSizeAttribute), CFGetTypeID(quanto) == AXValueGetTypeID(),
            AXValueGetValue(onde as! AXValue, .cgPoint, &ponto), AXValueGetValue(quanto as! AXValue, .cgSize, &tamanho)
        else { return nil }
        return Retangulo(x: ponto.x, y: ponto.y, largura: tamanho.width, altura: tamanho.height)
    }

    var filhos: [NoDoMac] { nos(kAXChildrenAttribute) }

    func nos(_ nome: String) -> [NoDoMac] {
        (valor(nome) as? [AXUIElement] ?? []).map(NoDoMac.init)
    }

    func no(_ nome: String) -> NoDoMac? {
        guard let valor = valor(nome), CFGetTypeID(valor) == AXUIElementGetTypeID() else { return nil }
        return NoDoMac(elemento: valor as! AXUIElement)
    }

    private func texto(_ nome: String) -> String { valor(nome) as? String ?? "" }

    private func valor(_ nome: String) -> CFTypeRef? {
        var valor: CFTypeRef?
        return AXUIElementCopyAttributeValue(elemento, nome as CFString, &valor) == .success ? valor : nil
    }
}
