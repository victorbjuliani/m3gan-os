import Foundation
import Leitura
import M3ganNucleo

/// O que a janela mostra em cada momento, já em texto. Fica fora do SwiftUI para ser testado sem abrir
/// janela. Nenhum texto diz que ela clica, nem que a tarefa terminou.
public struct Quadro: Equatable, Sendable {
    /// Amarelo é trabalho dela, e vermelho é quando ela precisa da pessoa.
    public enum Sinal: Sendable { case osso, amarelo, vermelho }

    public enum Acao: Hashable, Sendable {
        case comecar, aceitarEnvio, fizOPasso, dizerSim, dizerNao, continuar, tentarDeNovo, parar, verRelatorio, novoComando
    }

    public struct Botao: Hashable, Sendable {
        public let texto: String
        public let acao: Acao
    }

    /// Uma linha dos dados do passo, como "Risco" e "Não pediria confirmação".
    public struct Dado: Hashable, Sendable {
        public let nome, valor: String
    }

    public var sinal = Sinal.osso
    public var status: String
    /// Ao lado do status: se algo desta janela já saiu do Mac.
    public var lado: String?
    public var titulo: String?
    public var textos: [String] = []
    /// O que vai em lista, com uma linha entre um e outro.
    public var pontos: [String] = []
    /// Se o pedido e os passos já feitos aparecem.
    public var comPassos = false
    /// O que sairia do Mac, para a pessoa aceitar.
    public var previa: QuadroDaPrevia?
    /// O próximo passo, que fica em destaque.
    public var passo: ProximoPasso?
    /// O que ela perguntaria antes de agir, e por quê.
    public var pergunta: String?
    public var motivos: [String] = []
    public var dados: [Dado] = []
    public var teclas: TeclasMostradas?
    /// O primeiro é o principal. Só ele pode responder à tecla Return, e nem sempre.
    public var botoes: [Botao] = []
    /// Falso no primeiro envio, no sim e no teto de tentativas: dois Return seguidos não passam deles.
    public var aceitaReturn: Bool {
        ![.aceitarEnvio, .dizerSim, .continuar, .parar].contains(botoes.first?.acao)
    }
    /// Aparece onde há o que parar.
    public var dicaDoEsc: String? {
        botoes.contains { $0.acao == .parar || $0.acao == .dizerNao } ? "Esc duas vezes também para." : nil
    }
}

extension Quadro {
    private static let parar = Botao(texto: "Parar", acao: .parar)
    private static let voltar = Botao(texto: "Voltar", acao: .novoComando)
    private static let fim = [
        Botao(texto: "Ver relatório", acao: .verRelatorio), novo,
    ]
    private static let nadaFoi = "Nada enviado"
    private static let novo = Botao(texto: "Novo comando", acao: .novoComando)
    private static let naoLeioMais = "Não leio nem envio mais nada até você começar outro comando."

