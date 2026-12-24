import M3ganNucleo
import Testing

@testable import M3ganPresenca

/// A tabela da issue 135, número por número: os três de `rot`, os dois de `lid`, os dois de
/// `gaze`, e depois `pupil`, `glow`, `seam`, `level`, `brow`, `smile`, `under`, `crack` e `halo`.
private let tabela: [(Expressao, [Float], Cor)] = [
    (.esperando, [0, 0.05, 0.05, 0, 0, 0, 0, 0.2, 0.55, 0, 0.1, 0, 0.12, 0, 0.7, 0.25], .osso),
    (.ouvindo, [0, -0.02, 0.34, 1.14, 1.14, 0, 0, 0, 1, 0, 0.6, -0.3, 0.35, 0, 0.7, 0.45], .osso),
    (.pensando, [-0.1, 0.03, 0, 1, 1, 0.05, 0, 0.1, 1.1, 0.3, 0.1, 0, 0.12, 0, 0.7, 0.6], .amarelo),
    (
        .trabalhando,
        [-0.34, 0.04, 0, 1.02, 1.02, 0, 0, 0.12, 1, 0.8, 0.8, 0.4, 0.45, 0, 0.7, 0.6], .amarelo
    ),
    (
        .pedindoConfirmacao,
        [0, 0.17, 0, 0.8, 0.8, 0, 0.15, 0.1, 1.15, 0.15, 0.1, 0.9, 1, 1, 1, 1], .vermelho
    ),
    (
        .conferindoNaTela,
        [-0.3, 0.02, 0.1, 0.62, 1.12, -0.36, 0.05, 0, 1.1, 0.3, 0.1, 0.3, 0.1, 0, 0.7, 0.6],
        .amarelo
    ),
    (.concluido, [0, 0, 0, 0.5, 0.5, 0, 0, 0.6, 0.9, 0, 0.1, -0.2, 0.9, 0, 0.7, 0.45], .osso),
    (
        .semConfirmacao,
        [0.05, 0.04, -0.3, 0.55, 1.12, -0.1, 0.02, 0, 1, 0, 0.1, 0.2, 0.05, 0, 0.7, 0.7], .vermelho
    ),
    (
        .travou,
        [0.12, 0.06, -0.52, 1.1, 0.28, 0.02, 0.05, 0, 0.9, 0.5, 0.1, -0.3, 0, 0, 1, 0.7], .vermelho
    ),
    (.recusa, [0.04, 0.1, -0.1, 0.95, 0.95, 0, 0, 0, 0.9, 0, 0.1, 0.7, 0.65, 0, 1, 0.45], .osso),
    (.parei, [0, 0.02, 0.16, 1.1, 1.1, 0, 0, 0.05, 0.8, 0, 0.1, -0.4, 0, 0, 0.7, 0.45], .osso),
    (.surfe, [0, 0.02, 0, 1.16, 1.16, 0, 0, 0, 1.1, 0.7, 0.9, -0.4, 1, 0, 1, 0.6], .amarelo),
]

private func numeros(_ pose: Pose) -> [Float] {
    [
        pose.rot.x, pose.rot.y, pose.rot.z, pose.lid.x, pose.lid.y, pose.gaze.x, pose.gaze.y,
        pose.pupil, pose.glow, pose.seam, pose.level, pose.brow, pose.smile, pose.under,
        pose.crack, pose.halo,
    ]
}

/// As contas do nível de susto são feitas em `Float`, e a soma de duas frações pode errar a
/// última casa.
private func perto(_ a: [Float], _ b: [Float]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 1e-6 }
}

@Suite("Pose de cada expressão")
struct PoseTests {
    @Test("A tabela tem todas as expressões, uma vez cada")
    func tabelaCompleta() {
        #expect(tabela.map(\.0) == Expressao.allCases)
    }

    @Test("Cada expressão tem os números e a cor do protótipo")
    func numerosDoPrototipo() {
        for (expressao, esperados, cor) in tabela {
            let pose = Pose(expressao)
            #expect(perto(numeros(pose), esperados), "\(expressao): \(numeros(pose))")
            #expect(expressao.cor == cor, "\(expressao)")
            #expect(pose.tint == Paleta.luzDosOlhos(cor), "\(expressao)")
            #expect((pose.eyeB, pose.jaw) == (1, 0), "\(expressao)")
            #expect(abs(pose.dark - 0.95) < 1e-6, "\(expressao)")
        }
    }

    @Test("Sem nível informado, vale o pesado")
    func sustoPadrao() {
        for expressao in Expressao.allCases {
            #expect(Pose(expressao) == Pose(expressao, susto: .pesado))
            #expect(
                Pose(expressao, semMovimento: true)
                    == Pose(expressao, susto: .pesado, semMovimento: true))
        }
    }

    @Test(
        "O nível de susto muda a inclinação, o sorriso, a luz por baixo, a quebra e o escuro",
        arguments: [
            (Susto.leve, [-0.3341, 0.45, 0, 0.5125, 0.56] as [Float]),
            (.medio, [-0.4342, 0.8, 0.75, 0.775, 0.77]),
            (.pesado, [-0.52, 1, 1, 1, 0.95]),
        ])
    func niveis(susto: Susto, esperados: [Float]) {
        // A inclinação vem da pose travada, e o resto, do pedido de confirmação, onde valem 1.
        let pedido = Pose(.pedindoConfirmacao, susto: susto)
        let travada = Pose(.travou, susto: susto)
        let obtidos = [travada.rot.z, pedido.smile, pedido.under, pedido.crack, pedido.dark]
        #expect(perto(obtidos, esperados), "\(obtidos)")
        #expect(travada.dark == pedido.dark)
    }

    @Test("O nível de susto não mexe nos outros números", arguments: Expressao.allCases)
    func restoIgual(expressao: Expressao) {
        var esperados = numeros(Pose(expressao))
        for susto in Susto.allCases {
            var obtidos = numeros(Pose(expressao, susto: susto))
            // rot.z, smile, under e crack
            for i in [2, 12, 13, 14] {
                obtidos[i] = 0
                esperados[i] = 0
            }
            #expect(obtidos == esperados, "\(susto)")
        }
    }

    @Test("Sem movimento, a espera, o pensar e o travar têm os ajustes do protótipo")
    func semMovimento() {
        #expect(Pose(.esperando, semMovimento: true).lid == [0.62, 0])
        #expect(abs(Pose(.pensando, semMovimento: true).rot.x - 0.4) < 1e-6)
        let travada = Pose(.travou, semMovimento: true)
        #expect((travada.jaw, travada.eyeB) == (0.1, 0))

        for expressao in Expressao.allCases {
            var esperada = Pose(expressao)
            switch expressao {
            case .esperando: esperada.lid = [0.62, 0]
            case .pensando: esperada.rot.x += 0.5
            case .travou: (esperada.jaw, esperada.eyeB) = (0.1, 0)
            default: break
            }
            #expect(Pose(expressao, semMovimento: true) == esperada, "\(expressao)")
        }
    }
}

