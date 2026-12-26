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
    private let outro = Pose(.ouvindo).numeros(tamanho: [640, 480])

    /// O que `pede` responde a cada um dos números, na ordem. Fica fora do `#expect` porque
    /// `pede` muda o valor.
    private func pedidos(_ ultimo: inout UltimoDesenho, _ numeros: [Float]...) -> [Bool] {
        numeros.map { ultimo.pede($0) }
    }

    @Test("Antes do primeiro desenho, pede o desenho")
    func primeiro() {
        var ultimo = UltimoDesenho()
        let respostas = pedidos(&ultimo, desenhado)
        #expect(respostas == [true])
    }

    @Test("Com a mesma pose e o mesmo tamanho, não desenha de novo")
    func tudoIgual() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        let respostas = pedidos(&ultimo, desenhado, Pose(.esperando).numeros(tamanho: [640, 480]))
        #expect(respostas == [false, false])
    }

    @Test("Um número só que muda já pede o desenho", arguments: 0..<27)
    func umNumero(_ i: Int) throws {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        var mudado = desenhado
        try #require(mudado.indices.contains(i))
        mudado[i] = mudado[i].nextUp
        let respostas = pedidos(&ultimo, mudado)
        #expect(respostas == [true])
    }

    @Test("Mudar o tamanho ou a expressão pede o desenho")
    func tamanhoOuExpressao() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        let respostas = pedidos(
            &ultimo, Pose(.esperando).numeros(tamanho: [641, 480]),
            Pose(.esperando).numeros(tamanho: [640, 481]), outro)
        #expect(respostas == [true, true, true])
    }

    @Test("Vale o último desenho: o anterior volta a pedir")
    func troca() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        ultimo.desenhou(outro)
        let respostas = pedidos(&ultimo, outro, desenhado)
        #expect(respostas == [false, true])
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
        let pedido = pedidos(&ultimo, desenhado)
        #expect(pedido == [true])
    }

    @Test("A conta das falhas recomeça quando a falha é de outros números")
    func falhaRecomeca() {
        var ultimo = UltimoDesenho()
        _ = falhas(&ultimo, desenhado, 4)
        // Outros números são outro desenho, com as três tentativas dele.
        let doOutro = falhas(&ultimo, outro, 4)
        #expect(doOutro == [true, true, true, false])
        // Voltar aos números de antes também recomeça.
        let deVolta = falhas(&ultimo, desenhado, 4)
        #expect(deVolta == [true, true, true, false])
    }

    @Test("O desenho entregue não zera a conta: se ele volta a falhar sem outro pedido, ela segue")
    func entregueNaoZera() {
        var ultimo = UltimoDesenho()
        let antes = falhas(&ultimo, desenhado, 2)
        ultimo.desenhou(desenhado)
        let depois = falhas(&ultimo, desenhado, 3)
        #expect(antes == [true, true] && depois == [true, false, false])
    }

    @Test("Pedir outros números encerra a conta das falhas, mesmo sem desenho no meio")
    func outroPedidoRecomeca() {
        var ultimo = UltimoDesenho()
        _ = falhas(&ultimo, desenhado, 4)
        // Fora de uma janela a vista só pergunta: a pose muda e volta, sem desenho nem falha.
        let perguntas = pedidos(&ultimo, outro, desenhado)
        let deNovo = falhas(&ultimo, desenhado, 4)
        #expect(perguntas == [true, true])
        #expect(deNovo == [true, true, true, false])
    }

    @Test("O desenho que saiu depois de falhar tem as três tentativas quando volta a falhar")
    func saiuDepoisDeFalhar() {
        var ultimo = UltimoDesenho()
        // O desenho gasta as tentativas e depois sai. O rosto muda para outro, que também sai.
        let gastas = falhas(&ultimo, desenhado, 4)
        ultimo.desenhou(desenhado)
        let troca = pedidos(&ultimo, outro)
        ultimo.desenhou(outro)
        #expect(gastas == [true, true, true, false] && troca == [true])
        // De volta ao primeiro, ninguém perguntou por ele enquanto estava desenhado. A falha
        // seguinte é a primeira de novo.
        let volta = pedidos(&ultimo, desenhado)
        let deNovo = falhas(&ultimo, desenhado, 4)
        #expect(volta == [true])
        #expect(deNovo == [true, true, true, false])
    }

    @Test("Voltar aos números já desenhados devolve as tentativas ao desenho que tinha falhado")
    func voltaAoDesenhado() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        // O outro desenho é pedido e gasta as três tentativas.
        let antes = pedidos(&ultimo, outro)
        let gastas = falhas(&ultimo, outro, 4)
        #expect(antes == [true] && gastas == [true, true, true, false])
        // O rosto volta aos números já desenhados, e não há o que desenhar. Pedido de novo, o
        // outro desenho falha e tem as três tentativas dele.
        let volta = pedidos(&ultimo, desenhado, outro)
        let deNovo = falhas(&ultimo, outro, 4)
        #expect(volta == [false, true])
        #expect(deNovo == [true, true, true, false])
    }

    @Test("Perguntar de novo pelo desenho que falhou não zera a conta das falhas")
    func perguntarNaoZera() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        // A vista pergunta antes de cada tentativa, e as tentativas acabam do mesmo jeito.
        var respostas: [[Bool]] = []
        for _ in 0..<5 {
            respostas.append(pedidos(&ultimo, outro) + falhas(&ultimo, outro, 1))
        }
        #expect(
            respostas == [[true, true], [true, true], [true, true], [true, false], [true, false]])
    }

    @Test("Antes do primeiro desenho, perguntar pelo desenho que falhou também não zera a conta")
    func semDesenhoNaoZera() {
        var ultimo = UltimoDesenho()
        _ = falhas(&ultimo, outro, 4)
        // Sem desenho feito, os números pedidos nunca são os já desenhados.
        let pedido = pedidos(&ultimo, outro)
        let depois = falhas(&ultimo, outro, 1)
        #expect(pedido == [true] && depois == [false])
    }

    /// O que `errou` responde a cada vez que o desenho é pedido, é entregue e a placa o termina
    /// com erro.
    private func erros(_ ultimo: inout UltimoDesenho, _ numeros: [Float], _ vezes: Int) -> [Bool] {
        (0..<vezes).map { _ in
            _ = ultimo.pede(numeros)
            ultimo.desenhou(numeros)
            return ultimo.errou(numeros)
        }
    }

    @Test("O desenho que a placa termina com erro deixa de contar como feito e volta a ser pedido")
    func erroDaPlaca() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        let antes = pedidos(&ultimo, desenhado)
        let vale = ultimo.errou(desenhado)
        let depois = pedidos(&ultimo, desenhado)
        #expect(antes == [false] && vale && depois == [true])
    }

    @Test("Com a placa em erro a cada desenho, vale tentar de novo até três vezes")
    func erroDaPlacaTemLimite() {
        var ultimo = UltimoDesenho()
        // Cada tentativa é entregue, e a entrega não zera a conta: na quarta, o rosto espera.
        let respostas = erros(&ultimo, desenhado, 5)
        #expect(respostas == [true, true, true, false, false])
        // O desenho continua pedido, e outro desenho tem as três tentativas dele.
        let pedido = pedidos(&ultimo, desenhado)
        let doOutro = erros(&ultimo, outro, 4)
        #expect(pedido == [true] && doOutro == [true, true, true, false])
    }

    @Test("O desenho que não sai e o erro da placa somam na mesma conta")
    func falhaEErroNaMesmaConta() {
        var ultimo = UltimoDesenho()
        var respostas = falhas(&ultimo, desenhado, 1)
        respostas += erros(&ultimo, desenhado, 1)
        respostas += falhas(&ultimo, desenhado, 1)
        respostas += erros(&ultimo, desenhado, 1)
        #expect(respostas == [true, true, true, false])
    }

    @Test("Perguntar de novo pelo desenho entregue não zera a conta dos erros da placa")
    func perguntarPeloEntregueNaoZera() {
        var ultimo = UltimoDesenho()
        var repetidos: [Bool] = []
        var respostas: [Bool] = []
        for _ in 0..<5 {
            _ = ultimo.pede(desenhado)
            ultimo.desenhou(desenhado)
            // Com o desenho na placa, a vista pergunta de novo pelos mesmos números.
            repetidos += pedidos(&ultimo, desenhado)
            respostas.append(ultimo.errou(desenhado))
        }
        #expect(repetidos == [false, false, false, false, false])
        #expect(respostas == [true, true, true, false, false])
    }

    @Test("O erro de um desenho que já deu lugar a outro não muda nada")
    func erroDeDesenhoAntigo() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        let troca = pedidos(&ultimo, outro)
        ultimo.desenhou(outro)
        // O erro do primeiro chega depois de o segundo ser entregue.
        let vale = ultimo.errou(desenhado)
        let depois = pedidos(&ultimo, outro)
        #expect(troca == [true] && !vale && depois == [false])
        // Também não conta como falha: o segundo desenho tem as três tentativas dele.
        let doOutro = erros(&ultimo, outro, 4)
        #expect(doOutro == [true, true, true, false])
    }

    @Test("Com outro desenho já falhando, o erro da placa só tira o desenho antigo da conta")
    func erroComOutroFalhando() {
        var ultimo = UltimoDesenho()
        ultimo.desenhou(desenhado)
        // O rosto muda, e o desenho novo não sai.
        let pedido = pedidos(&ultimo, outro)
        let primeira = falhas(&ultimo, outro, 1)
        // O erro do desenho antigo chega agora. A nova tentativa e a conta são do desenho novo.
        let vale = ultimo.errou(desenhado)
        let seguintes = falhas(&ultimo, outro, 3)
        #expect(pedido == [true] && primeira == [true] && !vale)
        #expect(seguintes == [true, true, false])
        // O desenho antigo deixou de contar como feito.
        let antigo = pedidos(&ultimo, desenhado)
        #expect(antigo == [true])
    }
}
