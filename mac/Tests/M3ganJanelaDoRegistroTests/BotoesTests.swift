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
        nonisolated(unsafe) let janela: NSWindow
        private let vista: NSView
        private(set) var copias: [String] = []
        private(set) var falas: [String] = []
        /// Para onde a janela mandou o VoiceOver, em ordem.
        private(set) var vozes: [VistaDoRegistro.Foco?] = []
        /// A hora da janela, em segundos, quando o teste a controla.
        var hora: TimeInterval?
        /// Enquanto verdadeiro, a cópia não acaba de ser gravada depois de o painel fechar.
        var discoLento = false

        init(
            _ dados: Registro, erroAoLer: (any Error)? = nil, falhaAoMudar: Bool = false,
            largura: CGFloat = 860, altura: CGFloat = 1500, cliqueDuplo: TimeInterval = 0,
            salvou: VistaDoRegistro.Salvou = .desistiu, painelAberto: TimeInterval = 0,
            hora: TimeInterval? = nil
        ) async throws {
            self.hora = hora
            NSApplication.shared.accessibilitySetValue(
                true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
            guarda = GuardaDaVista(dados, erroAoLer: erroAoLer, falhaAoMudar: falhaAoMudar)
            registro = VistaDoRegistroTests.janela(guarda)
            await registro.atualiza()
            let quadro = NSRect(x: 0, y: 0, width: largura, height: altura)
            janela = NSWindow(
                contentRect: quadro, styleMask: [.titled], backing: .buffered, defer: false)
            janela.isReleasedWhenClosed = false
            // Como na janela do app, feita por `NSHostingController`. Sem isto, o Tab não passa pelos
            // botões que aparecem depois de a janela abrir.
            janela.autorecalculatesKeyViewLoop = true
            vista = NSView(frame: quadro)
            janela.contentView = vista
            var conteudo = VistaDoRegistro(registro) { [weak self] fala in
                self?.falas.append(fala)
            } salva: { [weak self] copia in
                self?.copias.append(copia)
                try? await Task.sleep(for: .seconds(painelAberto))
                // Como o macOS avisa que o painel fechou.
                NotificationCenter.default.post(name: NSWindow.didEndSheetNotification, object: nil)
                while self?.discoLento == true {
                    try? await Task.sleep(for: .milliseconds(5))
                }
                return salvou
            }
            conteudo.cliqueDuplo = cliqueDuplo
            if hora != nil { conteudo.relogio = { [weak self] in self?.hora ?? 0 } }
            conteudo.voz = { [weak self] foco in
                self?.vozes.append(foco)
                return foco
            }
            let desenho = NSHostingView(rootView: conteudo)
            desenho.frame = quadro
            vista.addSubview(desenho)
            janela.orderFront(nil)
            try await assenta()
        }

        /// Aberta, a janela continua sendo desenhada enquanto os outros testes rodam.
        deinit {
            nonisolated(unsafe) let janela = janela
            Task { @MainActor in janela.close() }
        }

        /// O que muda quando uma ação começa, acaba ou leva o foco a outro lugar.
        private func momento() async -> [String] {
            [
                "\(registro.tela) \(String(describing: registro.pergunta)) \(registro.ocupada)",
                "\(String(describing: registro.aviso)) \(String(describing: registro.aberto))",
                "\(registro.busca) \(registro.registro.pausado) \(registro.registro.pedidos.count)",
                "\(falas.count) \(vozes.count) \(copias.count)",
                "\(await guarda.leituras) \(await guarda.feitos)",
            ]
        }

        /// Espera a janela parar de mudar por três voltas da thread da tela. A ação de um botão entra
        /// na fila dela antes da primeira volta acabar. Com o disco preso, a ação não acaba, e a
        /// espera vai até o fim.
        func assenta() async throws {
            var (antes, paradas) = (await momento(), 0)
            for _ in 0..<20 where paradas < 3 {
                vista.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(5))
                let agora = await momento()
                paradas = agora == antes && !registro.ocupada ? paradas + 1 : 0
                antes = agora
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

        var botoes: [String] { todosOsBotoes.map(nome) }

        /// O que tem o foco do teclado.
        var comFoco: [String] {
            nos(vista).filter {
                $0.responds(to: NSSelectorFromString("isAccessibilityFocused"))
                    && $0.value(forKey: "accessibilityFocused") as? Bool == true
            }.map(nome)
        }

        /// O que o VoiceOver aperta depois de ir para onde a janela o mandou.
        func apertaOnde(_ foco: VistaDoRegistro.Foco?) async throws {
            switch foco {
            case .nao:
                let naos = ["Não apagar", "Cancelar", "Manter o prazo de hoje", "Não guardar"]
                if let nao = botoes.first(where: naos.contains) { try await aperta(nao) }
            case .pede: try await aperta("Apagar este pedido…")
            default: break
            }
        }

        func quadro(_ texto: String) -> NSRect? {
            let botao = todosOsBotoes.first { nome($0) == texto || nome($0).contains(texto + ",") }
            return (botao?.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
        }

        /// Um clique no mesmo ponto da tela, no botão que estiver lá agora.
        func clica(em ponto: NSPoint) async throws {
            let botao = todosOsBotoes.first {
                let quadro = ($0.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
                return quadro?.contains(ponto) == true
            }
            _ = botao?.perform(NSSelectorFromString("accessibilityPerformPress"))
            try await assenta()
        }

        /// O lugar de um texto na tela, mesmo que a rolagem o esconda.
        func lugar(_ texto: String) -> NSRect? {
            let no = nos(vista).first {
                nome($0).contains(texto)
                    || (le($0, "accessibilityValue") as? String)?.contains(texto) == true
            }
            return (no?.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
        }

        private func acha<V: NSView>(_ tipo: V.Type, em vista: NSView) -> V? {
            vista as? V ?? vista.subviews.lazy.compactMap { self.acha(tipo, em: $0) }.first
        }

        var menu: NSPopUpButton? { acha(NSPopUpButton.self, em: vista) }

        func escolhe(_ prazo: String) async throws {
            let menu = try #require(menu)
            menu.menu?.performActionForItem(at: menu.indexOfItem(withTitle: prazo))
            try await assenta()
        }

        func digita(_ texto: String) async throws {
            let campo = try #require(acha(NSTextField.self, em: vista))
            #expect(janela.makeFirstResponder(campo))
            let editor = try #require(campo.currentEditor() as? NSTextView)
            editor.insertText(texto, replacementRange: NSRange(location: NSNotFound, length: 0))
            try await assenta()
        }

        func rolaAteOFim() async throws {
            let rolagem = try #require(acha(NSScrollView.self, em: vista))
            let fim = (rolagem.documentView?.frame.height ?? 0) - rolagem.contentView.bounds.height
            #expect(fim > 100)
            rolagem.contentView.scroll(to: NSPoint(x: 0, y: fim))
            rolagem.reflectScrolledClipView(rolagem.contentView)
            try await assenta()
        }

        func largura(_ texto: String) -> CGFloat? {
            let botao = todosOsBotoes.first { nome($0) == texto }
            return (botao?.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue.width
        }

        /// Tudo o que o VoiceOver leria.
        var textos: String {
            nos(vista).map { nome($0) + " " + (le($0, "accessibilityValue") as? String ?? "") }
                .joined(separator: "\n")
        }

        func aperta(_ texto: String, vezes: Int = 1) async throws {
            let botao = try #require(
                todosOsBotoes.first { nome($0) == texto || nome($0).contains(texto + ",") },
                "não achei \(texto) em \(botoes)")
            for _ in 0..<vezes {
                _ = botao.perform(NSSelectorFromString("accessibilityPerformPress"))
            }
            try await assenta()
        }

        func tecla(_ texto: String, _ codigo: UInt16) async throws {
            let evento = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: janela.windowNumber, context: nil, characters: texto,
                    charactersIgnoringModifiers: texto, isARepeat: false, keyCode: codigo))
            if !janela.performKeyEquivalent(with: evento) { janela.sendEvent(evento) }
            let solta = try #require(
                NSEvent.keyEvent(
                    with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: janela.windowNumber, context: nil, characters: texto,
                    charactersIgnoringModifiers: texto, isARepeat: false, keyCode: codigo))
            janela.sendEvent(solta)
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
            #expect(tela.botoes.count == 8 + 3 && !tela.botoes.contains(""))
            try await tela.aperta("08:12")
            try await tela.aperta("Apagar este pedido…")
            #expect(await tela.guarda.feitos == [])
            #expect(tela.textos.contains("Apagar este pedido?"))
            #expect(tela.textos.contains("Ele sai do arquivo, e não dá para desfazer."))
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
            for texto in [
                "Apagar o registro inteiro?",
                "Saem do arquivo 8 pedidos e os totais dos meses antigos. Não dá para desfazer.",
                "As cópias que você exportou e os backups deste Mac não são apagados.",
            ] {
                #expect(tela.textos.contains(texto), "\(texto)")
            }
            #expect(!tela.textos.contains("Buscar nos pedidos") && tela.menu == nil)
            try await tela.aperta("Não apagar")
            #expect(tela.botoes.suffix(3) == Self.deBaixo)
            try await tela.aperta("Apagar tudo…")
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar tudo"])
            #expect(tela.botoes == ["Pausar o registro"])
        }

        @Test("Se só sobram itens que não se leem, o botão que o aviso indica está lá")
        func soIlegiveis() async throws {
            var dados = GuardaDaVista.cheio()
            (dados.pedidos, dados.totais, dados.ilegiveis) = ([], [], [GuardaDaVista.agora])
            let tela = try await JanelaAberta(dados)
            #expect(tela.botoes == ["Apagar tudo…", "Pausar o registro"])
            try await tela.aperta("Apagar tudo…")
            #expect(
                tela.textos.contains(
                    "O arquivo do registro começa de novo, vazio. Não dá para desfazer."))
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar tudo"])
            #expect(tela.botoes == ["Pausar o registro"])
        }

        @Test("Dois pedidos com o mesmo número aparecem os dois, e a pergunta conta os dois")
        func numeroRepetido() async throws {
            var dados = GuardaDaVista.cheio()
            let um = dados.pedidos[0]
            var outro = um
            outro.texto = "o outro com o mesmo número"
            (dados.pedidos, dados.totais) = ([um, outro], [])
            let tela = try await JanelaAberta(dados)
            #expect(tela.textos.contains(um.texto) && tela.textos.contains(outro.texto))
            try await tela.aperta("Apagar tudo…")
            #expect(tela.textos.contains("Saem do arquivo 2 pedidos. Não dá para desfazer."))
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar tudo"])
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
            #expect(sim.textos.contains("Posso guardar o que você me pede?"))
            #expect(sim.textos.contains("Até você responder, não guardo nada."))
            #expect(!sim.textos.contains("Buscar nos pedidos") && sim.menu == nil)
            // Aqui o não é uma resposta gravada, e Esc não responde pela pessoa.
            try await sim.tecla("\u{1B}", 53)
            try await sim.tecla("\r", 36)
            #expect(await sim.guarda.feitos == [])
            #expect(sim.botoes == ["Não guardar", "Guardar meus pedidos"])
            try await sim.aperta("Guardar meus pedidos")
            #expect(await sim.guarda.feitos == ["responder true"])
            #expect(sim.falas == ["Registro ligado"] && sim.vozes.last == .faixa)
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
                #expect(tela.textos.contains("A cópia leva o texto de 8 pedidos"))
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
            #expect(tela.botoes == ["Tentar de novo"] && tela.menu == nil)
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
                "Fechado", "Nenhum texto de janela foi ao modelo de IA.", "Depois do prazo",
                "Set. de 2026", "Custo: US$ 0,21 ou mais", "Pedidos: 41", "O registro fica só neste Mac.",
            ] {
                #expect(tela.textos.contains(texto), "\(texto)")
            }
        }

        @Test("Diminuir o prazo no menu pergunta antes, e o não devolve o menu ao prazo de hoje")
        func prazoNoMenu() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            #expect(tela.menu?.titleOfSelectedItem == "90 dias")
            try await tela.escolhe("90 dias")
            #expect(await tela.guarda.leituras == 1)
            try await tela.escolhe("30 dias")
            #expect(tela.registro.pergunta == .prazo(30))
            #expect(await tela.guarda.feitos == [])
            for texto in [
                "Guardar por 30 dias?",
                "2 pedidos são mais antigos que isso e são apagados agora. Ficam só os totais do mês, e não dá para desfazer.",
            ] {
                #expect(tela.textos.contains(texto), "\(texto)")
            }
            try await tela.aperta("Manter o prazo de hoje")
            #expect(await tela.guarda.feitos == [])
            #expect(tela.menu?.titleOfSelectedItem == "90 dias")
            try await tela.escolhe("1 ano")
            #expect(await tela.guarda.feitos == ["prazo 365"])
            #expect(tela.menu?.titleOfSelectedItem == "1 ano")
        }

        @Test("O prazo que não foi gravado não fica no menu")
        func prazoQueFalha() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(), falhaAoMudar: true)
            try await tela.escolhe("1 ano")
            #expect(tela.textos.contains("Não consegui mudar o prazo."))
            #expect(tela.menu?.titleOfSelectedItem == "90 dias")
        }

        @Test("Digitar no campo filtra a lista")
        func digitar() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.digita("excel")
            #expect(tela.registro.busca == "excel" && tela.botoes.count == 2 + 3)
        }

        @Test("Com a pergunta de apagar um aberta, os outros botões valem como não e seguem")
        func outroBotaoNoMeio() async throws {
            let acoes: [(@MainActor (JanelaAberta) async throws -> Void, JanelaDoRegistro.Pergunta?)] = [
                ({ try await $0.aperta("Pausar o registro") }, nil),
                ({ try await $0.aperta("Apagar tudo…") }, .apagarTudo),
                ({ try await $0.aperta("Exportar…") }, .exportar),
                ({ try await $0.escolhe("30 dias") }, .prazo(30)),
            ]
            for (acao, pergunta) in acoes {
                let tela = try await JanelaAberta(GuardaDaVista.cheio())
                tela.registro.abre(12)
                await tela.registro.pede(.apagar(12))
                try await tela.assenta()
                try await acao(tela)
                #expect(tela.registro.pergunta == pergunta)
                #expect(await tela.guarda.feitos == (pergunta == nil ? ["pausar"] : []))
            }
        }

        @Test("Voltar a guardar também segue com a pergunta de apagar um aberta")
        func voltaNoMeio() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(pausado: true))
            tela.registro.abre(12)
            await tela.registro.pede(.apagar(12))
            try await tela.assenta()
            try await tela.aperta("Voltar a guardar")
            #expect(await tela.guarda.feitos == ["voltar"])
        }

        @Test("Com a lista no fim, o aviso da falha continua à vista")
        func avisoAVista() async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.cheio(), falhaAoMudar: true, altura: 500)
            tela.registro.abre(4)
            await tela.registro.pede(.apagar(4))
            try await tela.rolaAteOFim()
            try await tela.aperta("Apagar")
            let lugar = try #require(tela.lugar("Não consegui apagar o pedido."))
            #expect(tela.janela.frame.contains(lugar), "\(lugar) \(tela.janela.frame)")
            #expect(tela.registro.aberto == 4)
        }

        @Test("Dois toques seguidos em Apagar apagam uma vez")
        func doisToques() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("08:12")
            try await tela.aperta("Apagar este pedido…", vezes: 2)
            #expect(await tela.guarda.feitos == [])
            try await tela.aperta("Apagar", vezes: 2)
            #expect(await tela.guarda.feitos == ["apagar 10"])
            try await tela.aperta("Apagar tudo…", vezes: 2)
            #expect(await tela.guarda.feitos == ["apagar 10"])
            try await tela.aperta("Apagar tudo", vezes: 2)
            #expect(await tela.guarda.feitos == ["apagar 10", "apagar tudo"])
        }

        @Test("Enquanto o sim lê o arquivo, só o não ainda vale")
        func ocupada() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("Apagar tudo…")
            await tela.guarda.prende()
            try await tela.aperta("Apagar tudo")
            #expect(tela.registro.ocupada)
            let falas = tela.falas
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.leituras == 3)
            // O toque ignorado não fala como se tivesse acabado.
            #expect(tela.falas == falas)
            try await tela.tecla("\u{1B}", 53)
            #expect(tela.registro.pergunta == nil)
            for botao in Self.deBaixo { try await tela.aperta(botao) }
            try await tela.escolhe("30 dias")
            #expect(tela.registro.pergunta == nil && tela.menu?.titleOfSelectedItem == "90 dias")
            #expect(await tela.guarda.leituras == 3)
            await tela.guarda.solta()
            try await tela.assenta()
            #expect(await tela.guarda.feitos == [])
        }

        @Test("Tentar de novo diz que falhou e, quando dá certo, leva o VoiceOver ao alto")
        func tentarDeNovoFalado() async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.cheio(), erroAoLer: GuardaDaVista.Quebrou())
            try await tela.aperta("Tentar de novo")
            #expect(tela.falas == ["Registro fora do ar"] && tela.vozes == [])
            await tela.guarda.conserta()
            try await tela.aperta("Tentar de novo")
            #expect(tela.falas == ["Registro fora do ar", "Registro ligado"])
            #expect(tela.vozes == [.faixa])
            // Se o arquivo some de novo, a janela diz e leva o VoiceOver ao alto.
            await tela.guarda.quebra()
            await tela.registro.atualiza()
            try await tela.assenta()
            #expect(tela.falas.last == "Registro fora do ar" && tela.vozes == [.faixa, .faixa])
            await tela.guarda.prende()
            try await tela.aperta("Tentar de novo", vezes: 2)
            #expect(tela.falas.count == 3)
            await tela.guarda.solta()
            try await tela.assenta()
            #expect(tela.falas.count == 4)
        }

        @Test("Se a conta muda, a pergunta volta e o número novo é falado")
        func contaNovaFalada() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("Apagar tudo…")
            await tela.guarda.entra()
            try await tela.aperta("Apagar tudo")
            #expect(tela.registro.pergunta == .apagarTudo && tela.vozes == [.titulo, .titulo])
            #expect(tela.falas.last?.hasPrefix("Saem do arquivo 9 pedidos") == true)
            let antes = tela.falas.count
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar tudo"])
            #expect(tela.falas.dropFirst(antes).allSatisfy { !$0.contains("Saem do arquivo") })
        }

        @Test("Se o pedido já saiu do arquivo, a janela diz e leva o VoiceOver ao alto")
        func pedidoQueSumiu() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("08:12")
            await tela.guarda.some(10)
            try await tela.aperta("Apagar este pedido…")
            #expect(tela.falas == ["Este pedido já não estava no registro."])
            #expect(tela.vozes == [.faixa])
        }

        @Test("A gravação que falhou por trás é falada, e não se mistura com outro aviso")
        func falhasFaladas() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(falhas: 1), falhaAoMudar: true)
            #expect(tela.falas == [])
            try await tela.aperta("Pausar o registro")
            #expect(tela.falas == ["Não consegui gravar a pausa. Ela vale só até você fechar o app."])
            tela.registro.abre(12)
            await tela.guarda.falhou()
            await tela.registro.atualiza()
            try await tela.assenta()
            #expect(tela.falas.count == 2)
            #expect(tela.falas.last?.hasPrefix("Não consegui gravar no registro 2 vezes") == true)
        }

        @Test("A resposta da primeira vez que não grava é falada a cada tentativa", arguments: ["Guardar meus pedidos", "Não guardar"])
        func respostaQueFalha(botao: String) async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.vazio(respondeu: false), falhaAoMudar: true)
            for vez in 1...2 {
                try await tela.aperta(botao)
                #expect(tela.falas.count == vez && tela.vozes == [])
                #expect(tela.falas.allSatisfy { $0.hasPrefix("Não consegui gravar a sua resposta.") })
            }
        }

        @Test("O segundo toque de um clique duplo não responde à pergunta que o primeiro abriu")
        func cliqueDuplo() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1000)
            try await tela.aperta("Apagar tudo…")
            try await tela.aperta("Apagar tudo")
            #expect(tela.registro.pergunta == .apagarTudo)
            #expect(await tela.guarda.leituras == 2)
            // O não vale sempre, porque não grava nada.
            try await tela.aperta("Não apagar")
            #expect(tela.registro.pergunta == nil)

            let nova = try await JanelaAberta(
                GuardaDaVista.vazio(respondeu: false), erroAoLer: GuardaDaVista.Quebrou(),
                cliqueDuplo: 1000)
            await nova.guarda.conserta()
            try await nova.aperta("Tentar de novo")
            for botao in ["Guardar meus pedidos", "Não guardar"] { try await nova.aperta(botao) }
            #expect(await nova.guarda.feitos == [])
            #expect(NSEvent.doubleClickInterval > 0)
        }

        @Test("O segundo toque de um clique duplo não volta a guardar")
        func cliqueDuploNaPausa() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1000)
            // A janela já abre com a leitura feita, sem troca de tela.
            try await tela.aperta("Pausar o registro")
            try await tela.aperta("Voltar a guardar")
            #expect(await tela.guarda.feitos == ["pausar"])

            let presa = try await JanelaAberta(
                GuardaDaVista.cheio(pausado: true), erroAoLer: GuardaDaVista.Quebrou(),
                cliqueDuplo: 1000)
            await presa.guarda.conserta()
            try await presa.aperta("Tentar de novo")
            try await presa.aperta("Voltar a guardar")
            #expect(await presa.guarda.feitos == [])

            let depois = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1.5)
            try await depois.aperta("Pausar o registro")
            try await Task.sleep(for: .seconds(1.6))
            try await depois.aperta("Voltar a guardar")
            #expect(await depois.guarda.feitos == ["pausar", "voltar"])
        }

        @Test("O intervalo conta de quando o botão da pausa troca de nome, e o toque ignorado o recomeça")
        func pausaComDiscoLento() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1, hora: 100)
            await tela.guarda.prende()
            try await tela.aperta("Pausar o registro")
            tela.hora = 110
            await tela.guarda.solta()
            try await tela.assenta()
            for hora in [110.5, 111.4, 112.3] {
                tela.hora = hora
                try await tela.aperta("Voltar a guardar")
                #expect(await tela.guarda.feitos == ["pausar"], "\(hora)")
            }
            tela.hora = 113.4
            try await tela.aperta("Voltar a guardar")
            #expect(await tela.guarda.feitos == ["pausar", "voltar"])
        }

        @Test("O segundo toque de quem volta a guardar, tenta de novo ou fecha o painel não pausa")
        func cliqueDuploNaoPausa() async throws {
            let volta = try await JanelaAberta(
                GuardaDaVista.cheio(pausado: true), cliqueDuplo: 1, hora: 100)
            try await volta.aperta("Voltar a guardar")
            try await volta.aperta("Pausar o registro")
            #expect(await volta.guarda.feitos == ["voltar"])
            volta.hora = 101.1
            try await volta.aperta("Pausar o registro")
            #expect(await volta.guarda.feitos == ["voltar", "pausar"])

            let presa = try await JanelaAberta(
                GuardaDaVista.cheio(), erroAoLer: GuardaDaVista.Quebrou(), cliqueDuplo: 1, hora: 100)
            await presa.guarda.conserta()
            try await presa.aperta("Tentar de novo")
            try await presa.aperta("Pausar o registro")
            #expect(await presa.guarda.feitos == [])

            let painel = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1, hora: 100)
            try await painel.aperta("Exportar…")
            painel.hora = 102
            painel.discoLento = true
            try await painel.aperta("Escolher onde salvar…")
            #expect(painel.copias.count == 1)
            try await painel.aperta("Pausar o registro")
            #expect(await painel.guarda.feitos == [])
            // Com a cópia ainda sendo gravada, a pausa pedida depois vale, e a cópia pronta não a segura.
            painel.hora = 103.1
            try await painel.aperta("Pausar o registro")
            #expect(await painel.guarda.feitos == ["pausar"])
            painel.hora = 105
            painel.discoLento = false
            try await painel.assenta()
            try await painel.aperta("Voltar a guardar")
            #expect(await painel.guarda.feitos == ["pausar", "voltar"])
        }

        @Test("Com a janela parada, um toque só pausa na hora")
        func pausaNaHora() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1000, hora: 100)
            try await tela.aperta("Pausar o registro")
            #expect(await tela.guarda.feitos == ["pausar"])

            // Nem a pergunta de apagar um segura a pausa.
            let aberta = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1000, hora: 100)
            try await aberta.aperta("abre o Outlook")
            try await aberta.aperta("Apagar este pedido…")
            try await aberta.aperta("Pausar o registro")
            #expect(await aberta.guarda.feitos == ["pausar"])

            // Nem o fim dela, porque o botão não saiu da tela.
            let apagada = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1, hora: 100)
            try await apagada.aperta("abre o Outlook")
            try await apagada.aperta("Apagar este pedido…")
            apagada.hora = 102
            try await apagada.aperta("Apagar")
            try await apagada.aperta("Pausar o registro")
            #expect(await apagada.guarda.feitos == ["apagar 10", "pausar"])
        }

        @Test("O segundo toque do não e o de quem tenta de novo depois de um não também não contam")
        func cliqueDuploDepoisDoNao() async throws {
            for pausado in [false, true] {
                let botao = pausado ? "Voltar a guardar" : "Pausar o registro"
                let tela = try await JanelaAberta(
                    GuardaDaVista.cheio(pausado: pausado), cliqueDuplo: 1, hora: 100)
                try await tela.aperta("Apagar tudo…")
                try await tela.aperta("Não apagar")
                try await tela.aperta(botao)
                #expect(await tela.guarda.feitos == [])

                // O arquivo cai e volta com a pessoa em outro app.
                await tela.guarda.quebra()
                await tela.registro.atualiza()
                try await tela.assenta()
                #expect(tela.botoes == ["Tentar de novo"])
                tela.hora = 200
                await tela.guarda.conserta()
                await tela.registro.atualiza()
                try await tela.assenta()
                try await tela.aperta(botao)
                #expect(await tela.guarda.feitos == [])
                tela.hora = 201.1
                try await tela.aperta(botao)
                #expect(await tela.guarda.feitos == [pausado ? "voltar" : "pausar"])
            }
        }

        @Test("Com o arquivo danificado, dá para apagar tudo, e só depois da pergunta")
        func danificado() async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.cheio(), erroAoLer: GuardaDaVista.danificado)
            #expect(tela.botoes == ["Apagar tudo…", "Tentar de novo"])
            try await tela.aperta("Tentar de novo")
            #expect(tela.falas == ["Registro fora do ar"])
            #expect(await tela.guarda.feitos == [] && tela.registro.tela == .danificado)
            try await tela.aperta("Apagar tudo…")
            #expect(tela.botoes == ["Não apagar", "Apagar tudo"])
            #expect(tela.textos.contains("Não sei dizer quantos pedidos estão no arquivo."))
            #expect(tela.vozes.last == .titulo)
            try await tela.aperta("Não apagar")
            #expect(tela.botoes == ["Apagar tudo…", "Tentar de novo"])
            #expect(await tela.guarda.feitos == [])
            try await tela.aperta("Apagar tudo…")
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar sem ver"])
            #expect(tela.textos.contains("Registro apagado."))
            #expect(tela.vozes.last == .faixa)
        }

        @Test("O segundo toque de quem fecha o painel de salvar não volta a guardar")
        func cliqueDuploNoPainel() async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.cheio(pausado: true), cliqueDuplo: 3, painelAberto: 3.1)
            try await tela.aperta("Exportar…")
            try await Task.sleep(for: .seconds(3.1))
            try await tela.aperta("Escolher onde salvar…")
            #expect(tela.copias.count == 1)
            // O painel fecha, e o intervalo do clique que o abriu já passou.
            try await Task.sleep(for: .seconds(3.3))
            try await tela.aperta("Voltar a guardar")
            #expect(await !tela.guarda.feitos.contains("voltar"))
        }

        @Test("Depois do intervalo, o sim vale, e a conta nova começa outro")
        func depoisDoIntervalo() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio(), cliqueDuplo: 1.5)
            try await tela.aperta("Apagar tudo…")
            try await Task.sleep(for: .seconds(1.6))
            await tela.guarda.entra()
            try await tela.aperta("Apagar tudo")
            #expect(tela.textos.contains("Saem do arquivo 9 pedidos"))
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == [])
            try await Task.sleep(for: .seconds(1.6))
            try await tela.aperta("Apagar tudo")
            #expect(await tela.guarda.feitos == ["apagar tudo"])
        }

        @Test("A mesma falha duas vezes é falada duas vezes")
        func falhaRepetida() async throws {
            // A pausa que falhou pode ser pedida de novo na hora.
            let tela = try await JanelaAberta(
                GuardaDaVista.cheio(), falhaAoMudar: true, cliqueDuplo: 1000)
            try await tela.aperta("Pausar o registro")
            try await tela.aperta("Pausar o registro")
            #expect(tela.falas.filter { $0.hasPrefix("Não consegui gravar a pausa.") }.count == 2)
        }

        @Test("O que muda sozinho é falado para quem usa o VoiceOver")
        func falas() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            #expect(tela.falas == [])
            try await tela.aperta("Pausar o registro")
            #expect(tela.falas == ["Registro pausado"])
            try await tela.aperta("Voltar a guardar")
            #expect(tela.falas.count == 3 && tela.falas.contains("Registro ligado"))
            #expect(
                tela.falas.contains(
                    "Voltei a guardar. O que você pediu durante a pausa ficou de fora."))
        }

        @Test("Limpar a busca devolve o foco ao campo")
        func focoNaBusca() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            tela.registro.busca = "contrato"
            try await tela.assenta()
            try await tela.aperta("Limpar a busca")
            #expect(tela.janela.firstResponder is NSTextView)
        }

        @Test("O foco vai para o não, volta para quem perguntou e não sai de onde a pessoa foi")
        func focos() {
            typealias Foco = VistaDoRegistro.Foco
            typealias Pergunta = JanelaDoRegistro.Pergunta
            func momento(_ tela: JanelaDoRegistro.Tela, _ pergunta: Pergunta?) -> VistaDoRegistro.Momento {
                .init(tela: tela, pergunta: pergunta)
            }
            let casos: [(Pergunta?, Pergunta?, VistaDoRegistro.Resposta?, [Foco]?)] = [
                (nil, .apagar(1), nil, [.nao, .nao]), (nil, .apagarTudo, nil, [.nao, .titulo]),
                (nil, .primeiraVez, nil, [.titulo, .titulo]),
                (.apagar(1), .exportar, nil, [.nao, .titulo]),
                (.apagar(1), nil, .nao, [.pede, .pede]), (.apagar(1), nil, .sim, [.faixa, .faixa]),
                (.apagar(1), nil, nil, nil), (.apagarTudo, nil, .nao, [.faixa, .faixa]),
                (.primeiraVez, nil, .sim, [.faixa, .faixa]), (.primeiraVez, nil, nil, [.faixa, .faixa]),
            ]
            for (antes, nova, resposta, esperado) in casos {
                let novos = VistaDoRegistro.focos(
                    de: momento(.aberta, antes), para: momento(.aberta, nova), por: resposta)
                #expect(
                    novos.map { [$0.0, $0.1] } == esperado,
                    "\(String(describing: (antes, nova, resposta)))")
            }
            // A tela que troca sempre tem um destino, com pergunta ou sem.
            for (antes, nova, esperado) in [
                (momento(.abrindo, nil), momento(.aberta, nil), Foco.faixa),
                (momento(.semAcesso, .primeiraVez), momento(.aberta, .primeiraVez), .titulo),
                (momento(.aberta, .primeiraVez), momento(.semAcesso, .primeiraVez), .titulo),
                (momento(.aberta, .apagar(1)), momento(.semAcesso, nil), .faixa),
            ] {
                let novos = VistaDoRegistro.focos(de: antes, para: nova, por: nil)
                #expect(novos?.0 == esperado && novos?.1 == esperado, "\(antes) \(nova)")
            }
        }

        /// Quanto o Mac deixa o teclado alcançar. O ajuste vem desligado de fábrica: Teclado,
        /// Navegação por teclado.
        nonisolated static var tecladoLigado: Bool {
            CFPreferencesCopyAppValue(
                "AppleKeyboardUIMode" as CFString, kCFPreferencesAnyApplication) as? Int == 2
        }

        /// Vale também no Mac em que a navegação está ligada: o app acredita que não está.
        private func semNavegacao(_ teste: () async throws -> Void) async throws {
            let metodo = try #require(
                class_getInstanceMethod(
                    NSApplication.self, NSSelectorFromString("isFullKeyboardAccessEnabled")))
            let desligada: @convention(block) (AnyObject) -> Bool = { _ in false }
            let antigo = method_setImplementation(metodo, imp_implementationWithBlock(desligada))
            defer { method_setImplementation(metodo, antigo) }
            try await teste()
        }

        @Test("Sem a navegação por teclado, a pergunta não mexe no foco, e o VoiceOver vai ao não")
        func semTeclado() async throws {
            try await semNavegacao {
                let tela = try await JanelaAberta(GuardaDaVista.cheio())
                try await tela.aperta("08:12")
                try await tela.aperta("Apagar este pedido…")
                #expect(tela.registro.pergunta == .apagar(10) && tela.comFoco == [])
                #expect(!(tela.janela.firstResponder is NSTextView))
                #expect(tela.vozes == [.nao])
            }
        }

        @Test("Depois de uma busca, o não devolve o VoiceOver ao botão, e o teclado fica no campo")
        func vozDepoisDaBusca() async throws {
            try await semNavegacao {
                let tela = try await JanelaAberta(GuardaDaVista.cheio())
                try await tela.digita("excel")
                try await tela.aperta("17:54")
                try await tela.aperta("Apagar este pedido…")
                try await tela.aperta("Não apagar")
                #expect(tela.vozes == [.nao, .pede])
                #expect(tela.janela.firstResponder is NSTextView)
            }
        }

        @Test("O VoiceOver segue as respostas, e não segue quem foi para outro lugar")
        func voz() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("Apagar tudo…")
            try await tela.aperta("Não apagar")
            #expect(tela.vozes == [.titulo, .faixa])
            try await tela.aperta("08:42")
            try await tela.aperta("Apagar este pedido…")
            try await tela.aperta("Não apagar")
            try await tela.aperta("Apagar este pedido…")
            #expect(tela.vozes.suffix(3) == [.nao, .pede, .nao])
            // Outro botão fecha a pergunta: o não de antes não vale para ela.
            try await tela.aperta("Pausar o registro")
            #expect(tela.registro.registro.pausado && tela.vozes.count == 5)
            try await tela.aperta("Apagar este pedido…")
            try await tela.aperta("Apagar")
            #expect(tela.vozes.suffix(2) == [.nao, .faixa])
            #expect(await tela.guarda.feitos == ["pausar", "apagar 12"])
            tela.registro.busca = "contrato"
            try await tela.assenta()
            try await tela.aperta("Limpar a busca")
            #expect(tela.vozes.last == .busca)
        }

        @Test("Quem sai enquanto o sim lê o arquivo não é puxado de volta")
        func saidaComDiscoPreso() async throws {
            let saidas: [(@MainActor (JanelaAberta) async throws -> Void, [VistaDoRegistro.Foco?])] = [
                ({ try await $0.aperta("08:12") }, []), ({ try await $0.digita("e") }, []),
                ({ try await $0.tecla("\u{1B}", 53) }, [.pede]),
            ]
            for (vez, (sai, depois)) in saidas.enumerated() {
                let tela = try await JanelaAberta(GuardaDaVista.cheio())
                try await tela.aperta("08:42")
                try await tela.aperta("Apagar este pedido…")
                await tela.guarda.prende()
                try await tela.aperta("Apagar")
                try await sai(tela)
                #expect(tela.registro.pergunta == nil && tela.vozes == [.nao] + depois, "\(vez)")
                #expect((tela.janela.firstResponder is NSTextView) == (vez == 1), "\(vez)")
                await tela.guarda.solta()
                try await tela.assenta()
                #expect(await tela.guarda.feitos == [])
            }
        }

        @Test(
            "Pelo teclado, espaço responde não, e outro pergunta de novo",
            .enabled(if: tecladoLigado))
        func focoDeVerdade() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            tela.registro.abre(12)
            try await tela.assenta()
            try await tela.aperta("Apagar este pedido…")
            #expect(tela.comFoco == ["Não apagar"])
            try await tela.tecla(" ", 49)
            #expect(tela.registro.pergunta == nil && tela.registro.aberto == 12)
            #expect(tela.comFoco == ["Apagar este pedido…"])
            try await tela.tecla(" ", 49)
            #expect(tela.registro.pergunta == .apagar(12))
            try await tela.aperta("Apagar tudo…")
            #expect(tela.comFoco == ["Não apagar"])
            #expect(await tela.guarda.feitos == [])
        }

        @Test(
            "Pelo teclado, tentar de novo não deixa o foco em cima do sim da primeira vez",
            .enabled(if: tecladoLigado), arguments: [false, true])
        func tentarDeNovoPeloTeclado(perguntaAberta: Bool) async throws {
            let tela = try await JanelaAberta(
                GuardaDaVista.vazio(respondeu: false),
                erroAoLer: perguntaAberta ? nil : GuardaDaVista.Quebrou())
            if perguntaAberta {
                await tela.guarda.quebra()
                await tela.registro.atualiza()
                try await tela.assenta()
                #expect(tela.vozes == [.titulo])
            }
            for _ in 0..<10 where tela.comFoco != ["Tentar de novo"] {
                try await tela.tecla("\t", 48)
            }
            // Uma falha deixa o foco onde está.
            try await tela.tecla(" ", 49)
            #expect(tela.comFoco == ["Tentar de novo"])
            await tela.guarda.conserta()
            try await tela.tecla(" ", 49)
            #expect(tela.registro.pergunta == .primeiraVez && tela.registro.tela == .aberta)
            #expect(tela.comFoco == ["Posso guardar o que você me pede?"])
            #expect(tela.vozes.last == .titulo)
            try await tela.tecla(" ", 49)
            #expect(await tela.guarda.feitos == [])
        }

        @Test("Pelo teclado, depois do sim o foco vai para a faixa", .enabled(if: tecladoLigado))
        func faixaPeloTeclado() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("Apagar tudo…")
            try await tela.aperta("Apagar tudo")
            #expect(tela.comFoco == ["Registro ligado"])
            try await tela.tecla(" ", 49)
            #expect(await tela.guarda.feitos == ["apagar tudo"])
        }

        @Test("Pelo teclado, pausar deixa o foco no botão, que agora volta", .enabled(if: tecladoLigado))
        func pausaPeloTeclado() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.vazio())
            for _ in 0..<10 where tela.comFoco != ["Pausar o registro"] {
                try await tela.tecla("\t", 48)
            }
            try await tela.tecla(" ", 49)
            #expect(tela.registro.registro.pausado && tela.comFoco == ["Voltar a guardar"])
            try await tela.tecla(" ", 49)
            #expect(await tela.guarda.feitos == ["pausar", "voltar"])
        }

        @Test("Pelo teclado, o botão guarda o foco enquanto o disco responde", .enabled(if: tecladoLigado))
        func focoComDiscoPreso() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            for _ in 0..<20 where tela.comFoco != ["Exportar…"] {
                try await tela.tecla("\t", 48)
            }
            await tela.guarda.prende()
            try await tela.tecla(" ", 49)
            #expect(tela.registro.ocupada && tela.comFoco == ["Exportar…"])
            await tela.guarda.solta()
            try await tela.assenta()
            #expect(tela.registro.pergunta == .exportar && tela.comFoco == ["Cancelar"])
        }

        @Test("Com a pergunta de apagar um aberta, a busca não perde o teclado na primeira letra")
        func buscaComPergunta() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            tela.registro.abre(12)
            await tela.registro.pede(.apagar(12))
            try await tela.assenta()
            try await tela.digita("e")
            #expect(tela.registro.busca == "e" && tela.registro.pergunta == nil)
            #expect(tela.janela.firstResponder is NSTextView)
        }

        @Test("O sim tem o peso do protótipo")
        func pesoDoSim() async {
            let casos: [(JanelaDoRegistro.Pergunta, Botao.Peso)] = [
                (.apagarTudo, .apaga), (.prazo(30), .apaga), (.exportar, .cheio),
            ]
            for (pergunta, peso) in casos {
                let janela = VistaDoRegistroTests.janela(GuardaDaVista(GuardaDaVista.cheio()))
                await janela.pede(pergunta)
                #expect(janela.pesoDoSim == peso)
            }
            let nova = VistaDoRegistroTests.janela(
                GuardaDaVista(GuardaDaVista.vazio(respondeu: false)))
            await nova.atualiza()
            #expect(nova.pesoDoSim == .leve)
        }

        @Test("O pedido com a marca explica a marca")
        func marca() async throws {
            let tela = try await JanelaAberta(GuardaDaVista.cheio())
            try await tela.aperta("08:18")
            #expect(tela.textos.contains("Este pedido parecia ter uma senha"))
            #expect(!tela.textos.contains("[oculto]"))
        }

        @Test("A letra da faixa contrasta com a cor dela")
        func letraDaFaixa() throws {
            let cores: [(JanelaDoRegistro.Sinal, [Int])] = [
                (.osso, [0x0D, 0x0F, 0x0D]), (.amarelo, [0x0D, 0x0F, 0x0D]),
                (.vermelho, [255, 255, 255]), (.pausa, [0xEC, 0xE8, 0xD8]),
            ]
            for (sinal, esperada) in cores {
                let cor = try #require(NSColor(Tom.letra(sinal)).usingColorSpace(.sRGB))
                let lida = [cor.redComponent, cor.greenComponent, cor.blueComponent]
                #expect(lida.map { Int(($0 * 255).rounded()) } == esperada, "\(sinal)")
            }
        }
    }
#endif
