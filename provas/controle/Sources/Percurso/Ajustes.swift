import Foundation

/// Um processo, e não só o número dele, que o macOS reaproveita.
public struct Processo: Codable, Hashable, Sendable {
    public let pid: Int32
    /// Quando começou, em microssegundos.
    public let inicio: Int64

    public init(pid: Int32, inicio: Int64) { (self.pid, self.inicio) = (pid, inicio) }
}

/// O que muda em outro app para a janela dele poder ser lida, e quem é ele agora.
public protocol Acessibilidade {
    /// O processo que tem este número agora.
    func processo(_ pid: Int32) -> Processo?
    func jaLigada(_ pid: Int32) -> Bool
    func mudar(_ pid: Int32, ligada: Bool) -> Bool
}

/// Liga o ajuste de acessibilidade em outros apps e o desfaz sempre. Cada app é anotado em disco
/// antes da mudança, para uma queda no meio não deixar o ajuste para trás. A ideia vem do
/// Freefall, de licença MIT, e o código é nosso.
public final class Ajustes<A: Acessibilidade> {
    private let acessibilidade: A
    private let arquivo: URL

    /// Já desfaz o que uma queda tenha deixado.
    public init(_ acessibilidade: A, arquivo: URL) throws {
        (self.acessibilidade, self.arquivo) = (acessibilidade, arquivo)
        try desfazer()
    }

    /// Devolve se o ajuste foi ligado agora. Quem já o tinha ligado fica como está.
    public func ligar(em pid: Int32) throws -> Bool {
        guard let processo = acessibilidade.processo(pid), !acessibilidade.jaLigada(pid) else { return false }
        let anotados = try anotados()
        try anotar(anotados + [processo])
        if acessibilidade.mudar(pid, ligada: true) { return true }
        try anotar(anotados)
        return false
    }

    /// Só mexe no mesmo processo em que ligou. O que não aceitar a mudança continua anotado.
    public func desfazer() throws {
        let restantes = try anotados().filter { processo in
            acessibilidade.processo(processo.pid) == processo && !acessibilidade.mudar(processo.pid, ligada: false)
        }
        try anotar(restantes)
    }

    private func anotados() throws -> [Processo] {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        return try JSONDecoder().decode([Processo].self, from: Data(contentsOf: arquivo))
    }

    private func anotar(_ processos: [Processo]) throws {
        if processos.isEmpty {
            if FileManager.default.fileExists(atPath: arquivo.path) { try FileManager.default.removeItem(at: arquivo) }
            return
        }
        try FileManager.default.createDirectory(
            at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(processos).write(to: arquivo, options: .atomic)
    }
}
