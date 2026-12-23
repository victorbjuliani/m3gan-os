import ApplicationServices
import Leitura
import Percurso

/// Um elemento da API de Acessibilidade. Cada propriedade é uma pergunta ao outro app.
struct NoDoMac: No {
    let elemento: AXUIElement

    var papel: String { get throws { try texto(kAXRoleAttribute) } }
    var subpapel: String { get throws { try texto(kAXSubroleAttribute) } }
    var titulo: String { get throws { try texto(kAXTitleAttribute) } }
    var descricao: String { get throws { try texto(kAXDescriptionAttribute) } }
    var dica: String { get throws { try texto(kAXPlaceholderValueAttribute) } }
    var conteudo: String { get throws { try texto(kAXValueAttribute) } }

    var rotulo: String {
        get throws {
            guard let no = try no(kAXTitleUIElementAttribute), try no.papel == kAXStaticTextRole else { return "" }
            let conteudo = try no.conteudo
            return conteudo.isEmpty ? try no.titulo : conteudo
        }
    }

    var lugar: Retangulo? {
        get throws {
            var (ponto, tamanho) = (CGPoint.zero, CGSize.zero)
            guard let onde = try valor(kAXPositionAttribute), CFGetTypeID(onde) == AXValueGetTypeID(),
                let quanto = try valor(kAXSizeAttribute), CFGetTypeID(quanto) == AXValueGetTypeID(),
                AXValueGetValue(onde as! AXValue, .cgPoint, &ponto),
                AXValueGetValue(quanto as! AXValue, .cgSize, &tamanho)
            else { return nil }
            return Retangulo(x: ponto.x, y: ponto.y, largura: tamanho.width, altura: tamanho.height)
        }
    }

    var filhos: [NoDoMac] { get throws { try nos(kAXChildrenAttribute) } }

    func nos(_ nome: String) throws -> [NoDoMac] {
        (try valor(nome) as? [AXUIElement] ?? []).map(NoDoMac.init)
    }

    func no(_ nome: String) throws -> NoDoMac? {
        guard let valor = try valor(nome), CFGetTypeID(valor) == AXUIElementGetTypeID() else { return nil }
        return NoDoMac(elemento: valor as! AXUIElement)
    }

    /// O macOS espera alguns segundos por resposta, se ninguém disser outra coisa. No elemento do
    /// sistema, o prazo vale para todos os deste programa.
    static func prazoCurto() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25) }

    private func texto(_ nome: String) throws -> String { try valor(nome) as? String ?? "" }

    private func valor(_ nome: String) throws -> CFTypeRef? {
        var valor: CFTypeRef?
        switch AXUIElementCopyAttributeValue(elemento, nome as CFString, &valor) {
        case .success: return valor
        case .noValue, .attributeUnsupported: return nil
        default: throw SemResposta()
        }
    }
}