    /// `nil` no começo, que é um formulário. `disseSim` é o passo a que a pessoa respondeu que sim, e
    /// `disseNao`, o que ela recusou. O sim não vale para outro passo que venha no lugar.
    public init?(_ momento: Momento, app: AppDoMac, disseSim: ProximoPasso? = nil, disseNao: String? = nil) {
        let nome = app.nome
        switch momento {
        case .pronto: return nil
        case .lendo:
            self.init(sinal: .amarelo, status: "Lendo a janela", comPassos: true, botoes: [Self.parar])
            textos = ["Estou lendo a janela do \(nome)."]
        case .previa(let previa):
            let dela = QuadroDaPrevia(previa)
            self.init(sinal: .vermelho, status: "Esperando a sua resposta", titulo: dela.titulo, textos: [dela.explicacao])
            (self.previa, lado) = (dela, previa.jaFoi ? nil : "Ainda não enviei")
            botoes = [Botao(texto: "Enviar ao Claude", acao: .aceitarEnvio), Botao(texto: "Não enviar", acao: .parar)]
        case .enviou(let outro):
            self.init(sinal: .amarelo, status: "Pensando", titulo: "Enviei a janela ao Claude", comPassos: true, botoes: [Self.parar])
            textos = [
                "As próximas janelas do \(outro.nome) vão sem prévia. Para voltar a ver antes, feche a simulação e abra de novo."
            ]
            pontos = [
                "Ler a janela", "Mostrar a prévia e receber o seu sim", "Decidir o próximo passo com o Claude", "Checar o risco",
            ]
        case .naoEnviou(let outro, let jaFoi):
            self.init(status: "Cancelado", lado: jaFoi ? nil : Self.nadaFoi, titulo: jaFoi ? "Fechei a prévia sem enviar" : "Não enviei nada", comPassos: true)
            textos = [
                "A prévia foi fechada, e nada dela ficou gravado no Mac. O \(outro.nome) continua sem o seu sim: se você tentar de novo, mostro outra prévia antes de enviar."
            ]
            botoes = [Botao(texto: "Tentar de novo", acao: .tentarDeNovo), Self.novo]
        case .nadaVai(let motivo, let jaFoi):
            self.init(
                status: "Parou", lado: jaFoi ? nil : Self.nadaFoi, titulo: jaFoi ? "Não posso enviar esta janela" : "Não enviei nada desta janela", textos: [motivo], comPassos: true, botoes: [Self.novo])
        case .envioTravado:
            self.init(sinal: .vermelho, status: "Falta uma coisa", titulo: "Ainda não envio janelas ao Claude")
            textos = [
                "Antes do primeiro envio, preciso mostrar a você o que sai do Mac, e essa parte não está pronta. Até lá, nenhuma janela é lida nem enviada.",
                "Comandos simples, como voltar uma página, já funcionam.",
            ]
            botoes = [Self.voltar]
        case .pensando:
            self.init(sinal: .amarelo, status: "Pensando", comPassos: true, botoes: [Self.parar])
            textos = ["Estou lendo a janela do \(nome) e escolhendo o próximo passo com o Claude."]
        case .esperandoOApp:
            self.init(sinal: .amarelo, status: "Esperando o \(nome) reagir", comPassos: true, botoes: [Self.parar])
            textos = ["A janela ainda está mudando. Vou ler de novo daqui a pouco, e você não precisa fazer nada."]
        case .passo(let passo):
            let disseSim = disseSim.map { $0.acao == passo.acao && $0.intencao == passo.intencao } ?? false
            self.init(status: "Sua vez", comPassos: true, passo: passo)
            textos = [
                disseSim
                    ? "Se você fizer este passo no \(nome), ele acontece de verdade. Para não fazer, use Parar."
                    : "Faça este passo no \(nome) e volte aqui. Depois eu leio a janela de novo e mostro o próximo."
            ]
            dados = passo.dados(risco: disseSim ? "Pediria a sua confirmação. Você disse sim." : "Não pediria confirmação")
            botoes = [Botao(texto: "Eu fiz este passo, continuar", acao: .fizOPasso), Self.parar]
        case .confirmar(let passo):
            self.init(sinal: .vermelho, status: "Esperando a sua resposta", comPassos: true, passo: passo)
            pergunta = "Posso \(passo.acaoEmTexto)?"
            motivos = passo.motivos
            textos = ["Isto é simulação. Se você disser sim, eu só mostro o passo, e nada acontece no \(nome)."]
            // Os motivos são os da assistente de verdade, que age sozinha.
            if motivos.contains(where: { $0.hasSuffix("?") }) {
                textos.append("Nesta simulação, quem fez o passo foi você, mesmo quando o texto diz “fiz” ou “cliquei”.")
            }
            dados = passo.dados(risco: "Pediria a sua confirmação")
            botoes = [Botao(texto: "Eu diria sim", acao: .dizerSim), Botao(texto: "Eu diria não", acao: .dizerNao)]
        case .atalho(let teclas):
            self.init(status: "Comando simples", teclas: teclas, botoes: Self.fim)
            titulo = teclas == nil ? "O seu teclado não tem este atalho" : "Eu apertaria estas teclas, juntas"
            textos = ["Este comando foi resolvido no Mac. Nada foi enviado ao Claude e nenhuma tecla foi apertada."]
            if let teclas {
                dados = [Dado(nome: "Atalho", valor: teclas.pedido), Dado(nome: "Teclado", valor: teclas.teclado)]
                let extras = teclas.acrescentadas.joined(separator: " e ")
                if !extras.isEmpty { dados.append(Dado(nome: "Diferença", valor: "Neste teclado, o atalho também precisa de \(extras).")) }
            }
        case .comandoSimples(let comando):
            self.init(status: "Comando simples", titulo: comando.emTexto, botoes: Self.fim)
            textos = ["Este comando foi resolvido no Mac. Nada foi enviado ao Claude, e nada mudou no \(nome)."]
        case .limite:
            self.init(sinal: .vermelho, status: "Esperando a sua resposta", titulo: "Quer que eu continue?", comPassos: true)
            textos = [
                "Já mostrei muitos passos, e a tarefa não chegou ao fim.",
                "Se continuar, faço mais pedidos ao Claude, e cada um gasta crédito da sua conta.",
            ]
            botoes = [Botao(texto: "Continuar", acao: .continuar), Self.parar]
        case .semConfirmacao(let motivo):
            self.init(status: "Sem confirmação", titulo: "Os passos acabaram", comPassos: true, botoes: Self.fim)
            textos = ["Esta versão ainda não confere se a tarefa terminou, então confira no \(nome)."]
            if let motivo { textos.append("Também houve uma falha no fim. \(Self.nesteApp(motivo))") }
        case .parou(let motivo):
            self.init(status: "Parou", titulo: "Parei a pedido seu", comPassos: true, botoes: Self.fim)
            textos = ["Se havia um pedido ao Claude em andamento, ele foi cancelado. \(Self.naoLeioMais)"]
            if let disseNao {
                titulo = "Parei porque você diria não"
                textos = ["O passo “\(disseNao)” ficou sem ser feito. \(Self.naoLeioMais)"]
            } else if let motivo, motivo.hasPrefix("Fiz isto e não vi") {
                titulo = "Não vi o resultado do passo"
                textos = ["Você fez o passo, e a janela não mostrou o resultado. Confira no \(nome) se ele deu certo antes de pedir de novo."]
            } else if let motivo, motivo.hasPrefix("Parei porque não posso fazer isto") {
                titulo = "Parei por causa do risco"
                textos = [
                    motivo,
                    "Este passo não é liberado nem com o seu sim. Se o pedido estiver certo, escreva de outro jeito e tente de novo.",
                ]
            } else if let motivo {
                titulo = "Parei antes do fim"
                textos = [Self.nesteApp(motivo)]
                // Alguns motivos já terminam dizendo o que fazer.
                if !["outra vez.", "de novo.", "esta parte você."].contains(where: motivo.hasSuffix) {
                    textos.append("Você pode escrever o pedido de outro jeito ou escolher outro app.")
                }
            }
        case .appBloqueado(let outro):
            self.init(sinal: .vermelho, status: "Falta uma coisa", titulo: "Não leio este app")
            textos = [
                "O app \(outro.nome) está na lista de apps bloqueados. Nada dele foi lido nem enviado.",
                "Escolha outro app para continuar.",
            ]
            botoes = [Botao(texto: "Escolher outro app", acao: .novoComando)]
        case .falhou(let motivo): self.init(falha: motivo)
        }
    }

