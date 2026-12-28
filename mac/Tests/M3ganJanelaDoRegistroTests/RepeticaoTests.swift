#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import Testing

    @testable import M3ganJanelaDoRegistro

    /// Repetir o mesmo gesto num botão que não é um sim nunca vira um sim.
    @MainActor
    @Suite("Repetir um gesto na janela do registro", .serialized)
    struct RepeticaoTests {
        enum Gesto: String, CaseIterable {
            case espaco, retorno, clique, voz

            /// Sem a navegação por teclado, nenhum botão recebe espaço nem Return.
            static var possiveis: [Gesto] { BotoesTests.tecladoLigado ? allCases : [.clique, .voz] }
        }

        /// Uma tela, e os botões dela que não são um sim.
        struct Caso: CustomTestStringConvertible, Sendable {
            let nome: String
            var botoes: [String]
            var respondeu = true
            var pausado = false
            var aberto: Int64?
            var maisNova = false
            var vazio = false
            /// O arquivo não abre na primeira leitura, e abre na seguinte.
            var conserta = false
            /// O arquivo abre e não se lê.
            var danificado = false
            var pergunta: JanelaDoRegistro.Pergunta?
            var busca = ""

            var testDescription: String { nome }
        }

        /// Com `REPETICOES` no ambiente, todos os casos, o que leva alguns minutos. Sem ele, um botão
        /// de cada tela em que o gesto seguinte cairia perto de um sim.
        nonisolated static let casos =
            ProcessInfo.processInfo.environment["REPETICOES"] != nil
            ? todos
            : todos.filter { ["lista", "apagar um", "não abriu, sem resposta", "não abriu, pausado"].contains($0.nome) }
                .map { caso in
                    var curto = caso
                    curto.botoes = [caso.botoes.first { $0.hasSuffix("…") } ?? caso.botoes[0]]
                    return curto
                }

        nonisolated static let todos = [
            Caso(
                nome: "lista",
                botoes: ["08:12", "Apagar tudo…", "Exportar…", "Pausar o registro"]),
            Caso(
                nome: "lista pausada", botoes: ["08:12", "Apagar tudo…", "Exportar…"], pausado: true),
            Caso(nome: "pedido aberto", botoes: ["Apagar este pedido…"], aberto: 10),
            Caso(nome: "busca vazia", botoes: ["Limpar a busca"], busca: "contrato"),
            Caso(
                nome: "apagar um", botoes: ["Não apagar", "08:18", "Apagar tudo…", "Exportar…", "Pausar o registro"],
                pergunta: .apagar(10)),
            Caso(nome: "apagar tudo", botoes: ["Não apagar"], pergunta: .apagarTudo),
            Caso(
                nome: "apagar tudo, pausado", botoes: ["Não apagar"], pausado: true,
                pergunta: .apagarTudo),
            Caso(nome: "exportar", botoes: ["Cancelar"], pergunta: .exportar),
            Caso(nome: "prazo", botoes: ["Manter o prazo de hoje"], pergunta: .prazo(30)),
            Caso(
                nome: "prazo, pausado", botoes: ["Manter o prazo de hoje"], pausado: true,
                pergunta: .prazo(30)),
            Caso(
                nome: "não abriu, pausado", botoes: ["Tentar de novo"], pausado: true, conserta: true),
            Caso(
                nome: "versão mais nova, pausado", botoes: ["Tentar de novo"], pausado: true,
                maisNova: true, conserta: true),
            Caso(nome: "não abriu", botoes: ["Tentar de novo"], conserta: true),
            Caso(
                nome: "não abriu, sem resposta", botoes: ["Tentar de novo"], respondeu: false,
                vazio: true, conserta: true),
            Caso(
                nome: "danificado", botoes: ["Tentar de novo", "Apagar tudo…"], danificado: true),
            Caso(
                nome: "danificado, apagar tudo", botoes: ["Não apagar"], danificado: true,
                pergunta: .apagarTudo),
            Caso(
                nome: "danificado, que volta pausado", botoes: ["Tentar de novo"], pausado: true,
                conserta: true, danificado: true),
            Caso(nome: "primeira vez", botoes: ["Não guardar"], respondeu: false, vazio: true),
        ]

        private func abre(_ caso: Caso, para gesto: Gesto) async throws -> JanelaAberta {
            let dados = caso.vazio
                ? GuardaDaVista.vazio(respondeu: caso.respondeu)
                : GuardaDaVista.cheio(pausado: caso.pausado)
            let erro: any Error =
                if caso.danificado {
                    GuardaDaVista.danificado
                } else if caso.maisNova {
                    VersaoMaisNova()
                } else {
                    GuardaDaVista.Quebrou()
                }
            // Só o clique conta com a espera do clique duplo. Quem repete uma tecla devagar passa dela.
            let tela = try await JanelaAberta(
                dados, erroAoLer: caso.conserta || caso.danificado ? erro : nil,
                cliqueDuplo: gesto == .clique ? 1000 : 0)
            if case .apagar(let id) = caso.pergunta { tela.registro.abre(id) }
            if let id = caso.aberto { tela.registro.abre(id) }
            if let pergunta = caso.pergunta { await tela.registro.pede(pergunta) }
            tela.registro.busca = caso.busca.isEmpty ? tela.registro.busca : caso.busca
            if caso.conserta { await tela.guarda.conserta() }
            try await tela.assenta()
            return tela
        }

        /// O que muda quando um botão faz efeito. "Tentar de novo" pode só ler outra vez.
        private func estado(_ tela: JanelaAberta) async -> String {
            let registro = tela.registro
            return "\(registro.tela) \(String(describing: registro.pergunta)) \(registro.busca) "
                + "\(String(describing: registro.aberto)) \(await tela.guarda.feitos) "
                + "\(await tela.guarda.leituras)"
        }

        /// O gesto uma vez no botão, e mais três onde ele deixou a pessoa.
        private func repete(_ gesto: Gesto, no botao: String, de tela: JanelaAberta) async throws {
            let quadro = try #require(tela.quadro(botao))
            let antes = await estado(tela)
            var vozes = tela.vozes.count
            switch gesto {
            case .espaco, .retorno:
                // Achar o foco percorre a janela inteira: uma vez por Tab.
                let e = { (foco: [String]) in
                    foco.first.map { $0 == botao || $0.contains(botao + ",") } == true
                }
                var caminho = [tela.comFoco]
                while !e(caminho.last!), caminho.count <= 40 {
                    try await tela.tecla("\t", 48)
                    caminho.append(tela.comFoco)
                }
                try #require(e(caminho.last!), "o teclado não chega a \(botao): \(caminho)")
                vozes = tela.vozes.count
                for vez in 0..<4 {
                    try await gesto == .espaco ? tela.tecla(" ", 49) : tela.tecla("\r", 36)
                    // Return não aperta botão. O espaço, sim.
                    if vez == 0, gesto == .espaco { #expect(await estado(tela) != antes, "\(botao)") }
                }
            case .clique:
                // Nos dois cantos de cada lado e no meio: o botão seguinte pode cobrir só uma ponta.
                for ponto in [
                    NSPoint(x: quadro.midX, y: quadro.midY),
                    NSPoint(x: quadro.minX + 4, y: quadro.minY + 4),
                    NSPoint(x: quadro.maxX - 4, y: quadro.minY + 4),
                    NSPoint(x: quadro.minX + 4, y: quadro.maxY - 4),
                    NSPoint(x: quadro.maxX - 4, y: quadro.maxY - 4),
                ] {
                    try await tela.clica(em: ponto)
                    try await tela.clica(em: ponto)
                }
            case .voz:
                try await tela.aperta(botao)
                #expect(await estado(tela) != antes, "\(botao)")
                for _ in 0..<3 {
                    // Sem ordem da janela, o VoiceOver continua no botão ou no que ficou no lugar dele.
                    if tela.vozes.count == vozes {
                        try await tela.clica(em: NSPoint(x: quadro.midX, y: quadro.midY))
                    } else {
                        try await tela.apertaOnde(tela.vozes.last ?? nil)
                    }
                }
            }
        }

        @Test(
            "Nenhuma repetição autoriza guardar, apagar nem encurtar o prazo", arguments: casos,
            Gesto.possiveis)
        func repetir(caso: Caso, gesto: Gesto) async throws {
            for botao in caso.botoes {
                let tela = try await abre(caso, para: gesto)
                try await repete(gesto, no: botao, de: tela)
                let feitos = await tela.guarda.feitos
                // Devagar, o botão da pausa liga e desliga, e o nome dele diz o que o toque seguinte faz.
                let alterna = botao == "Pausar o registro" && gesto != .clique
                let proibidos = feitos.filter {
                    $0 == "responder true" || $0.hasPrefix("apagar") || $0.hasPrefix("prazo")
                        || $0 == "voltar" && !alterna
                }
                #expect(proibidos == [], "\(gesto.rawValue) em \(botao)")
                #expect(tela.copias == [], "\(gesto.rawValue) em \(botao)")
            }
        }
    }
#endif
