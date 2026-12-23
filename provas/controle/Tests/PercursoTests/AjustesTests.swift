import Foundation
import Testing

@testable import Percurso

/// Apps inventados: quem está aberto e em quem o ajuste está ligado.
private final class MacDeMentira: Acessibilidade {
    var abertos: [Int32: Int64] = [1: 100, 2: 200]
    var ligados: Set<Int32> = []
    var recusa: Set<Int32> = []
    /// O que está em disco na hora de cada mudança.
    var aoMudar: () -> Void = {}

    func processo(_ pid: Int32) -> Processo? { abertos[pid].map { Processo(pid: pid, inicio: $0) } }
    func jaLigada(_ pid: Int32) -> Bool { ligados.contains(pid) }

    func mudar(_ pid: Int32, ligada: Bool) -> Bool {
        aoMudar()
        if recusa.contains(pid) { return false }
        if ligada { ligados.insert(pid) } else { ligados.remove(pid) }
        return true
    }
}

@Suite("Ajuste que se desfaz")
struct AjustesTests {
    private let mac = MacDeMentira()
    private let arquivo = FileManager.default.temporaryDirectory
        .appendingPathComponent("ajustes-\(UUID().uuidString)/apps.json")
    private var existe: Bool { FileManager.default.fileExists(atPath: arquivo.path) }

    @Test("Ao sair, desfaz e não deixa nada anotado")
    func sair() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1) && ajustes.ligar(em: 2))
        #expect(mac.ligados == [1, 2] && existe)
        try ajustes.desfazer()
        #expect(mac.ligados.isEmpty && !existe)
    }

    @Test("Depois de uma queda, a abertura seguinte desfaz")
    func queda() throws {
        let caiu = try Ajustes(mac, arquivo: arquivo)
        #expect(try caiu.ligar(em: 1))
        _ = try Ajustes(mac, arquivo: arquivo)
        #expect(mac.ligados.isEmpty && !existe)
    }

    @Test("O app é anotado antes da mudança")
    func anotaAntes() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        var anotado = false
        mac.aoMudar = { [arquivo] in anotado = FileManager.default.fileExists(atPath: arquivo.path) }
        #expect(try ajustes.ligar(em: 1) && anotado)
    }

    @Test("Quem já tinha o ajuste, quem o recusa e quem não existe ficam como estavam")
    func semMexer() throws {
        mac.ligados = [1]
        mac.recusa = [2]
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        for pid: Int32 in [1, 2, 3] { #expect(try !ajustes.ligar(em: pid)) }
        #expect(!existe)
        try ajustes.desfazer()
        #expect(mac.ligados == [1])
    }

    @Test("Um processo novo com o mesmo número não é mexido")
    func outroProcesso() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1))
        mac.abertos[1] = 999
        try ajustes.desfazer()
        #expect(mac.ligados == [1] && !existe)
    }

    @Test("O que não aceitou desfazer continua anotado para a próxima")
    func tentaDeNovo() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1) && ajustes.ligar(em: 2))
        mac.recusa = [1]
        try ajustes.desfazer()
        #expect(mac.ligados == [1] && existe)
        mac.recusa = []
        _ = try Ajustes(mac, arquivo: arquivo)
        #expect(mac.ligados.isEmpty && !existe)
    }
}
