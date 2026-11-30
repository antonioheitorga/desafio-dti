-- Checkpoint do item 5 (rodar depois do upload)
-- Estrutura: /Volumes/desafio_estoque/raw/erp/carga=<AAAA-MM-DD>/<tabela>.parquet
SHOW SCHEMAS IN desafio_estoque;                -- bronze, default, gold, information_schema, ml, raw, silver
LIST '/Volumes/desafio_estoque/raw/erp/carga=2026-09-30/';   -- 21 arquivos

SELECT count(*) FROM read_files('/Volumes/desafio_estoque/raw/erp/', format => 'parquet', pathGlobFilter => 'stock_move.parquet');          -- 1718091
SELECT count(*) FROM read_files('/Volumes/desafio_estoque/raw/erp/', format => 'parquet', pathGlobFilter => 'sale_order_line.parquet');     -- 1565341
SELECT count(*) FROM read_files('/Volumes/desafio_estoque/raw/erp/', format => 'parquet', pathGlobFilter => 'purchase_order_line.parquet'); -- 145997
SELECT carga, count(*) FROM read_files('/Volumes/desafio_estoque/raw/erp/', format => 'parquet', pathGlobFilter => 'stock_quant.parquet') GROUP BY carga;  -- 2026-09-30 | 1919
