-- =====================================================================
-- sql/05_privacidade_e_catalogo.sql   (itens 7, 8.1 e 8.4)
-- Rodar no SQL Editor DEPOIS do pipeline com a silver anonimizada.
-- 1) restringe o acesso por camada   2) marca PII e domínio com TAGS do Unity Catalog
-- 3) confere a anonimização
-- =====================================================================

-- 1) ACESSO: consumidores (dashboard, Genie, analistas) leem SÓ a gold.
--    Bronze (dado original, com PII) e silver ficam só para o dono do projeto.
GRANT USE CATALOG ON CATALOG desafio_estoque TO `account users`;
GRANT USE SCHEMA, SELECT ON SCHEMA desafio_estoque.gold TO `account users`;
GRANT EXECUTE ON FUNCTION desafio_estoque.gold.fmt_numero_br TO `account users`;
SHOW GRANTS ON SCHEMA desafio_estoque.gold;     -- account users: USE SCHEMA, SELECT
SHOW GRANTS ON SCHEMA desafio_estoque.bronze;   -- nenhum grant para account users

-- 2a) TAGS DE PII nas colunas originais da bronze (onde o dado pessoal ainda existe)
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner SET TAGS ('pii' = 'true', 'dominio' = 'cadastros');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN name    SET TAGS ('pii' = 'nome');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN complete_name SET TAGS ('pii' = 'nome');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN vat     SET TAGS ('pii' = 'documento');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN email   SET TAGS ('pii' = 'contato');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN phone   SET TAGS ('pii' = 'contato');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN street  SET TAGS ('pii' = 'endereco');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN street2 SET TAGS ('pii' = 'endereco');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN zip     SET TAGS ('pii' = 'endereco');
ALTER STREAMING TABLE desafio_estoque.bronze.res_partner ALTER COLUMN function SET TAGS ('pii' = 'cargo');
ALTER STREAMING TABLE desafio_estoque.bronze.res_users  SET TAGS ('pii' = 'true', 'dominio' = 'cadastros');
ALTER STREAMING TABLE desafio_estoque.bronze.res_users  ALTER COLUMN login SET TAGS ('pii' = 'contato');

-- 2b) Silver: o que sobrou de identificável está pseudonimizado
ALTER STREAMING TABLE desafio_estoque.silver.parceiro SET TAGS ('pii' = 'anonimizado', 'dominio' = 'cadastros');
ALTER STREAMING TABLE desafio_estoque.silver.parceiro ALTER COLUMN cd_documento_hash SET TAGS ('pii' = 'pseudonimizado');
ALTER STREAMING TABLE desafio_estoque.silver.usuario  SET TAGS ('pii' = 'anonimizado', 'dominio' = 'cadastros');

-- 2c) TAGS DE DOMÍNIO na gold (aparecem no Catalog Explorer e na busca)
ALTER MATERIALIZED VIEW desafio_estoque.gold.risco_ruptura_produto_cd SET TAGS ('dominio' = 'estoque',    'camada' = 'gold');
ALTER MATERIALIZED VIEW desafio_estoque.gold.fato_demanda_diaria      SET TAGS ('dominio' = 'vendas',     'camada' = 'gold');
ALTER MATERIALIZED VIEW desafio_estoque.gold.compras_abertas          SET TAGS ('dominio' = 'compras',    'camada' = 'gold');
ALTER MATERIALIZED VIEW desafio_estoque.gold.desempenho_fornecedor    SET TAGS ('dominio' = 'compras',    'camada' = 'gold');
ALTER MATERIALIZED VIEW desafio_estoque.gold.dim_produto              SET TAGS ('dominio' = 'cadastros',  'camada' = 'gold');
ALTER MATERIALIZED VIEW desafio_estoque.gold.contas_pagar_fornecedor  SET TAGS ('dominio' = 'financeiro', 'camada' = 'gold');

-- 3) CONFERÊNCIA
-- 3a) pessoas físicas anonimizadas: esperado 1860 (1579 consumidores finais + 281 contatos/funcionários)
SELECT count_if(NOT fl_pessoa_juridica)                          AS pessoas_fisicas,
       count_if(NOT fl_pessoa_juridica AND nm_parceiro LIKE 'Pessoa %') AS anonimizadas,
       count_if(cd_documento_hash IS NOT NULL)                   AS com_documento_hash
FROM desafio_estoque.silver.parceiro;                            -- 1860 | 1860 | 9555

-- 3b) nenhuma coluna de contato/endereço na silver
SELECT column_name FROM desafio_estoque.information_schema.columns
WHERE table_schema = 'silver' AND table_name = 'parceiro'
  AND column_name RLIKE 'email|telefone|logradouro|bairro|cep|cargo|nr_documento';   -- só fl_possui_email

-- 3c) duplicidade de documento continua detectável pelo hash: esperado 104
SELECT count(*) FROM (SELECT cd_documento_hash FROM desafio_estoque.silver.parceiro
                      WHERE cd_documento_hash IS NOT NULL GROUP BY 1 HAVING count(*) > 1);

-- 3d) a gold não mudou (os fornecedores são todos empresas): esperado 2039 | 209
SELECT count(*), count_if(ds_classe_risco = 'alto') FROM desafio_estoque.gold.risco_ruptura_produto_cd;

-- 3e) tags gravadas
SELECT schema_name, table_name, column_name, tag_name, tag_value
FROM desafio_estoque.information_schema.column_tags ORDER BY 1, 2, 3;
