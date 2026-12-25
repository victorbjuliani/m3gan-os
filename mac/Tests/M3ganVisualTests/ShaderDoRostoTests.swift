import Foundation
import M3ganPresenca
import Testing

@testable import M3ganVisual

@Suite("Shader do rosto")
struct ShaderDoRostoTests {
    /// Os campos de `struct Numeros`, na ordem em que o texto os declara. Um campo que não seja
    /// `float` volta com o tipo junto e desfaz a igualdade.
    static func campos(de texto: String) throws -> [String] {
        let inicio = try #require(texto.range(of: "struct Numeros {"))
        let fim = try #require(texto.range(of: "};", range: inicio.upperBound..<texto.endIndex))
        return texto[inicio.upperBound..<fim.lowerBound].split(separator: ";").flatMap { linha in
            let limpa = linha.trimmingCharacters(in: .whitespacesAndNewlines)
            guard limpa.hasPrefix("float ") else { return [limpa] }
            return limpa.dropFirst(6).split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
        }.filter { !$0.isEmpty }
    }

    @Test("O shader recebe os números na ordem de NumeroDoRosto, todos de 32 bits")
    func ordem() throws {
        #expect(
            try Self.campos(de: ShaderDoRosto.texto) == NumeroDoRosto.allCases.map { "\($0)" })
    }

    @Test("A leitura dos campos acusa ordem trocada, campo a mais e campo de outro tipo")
    func leitura() throws {
        #expect(
            try Self.campos(de: "struct Numeros {\n float a, b;\n float c;\n};") == ["a", "b", "c"])
        #expect(try Self.campos(de: "struct Numeros { float b, a; };") == ["b", "a"])
        #expect(try Self.campos(de: "struct Numeros { float a; half b; };") == ["a", "half b"])
    }

    /// O que o código tem e que serviria para ler o desenho de volta ou gravar imagem.
    static func leituras(em codigo: String) throws -> [String] {
        let nomes = try NSRegularExpression(
            pattern: #"getBytes|BlitCommandEncoder|contents\(\)|synchronize\(|makeImage\("#
                + #"|CGImageDestination\w*|NSBitmapImageRep|tiffRepresentation|write\(to"#
                + #"|storageMode(Shared|Managed)|storageMode\s*=\s*\.(shared|managed)"#
                + #"|CI(Image|Context)|[Ii][Oo][Ss]urface"#)
        return nomes.matches(in: codigo, range: NSRange(codigo.startIndex..., in: codigo)).map {
            String(codigo[Range($0.range, in: codigo)!])
        }
    }

    /// Quantas texturas o código cria e quantas delas ficam só na placa, onde ninguém as lê de
    /// volta. É uma conferência de texto: a linha `storageMode = .private` vale inteira, fora de
    /// comentário, entre a descrição da textura e o `makeTexture` dela, e fora de bloco aberto
    /// depois da descrição. Código que nunca roda por outro motivo, como um `#if`, passa por ela.
    static func texturas(em codigo: String) throws -> (criadas: Int, soNaPlaca: Int) {
        let inteiro = NSRange(codigo.startIndex..., in: codigo)
        let semBlocos = try NSRegularExpression(
            pattern: #"/\*.*?\*/"#, options: .dotMatchesLineSeparators
        ).stringByReplacingMatches(in: codigo, range: inteiro, withTemplate: "")
        let soNaPlaca = try NSRegularExpression(
            pattern: #"^\s*\w+\.storageMode\s*=\s*\.private\s*$"#)
        var descricoes = 0
        var pedidos = 0
        var privadas = 0
        // Com a descrição aberta: quantos blocos abriram depois dela e se a linha já apareceu.
        var aberta: (blocos: Int, privada: Bool)?
        for comComentario in semBlocos.components(separatedBy: "\n") {
            let linha = comComentario.components(separatedBy: "//")[0]
            if linha.contains("MTLTextureDescriptor") {
                descricoes += 1
                aberta = (0, false)
            }
            if linha.contains("makeTexture(") {
                pedidos += 1
                if aberta?.privada == true { privadas += 1 }
                aberta = nil
            } else if let (blocos, privada) = aberta {
                let vale =
                    blocos == 0
                    && soNaPlaca.firstMatch(
                        in: linha, range: NSRange(linha.startIndex..., in: linha)) != nil
                let abertos = linha.filter { $0 == "{" }.count - linha.filter { $0 == "}" }.count
                aberta = (blocos + abertos, privada || vale)
            }
        }
        return (max(descricoes, pedidos), privadas)
    }

    @Test(
        "O código das janelas, do desenho e do executável não lê o desenho de volta nem grava imagem"
    )
    func semLeitura() throws {
        let fontes = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources").standardizedFileURL
        var lidos: [String] = []
        var criadas = 0
        for alvo in ["M3ganVisual", "M3gan"] {
            let pasta = fontes.appendingPathComponent(alvo)
            let arquivos = try FileManager.default.contentsOfDirectory(atPath: pasta.path)
                .filter { $0.hasSuffix(".swift") }
            for arquivo in arquivos {
                let codigo = try String(
                    contentsOf: pasta.appendingPathComponent(arquivo), encoding: .utf8)
                #expect(try Self.leituras(em: codigo) == [], "\(alvo)/\(arquivo)")
                // Cada textura criada tem a linha que a deixa só na placa.
                let texturas = try Self.texturas(em: codigo)
                #expect(texturas.soNaPlaca == texturas.criadas, "\(alvo)/\(arquivo)")
                criadas += texturas.criadas
                lidos.append(arquivo)
            }
        }
        for arquivo in ["Pintor.swift", "VistaDoRosto.swift", "Janelas.swift", "main.swift"] {
            #expect(lidos.contains(arquivo), "\(arquivo) ficou fora da procura")
        }
        // A textura da medição entrou na conta.
        #expect(criadas == 1)
    }

    @Test("A conta das texturas acusa a que não fica só na placa")
    func texturaSoNaPlaca() throws {
        let cria = """
            let descricao = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: formato, width: lado, height: lado, mipmapped: false)
            descricao.usage = .renderTarget
            """
        let linha = "\ndescricao.storageMode = .private"
        let usa =
            "\nguard let textura = aparelho.makeTexture(descriptor: descricao) else { return }"
        #expect(try Self.texturas(em: cria + linha + usa) == (1, 1))
        // Sem a linha, a textura fica no modo padrão, que o processador lê.
        #expect(try Self.texturas(em: cria + usa) == (1, 0))
        // Num comentário, dentro de um bloco ou com outro modo, a linha não conta.
        for semEfeito in [
            "// descricao.storageMode = .private", "if rapido { descricao.storageMode = .private }",
            "descricao.storageMode = .privateOuOutro", "descricao.storageMode = .shared",
            "/*\ndescricao.storageMode = .private\n*/",
            "if rapido {\n    descricao.storageMode = .private\n}",
            "for _ in 0..<0 {\n    descricao.storageMode = .private\n}",
            "let muda = {\n    descricao.storageMode = .private\n}",
        ] {
            #expect(try Self.texturas(em: cria + "\n" + semEfeito + usa) == (1, 0), "\(semEfeito)")
        }
        // Depois de a textura estar criada, a linha já não tem efeito.
        #expect(try Self.texturas(em: cria + usa + linha) == (1, 0))
        // Um bloco que abriu e fechou antes da linha não a tira da conta, nem o comentário no fim.
        let bloco = "\nif rapido {\n    lado = 8\n}"
        #expect(try Self.texturas(em: cria + bloco + linha + usa) == (1, 1))
        #expect(try Self.texturas(em: cria + linha + " // fica só na placa" + usa) == (1, 1))
        // Duas texturas pedem duas linhas, cada uma antes do `makeTexture` dela.
        #expect(try Self.texturas(em: cria + linha + usa + "\n" + cria + usa) == (2, 1))
        #expect(try Self.texturas(em: cria + linha + usa + "\n" + cria + linha + usa) == (2, 2))
        // A descrição e o pedido na mesma linha são uma textura sem a linha.
        let junto = "let textura = aparelho.makeTexture(descriptor: MTLTextureDescriptor())"
        #expect(try Self.texturas(em: junto + linha) == (1, 0))
        // Com a descrição feita em outro lugar, cada pedido é uma textura sem a linha.
        #expect(try Self.texturas(em: usa + usa + linha) == (2, 0))
        // O nome num comentário não conta como textura.
        #expect(try Self.texturas(em: "// MTLTextureDescriptor e makeTexture(") == (0, 0))
        #expect(try Self.texturas(em: "let numeros = [Float](repeating: 0, count: 4)") == (0, 0))
    }

    @Test(
        "A procura acusa quem lê a textura ou grava imagem",
        arguments: [
            "textura.getBytes(&bytes, bytesPerRow: 4, from: regiao, mipmapLevel: 0)",
            "let leitor = comandos.makeBlitCommandEncoder()", "let bytes = copia.contents()",
            "descricao.storageMode = .shared", "leitor.synchronize(resource: textura)",
            "let imagem = contexto.makeImage()", "let foto = NSBitmapImageRep()",
            "let destino = CGImageDestinationCreateWithData(dados, tipo, 1, nil)",
            "let dados = imagem.tiffRepresentation", "try dados.write(to: arquivo)",
            "aparelho.makeBuffer(length: 4, options: .storageModeShared)",
            "let imagem = CIImage(mtlTexture: textura)", "let contexto = CIContext()",
            "aparelho.makeTexture(descriptor: descricao, iosurface: superficie, plane: 0)",
            "let superficie = IOSurface(properties: propriedades)",
        ])
    func leituraAcusada(_ codigo: String) throws {
        #expect(try !Self.leituras(em: codigo).isEmpty)
    }

    @Test("A procura deixa passar o desenho numa textura que ninguém lê")
    func leituraPermitida() throws {
        let codigo = """
            descricao.usage = .renderTarget
            descricao.storageMode = .private
            comandos.present(tela)
            comandos.waitUntilCompleted()
            _ = NSApplication.shared
            """
        #expect(try Self.leituras(em: codigo) == [])
    }

    @Test("O texto declara as duas funções que o desenho usa")
    func funcoes() {
        #expect(ShaderDoRosto.texto.contains("vertex Canto \(ShaderDoRosto.vertice)("))
        #expect(ShaderDoRosto.texto.contains("fragment float4 \(ShaderDoRosto.fragmento)("))
    }
}