    /// O que falta antes de a simulação existir.
    public init(_ falta: FaltaParaSimular) {
        self.init(sinal: .vermelho, status: "Falta uma coisa", titulo: falta.titulo, textos: falta.textos)
        botoes = [Botao(texto: "Verificar de novo", acao: .comecar), Self.voltar]
    }

    private init(falha motivo: String) {
        self.init(sinal: .vermelho, status: "Falta uma coisa", titulo: "Não consegui seguir", comPassos: true)
        textos = [Self.nesteApp(motivo), "O pedido e a chave continuam aqui."]
        botoes = [Botao(texto: "Tentar de novo", acao: .tentarDeNovo), Self.voltar]
        if motivo.contains("Confira a internet") {
            titulo = "Não consegui falar com o Claude"
            textos = [
                "Confira a internet deste Mac e tente de novo. O pedido e a chave continuam aqui.",
                "Comandos simples, como voltar uma página, funcionam sem internet.",
            ]
        }
        if motivo.hasPrefix(Self.chaveRecusada) {
            titulo = "A chave do Claude não foi aceita"
            textos = ["Ela pode ter sido copiada pela metade ou desativada na sua conta. Volte e cole outra. O pedido continua aqui."]
            botoes = [Self.voltar]
        }
    }

    private static let chaveRecusada = "A chave de acesso ao modelo de IA não foi aceita."

