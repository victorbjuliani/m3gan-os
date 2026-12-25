import Foundation

/// A cópia do registro no lugar que a pessoa escolheu.
public enum Copia {
    /// O nome que a janela sugere, com o dia de hoje.
    public static func nome(em dia: Date, calendario: Calendar = .current) -> String {
        let partes = calendario.dateComponents([.year, .month, .day], from: dia)
        let numeros = [partes.year, partes.month, partes.day].map { $0 ?? 0 }
        let data = numeros.map { $0 < 10 ? "0\($0)" : "\($0)" }.joined(separator: "-")
        return "registro-\(data).json"
    }

    /// Só o usuário do Mac lê e muda o arquivo, desde o primeiro byte. Ele nasce ao lado, com
    /// outro nome, e só toma o lugar do antigo depois de inteiro.
    public static func grava(_ texto: String, em lugar: URL) throws {
        let novo = lugar.deletingLastPathComponent()
            .appendingPathComponent(".registro-\(UUID().uuidString)")
        // `open` já cria o arquivo fechado aos outros; mudar a permissão depois deixaria uma brecha.
        let aberto = open(novo.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard aberto >= 0 else { throw CocoaError(.fileWriteUnknown) }
        do {
            let arquivo = FileHandle(fileDescriptor: aberto, closeOnDealloc: true)
            try arquivo.write(contentsOf: Data(texto.utf8))
            try arquivo.close()
            guard rename(novo.path, lugar.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? FileManager.default.removeItem(at: novo)
            throw error
        }
    }
}
