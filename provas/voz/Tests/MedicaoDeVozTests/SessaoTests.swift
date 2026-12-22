import Foundation
import Testing

@testable import MedicaoDeVoz

/// Substituto do macOS: responde o que o teste mandar e guarda o que a sessão pediu.
@MainActor
private final class OuvinteFalso: Ouvinte, Gravacao {
    var consultas: [Reconhecedor: Consulta] = [
        .speechTranscriber: Consulta(.speechTranscriber, disponivel: true, portugues: .instalado),
        .dictationTranscriber: Consulta(.dictationTranscriber, disponivel: true, portugues: .instalado),
    ]
    var liberaMicrofone = true
    var erroAoInstalar: (any Error)?
    var erroAoPreparar: (any Error)?
    var erroAoAbrir: (any Error)?
    var erroAoFechar: (any Error)?
    var antesDeInstalar: () async -> Void = {}
    var aoAbrir: () -> Void = {}
    var antesDePedir: () async -> Void = {}
    var antesDePreparar: () async -> Void = {}
    var antesDeFechar: () async -> Void = {}
    var instalados: [Reconhecedor] = []
    var preparados: [Reconhecedor] = []
    var descartes = 0
    var pedidos = 0
    var receber: @MainActor (Aviso) -> Void = { _ in }

    func instalarIdioma() {
        consultas[.speechTranscriber] = Consulta(.speechTranscriber, disponivel: true, portugues: .instalado)
    }

    func consultar(_ reconhecedor: Reconhecedor) async -> Consulta { consultas[reconhecedor]! }
    func instalar(_ reconhecedor: Reconhecedor) async throws {
        instalados.append(reconhecedor)
        await antesDeInstalar()
        if let erroAoInstalar { throw erroAoInstalar }
    }
    func pedirMicrofone() async -> Bool {
        pedidos += 1
        await antesDePedir()
        return liberaMicrofone
    }
    func preparar(_ reconhecedor: Reconhecedor, avisar: @escaping @MainActor (Aviso) -> Void) async throws
        -> any Gravacao
    {
        preparados.append(reconhecedor)
        receber = avisar
        await antesDePreparar()
        if let erroAoPreparar { throw erroAoPreparar }
        return self
    }
    func abrirMicrofone() throws {
        aoAbrir()
        if let erroAoAbrir { throw erroAoAbrir }
    }
    func fecharMicrofone() async throws {
        await antesDeFechar()
        if let erroAoFechar { throw erroAoFechar }
    }
    func descartar() { descartes += 1 }
}

private struct ErroQualquer: LocalizedError { var errorDescription: String? { "erro 42" } }

@MainActor
@Suite("Sessão de medição")
struct SessaoTests {
    private let ouvinte = OuvinteFalso()
    private let relogio = Relogio()
    private let sessao: Sessao

    private final class Relogio { var agora = ContinuousClock.now }

    init() {
        let relogio = relogio
        sessao = Sessao(ouvinte: ouvinte, agora: { relogio.agora })
    }

    private func passar(_ tempo: Duration) { relogio.agora += tempo }

    /// Diz a frase atual: 0,4 s até a primeira palavra e 0,25 s entre soltar o botão e o texto final.
    private func dizer(_ texto: String, primeira: Duration = .milliseconds(400)) async {
        sessao.apertar()
        passar(primeira)
        ouvinte.receber(.trecho(texto, final: false))
        passar(.seconds(2))
        ouvinte.antesDeFechar = { [ouvinte, relogio] in
            ouvinte.receber(.trecho(texto, final: true))
            relogio.agora += .milliseconds(250)
        }
        await sessao.soltar()
    }

    // MARK: Escolha do reconhecedor

    @Test("Usa o SpeechTranscriber quando ele serve")
    func principal() async {
        await sessao.abrir()
        #expect(sessao.escolhido == .speechTranscriber)
        #expect(ouvinte.preparados == [.speechTranscriber])
        #expect(sessao.fase == .pronta)
        #expect(sessao.consultas.map(\.reconhecedor) == [.speechTranscriber, .dictationTranscriber])
    }

    @Test("Cai para o DictationTranscriber sem o recurso ou sem o idioma", arguments: [
        Consulta(.speechTranscriber, disponivel: false, portugues: .instalado),
        Consulta(.speechTranscriber, disponivel: true, portugues: .naoAceito),
    ])
    func reserva(consulta: Consulta) async {
        ouvinte.consultas[.speechTranscriber] = consulta
        await sessao.abrir()
        #expect(sessao.escolhido == .dictationTranscriber)
        #expect(ouvinte.preparados == [.dictationTranscriber])
        await dizer(sessao.frase)
        #expect(sessao.medidas[0]?.reconhecedor == .dictationTranscriber)
    }

