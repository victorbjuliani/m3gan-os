// Liga o Swift à biblioteca final, para a CI conferir a arquitetura do binário.
import M3ganNucleo

let assistente = try Assistente()
try assistente.enviar(evento: .ouvir)
print(try assistente.atual().rotulo)
