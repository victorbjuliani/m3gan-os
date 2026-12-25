-- Se a pessoa já respondeu se o registro pode guardar. Até lá, nada entra e nada vence. Quem vem
-- de uma versão anterior também responde.
ALTER TABLE ajustes ADD COLUMN respondeu INTEGER NOT NULL DEFAULT 0;
