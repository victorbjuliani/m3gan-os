-- As linhas de pedidos e de totais que não deu para ler ao abrir. Saem com o prazo, contado de quando
-- foram achadas, porque a data delas pode ser justamente o que não se lê.
CREATE TABLE estranhas (
    achada_em INTEGER NOT NULL, -- milissegundos desde 1970, em UTC
    linha TEXT NOT NULL -- as colunas, como estavam
) STRICT;

-- Os mesmos totais, com a chave num índice que dá para refazer se só ele se estragar.
ALTER TABLE totais RENAME TO antigos;
CREATE TABLE totais (
    mes TEXT NOT NULL, -- AAAA-MM, na hora local
    origem TEXT NOT NULL,
    resultado TEXT NOT NULL,
    quantidade INTEGER NOT NULL,
    passos INTEGER NOT NULL,
    duracao_em_ms INTEGER NOT NULL,
    custo_em_microdolares INTEGER,
    sem_custo INTEGER
) STRICT;
INSERT INTO totais SELECT * FROM antigos;
DROP TABLE antigos;
CREATE UNIQUE INDEX totais_chave ON totais (mes, origem, resultado);
