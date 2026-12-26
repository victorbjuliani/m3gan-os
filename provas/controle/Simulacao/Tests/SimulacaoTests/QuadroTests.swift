import Foundation
import Leitura
import M3ganNucleo
import Testing

@testable import Simulacao

private let outlook = AppDoMac(nome: "Outlook", identidade: "com.microsoft.Outlook")
private let telas = [
    Monitor(nome: "principal", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900)),
    Monitor(nome: "monitor 2", lugar: Retangulo(x: 1440, y: 0, largura: 1920, altura: 1080)),
]
private let enviarNoOutlook = ElementoMostrado(
    papel: "botão", nome: "Enviar", detalhe: "Barra da mensagem",
    posicao: Posicao(de: Retangulo(x: 100, y: 50, largura: 20, altura: 10), em: telas))

private func proximo(
    _ acao: Acao = .clicar("Enviar"), _ alvo: ElementoMostrado? = enviarNoOutlook, motivos: [String] = []
) -> ProximoPasso {
    ProximoPasso(intencao: "enviar a resposta", acao: acao, alvo: alvo, motivos: motivos)
}

private func dados(_ quadro: Quadro?) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (quadro?.dados ?? []).map { ($0.nome, $0.valor) })
}

@Suite("O que a janela mostra")
struct QuadroTests {
    private static let previa = Momento.previa(PreviaDoEnvio(app: outlook, conteudo: .deTeste(), anterior: nil))
    private static let momentos: [Momento] = [
        previa, .envioTravado(outlook), .naoEnviou(outlook, jaFoi: false), .nadaVai(motivo: "Parei.", jaFoi: false), .lendo, .enviou(outlook), .pensando, .esperandoOApp, .passo(proximo()), .confirmar(proximo(motivos: ["Envia."])),
        .atalho(nil), .comandoSimples(.rolarLinhas(linhas: 9)), .limite, .semConfirmacao(motivo: nil), .parou(motivo: nil),
        .appBloqueado(outlook), .falhou(motivo: "Este app não está aberto."),
    ]
    private static let faltas: [FaltaParaSimular] = [.permissao, .esc, .chave, .teclado, .encerrada]

    private func todos() -> [Quadro] {
        let respostas: [(ProximoPasso?, String?)] = [(nil, nil), (proximo(), nil), (nil, "enviar")]
        let quadros = Self.momentos.flatMap { momento in
            respostas.compactMap { Quadro(momento, app: outlook, disseSim: $0.0, disseNao: $0.1) }
        }
        return quadros + Self.faltas.map { Quadro($0) }
    }

    @Test("Todo momento tem status, texto e uma saída, e nenhum diz que ela agiu ou terminou")
    func saidas() {
        #expect(todos().count == Self.momentos.count * 3 + Self.faltas.count)
        #expect(Quadro(.pronto, app: outlook) == nil)
        for quadro in todos() {
            #expect(!quadro.status.isEmpty && !quadro.botoes.isEmpty && !quadro.textos.isEmpty)
            #expect(quadro.titulo != nil || quadro.passo != nil || quadro.sinal == .amarelo)
            let titulos = [quadro.status, quadro.titulo, quadro.pergunta].compactMap { $0 }
            for texto in titulos + quadro.textos + quadro.pontos + quadro.botoes.map(\.texto) {
                let texto = texto.replacingOccurrences(of: "Não enviei nada", with: "Não")
                    .replacingOccurrences(of: "Enviei a janela ao Claude", with: "Foi")
                #expect(!texto.isEmpty && !texto.contains("—") && !texto.contains("  "), "\(texto)")
                for falso in ["cliquei", "escrevi", "enviei", "conclu", "terminei", "configurações", "faço o passo"] {
                    #expect(!texto.localizedCaseInsensitiveContains(falso), "\(texto)")
                }
            }
        }
    }

