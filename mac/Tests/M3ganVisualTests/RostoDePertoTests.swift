#if canImport(AppKit)
    import Metal
    import Testing

    @testable import M3ganVisual

    extension Recorte {
        // Recortes de um rosto de frente com 768 pixels de lado, fora o da quebra. Cada um pega um
        // detalhe fino, que a grade de 16 por 16 do desenho inteiro não mostra.

        /// O nariz, com as narinas e o sulco que desce até a boca.
        static let nariz = Recorte(x: 352, y: 430, largura: 64, altura: 64)
        /// Uma tira do alto da cabeça em volta de cada friso da calota. O friso desce pela coluna
        /// 8 da tira.
        static let frisoDaEsquerda = Recorte(x: 339, y: 156, largura: 16, altura: 8)
        static let frisoDaDireita = Recorte(x: 410, y: 156, largura: 16, altura: 8)
        /// Uma tira em pé no meio da calota, acima da máscara. Um anel a cruza na linha 8.
        static let anel = Recorte(x: 380, y: 171, largura: 8, altura: 13)
        /// O meio do pescoço, logo abaixo do queixo, na parte que ainda não some.
        static let pescoco = Recorte(x: 380, y: 636, largura: 8, altura: 32)
        /// A fileira de dentes, com o queixo caído. Quatro divisões entre dentes caem nas colunas
        /// 3, 15, 38 e 50.
        static let dentes = Recorte(x: 356, y: 514, largura: 54, altura: 6)
        /// O pé da fresta que separa a peça do queixo da máscara, com o queixo caído, do lado
        /// direito da tela. A fresta escura desce pela coluna 10, com a parede clara dela na
        /// coluna 11, e acaba na borda da máscara.
        static let frestaDoQueixo = Recorte(x: 430, y: 596, largura: 22, altura: 24)
        /// Um pedaço da quebra, num rosto com 1536 pixels de altura. O desenho tem só 448 de
        /// largura, a faixa do meio, para a placa trabalhar menos. Da esquerda para a direita: a
        /// máscara, um dente do recorte miúdo e a calota.
        static let quebra = Recorte(x: 414, y: 556, largura: 20, altura: 2)
    }

    /// Um traço claro que atravessa um recorte: a luz na borda de um friso ou de um anel.
    struct Traco: CustomStringConvertible {
        /// Quanto o pixel do traço fica acima da média dos dois que estão a dois pixels dele, um
        /// de cada lado. Vale a fileira em que essa distância é a menor.
        let destaque: Int
        /// As posições em que o traço caiu, de fileira em fileira.
        let lugares: [Int]

        var description: String {
            let onde = lugares.map { "\($0)" }.joined(separator: " e ")
            return "destaque de \(destaque), na posição \(onde)"
        }
    }

    extension Foto {
        /// A média dos três canais de cor de um pixel.
        func nivel(_ x: Int, _ y: Int) -> Int {
            let i = (y * largura + x) * 4
            return (Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2])) / 3
        }

        /// Os níveis de uma janela do recorte, linha por linha.
        func niveis(_ colunas: ClosedRange<Int>, _ linhas: ClosedRange<Int>) -> [Int] {
            linhas.flatMap { y in colunas.map { nivel($0, y) } }
        }

        /// O alfa mais baixo do recorte.
        var menorAlfa: Int {
            stride(from: 3, to: bytes.count, by: 4).map { Int(bytes[$0]) }.min() ?? 0
        }

        /// Procura um traço claro que atravessa o recorte de cima a baixo (`emPe`) ou de lado a
        /// lado. Cada fileira que cruza o traço dá o pixel que mais se destaca dos dois que estão
        /// a dois pixels dele.
        func traco(emPe: Bool) -> Traco {
            var destaque = Int.max
            var lugares: Set<Int> = []
            for fileira in 0..<(emPe ? altura : largura) {
                let niveis = (0..<(emPe ? largura : altura)).map {
                    emPe ? nivel($0, fileira) : nivel(fileira, $0)
                }
                var maior = Int.min
                var lugar = 0
                for i in 2..<(niveis.count - 2) {
                    let acima = niveis[i] - (niveis[i - 2] + niveis[i + 2]) / 2
                    if acima > maior {
                        maior = acima
                        lugar = i
                    }
                }
                destaque = min(destaque, maior)
                lugares.insert(lugar)
            }
            return Traco(destaque: destaque, lugares: lugares.sorted())
        }
    }

    @MainActor
    @Suite(
        "Detalhes do rosto, de perto",
        .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
    struct RostoDePertoTests {
        // Medido é o valor do desenho certo no Mac da CI, numa placa de vídeo virtual. O limite
        // fica no meio do caminho entre dois outros valores: o do desenho errado mais parecido
        // que o teste tem de reprovar e o mais baixo do desenho certo feito com contas levemente
        // diferentes, como em outra placa de vídeo: deslocado um quarto ou meio pixel, ou com
        // outro passo do raio.

        /// Quanto a parede de cada narina fica acima do vão. Medido: 74 e 74. Com contas
        /// diferentes cai até 64. Com uma narina só, a que falta dá 31.
        static let contrasteDasNarinas = 47
        /// Quanto a cor cai ao entrar no sulco. Medido: 72, e não cai com contas diferentes. Sem
        /// o sulco: 40.
        static let quedaDoSulco = 56
        /// O destaque do traço de cada friso. Medido: 57 e 63. Deslocado um quarto de pixel, o da
        /// esquerda cai a 17. Com o friso pela metade, o da esquerda dá 4.
        static let destaqueDoFriso = 10
        /// O destaque do traço do anel. Medido: 95. Deslocado meio pixel: 70. Sem os anéis: 3.
        static let destaqueDoAnel = 36
        /// Quanto um friso ou um anel pode fugir da posição 8. Medido: nada. Deslocado meio
        /// pixel, foge 1. Com os anéis mais espaçados, o anel foge 3. Fora do lugar, o friso foge
        /// até 6.
        static let folgaDoLugar = 2
        /// Quanto a cor varia no pescoço. Medido: 33. Com contas diferentes: 32. Com a sanfona
        /// pela metade: 10.
        static let variacaoDaSanfona = 21
        /// O degrau de cada divisão dos dentes. Medido: 122. Deslocado meio pixel: 67. Com a
        /// divisão pintada com o dobro da largura: 20.
        static let degrauDosDentes = 43
        /// Quanto a máscara fica acima do dente miúdo e da calota. Medido: 57 e 48. Com contas
        /// diferentes cai até 47. Com o recorte miúdo pela metade: 9.
        static let contrasteDaQuebra = 28
        /// O pixel mais claro em volta do pé da fresta do queixo. Este limite é um teto. Medido:
        /// 139, igual com contas diferentes. Com a luz de contorno sem piso, o pé da fresta, que
        /// fica de costas para quem olha, acende e chega a 203.
        static let brilhoDaFresta = 171
        /// Quanto o meio do desenho largo pode fugir do quadrado. Medido: nada. Com o contorno
        /// medido pela largura: 128.
        static let folgaDoMeio = 8

        let pintor: Pintor

        init() throws { pintor = try Pintor() }

        /// O rosto de frente com 768 pixels de lado, só no recorte pedido.
        func deFrente(_ recorte: Recorte, jaw: Float = 0) throws -> Foto {
            try Foto(pintor, PintorTests.numeros(768, 768, jaw: jaw), recorte: recorte)
        }

        @Test(
            "De perto, o nariz tem a forma do protótipo: as narinas e o sulco que desce até a boca")
        func nariz() throws {
            try PintorTests.confere(
                try deFrente(.nariz), FormaDoPrototipo.dePerto["frente/nariz"], "frente/nariz")
        }

        @Test("Debaixo do nariz, cada narina tem uma parede clara, e o vão entre as duas é escuro")
        func narinas() throws {
            let foto = try deFrente(.nariz)
            // O vão fica entre as colunas 29 e 35. A parede de cada narina fica logo ao lado
            // dele, e a janela para antes da bochecha, que é clara com ou sem narina.
            let vao = foto.niveis(29...35, 31...33).min() ?? 0
            let esquerda = (foto.niveis(23...27, 31...33).max() ?? 0) - vao
            let direita = (foto.niveis(36...41, 31...33).max() ?? 0) - vao
            let relato = "parede da esquerda \(esquerda) acima do vão, parede da direita \(direita)"
            print("Narinas: \(relato), limite \(Self.contrasteDasNarinas)")
            #expect(min(esquerda, direita) >= Self.contrasteDasNarinas, "narinas: \(relato)")
        }

        @Test("Entre as narinas, o sulco escurece a base do nariz")
        func sulco() throws {
            let foto = try deFrente(.nariz)
            // A linha 26 do recorte passa acima do sulco, e a 30, por dentro dele.
            let queda = (26...33).map { foto.nivel($0, 26) - foto.nivel($0, 30) }.min() ?? 0
            print("Sulco: a cor cai \(queda) ao entrar nele, limite \(Self.quedaDoSulco)")
            #expect(queda >= Self.quedaDoSulco, "sulco: a cor cai \(queda)")
        }

        @Test("No alto da cabeça, a luz pega a borda de cada friso da calota: um traço claro em pé")
        func frisos() throws {
            let tiras = [("esquerda", Recorte.frisoDaEsquerda), ("direita", Recorte.frisoDaDireita)]
            for (lado, tira) in tiras {
                let traco = try deFrente(tira).traco(emPe: true)
                print("Friso da \(lado): \(traco), limite \(Self.destaqueDoFriso)")
                let noLugar = traco.lugares.allSatisfy { abs($0 - 8) <= Self.folgaDoLugar }
                #expect(traco.destaque >= Self.destaqueDoFriso, "friso da \(lado): \(traco)")
                #expect(noLugar, "friso da \(lado) fora do lugar: \(traco)")
            }
        }

        @Test("No meio da calota, a luz pega a borda do anel: um traço claro deitado, no lugar dele")
        func anel() throws {
            let traco = try deFrente(.anel).traco(emPe: false)
            print("Anel da calota: \(traco), limite \(Self.destaqueDoAnel)")
            let noLugar = traco.lugares.allSatisfy { abs($0 - 8) <= Self.folgaDoLugar }
            #expect(traco.destaque >= Self.destaqueDoAnel, "anel: \(traco)")
            #expect(noLugar, "anel fora do lugar: \(traco)")
        }

        @Test("No pescoço, a sanfona faz a cor subir e descer de cima a baixo")
        func sanfona() throws {
            let foto = try deFrente(.pescoco)
            #expect(foto.menorAlfa == 255, "pescoço com alfa \(foto.menorAlfa)")
            // Sem a sanfona, o pescoço liso tem a mesma cor do alto ao pé de cada coluna.
            let variacoes = (0..<foto.largura).map { x -> Int in
                let niveis = (0..<foto.altura).map { foto.nivel(x, $0) }
                return (niveis.max() ?? 0) - (niveis.min() ?? 0)
            }
            let variacao = variacoes.min() ?? 0
            print("Sanfona do pescoço: a cor varia \(variacao), limite \(Self.variacaoDaSanfona)")
            #expect(variacao >= Self.variacaoDaSanfona, "sanfona: a cor varia \(variacao)")
        }

        @Test("Com o queixo caído, cada divisão entre os dentes é um degrau de cor")
        func dentes() throws {
            let foto = try deFrente(.dentes, jaw: 0.1)
            var degrau = Int.max
            for y in 0..<foto.altura {
                for divisao in [3, 15, 38, 50] {
                    // A divisão é escura, e o dente à direita dela, claro. A subida vale um pixel
                    // para cada lado.
                    let subidas = ((divisao - 1)...(divisao + 1)).map {
                        foto.nivel($0 + 2, y) - foto.nivel($0, y)
                    }
                    degrau = min(degrau, subidas.max() ?? 0)
                }
            }
            print("Divisão dos dentes: o menor degrau é \(degrau), limite \(Self.degrauDosDentes)")
            #expect(degrau >= Self.degrauDosDentes, "dentes: degrau de \(degrau)")
        }

        @Test("Com o queixo caído, a luz de contorno não acende o pé da fresta do queixo")
        func fresta() throws {
            let foto = try deFrente(.frestaDoQueixo, jaw: 0.1)
            let brilho = foto.niveis(0...(foto.largura - 1), 0...(foto.altura - 1)).max() ?? 255
            let relato = "o pixel mais claro vale \(brilho)"
            print("Fresta do queixo: \(relato), limite \(Self.brilhoDaFresta)")
            #expect(brilho <= Self.brilhoDaFresta, "fresta do queixo: \(relato)")
        }

        @Test(
            "Na quebra, um dente do recorte miúdo tem a cor da calota, com a máscara clara ao lado")
        func quebra() throws {
            let foto = try Foto(pintor, PintorTests.numeros(448, 1536), recorte: .quebra)
            /// A média de dois por dois pixels, a partir da coluna dada.
            func bloco(_ x: Int) -> Int {
                let cantos = [(x, 0), (x + 1, 0), (x, 1), (x + 1, 1)]
                return cantos.map { foto.nivel($0.0, $0.1) }.reduce(0, +) / 4
            }
            let mascara = bloco(1)
            let dente = bloco(9)
            let calota = bloco(18)
            let relato = "máscara \(mascara), dente miúdo \(dente), calota \(calota)"
            print("Quebra: \(relato), limite \(Self.contrasteDaQuebra)")
            #expect(mascara - dente >= Self.contrasteDaQuebra, "quebra: \(relato)")
            #expect(mascara - calota >= Self.contrasteDaQuebra, "quebra: \(relato)")
        }

        @Test(
            "Num desenho com o dobro da largura, o rosto fica no meio, igual ao do desenho quadrado")
        func meioDoLargo() throws {
            let quadrado = try Foto(pintor, PintorTests.numeros(256, 256))
            let largo = try Foto(pintor, PintorTests.numeros(512, 256))
            var diferenca = 0
            var fora = 0
            for y in 0..<256 {
                for x in 0..<512 {
                    for canal in 0..<4 {
                        let valor = Int(largo.bytes[(y * 512 + x) * 4 + canal])
                        if (128..<384).contains(x) {
                            let certo = Int(quadrado.bytes[(y * 256 + x - 128) * 4 + canal])
                            diferenca = max(diferenca, abs(valor - certo))
                        } else {
                            fora = max(fora, valor)
                        }
                    }
                }
            }
            let relato =
                "maior diferença para o quadrado \(diferenca), maior valor fora do meio \(fora)"
            print("Meio do desenho largo: \(relato), limite \(Self.folgaDoMeio)")
            #expect(diferenca <= Self.folgaDoMeio, "meio do largo: \(relato)")
            #expect(fora == 0, "meio do largo: \(relato)")
        }
    }
#endif
