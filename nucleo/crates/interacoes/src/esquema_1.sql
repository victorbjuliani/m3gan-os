-- Uma linha por pedido. Só `pedido` e `trabalho` têm texto livre, e os dois já mascarados.
CREATE TABLE interacoes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    quando INTEGER NOT NULL, -- milissegundos desde 1970, em UTC
    origem TEXT NOT NULL,
    pedido TEXT NOT NULL,
    apps TEXT NOT NULL, -- lista em JSON
    passos INTEGER NOT NULL,
    resultado TEXT NOT NULL,
    duracao_em_ms INTEGER NOT NULL,
    custo_em_microdolares INTEGER,
    leu_de_fora INTEGER NOT NULL,
    corrige INTEGER REFERENCES interacoes (id) ON DELETE SET NULL,
    avaliacao TEXT,
    trabalho TEXT
) STRICT;

CREATE INDEX interacoes_corrige ON interacoes (corrige);

CREATE TRIGGER marcas_nao_mudam BEFORE UPDATE ON interacoes
WHEN NEW.leu_de_fora <> OLD.leu_de_fora OR NEW.origem <> OLD.origem
BEGIN
    SELECT RAISE(ABORT, 'a origem e a marca de leitura externa não mudam');
END;
