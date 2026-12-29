import Foundation

/// O que a janela do registro mostra e o que cada botão faz. Quem desenha só lê e chama.
@MainActor
public final class JanelaDoRegistro {
    public enum Tela: Sendable { case abrindo, semAcesso, versaoMaisNova, danificado, aberta }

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
    /// O que ainda se sabe do arquivo, na tela `danificado`.
    private(set) var dano: Danificado?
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
    public var aoMudar: (() -> Void)?

    let calendario: Calendar
    let agora: () -> Date
    private let guarda: any GuardaDoRegistro
    struct Conta: Equatable {
        /// Um por um: se sai um e entra outro, a pergunta também volta. Num arquivo danificado, dois
        /// podem ter o mesmo número.
        var pedidos: [Int64] = []
        /// Quantos dos que não se leem saem com o prazo novo.
        var ilegiveis = 0
    }
    /// O que a pergunta disse que some.
    private(set) var contados = Conta()
    var somem: Int { contados.pedidos.count }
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
            _ = await self.le()
            guard self.cabe(nova) else {
                // Para quem escolheu o prazo, este já era o sim.
                if case .prazo = nova { self.falhou(nova) }
                return
            }
            guard self.pergunta == nil else { return }
            self.contados = self.quais(nova)
            switch nova {
            // Sem nada vencido, mudar o prazo não apaga nada, e não há o que perguntar.
            case .prazo where self.contados == Conta(): _ = await self.faz(nova)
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
            let (ditos, danoDito) = (self.contados, self.dano)
            _ = await self.le()
            guard self.cabe(pergunta) else {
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
            case .prazo where self.contados == Conta(): break
            // Os pedidos mudaram desde a pergunta, ou o que se sabe deles: ela volta com a conta
            // nova, e nada é apagado.
            default: guard self.contados == ditos, self.dano == danoDito else { return }
            }
            self.pergunta = nil
            copia = await self.faz(pergunta)
        }
        return copia
    }

    public func pausa() async {
        await controla(certo: nil, errado: Textos.pausaSoNaMemoria) { try await $0.pausar() }
    }

    public func voltaAGuardar() async {
        await controla(certo: Textos.voltou, errado: Textos.naoVoltou) {
            try await $0.voltarAGuardar()
        }
    }

    /// O que aconteceu com o arquivo da cópia, que quem salva é a janela.
    public func salvou(_ arquivo: String?) {
        aviso = arquivo.map { Aviso(texto: Textos.copia(salvaEm: $0), falhou: false) }
            ?? Aviso(texto: Textos.naoExportou, falhou: true)
    }

    /// Com o arquivo danificado, a única pergunta é a de apagar tudo.
    private func cabe(_ pergunta: Pergunta) -> Bool {
        tela == .aberta || (tela == .danificado && pergunta == .apagarTudo)
    }

    /// Se o "sim" à vista responde a uma pergunta. Se não, ele só tenta ler de novo.
    public var esperaResposta: Bool { pergunta.map(cabe) ?? false }

    /// Vale a conta do registro: o pedido vence no instante em que completa o prazo.
    private func quais(_ pergunta: Pergunta) -> Conta {
        if let dano { return Conta(pedidos: dano.pedidos ?? []) }
        let ids = registro.pedidos.map(\.id)
        switch pergunta {
        case .apagar(let id): return Conta(pedidos: ids.filter { $0 == id })
        case .prazo(let dias):
            let limite = agora().addingTimeInterval(-86400 * Double(dias))
            return Conta(
                pedidos: registro.pedidos.filter { $0.quando <= limite }.map(\.id),
                ilegiveis: registro.ilegiveis.filter { $0 <= limite }.count)
        case .apagarTudo, .exportar: return Conta(pedidos: ids)
        case .primeiraVez: return Conta()
        }
    }

    private func faz(_ pergunta: Pergunta) async -> String? {
        let (errado, vistos, ilegiveis) = (falha(pergunta), contados.pedidos, contados.ilegiveis)
        switch pergunta {
        case .apagar(let id):
            aberto = nil
            let apagou = await tenta(certo: Textos.apagouUm, errado: errado) {
                try await $0.apagar(id)
            }
            if !apagou, aberto == nil { aberto = id }
        case .apagarTudo:
            (aberto, busca) = (nil, "")
            let semVer = dano != nil && dano?.pedidos == nil
            await tenta(certo: Textos.apagouTudo, errado: errado, deNovo: pergunta) {
                if semVer { try await $0.apagarSemVer() } else { try await $0.apagarTudo(vistos: vistos) }
            }
        case .prazo(let dias):
            await tenta(certo: Textos.mudou(oPrazoPara: dias), errado: errado, deNovo: pergunta) {
                try await $0.mudarPrazo(dias: dias, vistos: vistos, ilegiveis: ilegiveis)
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

    private func controla(
        certo: String?, errado: String, _ acao: @Sendable (any GuardaDoRegistro) async throws -> Void
    ) async {
        guard tela == .aberta, pergunta == nil else { return }
        await ocupa {
            // O aviso de antes sai primeiro: a mesma falha de novo é um aviso novo.
            self.aviso = nil
            await self.tenta(certo: certo, errado: errado, acao)
        }
    }

    /// Faz e lê de novo, para a janela mostrar o que ficou no arquivo, e não o que ela pediu. Se os
    /// pedidos mudaram entre a leitura e a ordem, pergunta `deNovo`, com a conta nova.
    @discardableResult
    private func tenta(
        certo: String?, errado: String, deNovo: Pergunta? = nil,
        _ acao: @Sendable (any GuardaDoRegistro) async throws -> Void
    ) async -> Bool {
        var (novo, gravou) = (certo.map { Aviso(texto: $0, falhou: false) }, true)
        var mudou = false
        do { try await acao(guarda) } catch {
            (novo, gravou, mudou) = (Aviso(texto: errado, falhou: true), false, error is Mudou)
        }
        _ = await le()
        if mudou, let deNovo, cabe(deNovo), pergunta == nil {
            contados = quais(deNovo)
            // O que ia vencer já saiu sozinho, e mudar o prazo não apaga mais nada.
            if case .prazo = deNovo, contados == Conta() {
                _ = await faz(deNovo)
                return aviso?.falhou == false
            }
            (pergunta, novo) = (deNovo, nil)
        }
        aviso = novo
        return gravou
    }

    private func le() async -> Bool {
        faltaLer = false
        do {
            registro = try await guarda.ler()
            pergunta = registro.respondeu ? (pergunta == .primeiraVez ? nil : pergunta) : .primeiraVez
            (tela, dano) = (.aberta, nil)
            return true
        } catch {
            dano = error as? Danificado
            tela =
                dano != nil ? .danificado : error is VersaoMaisNova ? .versaoMaisNova : .semAcesso
            // A resposta volta a ser pedida quando o arquivo se ler.
            if dano != nil, pergunta == .primeiraVez { pergunta = nil }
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
