#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import SwiftUI
    import Testing

    @testable import M3ganJanelaDoRegistro

    @MainActor
    @Suite("O desenho da janela do registro", .serialized)
    struct VistaDoRegistroTests {
        static let calendario: Calendar = {
            var calendario = Calendar(identifier: .gregorian)
            calendario.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
            return calendario
        }()

        typealias Preparo = @MainActor (JanelaDoRegistro) async -> Void

        /// Os estados do protótipo aprovado: o nome dele, o registro e o que leva até ele.
        static let estados: [(nome: String, guarda: @MainActor () -> GuardaDaVista, preparo: Preparo)] = [
            ("abrindo", { GuardaDaVista(GuardaDaVista.cheio()) }, { _ in }),
            ("lista", { GuardaDaVista(GuardaDaVista.cheio()) }, { _ in }),
            ("detalhe", { GuardaDaVista(GuardaDaVista.cheio()) }, { $0.abre(12) }),
            ("oculto", { GuardaDaVista(GuardaDaVista.cheio()) }, { $0.abre(11) }),
            (
                "apagar-um", { GuardaDaVista(GuardaDaVista.cheio()) },
                {
                    $0.abre(10)
                    await $0.pede(.apagar(10))
                }
            ),
            ("busca", { GuardaDaVista(GuardaDaVista.cheio()) }, { $0.busca = "outlook" }),
            ("busca-vazia", { GuardaDaVista(GuardaDaVista.cheio()) }, { $0.busca = "contrato" }),
            ("pausado", { GuardaDaVista(GuardaDaVista.cheio(pausado: true)) }, { _ in }),
            ("vazio", { GuardaDaVista(GuardaDaVista.vazio()) }, { _ in }),
            ("vazio-pausado", { GuardaDaVista(GuardaDaVista.vazio(pausado: true)) }, { _ in }),
            ("primeira-vez", { GuardaDaVista(GuardaDaVista.vazio(respondeu: false)) }, { _ in }),
            ("apagar-tudo", { GuardaDaVista(GuardaDaVista.cheio()) }, { await $0.pede(.apagarTudo) }),
            (
                "apagado", { GuardaDaVista(GuardaDaVista.cheio()) },
                {
                    await $0.pede(.apagarTudo)
                    await $0.confirma()
                }
            ),
            ("exportar", { GuardaDaVista(GuardaDaVista.cheio()) }, { await $0.pede(.exportar) }),
            (
                "exportado", { GuardaDaVista(GuardaDaVista.cheio()) },
                { $0.salvou("registro-2026-12-24.json") }
            ),
            ("prazo-menor", { GuardaDaVista(GuardaDaVista.cheio()) }, { await $0.pede(.prazo(30)) }),
            (
                "erro-abrir",
                { GuardaDaVista(GuardaDaVista.vazio(), erroAoLer: GuardaDaVista.Quebrou()) }, { _ in }
            ),
            (
                "versao-nova", { GuardaDaVista(GuardaDaVista.vazio(), erroAoLer: VersaoMaisNova()) },
                { _ in }
            ),
            (
                "danificado",
                { GuardaDaVista(GuardaDaVista.vazio(), erroAoLer: GuardaDaVista.danificado) },
                { _ in }
            ),
            (
                "danificado-apagar",
                { GuardaDaVista(GuardaDaVista.vazio(), erroAoLer: GuardaDaVista.danificado) },
                { await $0.pede(.apagarTudo) }
            ),
            (
                "erro-apagar", { GuardaDaVista(GuardaDaVista.cheio(), falhaAoMudar: true) },
                {
                    await $0.pede(.apagar(10))
                    await $0.confirma()
                }
            ),
            ("nao-gravou", { GuardaDaVista(GuardaDaVista.cheio(falhas: 2)) }, { _ in }),
        ]

        static func janela(_ guarda: GuardaDaVista) -> JanelaDoRegistro {
            JanelaDoRegistro(guarda: guarda, calendario: calendario) { GuardaDaVista.agora }
        }

        /// Desenha a vista fora da tela, no tema e na largura pedidos.
        static func desenha(
            _ janela: JanelaDoRegistro, largura: CGFloat, altura: CGFloat, tema: NSAppearance.Name
        ) async throws -> NSBitmapImageRep {
            _ = NSApplication.shared
            let vista = NSHostingView(rootView: VistaDoRegistro(janela) { _ in .desistiu })
            let quadro = NSRect(x: 0, y: 0, width: largura, height: altura)
            let fora = NSWindow(
                contentRect: quadro, styleMask: [.borderless], backing: .buffered, defer: false)
            fora.isReleasedWhenClosed = false
            fora.appearance = NSAppearance(named: tema)
            fora.contentView = vista
            vista.frame = quadro
            vista.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
            vista.layoutSubtreeIfNeeded()
            let imagem = try #require(vista.bitmapImageRepForCachingDisplay(in: quadro))
            vista.cacheDisplay(in: quadro, to: imagem)
            return imagem
        }

        /// A cor de um ponto da imagem, em vermelho, verde e azul de 0 a 255.
        static func cor(_ imagem: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> [Int] {
            let escala = imagem.pixelsWide / Int(imagem.size.width)
            let ponto = try #require(imagem.colorAt(x: x * escala, y: y * escala))
            let cor = try #require(ponto.usingColorSpace(.sRGB))
            return [cor.redComponent, cor.greenComponent, cor.blueComponent].map {
                Int(($0 * 255).rounded())
            }
        }

        /// O Mac da CI desenha com a curva de cor do monitor dele, que clareia os tons. As cores que
        /// importam aqui ficam a mais de 100 uma da outra em algum canal.
        static func perto(_ um: [Int], _ outro: [Int]) -> Bool {
            zip(um, outro).allSatisfy { abs($0 - $1) <= 40 }
        }

        /// As cores da faixa no protótipo, escritas aqui para não repetir as do código.
        static let faixas: [JanelaDoRegistro.Sinal: [Int]] = [
            .osso: [0xEC, 0xE8, 0xD8], .amarelo: [0xFF, 0xC7, 0x26],
            .vermelho: [0xE0, 0x26, 0x1A], .pausa: [0x0D, 0x0F, 0x0D],
        ]

        /// Com `CAPTURAS` no ambiente, guarda cada imagem nessa pasta, para uma pessoa olhar, e
        /// desenha também na largura mínima.
        @Test("Todo estado do protótipo desenha a faixa na cor dele e o fundo no tema do Mac")
        func desenhaTudo() async throws {
            let pasta = ProcessInfo.processInfo.environment["CAPTURAS"].map {
                URL(fileURLWithPath: $0)
            }
            for (nome, guarda, preparo) in Self.estados {
                for (tema, rotulo) in [(NSAppearance.Name.aqua, "claro"), (.darkAqua, "escuro")] {
                    for largura in (pasta == nil ? [860] : [860, 560]) as [CGFloat] {
                        let janela = Self.janela(guarda())
                        // Antes da primeira leitura, a janela está abrindo.
                        if nome != "abrindo" { await janela.atualiza() }
                        await preparo(janela)
                        let imagem = try await Self.desenha(
                            janela, largura: largura, altura: 1500, tema: tema)
                        let faixa = try Self.cor(imagem, 4, 4)
                        let sinal = try #require(Self.faixas[janela.faixa.sinal])
                        #expect(Self.perto(faixa, sinal), "\(nome) \(rotulo): \(faixa) \(sinal)")
                        let fundo = try Self.cor(imagem, 4, 60)
                        let esperado = tema == .aqua ? [0xF4, 0xF3, 0xEA] : [0x19, 0x1D, 0x1B]
                        #expect(Self.perto(fundo, esperado), "\(nome) \(rotulo): \(fundo)")
                        guard let pasta else { continue }
                        let png = try #require(imagem.representation(using: .png, properties: [:]))
                        try png.write(
                            to: pasta.appendingPathComponent(
                                "\(nome)-\(Int(largura))-\(rotulo).png"))
                    }
                }
            }
        }
    }
#endif