    @Test("Return não envia, não diz sim, não passa do teto de tentativas e não para")
    func semReturn() {
        for quadro in todos() {
            let principal = quadro.botoes[0].acao
            let perigosos: Set<Quadro.Acao> = [.aceitarEnvio, .dizerSim, .continuar, .parar]
            #expect(quadro.aceitaReturn == !perigosos.contains(principal), "\(quadro.status)")
        }
        #expect(todos().contains { $0.aceitaReturn } && todos().contains { !$0.aceitaReturn })
    }

    @Test("Vermelho é quando ela precisa da pessoa, e o Esc aparece onde há o que parar")
    func sinais() {
        let quadros = Self.momentos.compactMap { Quadro($0, app: outlook) }
        #expect(
            quadros.map(\.sinal) == [
                .vermelho, .vermelho, .osso, .osso, .amarelo, .amarelo, .amarelo, .amarelo, .osso, .vermelho, .osso, .osso, .vermelho, .osso, .osso,
                .vermelho, .vermelho,
            ])
        let semPassos = [false, false, true, true, true, true]
        #expect(quadros.map { $0.dicaDoEsc != nil } == [true, false, false, false, true, true] + [true, true, true, true, false, false, true, false, false, false, false])
        #expect(quadros.map(\.comPassos) == semPassos + [true, true, true, true, false, false, true, true, true, false, true])
        #expect(Self.faltas.allSatisfy { Quadro($0).sinal == .vermelho && Quadro($0).dicaDoEsc == nil })
    }

    @Test("O próximo passo traz a ação, o item, o lugar e o risco")
    func passo() {
        let quadro = Quadro(.passo(proximo()), app: outlook)
        #expect(quadro?.passo?.intencao == "enviar a resposta" && quadro?.pergunta == nil)
        #expect(
            quadro?.dados.map(\.nome) == ["Eu iria", "Achei", "Posição", "Risco"]
                && quadro?.dados.map(\.valor) == [
                    "clicar em “Enviar”", "botão “Enviar”, Barra da mensagem",
                    "110 pontos da esquerda e 55 do topo, no monitor principal", "Não pediria confirmação",
                ])
        let semAlvo = Quadro(.passo(proximo(.abrir("Agenda"), nil)), app: outlook)
        #expect(semAlvo?.dados.map(\.nome) == ["Eu iria", "Risco"])
        let noOutro = Posicao(de: Retangulo(x: 2444, y: 998, largura: 2, altura: 4), em: telas)
        let aoLado = ElementoMostrado(papel: "botão", nome: "Ok", detalhe: nil, posicao: noOutro)
        #expect(dados(Quadro(.passo(proximo(.clicar("x"), aoLado)), app: outlook))["Posição"] == "1.005 pontos da esquerda e 1.000 do topo, no monitor 2")
        let semNome = ElementoMostrado(papel: "campo", nome: "", detalhe: nil, posicao: nil)
        #expect(dados(Quadro(.passo(proximo(.clicar("x"), semNome)), app: outlook))["Achei"] == "campo")
    }

    @Test("A ação usa o nome de verdade do item, e não a marca que o modelo viu")
    func acoes() {
        func texto(_ acao: Acao, _ nome: String? = nil, _ detalhe: String? = nil) -> String {
            let alvo = nome.map { ElementoMostrado(papel: "campo", nome: $0, detalhe: detalhe, posicao: nil) }
            return proximo(acao, alvo).acaoEmTexto
        }
        #expect(texto(.clicar("Pagar [oculto1]"), "Pagar R$ 199,90") == "clicar em “Pagar R$ 199,90”")
        #expect(texto(.clicar("Abrir")) == "clicar em “Abrir”" && texto(.clicar("Abrir"), "") == "clicar em “Abrir”")
        #expect(texto(.abrir("Agenda")) == "abrir “Agenda”")
        #expect(texto(.escrever(alvo: "x", texto: "Oi"), "Rascunho", "Mensagem") == "escrever “Oi” em “Mensagem”")
        #expect(texto(.escrever(alvo: "x", texto: "Oi"), "Rascunho") == "escrever “Oi” em “Rascunho”")
        #expect(texto(.escrever(alvo: "x", texto: "Oi")) == "escrever “Oi” em “x”")
        #expect(texto(.apertar(["cmd", "n"])) == "apertar cmd + n")
        #expect(texto(.rolar(3)) == "descer a página" && texto(.rolar(-3)) == "subir a página")
    }

    @Test("A pergunta vem com os motivos, e o sim avisa que o passo é de verdade")
    func pergunta() {
        let quadro = Quadro(.confirmar(proximo(motivos: ["Envia a mensagem."])), app: outlook)
        #expect(quadro?.pergunta == "Posso clicar em “Enviar”?" && quadro?.motivos == ["Envia a mensagem."])
        #expect(quadro?.textos.count == 1 && quadro?.textos[0].contains("nada acontece no Outlook") == true)
        #expect(dados(quadro)["Risco"] == "Pediria a sua confirmação")
        let repetida = proximo(motivos: ["Envia.", "Já fiz isto uma vez: enviar a mensagem. Faço de novo?"])
        #expect(Quadro(.confirmar(repetida), app: outlook)?.textos.last?.contains("quem fez o passo foi você") == true)
        let depois = Quadro(.passo(proximo()), app: outlook, disseSim: proximo())
        // O sim de um passo não vale para outro que venha no lugar.
        for outro in [proximo(.clicar("Apagar")), ProximoPasso(intencao: "outra", acao: .clicar("Enviar"), alvo: nil, motivos: [])] {
            let trocado = Quadro(.passo(outro), app: outlook, disseSim: proximo())
            #expect(dados(trocado)["Risco"] == "Não pediria confirmação")
        }
        #expect(depois?.textos[0].contains("acontece de verdade") == true)
        #expect(dados(depois)["Risco"] == "Pediria a sua confirmação. Você disse sim.")
        #expect(Quadro(.passo(proximo()), app: outlook)?.textos[0].contains("Faça este passo no Outlook") == true)
    }

    @Test("Cada fim diz o que aconteceu e o que conferir")
    func fins() {
        let nao = Quadro(.parou(motivo: nil), app: outlook, disseNao: "enviar a resposta")
        #expect(nao?.textos[0].hasPrefix("O passo “enviar a resposta” ficou sem ser feito.") == true)
        #expect(Quadro(.parou(motivo: nil), app: outlook)?.titulo == "Parei a pedido seu")
        let risco = Quadro(.parou(motivo: "Parei porque sim."), app: outlook)
        #expect(risco?.titulo == "Parei antes do fim" && risco?.textos[0] == "Parei porque sim.")
        let fim = Quadro(.semConfirmacao(motivo: nil), app: outlook)
        #expect(fim?.titulo == "Os passos acabaram")
        #expect(fim?.textos == ["Esta versão ainda não confere se a tarefa terminou, então confira no Outlook."])
        let feito = Quadro(.parou(motivo: "Fiz isto e não vi o resultado: enviar. Confira."), app: outlook)
        #expect(feito?.titulo == "Não vi o resultado do passo" && feito?.textos.count == 1)
        #expect(feito?.textos[0].hasPrefix("Você fez o passo, e a janela não mostrou o resultado.") == true)
        // O nome do passo não conta como o que fazer.
        let semAvanco = "Tentei de dois jeitos e não consegui avançar. Parei neste passo: abrir “Confira outra vez.” na lista."
        let parada = Quadro(.parou(motivo: semAvanco), app: outlook)
        #expect(parada?.textos.first == "A tarefa não avançou. Parei neste passo: abrir “Confira outra vez.” na lista.")
        #expect(parada?.textos.count == 2)
        for motivo in ["Parei. Peça outra vez.", "Parei. Tente de novo.", "Parei. Peça de outro jeito ou faça esta parte você."] {
            #expect(Quadro(.parou(motivo: motivo), app: outlook)?.textos == [motivo])
        }
        let recusado = Quadro(.parou(motivo: "Parei."), app: outlook, disseNao: "enviar")
        #expect(recusado?.titulo == "Parei porque você diria não")
        let caiu = Quadro(.semConfirmacao(motivo: "A conexão caiu."), app: outlook)?.textos
        #expect(caiu?.count == 2 && caiu?[1].hasSuffix("A conexão caiu.") == true)
        #expect(Quadro(.pensando, app: outlook)?.textos[0].contains("janela do Outlook") == true)
        #expect(Quadro(.esperandoOApp, app: outlook)?.status == "Esperando o Outlook reagir")
        #expect(Quadro(.appBloqueado(agenda), app: outlook)?.textos[0].hasPrefix("O app Agenda está") == true)
    }

    @Test("Antes de enviar, diz que nada saiu. Depois, diz que a janela foi e o que o sim liberou")
    func envio() {
        let quadro = Quadro(Self.previa, app: agenda)
        #expect(quadro?.titulo == "Posso enviar esta janela ao Claude?" && quadro?.previa?.app == "Outlook")
        #expect(quadro?.textos.first == quadro?.previa?.explicacao)
        #expect(
            Self.momentos.compactMap { Quadro($0, app: outlook)?.lado } == ["Ainda não enviei", "Nada enviado", "Nada enviado"],
            "Só a prévia e o que ela não enviou dizem se algo saiu")
        #expect(quadro?.botoes.map(\.texto) == ["Enviar ao Claude", "Não enviar"] && quadro?.botoes.map(\.acao) == [.aceitarEnvio, .parar])
        #expect(Quadro(.lendo, app: outlook)?.textos == ["Estou lendo a janela do Outlook."])
        // Depois de um pedido que parou ou falhou, a janela já pode ter saído, e a prévia não diz o contrário.
        let outraVez = PreviaDoEnvio(app: outlook, conteudo: .deTeste(), jaFoi: true, anterior: nil)
        #expect(Quadro(.previa(outraVez), app: outlook)?.lado == nil)
        let foi = Quadro(.enviou(outlook), app: agenda)
        #expect(foi?.titulo == "Enviei a janela ao Claude" && foi?.pontos == [
                "Ler a janela", "Mostrar a prévia e receber o seu sim", "Decidir o próximo passo com o Claude", "Checar o risco",
            ])
        #expect(foi?.textos == ["As próximas janelas do Outlook vão sem prévia. Para voltar a ver antes, feche a simulação e abra de novo."])
    }

    @Test("Com o envio travado, o aviso não tem como enviar")
    func travado() {
        let nada = Quadro(.nadaVai(motivo: "Parei porque este app guarda senhas.", jaFoi: false), app: outlook)
        #expect(nada?.titulo == "Não enviei nada desta janela" && nada?.textos == ["Parei porque este app guarda senhas."])
        #expect(nada?.botoes.map(\.acao) == [.novoComando])
        let cancelada = Quadro(.naoEnviou(agenda, jaFoi: false), app: outlook)
        #expect(cancelada?.titulo == "Não enviei nada" && cancelada?.textos[0].contains("O Agenda continua sem o seu sim") == true)
        // Se alguma janela já pode ter saído, não diz que nada foi, nem que esta não foi: pode ser a mesma.
        let segunda = Quadro(.naoEnviou(agenda, jaFoi: true), app: outlook)
        #expect(segunda?.titulo == "Fechei a prévia sem enviar" && segunda?.lado == nil && segunda?.textos == cancelada?.textos)
        let naoPode = Quadro(.nadaVai(motivo: "Parei.", jaFoi: true), app: outlook)
        #expect(naoPode?.lado == nil && naoPode?.titulo == "Não posso enviar esta janela")
        #expect(cancelada?.botoes.map(\.acao) == [.tentarDeNovo, .novoComando])
        let quadro = Quadro(.envioTravado(outlook), app: outlook)
        #expect(quadro?.titulo == "Ainda não envio janelas ao Claude" && quadro?.botoes.map(\.acao) == [.novoComando])
        #expect(quadro?.pontos.isEmpty == true && quadro?.textos[0].contains("nenhuma janela é lida nem enviada") == true)
    }

    @Test("Um comando simples diz o que ela faria, e as teclas a mais do teclado")
    func simples() {
        let comum = Quadro(.atalho(TeclasMostradas(["cmd", "c"], em: TecladoDeMentira())), app: outlook)
        #expect(comum?.titulo == "Eu apertaria estas teclas, juntas" && comum?.dados.map(\.valor) == ["Command + C", "Inventado"])
        let comOption = Quadro(.atalho(TeclasMostradas(["cmd", "["], em: TecladoDeMentira())), app: outlook)
        #expect(comOption?.teclas?.teclas == ["Option", "Command", "5"])
        #expect(comOption?.dados.first?.valor == "Command + [")
        #expect(comOption?.dados.last?.valor == "Neste teclado, o atalho também precisa de Option.")
        #expect(Quadro(.atalho(nil), app: outlook)?.titulo == "O seu teclado não tem este atalho")
        let comandos: [(ComandoSimples, String)] = [
            (.abrirApp(nome: "Safari"), "Eu abriria o app Safari"), (.rolarLinhas(linhas: 9), "Eu desceria a página"),
            (.rolarPaginas(paginas: -1), "Eu subiria a página"), (.apertar(teclas: ["cmd", "z"]), "Eu apertaria cmd + z"),
        ]
        for (comando, titulo) in comandos { #expect(Quadro(.comandoSimples(comando), app: outlook)?.titulo == titulo) }
    }

    @Test("A chave recusada e a falta de internet têm texto próprio")
    @MainActor
    func falhas() async throws {
        // O texto de verdade da ponte, para uma mudança nele aparecer aqui.
        let cerebro = try ProvedorDeProva(preparo: .recusarChave, decisoes: []).cerebro(configuracao: .deTeste())
        let erro = await #expect(throws: ErroCerebro.self) { try await cerebro.preparar() }
        let motivo = emTexto(try #require(erro))
        #expect(motivo.contains("configurações"))
        let recusada = Quadro(.falhou(motivo: motivo), app: outlook)
        #expect(recusada?.titulo == "A chave do Claude não foi aceita")
        #expect(recusada?.textos.count == 1 && recusada?.botoes.map(\.acao) == [.novoComando])
        let noFim = Quadro(.semConfirmacao(motivo: motivo), app: outlook)?.textos.last
        #expect(noFim == "Também houve uma falha no fim. A chave do Claude não foi aceita. Cole outra no próximo comando.")
        let janela = "Esta janela fala de senha ou chave."
        #expect(Quadro(.falhou(motivo: janela), app: outlook)?.textos[0] == janela)
        let semRede = Quadro(.falhou(motivo: "Não consegui me conectar ao modelo de IA. Confira a internet e tente de novo."), app: outlook)
        #expect(semRede?.titulo == "Não consegui falar com o Claude" && semRede?.botoes.first?.acao == .tentarDeNovo)
        #expect(semRede?.textos.count == 2 && semRede?.textos[1].hasSuffix("funcionam sem internet.") == true)
        let naFrente = "O app da frente agora é Rede (com.exemplo.internet)."
        #expect(Quadro(.falhou(motivo: naFrente), app: outlook)?.titulo == "Não consegui seguir")
        let modelo = Quadro(.falhou(motivo: "O modelo não serve. Confira as configurações."), app: outlook)
        #expect(modelo?.textos[0] == "O modelo não serve.")
        let outra = Quadro(.falhou(motivo: "Este app não está aberto."), app: outlook)
        #expect(outra?.titulo == "Não consegui seguir" && outra?.textos[0] == "Este app não está aberto.")
    }

    @Test("Um erro do macOS nunca aparece em inglês")
    func erros() throws {
        let estragado = #expect(throws: DecodingError.self) { try JSONDecoder().decode([Int].self, from: Data("{".utf8)) }
        #expect(emTexto(try #require(estragado)).contains("Apague o ajustes.json"))
        let pasta = FileManager.default.temporaryDirectory
        let disco = #expect(throws: (any Error).self) { try Data().write(to: pasta) }
        #expect(emTexto(try #require(disco)).hasPrefix("Não consegui usar o arquivo"))
        #expect(emTexto(NSError(domain: "NSPOSIXErrorDomain", code: 28)).hasPrefix("Não consegui usar o arquivo"))
        #expect(emTexto(FaltaParaSimular.chave) == "Falta a chave do Claude. Cole a chave da API do Claude para começar. Ela fica só na memória.")
    }

    @Test("O relatório sai em linhas, com vírgula, e o total não conta a espera pela pessoa")
    func relatorio() {
        var medido = Relatorio()
        #expect(medido.resumo.map(\.valor) == ["Parou", "0", "Nenhum", "Pico de 0 MB", "0,0 s"])
        (medido.segundosLendo, medido.segundosEsperandoOApp) = (0.94, 3.4)
        (medido.segundosNoTotal, medido.segundosEsperandoAPessoa) = (56.6, 48.2)
        (medido.passosFeitos, medido.picoDeMemoriaMB, medido.resultado) = (4, 184, .semConfirmacao)
        func chamada(_ papel: Relatorio.Chamada.Papel, _ segundos: Double, _ dolares: Double?) -> Relatorio.Chamada {
            .init(
                papel: papel, modelo: "modelo", desfecho: .concluida, entrada: 1, cacheGravado: nil, cacheLido: nil, saida: 1,
                segundosAtePrimeiroTexto: nil, segundos: segundos, dolares: dolares)
        }
        medido.chamadas = [chamada(.decisao, 1, 0.004), chamada(.decisao, 1.5, nil), chamada(.conferencia, 1.2, 0.0018)]
        #expect(medido.resumo.map(\.valor) == ["Sem confirmação", "4", "modelo", "Pico de 184 MB", "48,2 s"])
        #expect(
            medido.etapas.map(\.nome) == ["Ler a janela", "Escolher os passos", "Esperar o app reagir", "Conferir o fim", "Total"])
        #expect(medido.etapas.map(\.chamadas) == [0, 2, 0, 1, 3])
        #expect(medido.etapas.map(\.tempo) == ["0,9 s", "2,5 s", "3,4 s", "1,2 s", "8,4 s"])
        #expect(medido.etapas.map(\.custo) == ["US$ 0,0000", "US$ 0,0040", "US$ 0,0000", "US$ 0,0018", "US$ 0,0058"])
        #expect(medido.gasto.map(\.nome) == ["Tempo", "Custo"] && medido.gasto.map(\.valor) == ["8,4 s", "US$ 0,0058"])
        for (total, tempo) in [(108.1, "59,9 s"), (108.2, "1 min 0 s"), (182.9, "2 min 14 s")] {
            medido.segundosNoTotal = total
            #expect(medido.gasto[0].valor == tempo)
        }
        #expect(medido.notas == ["O custo é uma estimativa. Chamadas sem preço, fora da conta: 1 de 3. Se você não salvar, estes números somem no próximo comando."])
        #expect(Relatorio().notas == ["O custo é uma estimativa. Se você não salvar, estes números somem no próximo comando."])
        let nomes: [Relatorio.Resultado] = [.comandoSimples, .parou, .falhou]
        #expect(nomes.map(\.emTexto) == ["Comando simples", "Parou", "Falhou"])
    }
}