    /// A parte comum fala da assistente, que age sozinha e tem configurações. Aqui, quem faz é a pessoa.
    private static func nesteApp(_ motivo: String) -> String {
        guard !motivo.hasPrefix(chaveRecusada) else { return "A chave do Claude não foi aceita. Cole outra no próximo comando." }
        return motivo.replacingOccurrences(of: " Confira as configurações.", with: "")
            .replacingOccurrences(of: "Tentei de dois jeitos e não consegui avançar.", with: "A tarefa não avançou.")
    }
}

extension AppDoMac {
    /// Dois apps podem ter o mesmo nome.
    var comIdentidade: String { identidade.map { "\(nome) (\($0))" } ?? nome }
}

extension ProximoPasso {
    public var legendaDoMapa: String {
        if case .escrever = acao { "Eu escreveria na marca amarela." } else { "Eu clicaria na marca amarela." }
    }

    /// Depois de "Eu iria" ou "Posso". O nome é o do item da janela: o da ação pode ter uma parte
    /// escondida do modelo, e a pessoa precisa saber o que confirma.
    var acaoEmTexto: String {
        let nome = alvo.map(\.nome).flatMap { $0.isEmpty ? nil : $0 }
        return switch acao {
        case .abrir(let citado): "abrir “\(citado)”"
        case .clicar(let citado): "clicar em “\(nome ?? citado)”"
        case .escrever(let citado, let texto): "escrever “\(texto)” em “\(alvo?.detalhe ?? nome ?? citado)”"
        case .apertar(let teclas): "apertar \(teclas.joined(separator: " + "))"
        case .rolar(let linhas): linhas > 0 ? "descer a página" : "subir a página"
        }
    }

    func dados(risco: String) -> [Quadro.Dado] {
        var dados = [Quadro.Dado(nome: "Eu iria", valor: acaoEmTexto)]
        if let alvo {
            let nome = alvo.nome.isEmpty ? alvo.papel : "\(alvo.papel) “\(alvo.nome)”"
            dados.append(.init(nome: "Achei", valor: [nome, alvo.detalhe].compactMap { $0 }.joined(separator: ", ")))
        }
        if let lugar = alvo?.posicao {
            // O leitor chama o de cima dos menus só de "principal".
            let monitor = lugar.monitor == "principal" ? "monitor principal" : lugar.monitor
            let valor = "\(comMilhar(lugar.x)) pontos da esquerda e \(comMilhar(lugar.y)) do topo, no \(monitor)"
            dados.append(.init(nome: "Posição", valor: valor))
        }
        return dados + [.init(nome: "Risco", valor: risco)]
    }
}

/// "1.440", como se escreve em português.
func comMilhar(_ numero: Int) -> String {
    numero < 1000 ? "\(numero)" : "\(numero / 1000).\(String(numero % 1000 + 1000).dropFirst())"
}

extension ComandoSimples {
    var emTexto: String {
        switch self {
        case .abrirApp(let nome): "Eu abriria o app \(nome)"
        case .rolarLinhas(let quanto), .rolarPaginas(let quanto): quanto > 0 ? "Eu desceria a página" : "Eu subiria a página"
        case .apertar(let teclas): "Eu apertaria \(teclas.joined(separator: " + "))"
        }
    }
}
