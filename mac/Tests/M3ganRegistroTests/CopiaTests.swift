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
            Copia.nome(em: virada, calendario: Exemplo.calendario) == "registro-2026-01-05.json")
        #expect(
            Copia.nome(em: Exemplo.agora, calendario: Exemplo.calendario)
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
