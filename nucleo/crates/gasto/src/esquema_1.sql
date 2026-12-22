-- Valores em bilionésimos de dólar. Dias no horário do computador, como 2026-12-22.
CREATE TABLE gastos (
    dia TEXT NOT NULL,
    provedor TEXT NOT NULL,
    estimado INTEGER NOT NULL,
    valor INTEGER NOT NULL,
    PRIMARY KEY (dia, provedor, estimado)
) STRICT, WITHOUT ROWID;

-- Chamadas que vão começar ou estão em andamento, com o valor previsto.
CREATE TABLE reservas (
    passo INTEGER NOT NULL,
    dia TEXT NOT NULL,
    provedor TEXT NOT NULL,
    modelo TEXT NOT NULL,
    valor INTEGER NOT NULL
) STRICT;
