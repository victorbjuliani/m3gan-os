import Foundation

/// A cópia do registro no lugar que a pessoa escolheu.
public enum Copia {
    /// O nome que a janela sugere, com o dia de hoje, mesmo que o Mac use outro calendário.
    public static func nome(em dia: Date, fuso: TimeZone = .current) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let partes = calendario.dateComponents([.year, .month, .day], from: dia)
        let numeros = [partes.year, partes.month, partes.day].map { $0 ?? 0 }
        let data = numeros.map { $0 < 10 ? "0\($0)" : "\($0)" }.joined(separator: "-")
        return "registro-\(data).json"
    }

    /// Só o usuário do Mac lê e muda o arquivo, desde o primeiro byte. Ele nasce noutra pasta e só
    /// toma o lugar do antigo depois de inteiro.
    public static func grava(_ texto: String, em lugar: URL) throws {
        let (novo, arquivo) = try cria(para: lugar)
        try grava(texto, por: novo, arquivo, em: lugar)
    }

    /// Com sucesso ou não, a pasta do arquivo novo some.
    static func grava(_ texto: String, por novo: URL, _ arquivo: FileHandle, em lugar: URL) throws {
        defer { try? FileManager.default.removeItem(at: novo.deletingLastPathComponent()) }
        try arquivo.write(contentsOf: Data(texto.utf8))
        try arquivo.synchronize()
        try arquivo.close()
        guard rename(novo.path, lugar.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Um arquivo vazio, numa pasta só da pessoa e no mesmo disco. Na pasta que ela escolheu, ele
    /// herdaria a lista de quem mais pode ler, que vale mesmo com a permissão 600.
    static func cria(
        para lugar: URL, fecha: (URL) -> Bool = { Copia.fecha($0) }
    ) throws -> (URL, FileHandle) {
        let pasta = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: lugar, create: true)
        let novo = pasta.appendingPathComponent("registro.json")
        let aberto = fecha(pasta) ? open(novo.path, O_WRONLY | O_CREAT | O_EXCL, 0o600) : -1
        guard aberto >= 0 else {
            try? FileManager.default.removeItem(at: pasta)
            throw CocoaError(.fileWriteUnknown)
        }
        return (novo, FileHandle(fileDescriptor: aberto, closeOnDealloc: true))
    }

    /// Num disco externo, essa pasta também herda a lista da raiz dele. Sem a lista e fechada, nada
    /// que nasce dentro dela é de mais ninguém. Um disco que não guarda listas não tem o que tirar, e
    /// num que ignora o dono dos arquivos nada disto vale: ali todos os usuários do Mac leem tudo.
    static func fecha(_ pasta: URL, tira: (URL) -> Int32 = tiraALista) -> Bool {
        chmod(pasta.path, 0o700) == 0 && [0, ENOTSUP].contains(tira(pasta))
    }

    /// Zero, ou o erro do sistema.
    static func tiraALista(_ pasta: URL) -> Int32 {
        #if canImport(Darwin)
            let vazia = acl_init(1)
            defer { acl_free(UnsafeMutableRawPointer(vazia)) }
            return acl_set_file(pasta.path, ACL_TYPE_EXTENDED, vazia) == 0 ? 0 : errno
        #else
            return 0
        #endif
    }
}
