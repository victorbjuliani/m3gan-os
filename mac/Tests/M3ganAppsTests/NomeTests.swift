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
        try pasta.app("Calendar", id: "teste.calendario", traduzido: ["pt-BR": "Calendário"])
        try pasta.app("Notes", id: "teste.notas", traduzido: ["pt-BR": "Notas"])
        #expect(await pasta.busca().identidade(doApp: nome) == "teste.calendario")
    }

    @Test(
        "Nome parecido, vazio, caminho ou identidade não servem",
        arguments: ["Calendario", "Calend", "Calendar 2", "", " ", ".app", "./Calendar", "teste.calendario"])
    func semSemelhanca(_ nome: String) async throws {
        try pasta.app("Calendar", id: "teste.calendario", traduzido: ["pt-BR": "Calendário"])
        try pasta.app("Vazio", id: "teste.vazio", traduzido: ["pt-BR": " "])
        #expect(await pasta.busca().identidade(doApp: nome) == nil)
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
        try pasta.app("pessoa2/Outro", id: "teste.outro", traduzido: ["pt-BR": "Calendar"])
        #expect(await pasta.busca(["sistema"]).identidade(doApp: "Calendar") == "teste.calendario")
        #expect(await pasta.busca(["sistema", "pessoa"]).identidade(doApp: "Calendar") == nil)
        #expect(await pasta.busca(["sistema", "pessoa2"]).identidade(doApp: "Calendar") == nil)
    }

    @Test("App sem identidade conta como app de mesmo nome", arguments: [nil, ""])
    func semIdentidade(_ id: String?) async throws {
        try pasta.app("um/Alfa", id: id)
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

@Suite("Nome traduzido")
struct TraducaoTests {
    let pasta: PastaDeTeste
    private let nomes = ["en": "Planner", "es": "Agendario", "pt_PT": "Agenda Lusa", "pt_BR": "Agenda"]

    init() throws { pasta = try PastaDeTeste() }

    // No Linux, o Foundation não escolhe idioma: devolve o primeiro da lista.
    #if canImport(Darwin)
        @Test("Entre vários idiomas, vale o que o macOS escolheria", arguments: [false, true])
        func idioma(_ tabela: Bool) async throws {
            try pasta.app("Planner", id: "teste.agenda", traduzido: nomes, tabela: tabela)
            for (idioma, mostrado) in [
                ("pt-BR", "Agenda"), ("pt-PT", "Agenda Lusa"), ("es-AR", "Agendario"),
            ] {
                let busca = pasta.busca(idiomas: [idioma, "en-US"])
                for nome in ["Planner", "Agenda", "Agenda Lusa", "Agendario"] {
                    let achou = await busca.identidade(doApp: nome) == "teste.agenda"
                    #expect(achou == (nome == "Planner" || nome == mostrado), "\(idioma): \(nome)")
                }
            }
        }
    #endif

    @Test("Vale a tradução nos dois formatos, mas não o nome curto", arguments: [false, true])
    func formatos(_ tabela: Bool) async throws {
        try pasta.app("Planner", id: "teste.agenda", traduzido: ["pt_BR": "Agenda"], tabela: tabela)
        #expect(await pasta.busca().identidade(doApp: "Agenda") == "teste.agenda")
        #expect(await pasta.busca().identidade(doApp: "Planner") == "teste.agenda")
        #expect(await pasta.busca().identidade(doApp: "Curto") == nil)
    }

    @Test("Sem tradução para o idioma do Mac, vale só o nome do arquivo", arguments: [false, true])
    func semIdioma(_ tabela: Bool) async throws {
        try pasta.app("Planner", id: "teste.agenda", traduzido: ["es": "Agendario"], tabela: tabela)
        #expect(await pasta.busca().identidade(doApp: "Agendario") == nil)
        #expect(await pasta.busca().identidade(doApp: "Planner") == "teste.agenda")
    }

    @Test("App com o arquivo renomeado perde a tradução, como no Finder")
    func renomeado() async throws {
        try pasta.app("Planner 2", id: "teste.agenda", declarado: "Planner", traduzido: ["pt-BR": "Agenda"])
        #expect(await pasta.busca().identidade(doApp: "Agenda") == nil)
        #expect(await pasta.busca().identidade(doApp: "Planner 2") == "teste.agenda")
    }

    @Test("Tradução escrita como texto, e não como lista XML")
    func texto() async throws {
        let app = try pasta.app("Planner", id: "teste.agenda", traduzido: ["pt-BR": "Outro"])
        try Data("/* nome */\nCFBundleName = \"Agenda\";\n".utf8).write(
            to: app.appendingPathComponent("Contents/Resources/pt-BR.lproj/InfoPlist.strings"))
        #expect(await pasta.busca().identidade(doApp: "Agenda") == "teste.agenda")
    }
}

@Suite("Pastas da busca")
struct PastasTests {
    let pasta: PastaDeTeste

    init() throws { pasta = try PastaDeTeste() }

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
