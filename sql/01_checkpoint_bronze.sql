-- Checkpoint do item 6 (bronze). Rodar depois do "Run pipeline".
-- 1) Contagens por tabela: devem bater com os arquivos originais
SELECT 'stock_move' t, count(*) n FROM desafio_estoque.bronze.stock_move                    -- 1718091
UNION ALL SELECT 'sale_order_line', count(*) FROM desafio_estoque.bronze.sale_order_line    -- 1565341
UNION ALL SELECT 'sale_order', count(*) FROM desafio_estoque.bronze.sale_order              -- 248073
UNION ALL SELECT 'purchase_order', count(*) FROM desafio_estoque.bronze.purchase_order      -- 54246
UNION ALL SELECT 'purchase_order_line', count(*) FROM desafio_estoque.bronze.purchase_order_line  -- 145997
UNION ALL SELECT 'stock_quant', count(*) FROM desafio_estoque.bronze.stock_quant            -- 1919
UNION ALL SELECT 'res_partner', count(*) FROM desafio_estoque.bronze.res_partner            -- 9767
UNION ALL SELECT 'product_product', count(*) FROM desafio_estoque.bronze.product_product    -- 678
UNION ALL SELECT 'account_move_line', count(*) FROM desafio_estoque.bronze.account_move_line -- 267769
ORDER BY 1;

-- 2) Cada tabela leu só o seu arquivo e o lote foi reconhecido
SELECT carga, _arquivo_origem, count(*) FROM desafio_estoque.bronze.stock_move GROUP BY ALL;  -- 1 linha: 2026-09-30 | .../stock_move.parquet

-- 3) Tabelas criadas no schema bronze (esperado: 21)
--    O schema também contém, criados pelo Lakeflow (NÃO apagar):
--      __materialization_mat_<pipeline_id>_*  -> estado interno das streaming tables (21)
--      event_log_<pipeline_id>                -> log de eventos do pipeline (usado no item 8)
SELECT table_name FROM desafio_estoque.information_schema.tables
WHERE table_schema = 'bronze' AND table_type = 'STREAMING_TABLE'
ORDER BY table_name;

-- 4) Incremental: rode o pipeline DE NOVO sem arquivo novo e repita a consulta 1.
--    As contagens NÃO podem mudar (Auto Loader não relê arquivos já processados).
