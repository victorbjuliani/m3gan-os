#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import M3ganRegistro
    import SwiftUI

    /// As cores do protótipo aprovado que mudam com o tema do Mac. As da faixa são as da
    /// `Paleta`, iguais nos dois temas.
    enum Tom {
        static let janela = cor(0xF4F3EA, 0x191D1B)
        static let campo = cor(0xFFFEF8, 0x0F1211)
        static let linha = cor(0xCFCFC0, 0x363D39)
        static let borda = cor(0x85897B, 0x737B75)
        static let tinta = cor(0x151814, 0xEBE9DC)
        static let apoio = cor(0x565B50, 0xA3A89B)
        static let selecao = cor(0xD6D6C5, 0x333A36)
        static let acao = cor(0x0D0F0D, 0xECE8D8)
        static let letraDaAcao = cor(0xF1EEDF, 0x0D0F0D)
        static let foco = cor(0x8A6400, 0xFFC726)

        static func fixa(_ cor: SIMD3<Float>) -> Color {
            Color(red: Double(cor.x), green: Double(cor.y), blue: Double(cor.z))
        }

        static func fundo(_ sinal: JanelaDoRegistro.Sinal) -> Color {
            switch sinal {
            case .osso: fixa(Paleta.osso)
            case .amarelo: fixa(Paleta.amarelo)
            case .vermelho: fixa(Paleta.vermelho)
            case .pausa: fixa(Paleta.preto)
            }
        }

        static func letra(_ sinal: JanelaDoRegistro.Sinal) -> Color {
            switch sinal {
            case .osso, .amarelo: fixa(Paleta.preto)
            case .vermelho: .white
            case .pausa: fixa(Paleta.osso)
            }
        }

        private static func cor(_ clara: UInt32, _ escura: UInt32) -> Color {
            Color(
                nsColor: NSColor(name: nil) { tema in
                    let valor = tema.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? clara : escura
                    return NSColor(
                        srgbRed: CGFloat(valor >> 16 & 0xFF) / 255,
                        green: CGFloat(valor >> 8 & 0xFF) / 255, blue: CGFloat(valor & 0xFF) / 255,
                        alpha: 1)
                })
        }
    }

    extension Font {
        /// A fonte dos títulos do protótipo. Sem ela no app, a do sistema, estreita.
        static func titulo(_ tamanho: CGFloat, forte: Bool = false) -> Font {
            let nome = forte ? "BigShouldersDisplay-ExtraBold" : "BigShouldersDisplay-SemiBold"
            guard NSFont(name: nome, size: tamanho) == nil else {
                return .custom(nome, fixedSize: tamanho)
            }
            return .system(size: tamanho * 0.86, weight: forte ? .bold : .semibold)
        }
    }

    struct Botao: ButtonStyle {
        enum Peso { case leve, cheio, apaga }
        var peso = Peso.leve

        func makeBody(configuration: Configuration) -> some View {
            let (letra, fundo): (Color, Color) =
                switch peso {
                case .leve: (Tom.tinta, configuration.isPressed ? Tom.selecao : .clear)
                case .cheio: (Tom.letraDaAcao, Tom.acao)
                case .apaga: (.white, Tom.fixa(Paleta.vermelho))
                }
            return configuration.label
                .font(.system(size: 14, weight: .semibold))
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .foregroundStyle(letra)
                .background(fundo, in: .rect(cornerRadius: 8))
                .overlay {
                    if peso == .leve { RoundedRectangle(cornerRadius: 8).stroke(Tom.borda) }
                }
                .opacity(peso != .leve && configuration.isPressed ? 0.85 : 1)
                .contentShape(.rect)
        }
    }
#endif
