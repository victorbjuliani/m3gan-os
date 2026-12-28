#if canImport(AppKit)
    import Foundation
    import M3ganRegistro

    /// Um registro inventado, na memória, para desenhar cada estado do protótipo.
    actor GuardaDaVista: GuardaDoRegistro {
        struct Quebrou: Error {}

        var registro: Registro
        private(set) var erroAoLer: (any Error)?
        let falhaAoMudar: Bool
        private(set) var feitos: [String] = []
        private(set) var leituras = 0
        private var prender = false
        private var presa: CheckedContinuation<Void, Never>?

        /// O arquivo que abre, mas não se lê.
        static let danificado = Danificado(
            pedidos: nil, temTotais: true, pausado: false, respondeu: true, prazo: 90)

        func conserta() { erroAoLer = nil }
        func quebra() { erroAoLer = Quebrou() }
        func falhou() { registro.falhas += 1 }
        func some(_ id: Int64) { registro.pedidos.removeAll { $0.id == id } }

        /// Um pedido que entra enquanto a pessoa pensa.
        func entra() {
            registro.pedidos.insert(
                Pedido(
                    id: 13, quando: Self.agora, origem: .voz, texto: "abre o Word", apps: [],
                    passos: 1, resultado: .semConfirmacao, duracao: 1, custo: 0, leuDeFora: false),
                at: 0)
        }

        /// A próxima leitura fica presa até `solta`.
        func prende() { prender = true }
        func solta() {
            presa?.resume()
            presa = nil
        }

        init(_ registro: Registro, erroAoLer: (any Error)? = nil, falhaAoMudar: Bool = false) {
            (self.registro, self.erroAoLer) = (registro, erroAoLer)
            self.falhaAoMudar = falhaAoMudar
        }

        func ler() async throws -> Registro {
            leituras += 1
            if prender {
                prender = false
                await withCheckedContinuation { presa = $0 }
            }
            if let erroAoLer { throw erroAoLer }
            return registro
        }
        private func muda(_ nome: String, _ acao: (inout Registro) -> Void) throws {
            if falhaAoMudar { throw Quebrou() }
            feitos.append(nome)
            acao(&registro)
        }
        func responder(guardar: Bool) async throws {
            try muda("responder \(guardar)") { ($0.respondeu, $0.pausado) = (true, !guardar) }
        }
        func apagar(_ id: Int64) async throws {
            try muda("apagar \(id)") { $0.pedidos.removeAll { $0.id == id } }
        }
        func apagarTudo(vistos: [Int64]) async throws {
            try muda("apagar tudo") { ($0.pedidos, $0.totais, $0.ilegiveis) = ([], [], []) }
        }
        func apagarSemVer() async throws {
            try muda("apagar sem ver") { ($0.pedidos, $0.totais) = ([], []) }
            erroAoLer = nil
        }
        func exportar() async throws -> String { "{}" }
        func pausar() async throws { try muda("pausar") { $0.pausado = true } }
        func voltarAGuardar() async throws { try muda("voltar") { $0.pausado = false } }
        func mudarPrazo(dias: Int, vistos: [Int64], ilegiveis: Int) async throws { try muda("prazo \(dias)") { $0.prazo = dias } }

        static let agora = Date(timeIntervalSince1970: 1_798_113_600)  // 24/12/2026, 9h em São Paulo

        static func cheio(pausado: Bool = false, falhas: Int = 0) -> Registro {
            func pedido(
                _ id: Int64, _ horas: Double, _ texto: String, _ app: String,
                _ resultado: Pedido.Resultado, _ passos: Int, _ duracao: Double, _ custo: Int?,
                origem: Pedido.Origem = .voz, corrige: Int64? = nil, nota: Pedido.Nota? = nil,
                trabalho: String? = nil
            ) -> Pedido {
                Pedido(
                    id: id, quando: agora.addingTimeInterval(-3600 * horas), origem: origem,
                    texto: texto, apps: [app], passos: passos, resultado: resultado,
                    duracao: duracao, custo: custo, leuDeFora: id != 10, corrige: corrige,
                    nota: nota, trabalho: trabalho)
            }
            return Registro(
                pedidos: [
                    pedido(
                        12, 0.3, "responder o e-mail da Marina Duarte confirmando a reunião de quinta",
                        "Microsoft Outlook", .semConfirmacao, 4, 56.6, 7_300, nota: .boa,
                        trabalho: "Proposta Farol"),
                    pedido(
                        11, 0.7, "[oculto]", "Safari", .recusado, 0,
                        2.1, 1_100, origem: .texto),
                    pedido(
                        10, 0.8, "abre o Outlook", "Microsoft Outlook", .semConfirmacao, 1, 0.4, 0),
                    pedido(
                        9, 15, "não, é a planilha de novembro", "Microsoft Excel", .semConfirmacao,
                        3, 31, 5_200, corrige: 8),
                    pedido(
                        8, 15.1, "somar a coluna de despesas da planilha", "Microsoft Excel",
                        .parado, 2, 18.3, 4_900, nota: .ruim),
                    pedido(
                        6, 23.5, "criar um slide com os três números do mês",
                        "Microsoft PowerPoint", .travou, 6, 134, 31_200, origem: .outroPrograma),
                    pedido(
                        5, 24 * 36, "resumir os e-mails novos", "Microsoft Outlook",
                        .semConfirmacao, 2, 24.9, 8_600),
                    pedido(
                        4, 24 * 65, "escrever um parágrafo de abertura no Word", "Microsoft Word",
                        .semConfirmacao, 3, 22.4, 6_400, origem: .texto),
                ],
                totais: [
                    Total(mes: "2026-09", pedidos: 30, passos: 100, duracao: 1000, custo: 210_000, semCusto: 0),
                    Total(mes: "2026-09", pedidos: 11, passos: 18, duracao: 80, custo: nil, semCusto: 11),
                    Total(mes: "2026-08", pedidos: 26, passos: 73, duracao: 660, custo: 140_000, semCusto: 0),
                ], pausado: pausado, prazo: 90, respondeu: true, falhas: falhas)
        }

        static func vazio(pausado: Bool = false, respondeu: Bool = true) -> Registro {
            Registro(
                pedidos: [], totais: [], pausado: pausado, prazo: 90, respondeu: respondeu,
                falhas: 0)
        }
    }
#endif
