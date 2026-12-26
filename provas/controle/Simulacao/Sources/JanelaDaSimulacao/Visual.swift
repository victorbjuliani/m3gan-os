import AppKit
import Simulacao
import SwiftUI

/// As cores e as fontes do protótipo aprovado. Trocar uma fonte é mudar uma linha daqui.
enum Visual {
    static let osso = cor(0xECE8D8), preto = cor(0x0D0F0D), amarelo = cor(0xFFC726), vermelho = cor(0xE0261A)
    static let fundo = cor(0xF4F3EA, noEscuro: 0x191D1B)
    static let campo = cor(0xFFFEF8, noEscuro: 0x0F1211)
    static let linha = cor(0xCFCFC0, noEscuro: 0x363D39)
    static let borda = cor(0x74786B, noEscuro: 0x737B75)
    static let acao = cor(0x0D0F0D, noEscuro: 0xECE8D8)
    static let letraDaAcao = cor(0xF1EEDF, noEscuro: 0x0D0F0D)
    static let linhaDoCartao = cor(0xC9C5B2), letraFracaDoCartao = cor(0x55584B)
    static let texto = ui(15)

    /// O resto dos textos, com a fonte do sistema.
    static func ui(_ tamanho: CGFloat, _ peso: NSFont.Weight = .regular) -> Font {
        Font(NSFont.systemFont(ofSize: tamanho, weight: peso))
    }

    private static func cor(_ claro: UInt32, noEscuro: UInt32? = nil) -> Color {
        func hex(_ valor: UInt32) -> NSColor {
            let partes = [16, 8, 0].map { CGFloat(valor >> $0 & 0xFF) / 255 }
            return NSColor(srgbRed: partes[0], green: partes[1], blue: partes[2], alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { tema in
            tema.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? hex(noEscuro ?? claro) : hex(claro)
        })
    }

    /// O status, os títulos e a pergunta, com a Big Shoulders. Se ela não carregar, a do sistema.
    static func voz(_ tamanho: CGFloat, forte: Bool = false) -> Font {
        _ = carregada
        // "opsz" e "wght", os dois eixos da fonte.
        let eixos: [NSNumber: NSNumber] = [0x6F70_737A: 72, 0x7767_6874: forte ? 800 : 600]
        let descricao = NSFontDescriptor(fontAttributes: [.family: "Big Shoulders", .variation: eixos])
        return NSFont(descriptor: descricao, size: tamanho).map(Font.init) ?? ui(tamanho, .bold)
    }

    static let carregada: Bool = {
        recurso("BigShoulders.ttf").map { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) } ?? false
    }()

    static func recurso(_ nome: String) -> URL? { Bundle.module.url(forResource: nome, withExtension: nil, subdirectory: "Recursos") }
}

extension Quadro.Sinal {
    var fundo: Color {
        switch self {
        case .osso: Visual.osso
        case .amarelo: Visual.amarelo
        case .vermelho: Visual.vermelho
        }
    }
    var letra: Color { self == .vermelho ? .white : Visual.preto }
}

/// Um botão que responde ao espaço quando está em foco, mesmo com a navegação por teclado do macOS
/// desligada. O Return só vale onde `aceitaReturn` deixa.
struct Botao: View {
    let texto: String
    var principal = false
    var comReturn = false
    var comEsc = false
    let acao: () -> Void

    var body: some View {
        Button(texto) { if !segurando { acao() } }.buttonStyle(Estilo(principal: principal)).focusable()
            .onKeyPress(.space, phases: .down) { _ in
                acao()
                return .handled
            }
            .keyboardShortcut(comReturn ? .defaultAction : comEsc ? .cancelAction : nil)
    }

    /// Return segurado se repete, e cada repetição faria mais um passo.
    private var segurando: Bool { NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false }

    private struct Estilo: ButtonStyle {
        let principal: Bool
        @Environment(\.isEnabled) private var ligado

        func makeBody(configuration: Configuration) -> some View {
            let cheio = principal && ligado
            configuration.label.font(Visual.texto.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
                .foregroundStyle(cheio ? Visual.letraDaAcao : ligado ? .primary : .secondary)
                .background(cheio ? Visual.acao : .clear, in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(cheio ? Color.clear : .secondary) }
                .opacity(configuration.isPressed ? 0.8 : 1).contentShape(.rect)
        }
    }
}
