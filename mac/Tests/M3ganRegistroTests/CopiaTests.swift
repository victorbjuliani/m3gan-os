import Foundation
import Testing

@testable import M3ganRegistro

@Suite("A cópia exportada do registro", .serialized)
struct CopiaTests {
    private func naPasta(_ teste: (URL) throws -> Void) throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(
            "copia-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        try teste(pasta)
    }

    private func permissao(_ lugar: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: lugar.path)[.posixPermissions] as? Int
    }

    @Test("O nome sugerido leva o dia da pessoa")
    func nome() {
        let virada = Exemplo.data(2026, 1, 5, 23, 59)
        #expect(
            Copia.nome(em: virada, fuso: Exemplo.calendario.timeZone) == "registro-2026-01-05.json")
        #expect(
            Copia.nome(em: Exemplo.agora, fuso: Exemplo.calendario.timeZone)
                == "registro-2026-12-24.json")
    }

    @Test("Só o usuário do Mac lê e muda a cópia, e nada mais fica na pasta")
    func soDoUsuario() throws {
        try naPasta { pasta in
            let lugar = pasta.appendingPathComponent("meu.json")
            try Copia.grava("{\"pedidos\": \"ação\"}", em: lugar)
            #expect(try String(contentsOf: lugar, encoding: .utf8) == "{\"pedidos\": \"ação\"}")
            #expect(try permissao(lugar) == 0o600)
            #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path) == ["meu.json"])
        }
    }

    @Test("O arquivo da cópia nasce fechado aos outros, vazio e fora da pasta escolhida")
    func nasceFechado() throws {
        try naPasta { pasta in
            let (novo, arquivo) = try Copia.cria(para: pasta.appendingPathComponent("meu.json"))
            let lugar = novo.deletingLastPathComponent()
            defer { try? FileManager.default.removeItem(at: lugar) }
            #expect(try permissao(novo) == 0o600)
            #expect(try permissao(lugar) == 0o700)
            #expect(try Data(contentsOf: novo).isEmpty)
            #expect(!lugar.path.hasPrefix(pasta.path))
            try arquivo.close()
        }
    }

    @Test("Se a pasta não puder ser fechada, nada é gravado, e ela some")
    func semFechar() throws {
        try naPasta { pasta in
            #expect(Copia.fecha(pasta) { _ in 0 } && Copia.fecha(pasta) { _ in ENOTSUP })
            #expect(!Copia.fecha(pasta) { _ in EPERM })
            #expect(!Copia.fecha(pasta.appendingPathComponent("nenhuma")) { _ in 0 })
            #if canImport(Darwin)
                #expect(Copia.tiraALista(pasta) == 0)
                #expect(Copia.tiraALista(pasta.appendingPathComponent("nenhuma")) == ENOENT)
            #endif
            var dela: URL?
            #expect(throws: CocoaError.self) {
                try Copia.cria(para: pasta.appendingPathComponent("meu.json")) {
                    dela = $0
                    return false
                }
            }
            let sobrou = try #require(dela).path
            #expect(!FileManager.default.fileExists(atPath: sobrou))
        }
    }

    @Test("Com sucesso ou não, nada com os pedidos sobra na outra pasta")
    func semSobra() throws {
        try naPasta { pasta in
            for lugar in [pasta.appendingPathComponent("meu.json"), URL(fileURLWithPath: "/dev")] {
                let (novo, arquivo) = try Copia.cria(para: pasta.appendingPathComponent("meu.json"))
                try? Copia.grava("novo", por: novo, arquivo, em: lugar)
                let sobrou = novo.deletingLastPathComponent().path
                #expect(!FileManager.default.fileExists(atPath: sobrou), "\(lugar.path)")
            }
        }
    }

    #if os(macOS)
        @Test("A cópia não herda da pasta a lista de quem mais pode ler")
        func semListaHerdada() throws {
            try naPasta { pasta in
                func roda(_ programa: String, _ termos: [String]) throws -> String {
                    let (processo, cano) = (Process(), Pipe())
                    processo.executableURL = URL(fileURLWithPath: programa)
                    (processo.arguments, processo.standardOutput) = (termos, cano)
                    try processo.run()
                    processo.waitUntilExit()
                    return String(decoding: cano.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                }
                let regra = "everyone allow read,file_inherit,directory_inherit"
                _ = try roda("/bin/chmod", ["+a", regra, pasta.path])
                // A regra vale para quem nasce na pasta.
                let comum = pasta.appendingPathComponent("comum")
                try Data().write(to: comum)
                #expect(try roda("/bin/ls", ["-le", comum.path]).contains("everyone"))
                let lugar = pasta.appendingPathComponent("meu.json")
                try Copia.grava("novo", em: lugar)
                let lista = try roda("/bin/ls", ["-le", lugar.path])
                #expect(lista.hasPrefix("-rw-------") && !lista.contains("everyone"), "\(lista)")
                // Num disco externo, a pasta do arquivo novo também herda a regra.
                #expect(Copia.fecha(pasta))
                let depois = pasta.appendingPathComponent("depois")
                try Data().write(to: depois)
                #expect(try !roda("/bin/ls", ["-le", depois.path]).contains("everyone"))
            }
        }
    #endif

    @Test("O arquivo antigo sai do lugar inteiro, sem ser escrito por cima")
    func antigoInteiro() throws {
        try naPasta { pasta in
            let lugar = pasta.appendingPathComponent("meu.json")
            try Data("antigo".utf8).write(to: lugar)
            // Outro nome para o mesmo arquivo.
            let outro = pasta.appendingPathComponent("outro nome")
            try FileManager.default.linkItem(at: lugar, to: outro)
            try Copia.grava("novo", em: lugar)
            #expect(try String(contentsOf: lugar, encoding: .utf8) == "novo")
            #expect(try String(contentsOf: outro, encoding: .utf8) == "antigo")
        }
    }

    @Test("Por cima de um arquivo que todos leem, a cópia continua só do usuário")
    func porCima() throws {
        try naPasta { pasta in
            let lugar = pasta.appendingPathComponent("meu.json")
            try Data("antigo".utf8).write(to: lugar)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: lugar.path)
            try Copia.grava("novo", em: lugar)
            #expect(try String(contentsOf: lugar, encoding: .utf8) == "novo")
            #expect(try permissao(lugar) == 0o600)
        }
    }

    @Test("Se a troca falhar, o que estava no lugar continua, e o arquivo pela metade some")
    func trocaFalha() throws {
        try naPasta { pasta in
            // Uma pasta com algo dentro não pode ser trocada por um arquivo.
            let lugar = pasta.appendingPathComponent("meu.json")
            try FileManager.default.createDirectory(
                at: lugar.appendingPathComponent("dentro"), withIntermediateDirectories: true)
            #expect(throws: CocoaError.self) { try Copia.grava("novo", em: lugar) }
            #expect(try FileManager.default.contentsOfDirectory(atPath: lugar.path) == ["dentro"])
            #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path) == ["meu.json"])
        }
    }

    @Test("Numa pasta que não existe, gravar falha")
    func semPasta() {
        let lugar = URL(fileURLWithPath: "/nao-existe-\(UUID().uuidString)/meu.json")
        #expect(throws: CocoaError.self) { try Copia.grava("novo", em: lugar) }
    }
}
