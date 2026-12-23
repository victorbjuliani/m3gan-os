// Liga o Swift à biblioteca final, para a CI conferir a arquitetura e o tamanho do binário.
import M3ganNucleo

let assistente = try Assistente()
try assistente.enviar(evento: .ouvir)
print(try assistente.atual().rotulo)
print(try reconhecerFalaAAssistente(falaFinal: "desce", appAtivo: nil))
// A chave é inventada, e ligar não usa a rede.
let modelo = "claude-haiku-5-5"
_ = try await Cerebro.ligar(
    chave: "inventada",
    configuracao: ConfiguracaoDoCerebro(
        modeloDoPlano: modelo, modeloDaEscolha: modelo, limites: [modelo: 0.9],
        modeloDaConferencia: modelo, limiteDaConferencia: nil))
