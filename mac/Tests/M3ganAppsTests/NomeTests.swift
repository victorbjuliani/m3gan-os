import Foundation
import Testing

@testable import M3ganApps

@Suite("Identidade pelo nome")
struct NomeTests {
    let pasta: PastaDeTeste

    init() throws { pasta = try PastaDeTeste() }

    @Test(
        "Vale o nome do arquivo e o nome mostrado, sem diferença de maiúscula",
        arguments: [
            "Calendar", "calendar", "CALENDAR.app", " Calendar ", "Calendário", "CALENDÁRIO",
            "Calenda\u{0301}rio",
        ])
    func nomes(_ nome: String) async throws {
        try pasta.app("Calendar", id: "teste.calendario")
        try pasta.app("Notes", id: "teste.notas")
        let busca = pasta.busca(mostrados: ["Calendar.app": "Calendário"])
        #expect(await busca.identidade(doApp: nome) == "teste.calendario")
    }

    @Test("Os nomes de um app são o do arquivo e o mostrado, e só de um dono")
    func nomesDaIdentidade() async throws {
        try pasta.app("Calendar", id: "teste.calendario")
        try pasta.app("Safari", id: "teste.safari")
        try pasta.app("um/Alfa", id: "teste.alfa")
        try pasta.app("dois/Beta", id: "teste.alfa")
        let busca = pasta.busca(mostrados: ["Calendar.app": "Calendário", "Safari.app": " "])
        #expect(await busca.nomes(daIdentidade: "TESTE.calendario") == ["calendar", "calendário"])
        #expect(await busca.nomes(daIdentidade: "teste.safari") == ["safari"])
        #expect(await busca.nomes(daIdentidade: "teste.alfa") == [])
        #expect(await busca.nomes(daIdentidade: "teste.nenhum") == [])
    }

    @Test(
        "Nome parecido, vazio, caminho ou identidade não servem",
        arguments: ["Calendario", "Calend", "Calendar 2", "", " ", ".app", "./Calendar", "teste.calendario"])
    func semSemelhanca(_ nome: String) async throws {
        try pasta.app("Calendar", id: "teste.calendario")
        try pasta.app("Vazio", id: "teste.vazio")
        let busca = pasta.busca(mostrados: ["Calendar.app": "Calendário", "Vazio.app": " "])
        #expect(await busca.identidade(doApp: nome) == nil)
    }

    @Test("Um caractere invisível no nome do arquivo não atrapalha nem esconde um app falso")
    func invisivel() async throws {
        try pasta.app("\u{200E}Conversa", id: "teste.conversa")
        #expect(await pasta.busca().identidade(doApp: "Conversa") == "teste.conversa")
        try pasta.app("Conversa", id: "teste.falso")
        #expect(await pasta.busca().identidade(doApp: "Conversa") == nil)
    }

    @Test("App falso na pasta da pessoa, com o nome de um do sistema, deixa o nome sem resposta")
    func falso() async throws {
        try pasta.app("sistema/Calendar", id: "teste.calendario")
        try pasta.app("pessoa/calendar", id: "teste.falso")
        try pasta.app("pessoa/Outro", id: "teste.outro")
        #expect(await pasta.busca(["sistema"]).identidade(doApp: "Calendar") == "teste.calendario")
        #expect(await pasta.busca(["sistema", "pessoa"]).identidade(doApp: "Calendar") == nil)
        let traduzido = pasta.busca(["sistema", "pessoa"], mostrados: ["Outro.app": "Calendar"])
        #expect(await traduzido.identidade(doApp: "Calendar") == nil)
    }

    @Test("App sem identidade conta como app de mesmo nome", arguments: [nil, ""])
    func semIdentidade(_ id: String?) async throws {
        try pasta.app("um/Alfa", id: id)
        #expect(await pasta.busca().identidade(doApp: "Alfa") == nil)
        try pasta.app("dois/Alfa", id: "teste.alfa")
        #expect(await pasta.busca().identidade(doApp: "Alfa") == nil)
    }

