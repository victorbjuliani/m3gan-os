CREATE TABLE ajustes (
    limite INTEGER, -- vazio até a pessoa escolher
    renovacao INTEGER NOT NULL, -- dia do mês, de 1 a 31
    avisado TEXT NOT NULL -- começo do mês que já teve o aviso de 70%
) STRICT;
INSERT INTO ajustes VALUES (NULL, 1, '');