@Suite("Expressão de cada estado")
struct ExpressaoTests {
    private static let passo = Passo(atual: 2, total: 3)

    @Test("Cada estado da parte comum tem a expressão de mesmo nome")
    func estados() {
        let pares: [(Estado, Expressao)] = [
            (.esperando, .esperando), (.ouvindo, .ouvindo), (.pensando, .pensando),
            (.trabalhando(Self.passo), .trabalhando),
            (.trabalhando(Passo(atual: 1, total: 1)), .trabalhando),
            (.pedindoConfirmacao, .pedindoConfirmacao), (.conferindoNaTela, .conferindoNaTela),
            (.concluido, .concluido), (.semConfirmacao, .semConfirmacao), (.travou, .travou),
        ]
        for (estado, expressao) in pares {
            #expect(Expressao(estado) == expressao, "\(estado)")
        }
    }

    /// Cada caminho sai da espera. Juntos, passam pelos nove estados.
    @Test("A cor de cada estado é a que a parte comum dá")
    func corDaParteComum() throws {
        let passo = Self.passo
        let caminhos: [[Evento]] = [
            [
                .ouvir, .pensar, .trabalhar(passo), .pedirConfirmacao, .confirmar(passo),
                .conferir, .terminarConferencia(comProva: true),
            ],
            [.ouvir, .pensar, .trabalhar(passo), .conferir, .terminarConferencia(comProva: false)],
            [.ouvir, .travar],
        ]
        var vistas: Set<Expressao> = []
        for caminho in caminhos {
            let assistente = try Assistente()
            var mudancas = [try assistente.atual()]
            for evento in caminho {
                try assistente.enviar(evento: evento)
                mudancas.append(try assistente.atual())
            }
            for mudanca in mudancas {
                let expressao = Expressao(mudanca.estado)
                #expect(expressao.cor == mudanca.cor, "\(mudanca.estado)")
                #expect(Pose(expressao).tint == Paleta.luzDosOlhos(mudanca.cor))
                vistas.insert(expressao)
            }
        }
        #expect(vistas == Set(Expressao.allCases).subtracting([.recusa, .parei, .surfe]))
    }
}

@Suite("Susto e pose sem movimento em todas as expressões")
struct PoseEmTodasAsCombinacoesTests {
    /// O número das contas do protótipo e quanto sobra do sorriso e da luz por baixo, escritos
    /// aqui de novo para o esperado não sair do código que está em prova.
    private static let fatores: [(Susto, nivel: Float, sorriso: Float, luzPorBaixo: Float)] = [
        (.leve, 0.35, 0.45, 0), (.medio, 0.7, 0.8, 0.75), (.pesado, 1, 1, 1),
    ]

    @Test("Os fatores do teste cobrem todos os níveis de susto")
    func niveisCobertos() {
        #expect(Self.fatores.map(\.0) == Susto.allCases)
    }

    @Test("Em cada expressão, nível de susto e pose sem movimento, os números são os do protótipo")
    func todasAsCombinacoes() {
        for (expressao, linha, cor) in tabela {
            for (susto, nivel, sorriso, luzPorBaixo) in Self.fatores {
                for semMovimento in [false, true] {
                    var esperados = linha
                    var (eyeB, jaw): (Float, Float) = (1, 0)
                    if semMovimento {
                        // Na espera, um olho meio aberto. Pensando, a cabeça virada. Travada,
                        // a boca aberta e os olhos apagados.
                        if expressao == .esperando { (esperados[3], esperados[4]) = (0.62, 0) }
                        if expressao == .pensando { esperados[0] += 0.5 }
                        if expressao == .travou { (eyeB, jaw) = (0, 0.1) }
                    }
                    // rot.z, smile, under e crack
                    esperados[2] *= 0.45 + 0.55 * nivel
                    esperados[12] *= sorriso
                    esperados[13] *= luzPorBaixo
                    esperados[14] *= 0.25 + 0.75 * nivel
                    let pose = Pose(expressao, susto: susto, semMovimento: semMovimento)
                    let caso: Comment = "\(expressao), \(susto), sem movimento: \(semMovimento)"
                    #expect(perto(numeros(pose), esperados), caso)
                    #expect(abs(pose.dark - (0.35 + 0.6 * nivel)) < 1e-6, caso)
                    #expect((pose.eyeB, pose.jaw) == (eyeB, jaw), caso)
                    #expect(pose.tint == Paleta.luzDosOlhos(cor), caso)
                }
            }
        }
    }
}
