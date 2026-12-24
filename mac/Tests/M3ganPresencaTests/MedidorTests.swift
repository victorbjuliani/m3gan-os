import Testing

@testable import M3ganPresenca

private func medidor(_ tempos: [Double], preparo: Double = 0) -> Medidor {
    var medidor = Medidor(preparo: preparo)
    for tempo in tempos { medidor.anota(tempo) }
    return medidor
}

@Suite("Medidor do desenho do rosto")
struct MedidorTests {
    @Test("Sem tempo nenhum, não há estatística")
    func vazio() {
        #expect(Medidor(preparo: 0).estatistica == nil)
        // O quadro de preparo sozinho não vira estatística.
        #expect(Medidor(preparo: 80).estatistica == nil)
    }

    @Test("Com um quadro só, a mediana e o pior são o tempo dele")
    func umQuadro() {
        #expect(
            medidor([3.5]).estatistica
                == Estatistica(quadros: 1, mediana: 3.5, pior: 3.5, preparo: 0))
    }

    @Test("Com quantidade ímpar, a mediana é o tempo do meio, em qualquer ordem de chegada")
    func impar() {
        let esperada = Estatistica(quadros: 5, mediana: 4, pior: 9, preparo: 0)
        #expect(medidor([9, 1, 4, 2, 7]).estatistica == esperada)
        #expect(medidor([1, 2, 4, 7, 9]).estatistica == esperada)
        #expect(medidor([7, 9, 2, 1, 4]).estatistica == esperada)
    }

    @Test("Com quantidade par, a mediana é a média dos dois tempos do meio")
    func par() {
        #expect(
            medidor([8, 1, 3, 4]).estatistica
                == Estatistica(quadros: 4, mediana: 3.5, pior: 8, preparo: 0))
        #expect(
            medidor([5, 2]).estatistica
                == Estatistica(quadros: 2, mediana: 3.5, pior: 5, preparo: 0))
        #expect(
            medidor([6, 1, 1, 2, 10, 6]).estatistica
                == Estatistica(quadros: 6, mediana: 4, pior: 10, preparo: 0))
    }

    @Test("O pior quadro é o mais demorado, chegue quando chegar")
    func pior() {
        for tempos in [[9.0, 1, 2], [1, 9, 2], [1, 2, 9]] {
            #expect(medidor(tempos).estatistica?.pior == 9)
        }
    }

    @Test("A sequência tem 300 quadros e passa por todas as expressões nos três níveis de susto")
    func sequencia() {
        #expect(Medidor.poses.count == 300)
        for expressao in Expressao.allCases {
            for susto in Susto.allCases {
                #expect(
                    Medidor.poses.contains(Pose(expressao, susto: susto)),
                    "\(expressao), \(susto)")
            }
        }
    }

    @Test("Na sequência, todo quadro pede um desenho novo")
    func todoQuadroMuda() {
        var ultimo = UltimoDesenho()
        var desenhos = 0
        for pose in Medidor.poses {
            let numeros = pose.numeros(tamanho: [512, 512])
            if ultimo.pede(numeros) { desenhos += 1 }
            ultimo.desenhou(numeros)
        }
        #expect(desenhos == 300)
    }

    @Test("O tempo do quadro de preparo fica à parte, fora da mediana e do pior")
    func preparo() {
        // Com o preparo na conta, a mediana seria 2,5 e o pior, 80.
        #expect(
            medidor([1, 2, 3], preparo: 80).estatistica
                == Estatistica(quadros: 3, mediana: 2, pior: 3, preparo: 80))
        #expect(medidor([9, 1], preparo: 0.5).estatistica?.preparo == 0.5)
    }

    @Test("O relatório é uma linha com a quantidade e os tempos, arredondados na segunda casa")
    func relatorio() {
        #expect(
            Estatistica(quadros: 300, mediana: 2.314, pior: 6.018, preparo: 41.526).relatorio
                == "300 quadros, mediana 2.31 ms, pior 6.02 ms. "
                + "Quadro de preparo, fora da conta: 41.53 ms")
        #expect(
            Estatistica(quadros: 7, mediana: 0.126, pior: 12, preparo: 3).relatorio
                == "7 quadros, mediana 0.13 ms, pior 12.0 ms. "
                + "Quadro de preparo, fora da conta: 3.0 ms")
        #expect(!Estatistica(quadros: 1, mediana: 1, pior: 1, preparo: 1).relatorio.contains("\n"))
    }
}
