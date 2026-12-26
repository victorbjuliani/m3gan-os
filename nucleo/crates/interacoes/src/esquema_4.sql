-- Se a pessoa já respondeu se o registro pode guardar. Até lá, nada entra, e nada vence sozinho.
-- Quem vem de uma versão anterior também responde.
ALTER TABLE ajustes ADD COLUMN respondeu INTEGER NOT NULL DEFAULT 0;
-- O pedido feito antes de uma resposta ou de uma pausa é reconhecido pela marca, e não pela hora.
ALTER TABLE ajustes DROP COLUMN retomado_em;
