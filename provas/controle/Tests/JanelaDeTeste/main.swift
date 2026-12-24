import AppKit

// Uma janela inventada, para a leitura ter o que ler. Diz "pronta" quando aparece, e anota cada
// vez que alguém muda o ajuste de acessibilidade.

func dizer(_ texto: String) { FileHandle.standardOutput.write(Data((texto + "\n").utf8)) }

final class App: NSApplication {
    private var ligado = false

    override func accessibilityAttributeNames() -> [NSAccessibility.Attribute] {
        super.accessibilityAttributeNames() + [.init(rawValue: "AXManualAccessibility")]
    }
    override func accessibilityAttributeValue(_ nome: NSAccessibility.Attribute) -> Any? {
        nome.rawValue == "AXManualAccessibility" ? ligado : super.accessibilityAttributeValue(nome)
    }
    override func accessibilityIsAttributeSettable(_ nome: NSAccessibility.Attribute) -> Bool {
        nome.rawValue == "AXManualAccessibility" || super.accessibilityIsAttributeSettable(nome)
    }
    override func accessibilitySetValue(_ valor: Any?, forAttribute nome: NSAccessibility.Attribute) {
        guard nome.rawValue == "AXManualAccessibility" else { return super.accessibilitySetValue(valor, forAttribute: nome) }
        ligado = valor as? Bool ?? false
        dizer(ligado ? "ligado" : "desligado")
        // Como o Electron, que só monta a janela 2 segundos depois do pedido.
        guard ligado else {
            // Um app que demora a responder justo quando o ajuste é desfeito.
            if CommandLine.arguments.contains("lento") { Thread.sleep(forTimeInterval: 0.7) }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let atrasado = NSButton(title: "Chegou depois", target: nil, action: nil)
            atrasado.frame = NSRect(x: 260, y: 60, width: 120, height: 30)
            janela.contentView?.addSubview(atrasado)
        }
    }
}

@MainActor
func campo(_ campo: NSTextField, _ texto: String, em lugar: NSRect) -> NSTextField {
    campo.stringValue = texto
    campo.frame = lugar
    return campo
}

let app = App.shared
app.setActivationPolicy(.regular)
let janela = NSWindow(
    contentRect: NSRect(x: 200, y: 200, width: 500, height: 300), styleMask: [.titled, .closable], backing: .buffered,
    defer: false)
janela.title = "Entrar na conta"
let rotulo = { (texto: String, y: CGFloat) in
    let rotulo = NSTextField(labelWithString: texto)
    rotulo.frame = NSRect(x: 20, y: y, width: 90, height: 20)
    return rotulo
}
let botao = NSButton(title: "Continuar", target: nil, action: nil)
botao.frame = NSRect(x: 120, y: 60, width: 120, height: 30)
// O que o teste procura depois, e não pode achar.
let flor = "rosa azul inventada"
// Fora de ordem de propósito.
for vista: NSView in [
    botao, campo(NSSecureTextField(), flor, em: NSRect(x: 120, y: 150, width: 200, height: 24)),
    campo(NSTextField(), "ana-inventada", em: NSRect(x: 120, y: 200, width: 200, height: 24)),
    rotulo("Código", 152), rotulo("Apelido", 202), rotulo("Bem-vinda", 260),
] {
    janela.contentView?.addSubview(vista)
}
let cidade = rotulo("Cidade", 20)
let lisboa = campo(NSTextField(), "Lisboa", em: NSRect(x: 380, y: 230, width: 100, height: 24))
// Quem o macOS mostra à Acessibilidade é a célula, e não o campo.
lisboa.cell?.setAccessibilityTitleUIElement(cidade.cell)
janela.contentView?.addSubview(cidade)
janela.contentView?.addSubview(lisboa)
// Outra janela do mesmo app, atrás da primeira, que não pode ser lida.
let outra = NSWindow(
    contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
outra.title = "Atrás"
outra.contentView?.addSubview(rotulo("texto-de-tras", 20))
outra.orderFront(nil)
janela.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
DispatchQueue.main.async { dizer("pronta") }
app.run()
