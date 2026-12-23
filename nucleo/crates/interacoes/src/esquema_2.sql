-- O que sobra das interações vencidas: só números, sem texto, app nem horário.
CREATE TABLE totais (
    mes TEXT NOT NULL, -- AAAA-MM, em UTC
    origem TEXT NOT NULL,
    resultado TEXT NOT NULL,
    quantidade INTEGER NOT NULL,
    passos INTEGER NOT NULL,
    duracao_em_ms INTEGER NOT NULL,
    custo_em_microdolares INTEGER,
    PRIMARY KEY (mes, origem, resultado)
) STRICT;

-- Uma linha só.
CREATE TABLE ajustes (
    pausado INTEGER NOT NULL,
    retomado_em INTEGER NOT NULL, -- milissegundos desde 1970, em UTC
    prazo_em_dias INTEGER NOT NULL
) STRICT;
INSERT INTO ajustes VALUES (0, 0, 90);
