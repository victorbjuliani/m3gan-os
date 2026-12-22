import Foundation
import Observation

/// Tem as palavras da lista em frases comuns, para a rodada em silêncio testar a voz contra ela mesma.
public let falaDaMedicao = """
    Sua reunião com a equipe ficou para terça-feira, às dez da manhã. O convite vai para todos ainda hoje, e o \
    resumo chega por e-mail no fim da tarde. Separei três arquivos para você revisar antes disso. O primeiro traz \
    os números do mês, o segundo mostra o que falta para fechar o projeto, e o terceiro é a lista de compras para \
    o escritório. Se alguém cancela a presença, eu aviso você. A apresentação para o cliente também está pronta, \
    com quinze slides e um gráfico novo.
    """

/// Escuta contínua que também fala, com o cancelamento de eco ligado.
@MainActor
public protocol Conversa: Gravacao {
    func tocar()
    func calar()
}

@MainActor
public protocol Interlocutor: AnyObject {
    func conversar(_ reconhecedor: Reconhecedor, avisar: @escaping @MainActor (Aviso) -> Void) async throws
        -> any Conversa
}

/// Conduz dez falas por rodada e conta quantas foram interrompidas. O relógio da tela chama `tique`.
@MainActor
@Observable
public final class Interrupcao {
    public enum Fase: Hashable, Sendable {
        case livre, preparando, intervalo, falando, digaPara
        case falhou(Falha)
    }

    public static let falasPorRodada = 10
    static let duracao = Duration.seconds(20)
    static let intervalo = Duration.seconds(2)
    static let esperaDoEsc = Duration.milliseconds(500)

    public private(set) var fase = Fase.livre
    public private(set) var falas = 0
    public private(set) var texto = ""
    public private(set) var resultados: [ResultadoDaRodada] = []
    public var ocupada: Bool {
        switch fase {
        case .livre, .falhou: false
        default: true
        }
    }

    public var falaAtual: Int { min(falas + 1, Self.falasPorRodada) }

    /// O que a tela pede. `pronta` diz se o reconhecedor e o microfone já podem ser usados.
    public func orientacao(pronta: Bool) -> String {
        switch fase {
        case .livre where !pronta: "Termine a preparação na aba Transcrição antes de medir."
        case .livre: "Escolha a saída de som e comece uma rodada."
        case .preparando: "Preparando a voz e a escuta. Com esta janela na frente, Esc duas vezes cancela."
        case .intervalo: "A próxima fala já vai começar."
        case .falando where plano?.rodada == .silencio:
            "Fique em silêncio até o fim da rodada. Com esta janela na frente, Esc duas vezes interrompe a fala."
        case .falando: "Fique em silêncio até o aviso. Com esta janela na frente, Esc duas vezes interrompe a fala."
        case .digaPara: "Diga a ordem agora, na sua voz normal."
        case .falhou(let falha): falha.mensagem
        }
    }

    private var plano: (rodada: Rodada, saida: Saida, reconhecedor: Reconhecedor)?
    private var (sozinha, tempos) = (0, [Double]())
    private var escuta = Escuta()
    private var conversa: (any Conversa)?
    private var (desde, avisoEm): (ContinuousClock.Instant, ContinuousClock.Instant)
    private var momento = Duration.zero
    private var ultimoEsc: ContinuousClock.Instant?
    /// Muda quando uma rodada acaba. O que chega de uma rodada antiga é ignorado.
    private var vez = 0
    private let interlocutor: any Interlocutor
    private let sortear: () -> Duration
    private let agora: () -> ContinuousClock.Instant

    /// O aviso sai entre 3 e 15 segundos, e sobram pelo menos 5 para a ordem ser ouvida.
    public init(
        interlocutor: any Interlocutor, sortear: @escaping () -> Duration = { .milliseconds(.random(in: 3000...15000)) },
        agora: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        (self.interlocutor, self.sortear, self.agora) = (interlocutor, sortear, agora)
        (desde, avisoEm) = (agora(), agora())
    }

    public func comecar(_ rodada: Rodada, saida: Saida, reconhecedor: Reconhecedor) async {
        guard !ocupada else { return }
        let vez = encerrar()
        (plano, falas, sozinha, tempos, escuta, texto) = ((rodada, saida, reconhecedor), 0, 0, [], Escuta(), "")
        fase = .preparando
        do {
            let nova = try await interlocutor.conversar(reconhecedor) { [weak self] aviso in
                guard let self, vez == self.vez else { return }
                receber(aviso)
            }
            guard vez == self.vez else { return nova.descartar() }
            conversa = nova
            try nova.abrirMicrofone()
            (desde, fase) = (agora(), .intervalo)
        } catch { if vez == self.vez { falhar(error) } }
    }

    public func tique() {
        let passou = agora() - desde
        switch fase {
        case .intervalo where passou >= Self.intervalo:
            conversa?.tocar()
            (desde, momento, fase) = (agora(), sortear(), .falando)
        case .falando where passou >= Self.duracao, .digaPara where passou >= Self.duracao:
            conversa?.calar()
            terminarFala()
        case .falando where plano?.rodada == .ordem && passou >= momento:
            (avisoEm, fase) = (agora(), .digaPara)
        default: break
        }
    }

    /// Duas vezes seguidas, para a fala em qualquer fase e descarta a rodada.
    public func apertarEsc() {
        let agora = agora()
        if let ultimoEsc, agora - ultimoEsc <= Self.esperaDoEsc { parar() }
        ultimoEsc = agora
    }

    public func parar() {
        encerrar()
        fase = .livre
    }

    public func relatorio(macOS: String) -> RelatorioDaInterrupcao {
        RelatorioDaInterrupcao(macOS: macOS, rodadas: resultados)
    }

    private func receber(_ aviso: Aviso) {
        switch aviso {
        case .falha(let falha): falhar(falha)
        case .trecho(let trecho, let final):
            texto = trecho
            guard escuta.ouvir(trecho, final: final, em: agora()), fase == .falando || fase == .digaPara else { return }
            conversa?.calar()
            // Antes do aviso ninguém deu a ordem: a voz interrompeu a si mesma.
            if fase == .digaPara { tempos.append((agora() - avisoEm) / .seconds(1)) } else { sozinha += 1 }
            terminarFala()
        }
    }

    private func terminarFala() {
        falas += 1
        (desde, fase) = (agora(), .intervalo)
        guard falas == Self.falasPorRodada, let plano else { return }
        resultados.append(
            ResultadoDaRodada(
                saida: plano.saida, rodada: plano.rodada, reconhecedor: plano.reconhecedor, falas: falas,
                paradasSozinha: sozinha, segundosAteParar: tempos))
        parar()
    }

    private func falhar(_ erro: any Error) {
        encerrar()
        fase = .falhou(erro as? Falha ?? .reconhecimento(erro.localizedDescription))
    }

    @discardableResult
    private func encerrar() -> Int {
        conversa?.descartar()
        conversa = nil
        vez += 1
        return vez
    }
}
