import Foundation

/// O que a janela do registro mostra e o que cada botão faz. Quem desenha só lê e chama.
@MainActor
public final class JanelaDoRegistro {
    public enum Tela: Sendable { case abrindo, semAcesso, versaoMaisNova, aberta }

    /// O que espera a resposta da pessoa. Só `responde` faz o que ela pergunta.
    public enum Pergunta: Equatable, Sendable {
        case primeiraVez, apagar(Int64), apagarTudo, exportar, prazo(Int)
    }

    public struct Aviso: Equatable, Sendable {
        public let texto: String
        public let falhou: Bool
    }

    public private(set) var tela = Tela.abrindo { didSet { aoMudar?() } }
    public private(set) var registro = Registro(
        pedidos: [], totais: [], pausado: false, prazo: 90, respondeu: false, falhas: 0)
    public private(set) var pergunta: Pergunta? { didSet { aoMudar?() } }
    public private(set) var aviso: Aviso? { didSet { aoMudar?() } }
    /// O pedido com os detalhes à vista.
    public private(set) var aberto: Int64? { didSet { aoMudar?() } }
    /// Uma ação espera o disco. Até ela acabar, nenhuma outra começa.
    public private(set) var ocupada = false { didSet { aoMudar?() } }
    public var busca = "" {
        didSet {
            if busca != oldValue {
                (aberto, aviso) = (nil, nil)
                largaOPedido()
            }
        }
    }
    /// A pausa que não foi gravada acaba quando o app fecha.
    public private(set) var pausaSoAteFechar = false { didSet { aoMudar?() } }
    public var aoMudar: (() -> Void)?

    let calendario: Calendar
    let agora: () -> Date
    private let guarda: any GuardaDoRegistro
    /// Os pedidos que a pergunta contou, um por um: se sai um e entra outro, ela também volta.
    private var contados: Set<Int64> = []
    var somem: Int { contados.count }
    /// A pessoa voltou para a janela com uma pergunta aberta, e a leitura ficou para depois dela.
    private var faltaLer = false

    public init(
        guarda: any GuardaDoRegistro, calendario: Calendar = .autoupdatingCurrent,
        agora: @escaping () -> Date = Date.init
    ) {
        (self.guarda, self.calendario, self.agora) = (guarda, calendario, agora)
    }

    /// Ao abrir a janela, ao voltar para ela e no "Tentar de novo". Não mexe numa pergunta aberta: lê
    /// quando ela acabar.
    public func atualiza() async {
        guard pergunta == nil || pergunta == .primeiraVez else { return faltaLer = true }
        await ocupa { _ = await self.le() }
    }

    public func abre(_ id: Int64) {
        (aberto, aviso) = (aberto == id ? nil : id, nil)
        largaOPedido()
    }

    /// A pergunta de apagar um pedido vive dentro dele: se ele fecha, ela acaba, e é um não.
    private func largaOPedido() {
        guard case .apagar = pergunta else { return }
        pergunta = nil
        Task { await leOQueFalta() }
    }

    private func leOQueFalta() async {
        if faltaLer { await atualiza() }
    }

    public func pede(_ nova: Pergunta) async {
        guard pergunta == nil else { return }
        aviso = nil
        await ocupa {
            if case .apagar(let id) = nova { self.aberto = id }
            guard await self.le() else {
                // Para quem escolheu o prazo, este já era o sim.
                if case .prazo = nova { self.falhou(nova) }
                return
            }
            guard self.pergunta == nil else { return }
            self.contados = self.quais(nova)
            switch nova {
            // Sem pedido vencido, mudar o prazo não apaga nada, e não há o que perguntar.
            case .prazo where self.somem == 0: _ = await self.faz(nova)
            case .apagar where self.somem == 0:
                self.aviso = Aviso(texto: Textos.jaNaoEstava, falhou: false)
            // O pedido fechou durante a leitura, ou a busca o esconde: vale como não.
            case .apagar(let id)
            where self.aberto != id || !self.achados.contains { $0.id == id }: break
            default: self.pergunta = nova
            }
        }
    }

    /// O não de qualquer pergunta. Na primeira vez, "Não guardar" também é uma resposta.
    public func desiste() async {
        guard pergunta == .primeiraVez else {
            pergunta = nil
            return await leOQueFalta()
        }
        await ocupa { await self.responde(guardar: false) }
    }

    /// O sim. Devolve o texto da cópia quando a pergunta era exportar.
    @discardableResult
    public func confirma() async -> String? {
        guard let pergunta else { return nil }
        var copia: String?
        await ocupa {
            if pergunta == .primeiraVez { return await self.responde(guardar: true) }
            let ditos = self.contados
            guard await self.le() else {
                if self.pergunta == pergunta { self.falhou(pergunta) }
                return self.pergunta = nil
            }
            // Um não que chegou durante a leitura ainda vale.
            guard self.pergunta == pergunta else { return }
            self.contados = self.quais(pergunta)
            switch pergunta {
            case .apagar where self.somem == 0:
                self.pergunta = nil
                return self.aviso = Aviso(texto: Textos.jaNaoEstava, falhou: false)
            case .prazo where self.somem == 0: break
            // Os pedidos mudaram desde a pergunta: ela volta com a conta nova, e nada é apagado.
            default: guard self.contados == ditos else { return }
            }
            self.pergunta = nil
            copia = await self.faz(pergunta)
        }
        return copia
    }

