#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import SwiftUI
    import Testing

    @testable import M3ganJanelaDoRegistro

    /// A janela aberta num canto, lida e apertada pela árvore de acessibilidade do próprio teste.
    /// É a mesma que o VoiceOver usa, e ler a do próprio processo não pede permissão.
    @MainActor
    final class JanelaAberta {
        let registro: JanelaDoRegistro
        let guarda: GuardaDaVista
        let janela: NSWindow
        private let vista: NSView
        private(set) var copias: [String] = []

        init(
            _ dados: Registro, erroAoLer: (any Error)? = nil, largura: CGFloat = 860,
            salvou: VistaDoRegistro.Salvou = .desistiu
        ) async throws {
            NSApplication.shared.accessibilitySetValue(
                true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
            guarda = GuardaDaVista(dados, erroAoLer: erroAoLer)
            registro = VistaDoRegistroTests.janela(guarda)
            await registro.atualiza()
            let quadro = NSRect(x: 0, y: 0, width: largura, height: 1500)
            janela = NSWindow(
                contentRect: quadro, styleMask: [.titled], backing: .buffered, defer: false)
            janela.isReleasedWhenClosed = false
            vista = NSView(frame: quadro)
            janela.contentView = vista
            let desenho = NSHostingView(
                rootView: VistaDoRegistro(registro) { [weak self] copia in
                    self?.copias.append(copia)
                    return salvou
                })
            desenho.frame = quadro
            vista.addSubview(desenho)
            janela.orderFront(nil)
            try await assenta()
        }

        func assenta() async throws {
            for _ in 0..<5 {
                vista.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        private func le(_ no: NSObject, _ nome: String) -> Any? {
            let seletor = NSSelectorFromString(nome)
            guard no.responds(to: seletor) else { return nil }
            return no.perform(seletor)?.takeUnretainedValue()
        }

        private func nos(_ no: NSObject) -> [NSObject] {
            let filhos = le(no, "accessibilityChildren") as? [NSObject] ?? []
            return [no] + filhos.flatMap(nos)
        }

        private func nome(_ no: NSObject) -> String {
            [le(no, "accessibilityLabel"), le(no, "accessibilityTitle")]
                .compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        }

        private var todosOsBotoes: [NSObject] {
            nos(vista).filter { le($0, "accessibilityRole") as? String == "AXButton" }
        }

        var botoes: [String] { todosOsBotoes.map(nome).filter { !$0.isEmpty } }

        func largura(_ texto: String) -> CGFloat? {
            let botao = todosOsBotoes.first { nome($0) == texto }
            return (botao?.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue.width
        }

        /// Tudo o que o VoiceOver leria.
        var textos: String {
            nos(vista).map { nome($0) + " " + (le($0, "accessibilityValue") as? String ?? "") }
                .joined(separator: "\n")
        }

        func aperta(_ texto: String) async throws {
            let botao = try #require(
                todosOsBotoes.first { nome($0) == texto || nome($0).contains(texto + ",") },
                "não achei \(texto) em \(botoes)")
            _ = botao.perform(NSSelectorFromString("accessibilityPerformPress"))
            try await assenta()
        }

        func tecla(_ texto: String, _ codigo: UInt16) async throws {
            let evento = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: janela.windowNumber, context: nil, characters: texto,
                    charactersIgnoringModifiers: texto, isARepeat: false, keyCode: codigo))
            if !janela.performKeyEquivalent(with: evento) { janela.sendEvent(evento) }
            try await assenta()
        }
    }

    @MainActor
    @Suite("Os botões da janela do registro", .serialized)
    struct BotoesTests {
        static let deBaixo = ["Apagar tudo…", "Exportar…", "Pausar o registro"]

        @Test("Apagar um pede confirmação dentro do pedido, e o não desiste")
        func apagarUm() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            #expect(tela.botoes.count == 8 + 3)
            try await tela.aperta("08:12")
            try await tela.aperta("Apagar este pedido…")
            #expect(await tela.guarda.feitos == [])
            try await tela.aperta("Não apagar")
            #expect(tela.registro.pergunta == nil && tela.registro.aberto == 10)
            try await tela.aperta("Apagar este pedido…")
            try await tela.aperta("Apagar")
            #expect(await tela.guarda.feitos == ["apagar 10"])
            #expect(tela.textos.contains("Pedido apagado."))
        }

        @Test("Apagar tudo só com o botão de apagar")
        func apagarTudo() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("Apagar tudo…")
            #expect(tela.botoes == ["Não apagar", "Apagar tudo"])
            #expect(!tela.textos.contains("O registro fica só neste Mac."))
            try await tela.aperta("Não apagar")
            #expect(tela.botoes.suffix(3) == Self.deBaixo)
            try await tela.aperta("Apagar tudo…")
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar tudo"])
            #expect(tela.botoes == ["Pausar o registro"])
        }

        @Test("Na largura mínima, o nome de cada botão cabe numa linha")
        func estreita() async throws {
            let larga = try await JanelaAberta(GuardaDaVista.cheio())
            let estreita = try await JanelaAberta(GuardaDaVista.cheio(), largura: 560)
            for nome in Self.deBaixo {
                let inteiro = try #require(larga.largura(nome))
                #expect(inteiro > 60 && estreita.largura(nome) == inteiro, "\(nome)")
            }
        }

        @Test("Return não confirma nada, e Esc é o não")
        func teclas() async throws {
            for pergunta in [JanelaDoRegistro.Pergunta.apagarTudo, .prazo(30), .apagar(12)] {
                let tela = try await JanelaAberta(GuardaDaVista.cheio())
                tela.registro.abre(12)
                await tela.registro.pede(pergunta)
                try await tela.assenta()
                try await tela.tecla("\r", 36)
                #expect(await tela.guarda.feitos == [])
                #expect(tela.registro.pergunta == pergunta)
                try await tela.tecla("\u{1B}", 53)
                #expect(tela.registro.pergunta == nil)
                #expect(await tela.guarda.feitos == [])
            }
        }

        @Test("Pausar e voltar a guardar trocam de lugar")
        func pausar() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("Pausar o registro")
            #expect(tela.botoes.last == "Voltar a guardar")
            #expect(tela.textos.contains("Registro pausado"))
            #expect(tela.textos.contains("nem depois de reabrir o app"))
            try await tela.aperta("Voltar a guardar")
            #expect(await tela.guarda.feitos == ["pausar", "voltar"])
        }

        @Test("Na primeira vez, só há os dois botões da pergunta")
        func primeiraVez() async throws {
            let sim = try await JanelaAberta(GuardaDaVista.vazio(respondeu: false))
            #expect(sim.botoes == ["Não guardar", "Guardar meus pedidos"])
            try await sim.aperta("Guardar meus pedidos")
            #expect(await sim.guarda.feitos == ["responder true"])
            let nao = try await JanelaAberta(GuardaDaVista.vazio(respondeu: false))
            try await nao.aperta("Não guardar")
            #expect(await nao.guarda.feitos == ["responder false"])
        }

        @Test("A cópia vai para quem salva, e a janela diz como terminou")
        func exportar() async throws {
            let fins: [(VistaDoRegistro.Salvou, String?)] = [
                (.em("meu.json"), "Cópia salva como meu.json, na pasta que você escolheu."),
                (.falhou, "Não consegui salvar a cópia. O registro não mudou."), (.desistiu, nil),
            ]
            for (salvou, aviso) in fins {
                let tela = try await JanelaAberta(GuardaDaVista.cheio(), salvou: salvou)
                try await tela.aperta("Exportar…")
                #expect(tela.copias.isEmpty)
                try await tela.aperta("Escolher onde salvar…")
                #expect(tela.copias == ["{}"])
                #expect(tela.registro.recado?.texto == aviso)
            }
        }

        @Test("A busca sem resultado limpa a busca e mantém os botões do registro")
        func busca() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            tela.registro.busca = "contrato"
            try await tela.assenta()
            #expect(tela.botoes == ["Limpar a busca"] + Self.deBaixo)
            #expect(tela.textos.contains("Buscar nos pedidos"))
            try await tela.aperta("Limpar a busca")
            #expect(tela.registro.busca == "" && tela.botoes.count == 11)
        }

        @Test("Com a pergunta de apagar um aberta, buscar vale como não, e limpar a busca não apaga")
        func buscaNoMeioDaPergunta() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            tela.registro.abre(12)
            await tela.registro.pede(.apagar(12))
            tela.registro.busca = "contrato"
            try await tela.assenta()
            try await tela.aperta("Limpar a busca")
            #expect(await tela.guarda.feitos == [])
            #expect(tela.registro.pergunta == nil && tela.botoes.count == 11)
        }

        @Test("Sem acesso ao arquivo, o único botão tenta de novo")
        func tentarDeNovo() async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.vazio(), erroAoLer: GuardaDaVista.Quebrou())
            // A busca que ficou no campo não entra no lugar da saída.
            tela.registro.busca = "contrato"
            try await tela.assenta()
            #expect(tela.botoes == ["Tentar de novo"])
            let antes = await tela.guarda.leituras
            try await tela.aperta("Tentar de novo")
            #expect(await tela.guarda.leituras == antes + 1)
        }

        @Test("O VoiceOver lê a faixa, os dias, os detalhes e os totais")
        func leitura() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("08:12")
            for texto in [
                "Registro ligado", "8 pedidos guardados", "Buscar nos pedidos",
                "Guardar cada pedido por", "Hoje, quinta-feira, 24 de dezembro", "Aberto",
                "Fechado", "Nenhum e-mail, página ou documento.", "Depois do prazo",
                "Set. de 2026", "US$ 0,21 ou mais", "O registro fica só neste Mac.",
            ] {
                #expect(tela.textos.contains(texto), "\(texto)")
            }
        }
    }
#endif
