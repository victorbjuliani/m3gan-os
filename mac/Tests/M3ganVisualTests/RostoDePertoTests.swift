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
        /// Uma tira em pé no meio da calota. Um anel a cruza na linha 8.
        static let anel = Recorte(x: 380, y: 170, largura: 8, altura: 16)
        /// O meio do pescoço, logo abaixo do queixo, na parte que ainda não some.
        static let pescoco = Recorte(x: 380, y: 636, largura: 8, altura: 32)
        /// A fileira de dentes, com o queixo caído. Quatro divisões entre dentes caem nas colunas
        /// 3, 15, 38 e 50.
        static let dentes = Recorte(x: 356, y: 514, largura: 54, altura: 6)
        /// Um pedaço da quebra, num rosto com 1536 pixels de altura. O desenho tem só 448 de
        /// largura, a faixa do meio, para a placa trabalhar menos. Da esquerda para a direita: a
        /// máscara, um dente do recorte miúdo e a calota.
        static let quebra = Recorte(x: 414, y: 556, largura: 20, altura: 2)
    }

    /// Um risco escuro que atravessa um recorte.
    struct Risco: CustomStringConvertible {
        /// Quanto o pixel mais escuro de uma fileira fica abaixo da mediana dela. Vale a fileira
        /// em que essa distância é a menor.
        let desnivel: Int
        /// As posições em que o pixel mais escuro caiu, de fileira em fileira.
        let lugares: [Int]

        var description: String {
            let onde = lugares.map { "\($0)" }.joined(separator: " e ")
            return "desnível de \(desnivel), na posição \(onde)"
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

        /// Procura um risco escuro que atravessa o recorte de cima a baixo (`emPe`) ou de lado a
        /// lado. Cada fileira que cruza o risco dá o pixel mais escuro dela.
        func risco(emPe: Bool) -> Risco {
            var desnivel = Int.max
            var lugares: Set<Int> = []
            for fileira in 0..<(emPe ? altura : largura) {
                let niveis = (0..<(emPe ? largura : altura)).map {
                    emPe ? nivel($0, fileira) : nivel(fileira, $0)
                }
                let menor = niveis.min() ?? 0
                desnivel = min(desnivel, niveis.sorted()[niveis.count / 2] - menor)
                lugares.insert(niveis.firstIndex(of: menor) ?? 0)
            }
            return Risco(desnivel: desnivel, lugares: lugares.sorted())
        }
    }

    @MainActor
    @Suite(
        "Detalhes do rosto, de perto",
        .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
    struct RostoDePertoTests {
        // Medido é o valor do desenho certo no Mac da CI, numa placa de vídeo virtual. O outro
        // número é o do mesmo desenho com o detalhe mais fraco ou fora do lugar. O limite fica
        // entre os dois, mais perto do segundo onde o valor certo cai com o desenho deslocado uma
        // fração de pixel. A folga é quanto o valor medido pode cair sem o teste reprovar.

        /// Quanto a parede de cada narina fica acima do vão. Medido: 80 e 74. Com uma narina só:
        /// 36. Folga de 19.
        static let contrasteDasNarinas = 55
        /// Quanto a cor cai ao entrar no sulco. Medido: 34. Sem o sulco: 17. Folga de 9.
        static let quedaDoSulco = 25
        /// O desnível de cada friso. Medido: 23 e 23. Com o friso pela metade: 9 no da esquerda,
        /// que reprova, e 12 no da direita, que passa. Folga de 12.
        static let desnivelDoFriso = 11
        /// O desnível do anel. Medido: 13. Com os anéis mais espaçados: 3. Folga de 7.
        static let desnivelDoAnel = 6
        /// Quanto um friso ou um anel pode fugir da posição 8. Medido: nada. Fora do lugar, o
        /// friso foge 6.
        static let folgaDoLugar = 3
        /// Quanto a cor varia no pescoço. Medido: 11. Com a sanfona pela metade: 6. Folga de 3.
        static let variacaoDaSanfona = 8
        /// O degrau de cada divisão dos dentes. Medido: 23. Com a divisão rasa: 9. Folga de 7.
        static let degrauDosDentes = 16
        /// Quanto a máscara fica acima do dente miúdo e da calota. Medido: 59 e 60. Com o recorte
        /// miúdo pela metade: 19. Folga de 21.
        static let contrasteDaQuebra = 38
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
            let vao = foto.niveis(29...35, 31...33).min() ?? 0
            let esquerda = (foto.niveis(20...28, 30...34).max() ?? 0) - vao
            let direita = (foto.niveis(36...44, 30...34).max() ?? 0) - vao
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

        @Test("No alto da cabeça, cada friso da calota é um risco escuro em pé, no lugar dele")
        func frisos() throws {
            let tiras = [("esquerda", Recorte.frisoDaEsquerda), ("direita", Recorte.frisoDaDireita)]
            for (lado, tira) in tiras {
                let risco = try deFrente(tira).risco(emPe: true)
                print("Friso da \(lado): \(risco), limite \(Self.desnivelDoFriso)")
                let noLugar = risco.lugares.allSatisfy { abs($0 - 8) <= Self.folgaDoLugar }
                #expect(risco.desnivel >= Self.desnivelDoFriso, "friso da \(lado): \(risco)")
                #expect(noLugar, "friso da \(lado) fora do lugar: \(risco)")
            }
        }

        @Test("No meio da calota, o anel é um risco escuro deitado, no lugar dele")
        func anel() throws {
            let risco = try deFrente(.anel).risco(emPe: false)
            print("Anel da calota: \(risco), limite \(Self.desnivelDoAnel)")
            let noLugar = risco.lugares.allSatisfy { abs($0 - 8) <= Self.folgaDoLugar }
            #expect(risco.desnivel >= Self.desnivelDoAnel, "anel: \(risco)")
            #expect(noLugar, "anel fora do lugar: \(risco)")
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