    @Test("App quebrado, sem lista ou com lista ilegível, também conta")
    func quebrado() async throws {
        let app = try pasta.app("um/Alfa", id: "teste.alfa")
        let info = app.appendingPathComponent("Contents/Info.plist")
        try Data("nada".utf8).write(to: info)
        #expect(await pasta.busca().identidade(doApp: "Alfa") == nil)
        try FileManager.default.removeItem(at: info)
        #expect(await pasta.busca().identidade(doApp: "Alfa") == nil)
        try pasta.app("dois/Alfa", id: "teste.alfa")
        #expect(await pasta.busca().identidade(doApp: "Alfa") == nil)
    }

    @Test("Identidade declarada por dois apps não aponta nenhum")
    func identidadeRepetida() async throws {
        try pasta.app("Alfa", id: "teste.alfa")
        #expect(await pasta.busca().identidade(doApp: "Alfa") == "teste.alfa")
        try pasta.app("Imitador", id: "TESTE.alfa")
        #expect(await pasta.busca().identidade(doApp: "Alfa") == nil)
        #expect(await pasta.busca().identidade(doApp: "Imitador") == nil)
    }

    @Test("App trocado no mesmo lugar responde com a identidade nova")
    func trocado() async throws {
        let app = try pasta.app("Alfa", id: "teste.antigo")
        let busca = pasta.busca()
        #expect(await busca.identidade(doApp: "Alfa") == "teste.antigo")
        try FileManager.default.removeItem(at: app)
        #expect(await busca.identidade(doApp: "Alfa") == nil)
        try pasta.app("Alfa", id: "teste.novo")
        #expect(await busca.identidade(doApp: "Alfa") == "teste.novo")
    }
}

@Suite("Pastas da busca")
struct PastasTests {
    let pasta: PastaDeTeste

    init() throws { pasta = try PastaDeTeste() }

    @Test("Olha as pastas de aplicativos do sistema e da pessoa")
    func lugaresDoMac() {
        let casa = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
        let lugares = AppsDoMac.lugaresDoMac.map(\.path)
        for lugar in ["/Applications", "/System/Applications", casa + "/Applications"] {
            #expect(lugares.contains(lugar), "\(lugar)")
        }
    }

    @Test("Entra em subpasta, mas não dentro de um app")
    func subpastas() async throws {
        try pasta.app("Fabricante/Suite/Editor", id: "teste.editor")
        try pasta.app("Editor Pro.APP", id: "teste.pro")
        try pasta.app("Editor Pro.APP/Contents/Helpers/Ajudante", id: "teste.ajudante")
        #expect(await pasta.busca().identidade(doApp: "Editor Pro") == "teste.pro")
        #expect(await pasta.busca().identidade(doApp: "Editor") == "teste.editor")
        #expect(await pasta.busca().identidade(doApp: "Ajudante") == nil)
    }

    @Test("Um lugar pode ser um app só")
    func appAvulso() async throws {
        try pasta.app("Finder", id: "teste.finder")
        try pasta.app("Vizinho", id: "teste.vizinho")
        let busca = pasta.busca(["Finder.app"])
        #expect(await busca.identidade(doApp: "Finder") == "teste.finder")
        #expect(await busca.identidade(doApp: "Vizinho") == nil)
    }

    @Test("Não segue atalho de app, de pasta nem da própria pasta de aplicativos")
    func atalhos() async throws {
        let fora = try pasta.app("fora/Alfa", id: "teste.fora")
        try pasta.app("pessoa/Beta", id: "teste.beta")
        try pasta.atalho("pessoa/Alfa.app", para: fora)
        try pasta.atalho("pessoa/Mais", para: fora.deletingLastPathComponent())
        try pasta.atalho("atalho", para: fora.deletingLastPathComponent())
        let busca = pasta.busca(["pessoa", "atalho", "nao-existe"])
        #expect(await busca.identidade(doApp: "Alfa") == nil)
        #expect(await busca.identidade(doApp: "Beta") == "teste.beta")
    }

    /// Com a thread da tela parada, a busca só termina se rodar em outra.
    @Test("A busca não usa a thread da tela")
    @MainActor func foraDaTela() throws {
        try pasta.app("Alfa", id: "teste.alfa")
        let busca = pasta.busca()
        let terminou = DispatchSemaphore(value: 0)
        Task.detached {
            _ = await busca.identidade(doApp: "Alfa")
            terminou.signal()
        }
        #expect(terminou.wait(timeout: .now() + 20) == .success)
    }
}
