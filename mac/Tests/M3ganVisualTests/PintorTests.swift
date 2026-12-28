#if canImport(AppKit)
    import AppKit
    import M3ganPresenca
    import Metal
    import Testing

    @testable import M3ganVisual

    /// Um pedaço do desenho, em pixels, a partir do canto de cima à esquerda.
    struct Recorte: Sendable {
        let x: Int, y: Int, largura: Int, altura: Int

        /// A boca e o olho da esquerda da tela, num rosto de frente com 768 pixels de lado.
        static let boca = Recorte(x: 288, y: 468, largura: 192, altura: 96)
        static let olho = Recorte(x: 232, y: 326, largura: 144, altura: 96)
        /// Um pedaço do fundo da boca no mesmo rosto, com o queixo caído. Fica ao lado dos dentes,
        /// na linha por onde um friso da calota passaria se descesse até ali.
        static let fundoDaBoca = Recorte(x: 344, y: 516, largura: 9, altura: 15)
        /// O olho da esquerda no mesmo rosto, com a íris no meio do recorte.
        static let iris = Recorte(x: 244, y: 312, largura: 128, altura: 128)
        /// O lado do mesmo rosto por onde passam as rachaduras pintadas.
        static let rachadura = Recorte(x: 228, y: 236, largura: 88, altura: 248)
        /// Um pedaço da bochecha num rosto com 1536 pixels de altura e 448 de largura. De tão
        /// perto, o craquelado do esmalte aparece.
        static let craquelado = Recorte(x: 304, y: 960, largura: 64, altura: 64)
        /// A bochecha da esquerda, logo abaixo do olho, num rosto de frente com 256 pixels de
        /// lado.
        static let bochechaDoPequeno = Recorte(x: 32, y: 128, largura: 64, altura: 64)
        /// A bochecha ao lado da boca no estado `travou`, com 768 pixels de lado. Com a cabeça
        /// torta, uma parte dela fica de costas para a luz principal.
        static let bochechaDoTravou = Recorte(x: 412, y: 492, largura: 80, altura: 80)
        /// A calota acima da orelha num rosto de perfil com 768 pixels de lado, do lado que a luz
        /// principal não alcança.
        static let calotaDoPerfil = Recorte(x: 216, y: 280, largura: 64, altura: 64)
        /// A parte de baixo do queixo num rosto visto de baixo, com 384 pixels de lado: o fim das
        /// duas emendas da peça do queixo.
        static let queixoDeBaixo = Recorte(x: 160, y: 256, largura: 64, altura: 64)
        /// A testa e os olhos num rosto visto de cima, com 384 pixels de lado. O olho da direita
        /// aparece inteiro.
        static let olhoDeCima = Recorte(x: 156, y: 216, largura: 144, altura: 144)
    }

    /// Guarda o que o aviso de término recebeu. A placa avisa de uma thread dela.
    final class Avisos: @unchecked Sendable {
        private let trava = NSLock()
        private var lista: [(comando: ObjectIdentifier, certo: Bool)] = []

        var recebidos: [(comando: ObjectIdentifier, certo: Bool)] { trava.withLock { lista } }

        func anota(_ comando: ObjectIdentifier, _ certo: Bool) {
            trava.withLock { lista.append((comando: comando, certo: certo)) }
        }
    }

    /// O desenho lido de volta. A leitura fica só no teste: o `Pintor` não lê pixel.
    @MainActor
    struct Foto {
        let largura: Int, altura: Int
        /// Azul, verde, vermelho e alfa de cada pixel, com a cor já multiplicada pelo alfa, da
        /// linha de cima para a de baixo.
        let bytes: [UInt8]

        /// Desenha os números numa textura do tamanho que eles dizem e lê o recorte pedido, ou o
        /// desenho inteiro.
        init(_ pintor: Pintor, _ numeros: [Float], recorte: Recorte? = nil) throws {
            let inteiro = Recorte(
                x: 0, y: 0, largura: Int(numeros[NumeroDoRosto.resX.rawValue]),
                altura: Int(numeros[NumeroDoRosto.resY.rawValue]))
            let parte = recorte ?? inteiro
            largura = parte.largura
            altura = parte.altura
            let descricao = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Pintor.formato, width: inteiro.largura, height: inteiro.altura,
                mipmapped: false)
            descricao.usage = .renderTarget
            descricao.storageMode = .private
            let aparelho = pintor.aparelho
            let textura = try #require(aparelho.makeTexture(descriptor: descricao))
            try #require(pintor.desenha(numeros, em: textura)).waitUntilCompleted()
            let tamanho = largura * altura * 4
            let copia = try #require(
                aparelho.makeBuffer(length: tamanho, options: .storageModeShared))
            let comandos = try #require(aparelho.makeCommandQueue()?.makeCommandBuffer())
            let leitor = try #require(comandos.makeBlitCommandEncoder())
            leitor.copy(
                from: textura, sourceSlice: 0, sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: parte.x, y: parte.y, z: 0),
                sourceSize: MTLSize(width: largura, height: altura, depth: 1), to: copia,
                destinationOffset: 0, destinationBytesPerRow: largura * 4,
                destinationBytesPerImage: tamanho)
            leitor.endEncoding()
            comandos.commit()
            comandos.waitUntilCompleted()
            bytes = Array(
                UnsafeBufferPointer(
                    start: copia.contents().assumingMemoryBound(to: UInt8.self), count: tamanho))
        }

        /// A grade de 16 por 16 de `FormaDoPrototipo`: em cada célula, a média do alfa e a de cada
        /// canal de cor, na ordem vermelho, verde e azul, arredondadas.
        var assinatura: [UInt8] {
            let grade = 16
            var saida: [UInt8] = []
            for linha in 0..<grade {
                let linhas = (linha * altura / grade)..<((linha + 1) * altura / grade)
                for coluna in 0..<grade {
                    let colunas = (coluna * largura / grade)..<((coluna + 1) * largura / grade)
                    // Na ordem dos bytes do desenho: azul, verde, vermelho e alfa.
                    var somas = [0, 0, 0, 0]
                    for y in linhas {
                        for x in colunas {
                            let i = (y * largura + x) * 4
                            for canal in 0..<4 { somas[canal] += Int(bytes[i + canal]) }
                        }
                    }
                    let pixels = linhas.count * colunas.count
                    for canal in [3, 2, 1, 0] {
                        saida.append(UInt8((somas[canal] + pixels / 2) / pixels))
                    }
                }
            }
            return saida
        }

        /// Vermelho, verde, azul e alfa de um ponto. `x` e `y` são os do shader: o zero no meio
        /// do desenho, o y para cima e 1 na borda de cima.
        func ponto(_ x: Double, _ y: Double) -> [Int] {
            let coluna = Int(x * Double(altura) / 2 + Double(largura) / 2)
            let linha = Int(Double(altura) / 2 - y * Double(altura) / 2)
            let i = (linha * largura + coluna) * 4
            return [bytes[i + 2], bytes[i + 1], bytes[i], bytes[i + 3]].map { Int($0) }
        }
    }

    @MainActor
    @Suite(
        "Desenho do rosto",
        .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
    struct PintorTests {
        /// Quanto a assinatura do Metal pode fugir da do protótipo, em cada média. Entre uma placa
        /// e outra, só muda um ou outro pixel de borda.
        static let folga = 4

        /// Um rosto de frente, de olhos abertos e boca fechada, com o que o teste quer mexer. Os
        /// números do material são os de uma `Pose` em que ninguém mexeu, com a luz dos olhos na
        /// cor de osso. `outros` troca qualquer número, o do material inclusive.
        static func numeros(
            _ largura: Int, _ altura: Int, lid: [Float] = [1, 1], smile: Float = 0, jaw: Float = 0,
            mouth: Float = 0, _ outros: [NumeroDoRosto: Float] = [:]
        ) -> [Float] {
            var numeros = [Float](repeating: 0, count: NumeroDoRosto.allCases.count)
            let valores: [(NumeroDoRosto, Float)] = [
                (.resX, Float(largura)), (.resY, Float(altura)), (.lidE, lid[0]), (.lidD, lid[1]),
                (.smile, smile), (.jaw, jaw), (.mouth, mouth), (.pupil, 0.2), (.glow, 0.8),
                (.level, 0.1), (.eyeB, 1), (.dark, 0.95), (.crack, 0.7), (.halo, 0.45),
                (.tintR, 0.80), (.tintG, 0.92), (.tintB, 0.86),
            ]
            for (numero, valor) in valores { numeros[numero.rawValue] = valor }
            for (numero, valor) in outros { numeros[numero.rawValue] = valor }
            return numeros
        }

        static func hexa(_ bytes: [UInt8]) -> String {
            bytes.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
        }

        /// Confere a assinatura do desenho com a do protótipo. Na falha, mostra a que saiu.
        static func confere(_ foto: Foto, _ esperada: String?, _ nome: String) throws {
            let esperada = try #require(esperada, "\(nome) não tem assinatura")
            let certa = stride(from: 0, to: esperada.count, by: 2).map { i -> UInt8 in
                let inicio = esperada.index(esperada.startIndex, offsetBy: i)
                return UInt8(esperada[inicio..<esperada.index(inicio, offsetBy: 2)], radix: 16) ?? 0
            }
            let saiu = foto.assinatura
            try #require(certa.count == saiu.count, "\(nome): \(certa.count) e \(saiu.count)")
            let diferencas = zip(certa, saiu).map { abs(Int($0) - Int($1)) }
            let maior = diferencas.max() ?? 0
            print("Desenho de \(nome): maior diferença para o protótipo \(maior), folga \(folga)")
            #expect(
                maior <= folga,
                "\(nome): célula \((diferencas.firstIndex(of: maior) ?? 0) / 4). Saiu \(hexa(saiu))"
            )
        }

        @Test(
            "Cada estado desenha o rosto do protótipo aprovado, na pose parada",
            arguments: Expressao.allCases)
        func estado(_ expressao: Expressao) throws {
            let numeros = Pose(expressao, semMovimento: true).numeros(tamanho: SIMD2(256, 256))
            try Self.confere(
                try Foto(try Pintor(), numeros), FormaDoPrototipo.inteiro["\(expressao)"],
                "\(expressao)")
        }

        @Test(
            "Com o cosseno impreciso de outra placa de vídeo, cada estado continua igual ao protótipo",
            arguments: Expressao.allCases)
        func cossenoImpreciso(_ expressao: Expressao) throws {
            // O erro que uma placa pode ter no cosseno, posto de propósito no giro da cabeça.
            let certo = "float c = cos(a), s = sin(a);"
            try #require(ShaderDoRosto.texto.components(separatedBy: certo).count == 2)
            let texto = ShaderDoRosto.texto.replacingOccurrences(
                of: certo, with: "float c = cos(a) - 1.5e-4, s = sin(a);")
            let numeros = Pose(expressao, semMovimento: true).numeros(tamanho: SIMD2(256, 256))
            try Self.confere(
                try Foto(try Pintor(texto: texto), numeros),
                FormaDoPrototipo.inteiro["\(expressao)"], "\(expressao) com o cosseno impreciso")
        }

        @Test("Num desenho mais largo do que alto, o rosto não estica nem sai do meio")
        func largo() throws {
            try Self.confere(
                try Foto(try Pintor(), Self.numeros(320, 256)), FormaDoPrototipo.inteiro["largo"],
                "largo")
        }

        /// Um rosto de frente visto de perto: o que muda nele e o recorte conferido.
        struct DePerto: Sendable, CustomTestStringConvertible {
            let nome: String, janela: String
            var smile: Float = 0
            var jaw: Float = 0
            var mouth: Float = 0
            var testDescription: String { "\(nome)/\(janela)" }
        }

        @Test(
            "De perto, a boca e o olho são os do protótipo: dentes, queixo caído e boca aberta",
            arguments: [
                DePerto(nome: "frente", janela: "olho"), DePerto(nome: "frente", janela: "boca"),
                DePerto(nome: "sorriso", janela: "boca", smile: 1),
                DePerto(nome: "queixoCaido", janela: "boca", jaw: 0.1),
                DePerto(nome: "bocaAberta", janela: "boca", mouth: 1),
            ])
        func dePerto(_ caso: DePerto) throws {
            let numeros = Self.numeros(
                768, 768, smile: caso.smile, jaw: caso.jaw, mouth: caso.mouth)
            let recorte = caso.janela == "olho" ? Recorte.olho : Recorte.boca
            try Self.confere(
                try Foto(try Pintor(), numeros, recorte: recorte),
                FormaDoPrototipo.dePerto[caso.testDescription], caso.testDescription)
        }

        /// Um rosto com números do material mexidos, ou visto de outro lado ou de outro tamanho, e
        /// o recorte conferido.
        struct Material: Sendable, CustomTestStringConvertible {
            let nome: String
            var largura = 768
            var altura = 768
            var recorte: Recorte?
            /// A pose parada de um estado, no lugar do rosto de frente. `numeros` vale por cima.
            var estado: Expressao?
            var numeros: [NumeroDoRosto: Float] = [:]
            var testDescription: String { nome }
        }

        @Test(
            "O material é o do protótipo com outros números da pose, de outro lado e de outro tamanho",
            arguments: [
                // De costas aparece o adesivo da nuca. De perfil, o anel da orelha e o fio da
                // calota, os dois acesos.
                Material(
                    nome: "costas", largura: 256, altura: 256,
                    numeros: [.rotX: 3.14, .rotY: 0.03, .seam: 1, .under: 1]),
                Material(
                    nome: "perfil", largura: 256, altura: 256,
                    numeros: [.rotX: -0.95, .rotY: 0.04, .glow: 0, .seam: 1, .level: 1, .under: 1]),
                // O anel do olho girado, e o olho com menos escuro em volta, menos luz e mais halo.
                Material(nome: "anelGirado", recorte: .iris, numeros: [.ring: 1]),
                Material(
                    nome: "olhoEscuro", recorte: .iris, numeros: [.dark: 0.3, .glow: 0.2, .halo: 1]),
                // As rachaduras pintadas: nenhuma com `crack` em 0, os dois ramos com ele em 1.
                Material(nome: "semRachadura", recorte: .rachadura, numeros: [.crack: 0]),
                Material(nome: "rachaduraInteira", recorte: .rachadura, numeros: [.crack: 1]),
                Material(
                    nome: "craquelado", largura: 448, altura: 1536, recorte: .craquelado,
                    numeros: [.crack: 1]),
                // Com 256 pixels de lado, os cílios e o craquelado não aparecem.
                Material(
                    nome: "rostoPequeno", largura: 256, altura: 256, recorte: .bochechaDoPequeno),
                // Onde a superfície fica de costas para a luz principal, ou quase de lado para
                // quem olha, a luz não fica negativa: no `travou`, com a cabeça torta, e de perfil.
                Material(nome: "travouDePerto", recorte: .bochechaDoTravou, estado: .travou),
                Material(
                    nome: "perfilDePerto", recorte: .calotaDoPerfil,
                    numeros: [.rotX: -0.95, .rotY: 0.04, .glow: 0, .seam: 1, .level: 1, .under: 1]),
                // Visto de baixo, a emenda do queixo acaba na metade da frente da cabeça. Visto de
                // cima, o olho não reflete a janela, que fica do lado da luz principal.
                Material(
                    nome: "deBaixo", largura: 384, altura: 384, recorte: .queixoDeBaixo,
                    numeros: [.rotY: -0.9]),
                Material(
                    nome: "deCima", largura: 384, altura: 384, recorte: .olhoDeCima,
                    numeros: [.rotY: 0.9]),
            ])
        func material(_ caso: Material) throws {
            var numeros = Self.numeros(caso.largura, caso.altura, caso.numeros)
            if let estado = caso.estado {
                numeros = Pose(estado, semMovimento: true).numeros(
                    tamanho: SIMD2(Float(caso.largura), Float(caso.altura)))
                for (numero, valor) in caso.numeros { numeros[numero.rawValue] = valor }
            }
            try Self.confere(
                try Foto(try Pintor(), numeros, recorte: caso.recorte),
                FormaDoPrototipo.material[caso.nome], caso.nome)
        }

        @Test(
            "Com o queixo caído, o fundo da boca é liso: o friso da calota fica no alto da cabeça")
        func fundoDaBoca() throws {
            let foto = try Foto(
                try Pintor(), Self.numeros(768, 768, jaw: 0.1), recorte: .fundoDaBoca)
            // O recorte tem de estar desenhado: numa textura vazia a cor também não muda.
            print("Fundo da boca: o alfa mais baixo é \(foto.menorAlfa)")
            #expect(foto.menorAlfa == 255, "fundo da boca com alfa \(foto.menorAlfa)")
            // Não compara com o protótipo: no recorte a cor quase não muda, e um friso ali
            // deixaria uma linha escura.
            for canal in 0..<3 {
                let valores = stride(from: canal, to: foto.bytes.count, by: 4).map {
                    foto.bytes[$0]
                }
                let menor = try #require(valores.min())
                let maior = try #require(valores.max())
                print("Fundo da boca, canal \(canal): a cor vai de \(menor) a \(maior)")
                #expect(maior - menor <= 12, "canal \(canal): de \(menor) a \(maior)")
            }
        }

        /// Dois pontos têm a mesma cor quando nenhum canal foge mais de 12.
        static func igual(_ cor: [Int], _ esperada: [Int]) -> Bool {
            zip(cor, esperada).allSatisfy { abs($0 - $1) <= 12 }
        }

        /// A cor de cada parte do rosto de frente no protótipo, com 768 pixels de lado. Os pontos
        /// ficam onde a cor quase não muda de um pixel para o vizinho.
        static let pontosDasPartes: [(nome: String, x: Double, y: Double, cor: [Int])] = [
            ("a porcelana da testa", 0, 0.30, [208, 204, 192, 255]),
            ("a pupila da esquerda", -0.199, 0.021, [32, 35, 37, 255]),
            ("a pupila da direita", 0.199, 0.021, [32, 35, 37, 255]),
            ("o titânio da calota", 0, 0.60, [73, 73, 73, 255]),
            // A luz principal vem da esquerda da tela: uma orelha fica clara e a outra, na sombra.
            ("a orelha da esquerda, na luz", -0.501, 0.043, [221, 219, 215, 255]),
            ("a orelha da direita, na sombra", 0.475, 0.10, [46, 47, 47, 255]),
            // O pescoço é escuro e some aos poucos na borda de baixo.
            ("a borracha do pescoço", 0, -0.71, [11, 12, 12, 255]),
            ("o pescoço sumindo", 0, -0.80, [20, 21, 21, 220]),
            ("o pescoço quase sumido", 0, -0.90, [12, 13, 13, 85]),
        ]

        @Test("De frente, cada parte do rosto fica no lugar e tem a cor do material dela")
        func partes() throws {
            let foto = try Foto(try Pintor(), Self.numeros(768, 768))
            for parte in Self.pontosDasPartes {
                let cor = foto.ponto(parte.x, parte.y)
                #expect(Self.igual(cor, parte.cor), "\(parte.nome): saiu \(cor)")
            }
            // Fora do rosto, o desenho é transparente, para o app de baixo aparecer.
            #expect(foto.ponto(0, 0.97) == [0, 0, 0, 0])
            #expect(foto.ponto(-0.95, 0.95) == [0, 0, 0, 0])
        }

        @Test(
            "A pálpebra da esquerda da tela obedece ao primeiro número, e a da direita, ao segundo")
        func palpebras() throws {
            let pintor = try Pintor()
            // No meio do olho, a pupila com ele aberto e a porcelana da pálpebra com ele fechado.
            let pupila = [32, 35, 37, 255]
            let palpebra = [124, 116, 95, 255]
            let esquerdo = try Foto(pintor, Self.numeros(768, 768, lid: [1, 0]))
            #expect(Self.igual(esquerdo.ponto(-0.199, 0.021), pupila))
            #expect(Self.igual(esquerdo.ponto(0.199, 0.021), palpebra))
            let direito = try Foto(pintor, Self.numeros(768, 768, lid: [0, 1]))
            #expect(Self.igual(direito.ponto(-0.199, 0.021), palpebra))
            #expect(Self.igual(direito.ponto(0.199, 0.021), pupila))
        }

        /// Uma textura pequena, que ninguém lê, só para o desenho ter onde cair.
        static func textura(_ pintor: Pintor) throws -> MTLTexture {
            let descricao = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Pintor.formato, width: 8, height: 8, mipmapped: false)
            descricao.usage = .renderTarget
            descricao.storageMode = .private
            return try #require(pintor.aparelho.makeTexture(descriptor: descricao))
        }

        @Test("Com números de menos ou de mais, não desenha")
        func numerosErrados() throws {
            let pintor = try Pintor()
            let textura = try Self.textura(pintor)
            let certos = Self.numeros(8, 8)
            #expect(pintor.desenha(Array(certos.dropLast()), em: textura) == nil)
            #expect(pintor.desenha(certos + [0], em: textura) == nil)
            #expect(pintor.desenhos == 0)
            #expect(pintor.desenha(certos, em: textura) != nil)
            #expect(pintor.desenhos == 1)
            // Sem tela para mostrar, o desenho fica só na textura.
            #expect(pintor.mostrados == 0)
        }

        /// O erro de criar o desenho com este texto, ou `nil` quando dá certo.
        static func erro(com texto: String) -> ErroDoRosto? {
            do throws(ErroDoRosto) {
                _ = try Pintor(texto: texto)
                return nil
            } catch {
                return error
            }
        }

        @Test("Um erro de escrita no shader vira erro com a linha, sem fechar o app")
        func erroDeEscrita() throws {
            let linhas = ShaderDoRosto.texto.components(separatedBy: "\n")
            let lugar = try #require(linhas.firstIndex { $0.contains("float resX, resY;") })
            var quebradas = linhas
            quebradas[lugar] = quebradas[lugar].replacingOccurrences(
                of: "resX, resY", with: "resX resY")
            guard case .shader(let mensagem)? = Self.erro(com: quebradas.joined(separator: "\n"))
            else {
                Issue.record("O texto quebrado não deu erro de shader")
                return
            }
            print("Erro de shader que o teste provocou: \(mensagem)")
            #expect(mensagem.contains("program_source:\(lugar + 1):"), "\(mensagem)")
        }

        @Test(
            "Um texto sem uma das duas funções vira erro de shader",
            arguments: ["vertex Canto cantos(", "fragment float4 rosto("])
        func semFuncao(_ declaracao: String) {
            let texto = ShaderDoRosto.texto.replacingOccurrences(
                of: declaracao, with: declaracao.replacingOccurrences(of: "(", with: "2("))
            #expect(texto != ShaderDoRosto.texto)
            #expect(Self.erro(com: texto) == .shader("O texto não tem as funções cantos e rosto."))
        }

        @Test(
            "A medição não vale se a placa não termina um quadro com sucesso, o de preparo inclusive",
            arguments: [1, 2, 301])
        func medicaoComErro(_ ruim: Int) throws {
            let pintor = try Pintor()
            var conferidos = 0
            let estatistica = pintor.mede(lado: 64) { _ in
                conferidos += 1
                return conferidos != ruim
            }
            #expect(estatistica == nil)
            // A medição para no quadro que falhou. O primeiro é o de preparo.
            #expect(conferidos == ruim)
            #expect(pintor.desenhos == ruim)
        }

        @Test("Com todos os quadros terminados, a medição confere os 301 e traz o preparo à parte")
        func medicaoConferida() throws {
            let pintor = try Pintor()
            var conferidos = 0
            let medida = pintor.mede(lado: 64) { comandos in
                conferidos += 1
                return Pintor.terminou(comandos.status)
            }
            let estatistica = try #require(medida)
            #expect(conferidos == 301)
            #expect(estatistica.quadros == 300 && estatistica.preparo > 0)
        }

        @Test("Dos estados de um comando, só o de terminado sem erro conta como terminado")
        func terminou() {
            // O estado de erro é o que a placa dá ao comando que ela não conseguiu terminar.
            let estados: [MTLCommandBufferStatus] = [
                .notEnqueued, .enqueued, .committed, .scheduled, .completed, .error,
            ]
            let terminados = estados.filter { Pintor.terminou($0) }
            #expect(terminados == [MTLCommandBufferStatus.completed])
        }

        @Test("O comando que a placa terminou conta como terminado, e o que nunca foi enviado, não")
        func terminouDeVerdade() throws {
            let pintor = try Pintor()
            let textura = try Self.textura(pintor)
            let feito = try #require(pintor.desenha(Self.numeros(8, 8), em: textura))
            feito.waitUntilCompleted()
            #expect(Pintor.terminou(feito.status))
            // Um comando que nunca foi enviado não chega à placa.
            let parado = try #require(pintor.aparelho.makeCommandQueue()?.makeCommandBuffer())
            #expect(!Pintor.terminou(parado.status))
        }

        @Test("O aviso de término pedido no desenho chega com o comando, quando a placa termina")
        func avisoDeTermino() throws {
            let pintor = try Pintor()
            let textura = try Self.textura(pintor)
            let avisos = Avisos()
            let chegou = DispatchSemaphore(value: 0)
            let enviado = pintor.desenha(Self.numeros(8, 8), em: textura) { terminado in
                avisos.anota(ObjectIdentifier(terminado), Pintor.terminou(terminado.status))
                chegou.signal()
            }
            let comandos = try #require(enviado)
            // A placa avisa de uma thread dela, então esperar aqui não trava o aviso.
            #expect(chegou.wait(timeout: .now() + 20) == .success)
            let recebidos = avisos.recebidos
            #expect(recebidos.count == 1)
            #expect(recebidos.first?.comando == ObjectIdentifier(comandos))
            #expect(recebidos.first?.certo == true)
        }

        @Test("O medidor desenha 300 quadros e só devolve os tempos")
        func medicao() throws {
            let pintor = try Pintor()
            let textura = try Self.textura(pintor)
            var mediana = 0.0
            for (vez, lado) in [250, 500].enumerated() {
                let estatistica = try #require(pintor.mede(lado: lado))
                mediana = estatistica.mediana
                #expect(estatistica.quadros == Medidor.poses.count)
                #expect(estatistica.quadros == 300)
                #expect(estatistica.mediana > 0)
                #expect(estatistica.pior >= estatistica.mediana)
                #expect(estatistica.preparo > 0)
                // Um desenho antes, que prepara a placa e fica fora da conta, e os 300 medidos.
                #expect(pintor.desenhos == 301 * (vez + 1))
                print(
                    "Medição do desenho em \(pintor.aparelho.name), \(lado) pixels de lado:",
                    estatistica.relatorio)
            }
            // A medição não vai para a tela.
            #expect(pintor.mostrados == 0)
            // A medição espera a placa terminar cada quadro. Por isso, quando ela volta, o desenho
            // seguinte, de 8 pixels de lado, não encontra fila: termina em até 16 medianas do
            // quadro de 500 pixels. Um soluço da máquina também atrasa um desenho, então valem
            // três tentativas, cada uma depois de uma medição.
            var tempos: [String] = []
            var livre = false
            for vez in 0..<3 where !livre {
                if vez > 0 { mediana = try #require(pintor.mede(lado: 500)).mediana }
                let inicio = ProcessInfo.processInfo.systemUptime
                try #require(pintor.desenha(Self.numeros(8, 8), em: textura)).waitUntilCompleted()
                let seguinte = (ProcessInfo.processInfo.systemUptime - inicio) * 1000
                tempos.append("\(seguinte) ms depois de mediana de \(mediana) ms")
                livre = seguinte < mediana * 16
            }
            let relato = tempos.joined(separator: "; ")
            print("Desenho seguinte à medição:", relato)
            #expect(livre, "\(relato)")
        }
    }

    @MainActor
    @Test("Sem placa de vídeo que o Metal use, o desenho não é criado e o erro diz por quê")
    func semMetal() {
        do throws(ErroDoRosto) {
            _ = try Pintor(aparelho: nil)
            Issue.record("Criou o desenho sem aparelho")
        } catch {
            #expect(error == .semMetal)
        }
    }
#endif
