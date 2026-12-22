import FreefallClient

// Sem app alvo, a leitura devolve uma tabela vazia e não pede permissão.
let tabela = ElementReader.table(of: nil, mapping: nil)
precondition(tabela.entries.isEmpty && !tabela.truncated)
print("FreefallClient respondeu fora do app dele.")
