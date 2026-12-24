import Testing

@testable import M3ganPresenca

/// Uma pose inventada em que nenhum número se repete, para um número fora do lugar aparecer.
private let inventada = Pose(
    rot: [1, 2, 3], lid: [4, 5], gaze: [6, 7], pupil: 8, glow: 9, seam: 10, level: 11, brow: 12,
    smile: 13, under: 14, crack: 15, halo: 16, eyeB: 17, jaw: 18, dark: 19, tint: [20, 21, 22])

/// A ordem combinada com o shader, escrita de novo aqui: a posição, o nome e o valor que a pose
/// inventada põe ali num desenho de 640 por 480 pixels.
private let esperados: [(Int, NumeroDoRosto, Float)] = [
    (0, .resX, 640), (1, .resY, 480),
    (2, .rotX, 1), (3, .rotY, 2), (4, .rotZ, 3),
    (5, .lidE, 4), (6, .lidD, 5),
    (7, .gazeX, 6), (8, .gazeY, 7),
    (9, .pupil, 8), (10, .ring, 0), (11, .glow, 9), (12, .mouth, 0), (13, .seam, 10),
    (14, .level, 11), (15, .eyeB, 17), (16, .day, 0),
    (17, .brow, 12), (18, .smile, 13), (19, .jaw, 18), (20, .dark, 19), (21, .crack, 15),
    (22, .under, 14), (23, .halo, 16),
    (24, .tintR, 20), (25, .tintG, 21), (26, .tintB, 22),
]

@Suite("Números do desenho do rosto")
struct NumerosDoRostoTests {
    private let numeros = inventada.numeros(tamanho: [640, 480])

    @Test("São 27 números, e a tabela do teste tem um de cada")
    func quantidade() {
        #expect(numeros.count == 27)
        #expect(NumeroDoRosto.allCases.count == 27)
        #expect(Set(esperados.map(\.1)).count == 27)
    }

    @Test("Cada número vai na posição combinada", arguments: 0..<27)
    func posicao(_ i: Int) {
        let (posicao, numero, valor) = esperados[i]
        #expect(posicao == i)
        #expect(numero.rawValue == posicao)
        #expect(numeros.indices.contains(posicao) && numeros[posicao] == valor)
    }
}

@Suite("Quando desenhar o rosto de novo")
struct UltimoDesenhoTests {
    private let desenhado = Pose(.esperando).numeros(tamanho: [640, 480])

    @Test("Antes do primeiro desenho, pede o desenho")
    func primeiro() {
        #expect(UltimoDesenho().pede(desenhado))
    }

    @Test("Com a mesma pose e o mesmo tamanho, não desenha de novo")
    func tudoIgual() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        #expect(!ultimo.pede(desenhado))
        #expect(!ultimo.pede(Pose(.esperando).numeros(tamanho: [640, 480])))
    }

    @Test("Um número só que muda já pede o desenho", arguments: 0..<27)
    func umNumero(_ i: Int) throws {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        var outro = desenhado
        try #require(outro.indices.contains(i))
        outro[i] = outro[i].nextUp
        #expect(ultimo.pede(outro))
    }

    @Test("Mudar o tamanho ou a expressão pede o desenho")
    func tamanhoOuExpressao() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        #expect(ultimo.pede(Pose(.esperando).numeros(tamanho: [641, 480])))
        #expect(ultimo.pede(Pose(.esperando).numeros(tamanho: [640, 481])))
        #expect(ultimo.pede(Pose(.ouvindo).numeros(tamanho: [640, 480])))
    }

    @Test("Vale o último desenho: o anterior volta a pedir")
    func troca() {
        let outro = Pose(.ouvindo).numeros(tamanho: [640, 480])
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        ultimo.desenhou(outro)
        #expect(!ultimo.pede(outro))
        #expect(ultimo.pede(desenhado))
    }

    /// O que `falhou` responde a cada falha seguida com os mesmos números.
    private func falhas(_ ultimo: inout UltimoDesenho, _ numeros: [Float], _ vezes: Int) -> [Bool] {
        (0..<vezes).map { _ in ultimo.falhou(numeros) }
    }

    @Test("Um desenho que não saiu continua pedido, e vale tentar de novo até três vezes")
    func falha() {
        var ultimo = UltimoDesenho()
        #expect(UltimoDesenho.tentativas == 3)
        // Na quarta falha seguida, o rosto parado espera a próxima mudança.
        let respostas = falhas(&ultimo, desenhado, 5)
        #expect(respostas == [true, true, true, false, false])
        #expect(ultimo.pede(desenhado))
    }

    @Test("A conta das falhas recomeça quando um desenho sai ou quando os números mudam")
    func falhaRecomeca() {
        let outro = Pose(.ouvindo).numeros(tamanho: [640, 480])
        var ultimo = UltimoDesenho()
        _ = falhas(&ultimo, desenhado, 4)
        // Outros números são outro desenho, com as três tentativas dele.
        let doOutro = falhas(&ultimo, outro, 4)
        #expect(doOutro == [true, true, true, false])
        // Voltar aos números de antes também recomeça.
        let deVolta = falhas(&ultimo, desenhado, 4)
        #expect(deVolta == [true, true, true, false])
        // Depois de um desenho que saiu, a falha seguinte é a primeira de novo.
        ultimo.desenhou(desenhado)
        #expect(!ultimo.pede(desenhado))
        let depois = falhas(&ultimo, desenhado, 4)
        #expect(depois == [true, true, true, false])
    }
}
