-- As linhas de pedidos e de totais que não deu para ler ao abrir. Saem com o prazo, contado de quando
-- foram achadas, porque a data delas pode ser justamente o que não se lê.
CREATE TABLE estranhas (
    achada_em INTEGER NOT NULL, -- milissegundos desde 1970, em UTC
    linha TEXT NOT NULL -- as colunas, como estavam
) STRICT;