    public func pausa() async {
        let gravou = await controla(certo: nil, errado: Textos.pausaSoNaMemoria) {
            try await $0.pausar()
        }
        if let gravou { pausaSoAteFechar = !gravou }
    }

    public func voltaAGuardar() async {
        let gravou = await controla(certo: Textos.voltou, errado: Textos.naoVoltou) {
            try await $0.voltarAGuardar()
        }
        if gravou == true { pausaSoAteFechar = false }
    }

    /// O que aconteceu com o arquivo da cópia, que quem salva é a janela.
    public func salvou(_ arquivo: String?) {
        aviso = arquivo.map { Aviso(texto: Textos.copia(salvaEm: $0), falhou: false) }
            ?? Aviso(texto: Textos.naoExportou, falhou: true)
    }

    /// Vale a conta do registro: o pedido vence no instante em que completa o prazo.
    private func quais(_ pergunta: Pergunta) -> Set<Int64> {
        let hora = agora()
        let pedidos = registro.pedidos.filter { pedido in
            switch pergunta {
            case .apagar(let id): pedido.id == id
            case .prazo(let dias): pedido.quando <= hora.addingTimeInterval(-86400 * Double(dias))
            case .apagarTudo, .exportar: true
            case .primeiraVez: false
            }
        }
        return Set(pedidos.map(\.id))
    }

    private func faz(_ pergunta: Pergunta) async -> String? {
        let errado = falha(pergunta)
        switch pergunta {
        case .apagar(let id):
            aberto = nil
            let apagou = await tenta(certo: Textos.apagouUm, errado: errado) {
                try await $0.apagar(id)
            }
            if !apagou, aberto == nil { aberto = id }
        case .apagarTudo:
            (aberto, busca) = (nil, "")
            await tenta(certo: Textos.apagouTudo, errado: errado) { try await $0.apagarTudo() }
        case .prazo(let dias):
            await tenta(certo: Textos.mudou(oPrazoPara: dias), errado: errado) {
                try await $0.mudarPrazo(dias: dias)
            }
        case .exportar:
            do { return try await guarda.exportar() } catch { falhou(pergunta) }
        case .primeiraVez: break
        }
        return nil
    }

    private func falha(_ pergunta: Pergunta) -> String {
        switch pergunta {
        case .primeiraVez: Textos.naoGravouAResposta
        case .apagar: Textos.naoApagouUm
        case .apagarTudo: Textos.naoApagouTudo
        case .exportar: Textos.naoExportou
        case .prazo: Textos.naoMudouOPrazo
        }
    }

    private func falhou(_ pergunta: Pergunta) {
        aviso = Aviso(texto: falha(pergunta), falhou: true)
    }

    private func responde(guardar: Bool) async {
        // A mesma falha de novo é um aviso novo.
        aviso = nil
        await tenta(certo: nil, errado: falha(.primeiraVez)) {
            try await $0.responder(guardar: guardar)
        }
    }

    /// Se a ordem foi gravada. `nil` quando ela nem saiu.
    private func controla(
        certo: String?, errado: String, _ acao: @Sendable (any GuardaDoRegistro) async throws -> Void
    ) async -> Bool? {
        guard tela == .aberta, pergunta == nil else { return nil }
        var gravou: Bool?
        await ocupa {
            // O aviso de antes sai primeiro: a mesma falha de novo é um aviso novo.
            self.aviso = nil
            gravou = await self.tenta(certo: certo, errado: errado, acao)
        }
        return gravou
    }

    /// Faz e lê de novo, para a janela mostrar o que ficou no arquivo, e não o que ela pediu.
    @discardableResult
    private func tenta(
        certo: String?, errado: String, _ acao: @Sendable (any GuardaDoRegistro) async throws -> Void
    ) async -> Bool {
        var novo = certo.map { Aviso(texto: $0, falhou: false) }
        var gravou = true
        do { try await acao(guarda) } catch {
            (novo, gravou) = (Aviso(texto: errado, falhou: true), false)
        }
        _ = await le()
        aviso = novo
        return gravou
    }

    private func le() async -> Bool {
        faltaLer = false
        do {
            registro = try await guarda.ler()
            pergunta = registro.respondeu ? (pergunta == .primeiraVez ? nil : pergunta) : .primeiraVez
            tela = .aberta
            return true
        } catch {
            tela = error is VersaoMaisNova ? .versaoMaisNova : .semAcesso
            return false
        }
    }

    private func ocupa(_ trabalho: () async -> Void) async {
        guard !ocupada else { return }
        ocupada = true
        await trabalho()
        ocupada = false
        await leOQueFalta()
    }
}
