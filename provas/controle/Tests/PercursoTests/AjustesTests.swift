import Foundation
import Testing

@testable import Percurso

/// Apps inventados: quem está aberto e em quem o ajuste está ligado.
private final class MacDeMentira: Acessibilidade {
    var abertos: [Int32: Int64] = [1: 100, 2: 200]
    var ligados: Set<Int32> = []
    var recusa: Set<Int32> = []
    /// Faz a mudança e responde que não.
    var desmente: Set<Int32> = []
    var mudo: Set<Int32> = []
    /// O que está em disco na hora de cada mudança.
    var aoMudar: () -> Void = {}

    func processo(_ pid: Int32) -> Processo? { abertos[pid].map { Processo(pid: pid, inicio: $0) } }
    func jaLigada(_ pid: Int32) -> Bool? { mudo.contains(pid) ? nil : ligados.contains(pid) }

    func mudar(_ pid: Int32, ligada: Bool) -> Bool {
        aoMudar()
        if recusa.contains(pid) { return false }
        if ligada { ligados.insert(pid) } else { ligados.remove(pid) }
        return !ligada || !desmente.contains(pid)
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
        #expect(try ajustes.ligar(em: 1) == .ligado && ajustes.ligar(em: 2) == .ligado)
        #expect(mac.ligados == [1, 2] && existe)
        #expect(try ajustes.desfazer())
        #expect(mac.ligados.isEmpty && !existe)
    }

    @Test("Depois de uma queda, a abertura seguinte desfaz")
    func queda() throws {
        let caiu = try Ajustes(mac, arquivo: arquivo)
        #expect(try caiu.ligar(em: 1) == .ligado)
        _ = try Ajustes(mac, arquivo: arquivo)
        #expect(mac.ligados.isEmpty && !existe)
    }

    @Test("O app é anotado antes da mudança")
    func anotaAntes() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        var anotado = false
        mac.aoMudar = { [arquivo] in anotado = FileManager.default.fileExists(atPath: arquivo.path) }
        #expect(try ajustes.ligar(em: 1) == .ligado && anotado)
    }

    @Test("Quem já tinha o ajuste, quem não responde e quem não existe ficam como estavam")
    func semMexer() throws {
        mac.ligados = [1]
        mac.mudo = [2]
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1) == .jaLigado)
        for pid: Int32 in [2, 3] { #expect(try ajustes.ligar(em: pid) == .semResposta) }
        #expect(!existe)
        try ajustes.desfazer()
        #expect(mac.ligados == [1])
    }

    @Test("Sem a confirmação, o app continua anotado, e o ajuste é desfeito")
    func semConfirmacao() throws {
        mac.desmente = [1]
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1) == .semResposta)
        #expect(mac.ligados == [1] && existe)
        #expect(try ajustes.desfazer())
        #expect(mac.ligados.isEmpty && !existe)
    }

    @Test("Um processo novo com o mesmo número não é mexido")
    func outroProcesso() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1) == .ligado)
        mac.abertos[1] = 999
        try ajustes.desfazer()
        #expect(mac.ligados == [1] && !existe)
    }

    @Test("O que não aceitou desfazer continua anotado para a próxima")
    func tentaDeNovo() throws {
        let ajustes = try Ajustes(mac, arquivo: arquivo)
        #expect(try ajustes.ligar(em: 1) == .ligado && ajustes.ligar(em: 2) == .ligado)
        mac.recusa = [1]
        #expect(try !ajustes.desfazer())
        #expect(mac.ligados == [1] && existe)
        mac.recusa = []
        _ = try Ajustes(mac, arquivo: arquivo)
        #expect(mac.ligados.isEmpty && !existe)
    }
}
