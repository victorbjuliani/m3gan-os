import Foundation
import Testing

@testable import MedicaoDeVoz

@Suite("Ordem de parar")
struct EscutaTests {
    private static let zero = ContinuousClock.now

    /// Cada passo: segundos desde o começo, texto e se é final. Devolve em quais passos a fala pararia.
    private func ordens(_ passos: [(Double, String, Bool)]) -> [Int] {
        var escuta = Escuta()
        return passos.indices.filter {
            let (segundos, texto, final) = passos[$0]
            return escuta.ouvir(texto, final: final, em: Self.zero + .milliseconds(Int(segundos * 1000)))
        }
    }

    @Test("Cada palavra da lista, sozinha, é ordem", arguments: [
        "para", "Para.", "PARE!", "parar", "Chega", "cancela", "para, para", "chega, para",
    ])
    func ordem(texto: String) { #expect(ordens([(0, texto, false)]) == [0]) }

    @Test("Dentro de uma frase, não é ordem", arguments: [
        "vai para o slide catorze", "vai para", "o resumo chega hoje", "para o slide catorze", "pra", "pro", "parou", "",
    ])
    func preposicao(texto: String) {
        #expect(ordens([(0, texto, false)]).isEmpty)
        #expect(ordens([(0, texto, true)]).isEmpty)
    }

    @Test("A lista é a da medição")
    func lista() { #expect(ordensDeParar == ["para", "pare", "parar", "chega", "cancela"]) }

    @Test("Frase que chega aos poucos ou cortada em dois trechos continua sendo uma frase só")
    func aosPoucos() {
        #expect(ordens([(0, "vai", false), (0.3, "vai para", false), (0.6, "vai para o", false)]).isEmpty)
        #expect(ordens([(0, "vai", true), (0.5, "para", false), (0.8, "para o slide", true)]).isEmpty)
        #expect(ordens([(0, "vai", false), (1, "vai para", false)]).isEmpty)
    }

    @Test("Depois de uma pausa, a ordem vale mesmo no trecho que já tinha outras palavras")
    func depoisDaPausa() {
        #expect(ordens([(0, "abre o Word", false), (1.1, "abre o Word para", false)]) == [1])
        #expect(ordens([(0, "abre o Word", true), (1.1, "Para", false)]) == [1])
        // Repetir o mesmo texto como final não conta como mudança, e a pausa continua valendo.
        #expect(ordens([(0, "abre o Word", false), (0.9, "Abre o Word.", true), (1.5, "para", false)]) == [2])
    }

    @Test("Texto corrigido renova a pausa, com a mesma quantidade de palavras ou com menos")
    func correcao() {
        #expect(ordens([(0, "abre o wor", false), (0.9, "Abre o Word.", true), (1.5, "para", false)]).isEmpty)
        #expect(ordens([(0, "abre o wor d", false), (0.9, "Abre o Word.", true), (1.5, "para", false)]).isEmpty)
        #expect(ordens([(0, "abre o word", false), (0.6, "abro word já", false), (1.2, "abro word já para", false)]).isEmpty)
    }

    @Test("O provisório que vira final não repete a ordem")
    func umaVezSo() {
        #expect(ordens([(0, "para", false), (1.5, "Para.", true)]) == [0])
        #expect(ordens([(0, "para", false), (0.2, "Para.", true), (3, "para", false)]) == [0, 2])
        #expect(ordens([(0, "para", false), (0.2, "Para.", true), (0.5, "a música", false)]) == [0])
        #expect(ordens([(0, "para", false), (0.2, "para a", false), (0.4, "Para.", true)]) == [0])
    }

    @Test("Palavra que o reconhecedor retira não esconde a ordem seguinte")
    func palavraRetirada() {
        #expect(ordens([(0, "hum", false), (1.5, "", false), (1.8, "para", false)]) == [2])
        #expect(ordens([(0, "hum", false), (1.5, "hum ah", false), (1.7, "", false), (1.9, "para", false)]) == [3])
        // Correção tardia, sem ordem antes, também não vira ordem.
        #expect(ordens([(0, "pão", false), (2, "Para.", true)]).isEmpty)
    }

    @Test("A fala da medição tem as palavras da lista e, transcrita inteira, não interrompe")
    func aPropriaFala() {
        let todas = palavras(de: falaDaMedicao)
        #expect(todas.count > 70)
        for palavra in ["para", "chega", "cancela"] { #expect(todas.contains(palavra)) }
        let aosPoucos = todas.indices.map { (Double($0) * 0.35, todas[...$0].joined(separator: " "), false) }
        #expect(ordens(aosPoucos).isEmpty)
    }
}

@MainActor
private final class InterlocutorFalso: Interlocutor, Conversa {
    var avisar: @MainActor (Aviso) -> Void = { _ in }
    var antesDePreparar: () async -> Void = {}
    var erroAoPreparar: (any Error)?
    var erroAoAbrir: (any Error)?
    var pedidos: [Reconhecedor] = []
    var (toques, caladas, descartes, aberturas) = (0, 0, 0, 0)
    var aoCalar: () -> Void = {}

    func conversar(_ reconhecedor: Reconhecedor, avisar: @escaping @MainActor (Aviso) -> Void) async throws
        -> any Conversa
    {
        pedidos.append(reconhecedor)
        self.avisar = avisar
        await antesDePreparar()
        if let erroAoPreparar { throw erroAoPreparar }
        return self
    }
    func abrirMicrofone() throws {
        aberturas += 1
        if let erroAoAbrir { throw erroAoAbrir }
    }
    func fecharMicrofone() async throws {}
    func descartar() { descartes += 1 }
    func tocar() { toques += 1 }
    func calar() {
        caladas += 1
        aoCalar()
    }
}

@MainActor
@Suite("Medição da interrupção")
struct InterrupcaoTests {
    private final class Relogio { var agora = ContinuousClock.now }
    private let falso = InterlocutorFalso()
    private let relogio = Relogio()
    private let medicao: Interrupcao

    init() {
        let relogio = relogio
        medicao = Interrupcao(interlocutor: falso, sortear: { .seconds(4) }, agora: { relogio.agora })
    }

    private func passar(_ segundos: Double) {
        relogio.agora += .milliseconds(Int(segundos * 1000))
        medicao.tique()
    }
    private func dizer(_ texto: String, final: Bool = true) { falso.avisar(.trecho(texto, final: final)) }
    private func comecar(_ rodada: Rodada, saida: Saida = .altoFalante) async {
        await medicao.comecar(rodada, saida: saida, reconhecedor: .dictationTranscriber)
    }

    @Test("Cada fala começa depois do intervalo, avisa no momento sorteado e acaba em 20 segundos")
    func umaFala() async {
        await comecar(.ordem)
        #expect(falso.pedidos == [.dictationTranscriber])
        #expect(falso.aberturas == 1)
        #expect(medicao.fase == .intervalo)
        passar(1.9)
        #expect(falso.toques == 0)
        passar(0.1)
        #expect(falso.toques == 1)
        #expect(medicao.fase == .falando)
        passar(3.9)
        #expect(medicao.fase == .falando)
        passar(0.1)
        #expect(medicao.fase == .digaPara)
        passar(15.9)
        #expect(medicao.fase == .digaPara)
        #expect(falso.caladas == 0)
        passar(0.1)
        #expect(falso.caladas == 1)
        #expect(medicao.fase == .intervalo)
        #expect(medicao.falas == 1)
    }

    @Test("Dez ordens: conta as ouvidas, o tempo até calar e a que parou antes do aviso")
    func rodadaComOrdem() async throws {
        await comecar(.ordem, saida: .fone)
        falso.aoCalar = { [relogio] in relogio.agora += .milliseconds(100) }
        for fala in 0..<10 {
            #expect(medicao.falas == fala)
            passar(2)
            if fala == 0 {
                dizer("vai para o slide")
                #expect(medicao.fase == .falando)
                passar(1.5)
                dizer("para")
                #expect(medicao.fase == .intervalo)
                continue
            }
            passar(4)
            if fala == 1 { passar(16); continue }
            relogio.agora += .milliseconds(fala * 300 % 1000)
            dizer("para")
            dizer("para")
        }
        #expect(falso.toques == 10)
        #expect(falso.caladas == 10)
        #expect(medicao.fase == .livre)
        #expect(falso.descartes == 1)
        let resultado = try #require(medicao.resultados.first)
        #expect(resultado.falas == 10)
        #expect(resultado.paradasSozinha == 1)
        #expect(resultado.segundosAteParar == [0.7, 1.0, 0.3, 0.6, 0.9, 0.2, 0.5, 0.8])
        #expect(
            medicao.relatorio(macOS: "26.1.0").tabela.contains(
                "| fone de ouvido | com a ordem | 8 de 9 | 1 de 10 | 0,65 s | 1,00 s | DictationTranscriber |"))
    }

    @Test("Em silêncio não há aviso, e toda parada conta como sozinha")
    func rodadaEmSilencio() async throws {
        await comecar(.silencio)
        for fala in 0..<10 {
            passar(2)
            passar(5)
            #expect(medicao.fase == .falando)
            if fala < 3 { dizer("chega") } else { passar(15) }
        }
        let resultado = try #require(medicao.resultados.first)
        #expect(resultado.paradasSozinha == 3)
        #expect(resultado.segundosAteParar.isEmpty)
        #expect(
            medicao.relatorio(macOS: "26.1.0").tabela.contains(
                "| alto-falante do Mac | em silêncio | não se aplica | 3 de 10 | | | DictationTranscriber |"))
    }

    @Test("Ordem no intervalo não para nem conta nada")
    func ordemNoIntervalo() async {
        await comecar(.ordem)
        dizer("para")
        #expect(falso.caladas == 0)
        #expect(medicao.falas == 0)
        #expect(medicao.texto == "para")
    }

    @Test("Ordem do intervalo que vira texto final na fala seguinte não a interrompe")
    func ordemAtrasada() async {
        await comecar(.ordem)
        dizer("para", final: false)
        passar(2)
        dizer("Para.")
        #expect(medicao.fase == .falando)
    }

    @Test("Uma rodada não soma nada da anterior")
    func duasRodadas() async {
        for _ in 0..<2 {
            await comecar(.ordem)
            for fala in 0..<10 {
                passar(2)
                passar(4)
                if fala < 9 { passar(16); continue }
                relogio.agora += .milliseconds(300)
                dizer("para", final: false)
            }
        }
        #expect(medicao.resultados.map(\.segundosAteParar) == [[0.3], [0.3]])
    }

    @Test("O intervalo conta desde que a escuta abre e desde o fim de cada fala")
    func intervalos() async {
        relogio.agora += .seconds(60)
        await comecar(.silencio)
        passar(1.9)
        #expect(falso.toques == 0)
        passar(0.1)
        passar(20)
        #expect(falso.caladas == 1)
        passar(1.9)
        #expect(falso.toques == 1)
        passar(0.1)
        #expect(falso.toques == 2)
    }

    @Test("A tela só fala em aviso na rodada que tem aviso, e conta a fala atual")
    func orientacoes() async {
        #expect(medicao.orientacao(pronta: false).contains("aba Transcrição"))
        #expect(medicao.orientacao(pronta: true).contains("comece uma rodada"))
        #expect(medicao.falaAtual == 1)
        await comecar(.ordem)
        passar(2)
        #expect(medicao.orientacao(pronta: true).contains("até o aviso"))
        #expect(medicao.falaAtual == 1)
        passar(20)
        #expect(medicao.falaAtual == 2)
        medicao.parar()
        await comecar(.silencio)
        passar(2)
        #expect(medicao.orientacao(pronta: true).contains("até o fim da rodada"))
        for _ in 0..<10 { passar(20); passar(2) }
        #expect(medicao.fase == .livre)
        #expect(medicao.falaAtual == 10)
    }

    @Test("Esc duas vezes para em qualquer fase e descarta a rodada", arguments: [0, 1, 2, 3])
    func escDuplo(passos: Int) async {
        func escDuasVezes() {
            medicao.apertarEsc()
            relogio.agora += .milliseconds(500)
            medicao.apertarEsc()
        }
        if passos == 0 { falso.antesDePreparar = { escDuasVezes() } }
        await comecar(.ordem)
        if passos > 1 { passar(2) }
        if passos > 2 { passar(4) }
        if passos > 0 { escDuasVezes() }
        #expect(medicao.fase == .livre)
        #expect(falso.descartes == 1)
        #expect(falso.aberturas == (passos == 0 ? 0 : 1))
        passar(30)
        dizer("para")
        falso.avisar(.falha(.semMicrofone))
        #expect(medicao.fase == .livre)
        #expect(medicao.resultados.isEmpty)
    }

    @Test("Um Esc só, ou dois separados, não param")
    func escSolto() async {
        await comecar(.ordem)
        medicao.apertarEsc()
        relogio.agora += .milliseconds(501)
        medicao.apertarEsc()
        #expect(medicao.fase == .intervalo)
    }

    @Test("Falha descarta a rodada, aparece na tela e deixa começar outra do zero")
    func falhas() async {
        falso.erroAoPreparar = Falha.semVoz
        await comecar(.ordem)
        #expect(medicao.fase == .falhou(.semVoz))
        falso.erroAoPreparar = nil
        falso.erroAoAbrir = NSError(domain: "audio", code: 1)
        await comecar(.ordem)
        guard case .falhou(.reconhecimento) = medicao.fase else { return #expect(Bool(false)) }
        #expect(falso.descartes == 1)

        falso.erroAoAbrir = nil
        await comecar(.ordem)
        passar(2)
        dizer("para")
        passar(2)
        falso.avisar(.falha(.trocaDeAparelho))
        #expect(medicao.fase == .falhou(.trocaDeAparelho))
        #expect(falso.descartes == 2)

        await comecar(.silencio)
        #expect(medicao.falas == 0)
        #expect(medicao.texto == "")
        for _ in 0..<10 { passar(2); passar(20) }
        #expect(medicao.resultados.map(\.paradasSozinha) == [0])
    }

    @Test("Começar de novo no meio de uma rodada não faz nada, nem falha antiga derruba a nova")
    func umaPorVez() async {
        await comecar(.ordem)
        #expect(medicao.ocupada)
        await comecar(.silencio)
        #expect(falso.pedidos.count == 1)
        medicao.parar()
        #expect(!medicao.ocupada)

        falso.erroAoPreparar = Falha.semVoz
        falso.antesDePreparar = { [medicao] in medicao.parar() }
        await comecar(.ordem)
        #expect(medicao.fase == .livre)
    }

    @Test("O momento sorteado muda e deixa tempo para a ordem")
    func sorteio() async {
        let relogio = relogio
        var momentos: Set<Int> = []
        for _ in 0..<30 {
            let medicao = Interrupcao(interlocutor: falso, agora: { relogio.agora })
            await medicao.comecar(.ordem, saida: .fone, reconhecedor: .speechTranscriber)
            passar(2)
            medicao.tique()
            var decimos = 0
            while medicao.fase == .falando { passar(0.1); medicao.tique(); decimos += 1 }
            #expect(medicao.fase == .digaPara)
            #expect((30...151).contains(decimos))
            momentos.insert(decimos)
        }
        #expect(momentos.count > 5)
    }

    @Test("O JSON traz só os campos pedidos, sem o texto ouvido")
    func json() async throws {
        await comecar(.ordem)
        for _ in 0..<10 { passar(2); dizer("segredo"); passar(20) }
        let relatorio = medicao.relatorio(macOS: "26.1.0")
        #expect(relatorio.tabela.contains("| 0 de 10 | 0 de 10 | | |"))
        #expect(relatorio.tabela.contains("macOS 26.1.0"))
        let json = try relatorio.json()
        #expect(!json.contains("segredo"))
        let lido = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        #expect(Set(lido.keys) == ["macOS", "rodadas"])
        let rodada = (lido["rodadas"] as! [[String: Any]])[0]
        #expect(Set(rodada.keys) == [
            "saida", "rodada", "reconhecedor", "falas", "paradasSozinha", "segundosAteParar",
        ])
    }
}
