#if canImport(AppKit)
    import Foundation
    import M3ganPresenca
    import Metal
    import Testing

    @testable import M3ganVisual

    /// Um canal de cor de um pixel da `Foto`, pelo lugar dele nos bytes.
    enum CanalDaFoto: Int, Sendable {
        case azul, verde, vermelho
    }

    extension Recorte {
        /// O menor recorte que cobre este e o outro.
        func com(_ outro: Recorte?) -> Recorte {
            guard let outro else { return self }
            let esquerda = min(x, outro.x)
            let topo = min(y, outro.y)
            let direita = max(x + largura, outro.x + outro.largura)
            let base = max(y + altura, outro.y + outro.altura)
            return Recorte(x: esquerda, y: topo, largura: direita - esquerda, altura: base - topo)
        }
    }

    extension Foto {
        /// A soma dos canais pedidos num pedaço da foto. `parte` vem nas medidas do desenho
        /// inteiro, e `lido` é o recorte que a foto leu.
        func soma(_ parte: Recorte, lido: Recorte, _ canais: [CanalDaFoto]) -> Int {
            var soma = 0
            for y in (parte.y - lido.y)..<(parte.y - lido.y + parte.altura) {
                for x in (parte.x - lido.x)..<(parte.x - lido.x + parte.largura) {
                    let pixel = (y * largura + x) * 4
                    for canal in canais { soma += Int(bytes[pixel + canal.rawValue]) }
                }
            }
            return soma
        }

        /// Quantos pixels de um pedaço mudam mais de 8 níveis desta foto para a outra, que leu o
        /// mesmo recorte.
        func mudam(para outra: Foto, _ parte: Recorte, lido: Recorte) -> Int {
            var quantos = 0
            for y in (parte.y - lido.y)..<(parte.y - lido.y + parte.altura) {
                for x in (parte.x - lido.x)..<(parte.x - lido.x + parte.largura)
                where abs(nivel(x, y) - outra.nivel(x, y)) > 8 {
                    quantos += 1
                }
            }
            return quantos
        }
    }

    /// Uma medida de um uso do material do rosto: um número só, tirado de um desenho ou da
    /// comparação de dois. Cada uma olha uma pose e um lugar em que só aquele uso responde, e
    /// reprova quando ele sai do shader ou muda mais do que a metade do efeito dele.
    ///
    /// O número de referência é o que a medida dá no protótipo aprovado na #3, desenhado fora do
    /// app como as assinaturas de `FormaDoPrototipo`. A folga é a metade da distância até o que o
    /// protótipo dá com o uso trocado: uma mudança menor do que essa metade passa. Nenhum dos
    /// dois números sai do desenho do app.
    struct MedidaDoMaterial: Sendable, CustomTestStringConvertible {
        enum Conta: Sendable {
            /// A soma do recorte no desenho `a` menos a soma no desenho `b`.
            case entreDesenhos
            /// Quantos pixels do recorte mudam mais de 8 níveis do desenho `a` para o `b`. Os do
            /// segundo recorte, que fica dentro do primeiro, não contam.
            case pixelsQueMudam
            /// No desenho `a`, a soma do recorte menos a do segundo recorte.
            case entreRecortes
            /// No desenho `a`, a soma do recorte.
            case somaDoRecorte
        }

        let nome: String
        var largura = 768
        var altura = 768
        var conta = Conta.entreDesenhos
        /// O que muda no rosto de frente de `PintorTests.numeros`: nos dois desenhos, só no `a`
        /// e só no `b`.
        var comum: [NumeroDoRosto: Float] = [:]
        var a: [NumeroDoRosto: Float] = [:]
        var b: [NumeroDoRosto: Float] = [:]
        let recorte: Recorte
        var segundo: Recorte?
        var canais: [CanalDaFoto] = [.vermelho, .verde, .azul]
        let prototipo: Int
        let folga: Int

        var testDescription: String { nome }

        /// A luz dos olhos na cor de osso, a de quase todos os estados, e na vermelha.
        static let osso: [NumeroDoRosto: Float] = [.tintR: 0.80, .tintG: 0.92, .tintB: 0.86]
        static let vermelha: [NumeroDoRosto: Float] = [.tintR: 1.0, .tintG: 0.15, .tintB: 0.08]

        static let todas: [MedidaDoMaterial] = [
            // O craquelado escurece o esmalte quando `crack` vai de 0 a 1. Na testa, as manchas em
            // que ele aparece já estão cheias com `crack` em 0, e só a força das linhas muda. Com a
            // força das linhas fixa, o protótipo dá 168.
            MedidaDoMaterial(
                nome: "craqueladoNaTesta", a: [.crack: 0], b: [.crack: 1],
                recorte: Recorte(x: 320, y: 208, largura: 128, altura: 80),
                prototipo: 3666, folga: 1749),
            // Na bochecha da direita da tela, as manchas do craquelado só aparecem com `crack`
            // alto. Com as manchas fixas, o protótipo dá 1250.
            MedidaDoMaterial(
                nome: "craqueladoNaBochecha", a: [.crack: 0], b: [.crack: 1],
                recorte: Recorte(x: 416, y: 384, largura: 144, altura: 96),
                prototipo: 4007, folga: 1378),
            // Com `under`, a luz dos olhos contorna o queixo por trás. A cor de osso põe mais verde
            // nessa borda do que a vermelha: a medida é o verde de um desenho menos o do outro. Sem
            // `under` nessa luz, o protótipo dá 6155.
            MedidaDoMaterial(
                nome: "contraluzNoQueixo", comum: [.under: 1, .seam: 0, .halo: 0],
                a: MedidaDoMaterial.osso, b: MedidaDoMaterial.vermelha,
                recorte: Recorte(x: 448, y: 432, largura: 112, altura: 160), canais: [.verde],
                prototipo: 14323, folga: 4084),
            // De perfil, o anel da orelha acende com `glow`. Sem `glow` no anel, o protótipo dá 0.
            MedidaDoMaterial(
                nome: "brilhoDaOrelha", comum: [.rotX: -0.95, .rotY: 0.04, .level: 0, .halo: 0],
                a: [.glow: 1], b: [.glow: 0],
                recorte: Recorte(x: 224, y: 352, largura: 64, altura: 96),
                prototipo: 250550, folga: 125275),
            // De olhos fechados, o brilho que vaza dos olhos apaga, e sobra a luz deles na pálpebra
            // e na maçã do rosto. Ela obedece a `glow`. Sem `glow` nela, o protótipo dá 0.
            MedidaDoMaterial(
                nome: "brilhoNaPalpebra", comum: [.lidE: 0, .lidD: 0, .halo: 1], a: [.glow: 1],
                b: [.glow: 0], recorte: Recorte(x: 416, y: 320, largura: 96, altura: 96),
                prototipo: 108639, folga: 54319),
            // A mesma luz obedece a `halo`. Sem `halo` nela, o protótipo dá 0.
            MedidaDoMaterial(
                nome: "haloNaPalpebra", comum: [.lidE: 0, .lidD: 0, .glow: 1], a: [.halo: 1],
                b: [.halo: 0], recorte: Recorte(x: 416, y: 320, largura: 96, altura: 96),
                prototipo: 108639, folga: 54319),
            // Abaixo do olho fechado, a dobra da pálpebra segura parte dessa luz. Sem a dobra, o
            // protótipo dá 44201.
            MedidaDoMaterial(
                nome: "brilhoNaDobra", comum: [.lidE: 0, .lidD: 0, .halo: 1], a: [.glow: 1],
                b: [.glow: 0], recorte: Recorte(x: 448, y: 400, largura: 80, altura: 48),
                prototipo: 36255, folga: 3973),
            // Com a cabeça virada, o brilho só vaza para a bochecha quando o olho olha para quem
            // vê. Sem contar o olhar, o protótipo dá 0.
            MedidaDoMaterial(
                nome: "olharNoBrilho", comum: [.rotX: 1.1, .halo: 1, .glow: 1], a: [.gazeX: 0.3],
                b: [.gazeX: -0.3], recorte: Recorte(x: 288, y: 336, largura: 64, altura: 64),
                prototipo: 317588, folga: 158794),
            // Com a cabeça baixa e os olhos virados para cima, o brilho que vaza chega à borda de
            // baixo do desenho, onde tudo some aos poucos. Sem sumir, o protótipo dá 263536.
            MedidaDoMaterial(
                nome: "brilhoSomeEmbaixo", comum: [.rotY: 1.2, .gazeY: 1.5, .glow: 1],
                a: [.halo: 1], b: [.halo: 0],
                recorte: Recorte(x: 256, y: 704, largura: 256, altura: 32),
                prototipo: 139497, folga: 62019),
            // Com um terço de volta em `ring`, o anel de fora do olho cai no mesmo lugar. No meio
            // do olho, as lâminas do diafragma giram. Com as lâminas paradas, o protótipo dá 2.
            MedidaDoMaterial(
                nome: "laminasGiram", conta: .pixelsQueMudam, a: [.ring: 2.0944], b: [.ring: 0],
                recorte: Recorte(x: 292, y: 360, largura: 32, altura: 32),
                prototipo: 157, folga: 77),
            // Em volta das lâminas, o anel de dentro também gira. O segundo recorte tira as lâminas
            // da conta. Com esse anel parado, o protótipo dá 0.
            MedidaDoMaterial(
                nome: "anelDeDentroGira", conta: .pixelsQueMudam, a: [.ring: 2.0944], b: [.ring: 0],
                recorte: Recorte(x: 276, y: 340, largura: 64, altura: 64),
                segundo: Recorte(x: 292, y: 360, largura: 32, altura: 32),
                prototipo: 91, folga: 45),
            // O titânio da lateral da cabeça é escovado: uma faixa clara em cima de uma escura. O
            // desenho tem 1536 pixels de altura e só a faixa do meio, com 512 de largura. Com o
            // titânio liso, o protótipo dá 820.
            MedidaDoMaterial(
                nome: "escovadoDoTitanio", largura: 512, altura: 1536, conta: .entreRecortes,
                recorte: Recorte(x: 464, y: 504, largura: 48, altura: 16),
                segundo: Recorte(x: 464, y: 528, largura: 48, altura: 16),
                prototipo: -12799, folga: 6809),
            // A borda da quebra da máscara tem uma massa branca. O desenho tem 1536 pixels de
            // altura e 768 de largura. Sem a massa, o protótipo dá -49102.
            MedidaDoMaterial(
                nome: "massaDoCaco", largura: 768, altura: 1536, conta: .entreRecortes,
                recorte: Recorte(x: 564, y: 584, largura: 48, altura: 16),
                segundo: Recorte(x: 612, y: 584, largura: 48, altura: 16),
                prototipo: -63271, folga: 7084),
            // No mesmo desenho, o caco da quebra não tem esmalte e brilha menos do que a máscara.
            // Com esmalte no caco, o protótipo dá 9569.
            MedidaDoMaterial(
                nome: "esmalteDoCaco", largura: 768, altura: 1536, conta: .entreRecortes,
                recorte: Recorte(x: 712, y: 720, largura: 24, altura: 32),
                segundo: Recorte(x: 712, y: 752, largura: 24, altura: 32),
                prototipo: 17932, folga: 4181),
            // O reflexo na borracha do pescoço some dentro das dobras. Sem a dobra, o protótipo dá
            // 43456. Com ela descendo a zero, 35871.
            MedidaDoMaterial(
                nome: "reflexoNoPescoco", conta: .entreRecortes,
                recorte: Recorte(x: 348, y: 636, largura: 64, altura: 12),
                segundo: Recorte(x: 348, y: 652, largura: 64, altura: 12),
                prototipo: 38194, folga: 1161),
            // Visto de baixo, a luz direta do pescoço também some nas dobras, e no fundo delas
            // sobra um quarto. O desenho tem 1536 pixels de altura e 512 de largura. Sem a dobra, o
            // protótipo dá -2029. Com o fundo descendo a zero, -8025.
            MedidaDoMaterial(
                nome: "luzNaDobraDoPescoco", largura: 512, altura: 1536, conta: .entreRecortes,
                a: [.rotY: -0.9], recorte: Recorte(x: 280, y: 1172, largura: 32, altura: 48),
                segundo: Recorte(x: 280, y: 1220, largura: 32, altura: 48),
                prototipo: -6472, folga: 776),
            // Também de baixo, o reflexo do esmalte enfraquece nas dobras do rosto e não chega a
            // sumir. Sem a dobra, o protótipo dá -3224. Com ela descendo a zero, -8391.
            MedidaDoMaterial(
                nome: "reflexoDoEsmalteNaDobra", conta: .entreRecortes, a: [.rotY: -0.9],
                recorte: Recorte(x: 436, y: 364, largura: 24, altura: 64),
                segundo: Recorte(x: 468, y: 364, largura: 24, altura: 64),
                prototipo: -6024, folga: 1183),
            // Com os olhos apagados, as lâminas do diafragma ainda levam um pouco da cor do estado.
            // A medida é o verde e o azul do desenho com a luz cor de osso menos os do desenho com
            // a vermelha, num desenho de 1536 pixels de altura e 512 de largura. Com as lâminas
            // sempre na cor de osso, o protótipo dá 282383.
            MedidaDoMaterial(
                nome: "corDoEstadoNasLaminas", largura: 512, altura: 1536,
                comum: [.glow: 0, .halo: 0], a: MedidaDoMaterial.osso, b: MedidaDoMaterial.vermelha,
                recorte: Recorte(x: 384, y: 720, largura: 48, altura: 64), canais: [.verde, .azul],
                prototipo: 293977, folga: 5797),
            // Do outro perfil, o reflexo escovado do titânio enfraquece na dobra da lateral da
            // cabeça e não chega a sumir. O desenho tem 1536 pixels de altura e 768 de largura. Com
            // ele descendo a zero, o protótipo dá 97812.
            MedidaDoMaterial(
                nome: "dobraNoTitanio", largura: 768, altura: 1536, conta: .entreRecortes,
                a: [.rotX: 0.95, .rotY: 0.04],
                recorte: Recorte(x: 528, y: 632, largura: 128, altura: 16),
                segundo: Recorte(x: 528, y: 656, largura: 128, altura: 16),
                prototipo: 87151, folga: 5330),
            // No mesmo perfil, a conta das dobras não passa de 1: numa parte saliente, ela não
            // clareia a peça. A medida é a soma de um recorte só, no alto da calota de titânio. Sem
            // esse teto, o protótipo dá 251821.
            MedidaDoMaterial(
                nome: "tetoDaDobra", conta: .somaDoRecorte, a: [.rotX: 0.95, .rotY: 0.04],
                recorte: Recorte(x: 380, y: 136, largura: 48, altura: 24),
                prototipo: 248493, folga: 1664),
            // No mesmo perfil, com o dobro do tamanho, o segundo reflexo do titânio, o que cresce
            // no contorno, também enfraquece na dobra. Sem a dobra nesse reflexo, o protótipo dá
            // 113863.
            MedidaDoMaterial(
                nome: "segundoReflexoDoTitanio", largura: 768, altura: 1536, conta: .entreRecortes,
                a: [.rotX: 0.95, .rotY: 0.04],
                recorte: Recorte(x: 536, y: 620, largura: 96, altura: 24),
                segundo: Recorte(x: 536, y: 652, largura: 96, altura: 24),
                prototipo: 117772, folga: 1954),
            // De costas, com o dobro do tamanho, uma parte da luz do adesivo da nuca vem da conta
            // das dobras: ele escurece onde a peça dobra. A medida é a soma de um recorte só, no
            // relevo do adesivo. Sem a dobra nessa luz, o protótipo dá 823029.
            MedidaDoMaterial(
                nome: "dobraNoAdesivo", largura: 768, altura: 1536, conta: .somaDoRecorte,
                a: [.rotX: 3.14, .rotY: 0.03, .seam: 1, .under: 1],
                recorte: Recorte(x: 356, y: 596, largura: 64, altura: 24),
                prototipo: 821544, folga: 742),
        ]
    }

    @MainActor
    @Suite(
        "Medidas do material do rosto",
        .enabled(if: MTLCreateSystemDefaultDevice() != nil, "Esta máquina não tem Metal"))
    struct MedidasDoMaterialTests {
        /// O valor da medida no rosto que este pintor desenha.
        static func valor(_ medida: MedidaDoMaterial, _ pintor: Pintor) throws -> Int {
            // A foto lê só o pedaço que cobre os dois recortes.
            let lido = medida.recorte.com(medida.segundo)
            func foto(_ numeros: [NumeroDoRosto: Float]) throws -> Foto {
                let todos = medida.comum.merging(numeros) { _, novo in novo }
                return try Foto(
                    pintor, PintorTests.numeros(medida.largura, medida.altura, todos),
                    recorte: lido)
            }
            let a = try foto(medida.a)
            switch medida.conta {
            case .entreRecortes:
                let segundo = try #require(medida.segundo, "\(medida.nome) pede dois recortes")
                return a.soma(medida.recorte, lido: lido, medida.canais)
                    - a.soma(segundo, lido: lido, medida.canais)
            case .somaDoRecorte:
                return a.soma(medida.recorte, lido: lido, medida.canais)
            case .entreDesenhos:
                let b = try foto(medida.b)
                return a.soma(medida.recorte, lido: lido, medida.canais)
                    - b.soma(medida.recorte, lido: lido, medida.canais)
            case .pixelsQueMudam:
                let b = try foto(medida.b)
                let todos = a.mudam(para: b, medida.recorte, lido: lido)
                guard let buraco = medida.segundo else { return todos }
                return todos - a.mudam(para: b, buraco, lido: lido)
            }
        }

        @Test(
            "Cada uso do material dá a medida do protótipo, mesmo com o cosseno de outra placa",
            arguments: MedidaDoMaterial.todas)
        func medida(_ caso: MedidaDoMaterial) throws {
            // O erro que uma placa pode ter no cosseno, posto de propósito no giro da cabeça, como
            // em `PintorTests.cossenoImpreciso`.
            let certo = "float c = cos(a), s = sin(a);"
            try #require(ShaderDoRosto.texto.components(separatedBy: certo).count == 2)
            let impreciso = ShaderDoRosto.texto.replacingOccurrences(
                of: certo, with: "float c = cos(a) - 1.5e-4, s = sin(a);")
            let textos = [
                (caso.nome, ShaderDoRosto.texto),
                ("\(caso.nome) com o cosseno impreciso", impreciso),
            ]
            for (nome, texto) in textos {
                let saiu = try Self.valor(caso, try Pintor(texto: texto))
                let limites = "protótipo \(caso.prototipo), folga \(caso.folga)"
                print("Medida de \(nome): \(saiu), \(limites)")
                #expect(
                    abs(saiu - caso.prototipo) <= caso.folga,
                    "\(nome): saiu \(saiu), e o protótipo dá \(caso.prototipo)")
            }
        }
    }
#endif
