-- 04_funcoes_gold.sql · Funções do Unity Catalog usadas pelo pipeline (rodar ANTES do pipeline)
-- Formata número no padrão brasileiro: 1524.5 -> '1.524,5'
CREATE OR REPLACE FUNCTION desafio_estoque.gold.fmt_numero_br(valor DOUBLE, casas INT)
RETURNS STRING
COMMENT 'Formata um número no padrão brasileiro (ponto como separador de milhar, vírgula como decimal). Ex.: fmt_numero_br(1524.5, 1) = 1.524,5'
RETURN translate(format_number(valor, casas), ',.', '.,');

-- teste: esperado '1.524,5' e '6,5'
SELECT desafio_estoque.gold.fmt_numero_br(1524.5, 1), desafio_estoque.gold.fmt_numero_br(6.5, 1);
