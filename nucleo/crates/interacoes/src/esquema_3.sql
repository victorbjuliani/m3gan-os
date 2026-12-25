-- Quantas interações do total estavam sem custo conhecido. Vazio quando não dá para saber: o
-- total é antigo e só tem a soma das outras. Deste passo em diante, `mes` sai na hora local.
ALTER TABLE totais ADD COLUMN sem_custo INTEGER;
UPDATE totais SET sem_custo = quantidade WHERE custo_em_microdolares IS NULL;