    @Test("Modelo por instalar não troca o reconhecedor: oferece instalar")
    func modeloPorInstalar() async {
        ouvinte.consultas[.speechTranscriber] = Consulta(
            .speechTranscriber, disponivel: true, portugues: .faltaInstalar)
        await sessao.abrir()
        #expect(sessao.fase == .faltaModelo)
        #expect(ouvinte.preparados.isEmpty)
        ouvinte.antesDeInstalar = { [ouvinte] in ouvinte.instalarIdioma() }
        await sessao.instalar()
        #expect(ouvinte.instalados == [.speechTranscriber])
        #expect(sessao.fase == .pronta)
        #expect(sessao.consultas[0].descricao.hasSuffix("idioma instalado"))
    }

    @Test("Sem nenhum reconhecedor em português, explica e deixa tentar de novo")
    func nenhum() async {
        let consultas = ouvinte.consultas
        for tipo in Reconhecedor.allCases {
            ouvinte.consultas[tipo] = Consulta(tipo, disponivel: true, portugues: .naoAceito)
        }
        await sessao.abrir()
        #expect(sessao.fase == .falhou(.semPortugues))
        #expect(ouvinte.preparados.isEmpty)
        #expect(ouvinte.pedidos == 0)
        #expect(!sessao.podeAvancar)
        ouvinte.consultas = consultas
        await sessao.abrir()
        #expect(sessao.fase == .pronta)
    }

    @Test("Falha ao instalar aparece com o motivo e volta a oferecer")
    func falhaAoInstalar() async {
        ouvinte.consultas[.speechTranscriber] = Consulta(
            .speechTranscriber, disponivel: true, portugues: .faltaInstalar)
        ouvinte.erroAoInstalar = ErroQualquer()
        await sessao.abrir()
        await sessao.instalar()
        #expect(sessao.fase == .falhou(.instalacao("erro 42")))
        #expect(!sessao.podeAvancar)
        await sessao.abrir()
        #expect(sessao.fase == .faltaModelo)
    }

    @Test("A tela diz o que cada reconhecedor oferece", arguments: [
        (Consulta(.speechTranscriber, disponivel: false, portugues: .naoAceito), "não funciona neste Mac"),
        (Consulta(.speechTranscriber, disponivel: true, portugues: .naoAceito), "não aceita português do Brasil"),
        (Consulta(.speechTranscriber, disponivel: true, portugues: .faltaInstalar), "aceita português do Brasil, falta instalar o idioma"),
        (Consulta(.speechTranscriber, disponivel: true, portugues: .instalado), "aceita português do Brasil, idioma instalado"),
    ])
    func descricao(consulta: Consulta, texto: String) {
        #expect(consulta.descricao == "SpeechTranscriber: \(texto)")
    }

    // MARK: Medição

    @Test("Mede o tempo até a primeira palavra e do fim da fala ao texto final")
    func tempos() async throws {
        await sessao.abrir()
        await dizer(sessao.frase)
        #expect(sessao.fase == .medida)
        let medida = try #require(sessao.medidas[0])
        #expect(medida.segundosAtePrimeiraPalavra == 0.4)
        #expect(medida.segundosAteTextoFinal == 0.25)
        #expect(medida.erroPorPalavra == 0)
        #expect(!medida.mudaOComando)
        #expect(medida.reconhecedor == .speechTranscriber)
    }

    @Test("Cada frase e cada repetição contam o tempo do zero")
    func temposDepoisDaPrimeira() async throws {
        await sessao.abrir()
        await dizer(sessao.frase)
        await sessao.avancar()
        await dizer(sessao.frase, primeira: .milliseconds(700))
        #expect(try #require(sessao.medidas[1]).segundosAtePrimeiraPalavra == 0.7)
        await sessao.abrir()
        await dizer(sessao.frase, primeira: .milliseconds(900))
        #expect(try #require(sessao.medidas[1]).segundosAtePrimeiraPalavra == 0.9)
        await sessao.avancar()
        await dizer("")
        #expect(sessao.fase == .falhou(.nadaOuvido))
    }

