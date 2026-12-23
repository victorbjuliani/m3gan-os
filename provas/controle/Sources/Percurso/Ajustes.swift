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
    /// `nil` se o app não respondeu.
    func jaLigada(_ pid: Int32) -> Bool?
    /// Se o app confirmou. Sem a confirmação, a mudança ainda pode ter sido feita.
    func mudar(_ pid: Int32, ligada: Bool) -> Bool
}

/// Como ficou o ajuste no app que ia ser lido.
public enum Ajuste: String, Codable, Sendable { case semNecessidade, jaLigado, ligado, semResposta }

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

    /// Quem já o tinha ligado fica como está. Sem confirmação, o app continua anotado, para o ajuste
    /// ser desfeito se tiver sido feito.
    public func ligar(em pid: Int32) throws -> Ajuste {
        guard let processo = acessibilidade.processo(pid), let ligada = acessibilidade.jaLigada(pid) else {
            return .semResposta
        }
        if ligada { return .jaLigado }
        try anotar(try anotados() + [processo])
        return acessibilidade.mudar(pid, ligada: true) ? .ligado : .semResposta
    }

    /// Só mexe no mesmo processo em que ligou. O que não confirmar continua anotado. Devolve se
    /// não sobrou nenhum.
    @discardableResult
    public func desfazer() throws -> Bool {
        let restantes = try anotados().filter { processo in
            acessibilidade.processo(processo.pid) == processo && !acessibilidade.mudar(processo.pid, ligada: false)
        }
        try anotar(restantes)
        return restantes.isEmpty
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