    @Test("O que chega depois da medida não muda a tela nem a conta")
    func avisoDepoisDaMedida() async {
        await sessao.abrir()
        await dizer(sessao.frase)
        ouvinte.receber(.trecho(" extra", final: true))
        ouvinte.receber(.falha(.trocaDeMicrofone))
        #expect(sessao.fase == .medida)
        #expect(sessao.texto == sessao.frase)
        #expect(ouvinte.descartes == 1)
    }

    @Test("Trecho vazio não conta como primeira palavra")
    func trechoVazio() async throws {
        await sessao.abrir()
        sessao.apertar()
        passar(.milliseconds(100))
        ouvinte.receber(.trecho(" .", final: false))
        passar(.milliseconds(500))
        ouvinte.receber(.trecho("abre", final: false))
        passar(.milliseconds(500))
        ouvinte.receber(.trecho("abre o Excel", final: true))
        await sessao.soltar()
        #expect(try #require(sessao.medidas[0]).segundosAtePrimeiraPalavra == 0.6)
    }

    @Test("Soma os trechos finais e troca o provisório")
    func trechos() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("abri", final: false))
        ouvinte.receber(.trecho("abre ", final: true))
        ouvinte.receber(.trecho("os", final: false))
        #expect(sessao.texto == "abre os")
        ouvinte.receber(.trecho("o Excel", final: true))
        #expect(sessao.texto == "abre o Excel")
    }

    @Test("Trechos finais colados viram palavras separadas")
    func trechosColados() async throws {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("Abre", final: true))
        ouvinte.receber(.trecho("o Excel", final: true))
        #expect(sessao.texto == "Abre o Excel")
        await sessao.soltar()
        #expect(try #require(sessao.medidas[0]).erros == 0)
    }

    @Test("Provisório que não virou final fica fora da conta")
    func provisorioSemFinal() async throws {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("abre o Excel ", final: true))
        ouvinte.receber(.trecho("agora", final: false))
        await sessao.soltar()
        #expect(try #require(sessao.medidas[0]).erros == 0)
    }

    @Test("Só provisório, sem nenhum final, é falha e não erro de 100%")
    func soProvisorio() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("abre o Excel", final: false))
        await sessao.soltar()
        #expect(sessao.fase == .falhou(.nadaOuvido))
        #expect(sessao.medidas[0] == nil)
    }

    @Test("Repetir a frase troca a medida e conta a tentativa")
    func repetirFrase() async throws {
        await sessao.abrir()
        await dizer("fecha o Word")
        #expect(try #require(sessao.medidas[0]).mudaOComando)
        await sessao.abrir()
        #expect(sessao.fase == .pronta)
        #expect(sessao.texto.isEmpty)
        await dizer(sessao.frase)
        #expect(try #require(sessao.medidas[0]).mudaOComando == false)
        // A repetição que falha mantém a medida e entra na contagem.
        await sessao.abrir()
        await dizer("")
        let linha = sessao.relatorio(macOS: "26.1.0", picoDeMemoriaMB: 1).frases[0]
        #expect(linha.medida != nil)
        #expect(linha.tentativas == 3)
    }

    @Test("Repetir e Próxima só ficam ligados quando fazem sentido")
    func botoesPorFase() async {
        func conferir(_ fase: Sessao.Fase, repetir: Bool, avancar: Bool) {
            #expect(sessao.fase == fase)
            #expect(sessao.podeRepetir == repetir, "\(fase)")
            #expect(sessao.podeAvancar == avancar, "\(fase)")
            #expect(sessao.podeFalar == (fase == .pronta || fase == .gravando), "\(fase)")
            #expect(sessao.podeConversar == [.pronta, .medida, .terminada].contains(fase), "\(fase)")
        }
        ouvinte.consultas[.speechTranscriber] = Consulta(
            .speechTranscriber, disponivel: true, portugues: .faltaInstalar)
        ouvinte.antesDePedir = { conferir(.verificando, repetir: false, avancar: false) }
        ouvinte.antesDeInstalar = { [ouvinte] in
            conferir(.instalando, repetir: false, avancar: false)
            ouvinte.instalarIdioma()
        }
        ouvinte.antesDePreparar = { conferir(.preparando, repetir: false, avancar: false) }
        ouvinte.antesDeFechar = { [ouvinte] in
            conferir(.transcrevendo, repetir: true, avancar: false)
            ouvinte.receber(.trecho("abre", final: true))
        }
        await sessao.abrir()
        conferir(.faltaModelo, repetir: false, avancar: false)
        await sessao.instalar()
        conferir(.pronta, repetir: false, avancar: false)
        sessao.apertar()
        conferir(.gravando, repetir: false, avancar: false)
        await sessao.soltar()
        conferir(.medida, repetir: true, avancar: true)
        ouvinte.antesDeFechar = {}
        while sessao.fase != .terminada, sessao.podeAvancar {
            await sessao.avancar()
            sessao.apertar()
            await sessao.soltar()
        }
        conferir(.terminada, repetir: false, avancar: false)
    }

    @Test("Passa pelas dez frases e termina")
    func dezFrases() async {
        await sessao.abrir()
        for frase in roteiro {
            #expect(sessao.frase == frase)
            await dizer(frase)
            await sessao.avancar()
        }
        #expect(sessao.fase == .terminada)
        #expect(sessao.medidas.count == 10)
        #expect(ouvinte.preparados.count == 10)
    }

    @Test("O botão só grava com tudo pronto, e soltar só vale gravando")
    func botaoForaDeHora() async {
        sessao.apertar()
        #expect(sessao.fase == .verificando)
        await sessao.abrir()
        await sessao.soltar()
        #expect(sessao.fase == .pronta)
        #expect(sessao.tentativas[0] == nil)

        sessao.apertar()
        sessao.apertar()
        #expect(sessao.tentativas[0] == 1)
        ouvinte.receber(.trecho(sessao.frase, final: true))
        var fechamentos = 0
        ouvinte.antesDeFechar = { [ouvinte, sessao] in
            fechamentos += 1
            ouvinte.antesDeFechar = { fechamentos += 1 }
            await sessao.soltar()
            sessao.apertar()
        }
        await sessao.soltar()
        await sessao.soltar()
        sessao.apertar()
        #expect(fechamentos == 1)
        #expect(sessao.fase == .medida)
        #expect(sessao.tentativas[0] == 1)
    }

    // MARK: Falhas

    @Test("Sem permissão de microfone, explica; liberada, segue")
    func semPermissao() async {
        ouvinte.liberaMicrofone = false
        await sessao.abrir()
        #expect(sessao.fase == .falhou(.semPermissao))
        #expect(ouvinte.preparados.isEmpty)
        ouvinte.liberaMicrofone = true
        await sessao.abrir()
        #expect(sessao.fase == .pronta)
    }

    @Test("Troca de microfone no meio interrompe, explica e deixa repetir")
    func trocaDeMicrofone() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("abre", final: false))
        ouvinte.receber(.falha(.trocaDeMicrofone))
        #expect(sessao.fase == .falhou(.trocaDeMicrofone))
        #expect(ouvinte.descartes == 1)
        await sessao.soltar()
        #expect(sessao.medidas[0] == nil)
        await sessao.abrir()
        #expect(sessao.fase == .pronta)
        #expect(sessao.frase == roteiro[0])
        let relatorio = sessao.relatorio(macOS: "26.1.0", picoDeMemoriaMB: 1)
        #expect(relatorio.frases[0].tentativas == 1)
        #expect(relatorio.tabela.contains("| Abre o Excel | 1 | não medida |"))
    }

    @Test("Troca durante a transcrição também não vira medida")
    func trocaDepoisDeSoltar() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("abre o Excel", final: true))
        ouvinte.antesDeFechar = { [ouvinte] in ouvinte.receber(.falha(.trocaDeMicrofone)) }
        await sessao.soltar()
        #expect(sessao.fase == .falhou(.trocaDeMicrofone))
        #expect(sessao.medidas[0] == nil)
    }

    @Test("Erro do cancelamento não encobre a falha que já apareceu")
    func erroDepoisDaFalha() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.antesDeFechar = { [ouvinte] in ouvinte.receber(.falha(.trocaDeMicrofone)) }
        ouvinte.erroAoFechar = CancellationError()
        await sessao.soltar()
        #expect(sessao.fase == .falhou(.trocaDeMicrofone))
    }

    @Test("A segunda falha da mesma tentativa não troca a explicação")
    func segundaFalha() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.falha(.trocaDeMicrofone))
        ouvinte.receber(.falha(.reconhecimento("cancelado")))
        #expect(sessao.fase == .falhou(.trocaDeMicrofone))
    }

    @Test("Repetir durante a transcrição descarta a tentativa presa")
    func repetirPresa() async {
        await sessao.abrir()
        sessao.apertar()
        ouvinte.receber(.trecho("abre o Excel", final: true))
        ouvinte.antesDeFechar = { [ouvinte, sessao] in
            #expect(sessao.podeRepetir)
            await sessao.abrir()
            #expect(ouvinte.descartes == 1)
        }
        await sessao.soltar()
        #expect(sessao.fase == .pronta)
        #expect(sessao.medidas[0] == nil)
    }

    @Test("Só avança com a frase medida ou com uma falha que não impede a próxima")
    func avancarForaDeHora() async {
        await sessao.avancar()
        #expect(sessao.indice == 0)
        #expect(!sessao.podeRepetir)
        ouvinte.liberaMicrofone = false
        await sessao.abrir()
        #expect(sessao.podeRepetir)
        await sessao.avancar()
        #expect(sessao.fase == .falhou(.semPermissao))
        ouvinte.liberaMicrofone = true
        await sessao.abrir()
        #expect(!sessao.podeRepetir)
        await sessao.avancar()
        #expect(sessao.indice == 0)
        await dizer("")
        #expect(sessao.podeRepetir)
        await sessao.avancar()
        #expect(sessao.indice == 1)
        await dizer(sessao.frase)
        #expect(sessao.podeRepetir)
        #expect(sessao.relatorio(macOS: "26.0.0", picoDeMemoriaMB: 1).frases[0].medida == nil)
    }

    @Test("Aviso atrasado da tentativa anterior é ignorado")
    func avisoAtrasado() async {
        await sessao.abrir()
        let antigo = ouvinte.receber
        await sessao.abrir()
        sessao.apertar()
        antigo(.trecho("fecha", final: true))
        antigo(.falha(.trocaDeMicrofone))
        #expect(sessao.texto.isEmpty)
        #expect(sessao.fase == .gravando)
    }

    @Test("Verificação antiga que termina depois não derruba a gravação nova")
    func verificacaoAtrasada() async {
        ouvinte.antesDePedir = { [ouvinte, sessao] in
            ouvinte.antesDePedir = {}
            await sessao.abrir()
            sessao.apertar()
        }
        await sessao.abrir()
        #expect(sessao.fase == .gravando)
        #expect(ouvinte.preparados.count == 1)
    }

    @Test("Instalar fora de hora não faz nada")
    func instalarForaDeHora() async {
        await sessao.abrir()
        await sessao.instalar()
        #expect(ouvinte.instalados.isEmpty)
        #expect(ouvinte.preparados.count == 1)
    }

    @Test("Instalação antiga que termina ou falha depois não derruba a gravação nova", arguments: [false, true])
    func instalacaoAtrasada(comErro: Bool) async {
        let instalado = ouvinte.consultas[.speechTranscriber]
        ouvinte.consultas[.speechTranscriber] = Consulta(
            .speechTranscriber, disponivel: true, portugues: .faltaInstalar)
        ouvinte.antesDeInstalar = { [ouvinte, sessao] in
            ouvinte.consultas[.speechTranscriber] = instalado
            await sessao.abrir()
            sessao.apertar()
            if comErro { ouvinte.erroAoInstalar = ErroQualquer() }
        }
        await sessao.abrir()
        await sessao.instalar()
        #expect(sessao.fase == .gravando)
        #expect(ouvinte.descartes == 0)
    }

    @Test("Falha avisada enquanto o microfone abre não é coberta pela gravação")
    func falhaAoAbrir() async {
        await sessao.abrir()
        ouvinte.aoAbrir = { [ouvinte] in ouvinte.receber(.falha(.semMicrofone)) }
        sessao.apertar()
        #expect(sessao.fase == .falhou(.semMicrofone))
    }

    @Test("Preparo antigo que termina ou falha depois não mexe na tentativa nova", arguments: [false, true])
    func preparoAtrasado(comErro: Bool) async {
        ouvinte.antesDePreparar = { [ouvinte, sessao] in
            ouvinte.antesDePreparar = {}
            await sessao.abrir()
            sessao.apertar()
            if comErro { ouvinte.erroAoPreparar = ErroQualquer() }
        }
        await sessao.abrir()
        #expect(sessao.fase == .gravando)
        // O preparo antigo que deu certo é descartado, e o novo fica.
        #expect(ouvinte.descartes == (comErro ? 0 : 1))
    }

    @Test("Silêncio explica e não vira medida")
    func silencio() async {
        await sessao.abrir()
        await dizer("  ")
        #expect(sessao.fase == .falhou(.nadaOuvido))
        #expect(sessao.medidas[0] == nil)
    }

    @Test("Erro ao preparar, abrir ou fechar chega à tela com o motivo")
    func erros() async {
        ouvinte.erroAoPreparar = ErroQualquer()
        await sessao.abrir()
        #expect(sessao.fase == .falhou(.reconhecimento("erro 42")))

        ouvinte.erroAoPreparar = nil
        ouvinte.erroAoAbrir = Falha.semMicrofone
        await sessao.abrir()
        sessao.apertar()
        #expect(sessao.fase == .falhou(.semMicrofone))

        ouvinte.erroAoAbrir = nil
        ouvinte.erroAoFechar = ErroQualquer()
        await sessao.abrir()
        sessao.apertar()
        await sessao.soltar()
        #expect(sessao.fase == .falhou(.reconhecimento("erro 42")))
    }

    @Test("Cada falha tem uma explicação própria com o próximo passo")
    func mensagens() {
        let falhas: [Falha] = [
            .semPermissao, .semPortugues, .instalacao("x"), .semMicrofone, .trocaDeMicrofone, .nadaOuvido,
            .reconhecimento("x"), .trocaDeAparelho, .semVoz,
        ]
        #expect(Set(falhas.map(\.mensagem)).count == falhas.count)
        for falha in falhas { #expect(falha.mensagem.contains("de novo")) }
        #expect(Falha.semPermissao.mensagem.contains("Privacidade e Segurança"))
        #expect(Falha.instalacao("erro 42").mensagem.contains("erro 42"))
        #expect(Falha.reconhecimento("erro 42").mensagem.contains("erro 42"))
    }

    // MARK: Relatório

    @Test("O relatório traz os campos pedidos e nenhuma palavra fora do roteiro")
    func relatorio() async throws {
        await sessao.abrir()
        await dizer("fecha o segredo")
        let relatorio = sessao.relatorio(macOS: "26.1.0", picoDeMemoriaMB: 87)
        #expect(relatorio.erroPorPalavra == 2.0 / 3.0)
        #expect(relatorio.frases.map(\.frase) == roteiro)

        let json = try relatorio.json()
        #expect(!json.contains("segredo"))
        let lido = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        #expect(Set(lido.keys) == ["macOS", "picoDeMemoriaMB", "erroPorPalavra", "frases"])
        #expect(lido["picoDeMemoriaMB"] as? Int == 87)
        let frase = (lido["frases"] as! [[String: Any]])[0]
        #expect(Set(frase.keys) == ["frase", "tentativas", "medida"])
        let medida = frase["medida"] as! [String: Any]
        #expect(medida["reconhecedor"] as? String == "SpeechTranscriber")
        #expect(Set(medida.keys) == [
            "reconhecedor", "palavras", "erros", "erroPorPalavra", "palavrasErradas", "mudaOComando",
            "segundosAtePrimeiraPalavra", "segundosAteTextoFinal",
        ])

        let tabela = relatorio.tabela
        #expect(!tabela.contains("segredo"))
        #expect(tabela.contains("macOS 26.1.0, pico de memória do app de 87 MB.\nErro por palavra no total: 67%."))
        #expect(tabela.contains("| Abre o Excel | 1 | 67% | sim | 0,40 s | 0,25 s | SpeechTranscriber |"))
        #expect(tabela.contains("| \(roteiro[1]) | 0 | não medida | | | | |"))
    }

    @Test("O erro total soma as palavras de todas as frases medidas")
    func erroTotal() async {
        await sessao.abrir()
        await dizer("fecha o segredo")
        await sessao.avancar()
        await dizer("abre o Claude e cola a planilha")
        #expect(sessao.relatorio(macOS: "26.1.0", picoDeMemoriaMB: 1).erroPorPalavra == 0.3)
    }

    @Test("Erro que não muda o comando sai como não na tabela")
    func tabelaSemMudanca() async {
        await sessao.abrir()
        await dizer("abra o Excel")
        #expect(sessao.relatorio(macOS: "26.1.0", picoDeMemoriaMB: 1).tabela.contains("| 33% | não |"))
    }

    @Test("Sem nenhuma frase medida, o erro geral fica vazio")
    func relatorioVazio() async {
        await sessao.abrir()
        let relatorio = sessao.relatorio(macOS: "26.1.0", picoDeMemoriaMB: 1)
        #expect(relatorio.erroPorPalavra == nil)
        #expect(relatorio.tabela.contains("Nenhuma frase medida"))
    }
}
