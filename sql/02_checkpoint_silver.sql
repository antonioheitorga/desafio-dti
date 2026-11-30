-- Checkpoint do item 6 (silver). Rodar depois do "Run pipeline".

-- 1) Contagens: bronze -> silver (o que muda e por quê)
SELECT 'movimento_estoque' t, count(*) n FROM desafio_estoque.silver.movimento_estoque   -- 1715526 (1718091 - 2565 ids duplicados)
UNION ALL SELECT 'item_pedido_venda',  count(*) FROM desafio_estoque.silver.item_pedido_venda   -- 1562865 (1565341 - 2476 linhas de observação)
UNION ALL SELECT 'pedido_venda',       count(*) FROM desafio_estoque.silver.pedido_venda        -- 248073
UNION ALL SELECT 'pedido_compra',      count(*) FROM desafio_estoque.silver.pedido_compra       -- 54246
UNION ALL SELECT 'item_pedido_compra', count(*) FROM desafio_estoque.silver.item_pedido_compra  -- 145997
UNION ALL SELECT 'saldo_estoque',      count(*) FROM desafio_estoque.silver.saldo_estoque       -- 1919
UNION ALL SELECT 'parceiro',           count(*) FROM desafio_estoque.silver.parceiro            -- 9767
UNION ALL SELECT 'produto_variante',   count(*) FROM desafio_estoque.silver.produto_variante    -- 678
UNION ALL SELECT 'fornecedor_produto', count(*) FROM desafio_estoque.silver.fornecedor_produto  -- 819 (1 versão por id no 1º lote)
UNION ALL SELECT 'parcela_pagar',      count(*) FROM desafio_estoque.silver.parcela_pagar       -- 267769
ORDER BY 1;

-- 2) Correções aplicadas no movimento_estoque
SELECT sum(fl_data_corrigida::int)      AS datas_corrigidas,      -- 88
       sum(fl_qtd_negativa_origem::int) AS sinais_corrigidos,     -- 71
       min(dt_movimento) FILTER (WHERE st_movimento = 'done') AS primeira_data,  -- 2022-12-31
       max(dt_movimento) FILTER (WHERE st_movimento = 'done') AS ultima_data     -- 2026-09-30
FROM desafio_estoque.silver.movimento_estoque;

-- 3) Nenhum id duplicado sobrou
SELECT count(*) - count(DISTINCT id_movimento) AS duplicados FROM desafio_estoque.silver.movimento_estoque;  -- 0

-- 4) Fuso: a venda feita às 23h55 de 30/09 em Belém deve cair em 30/09 (e não 01/10)
SELECT max(dh_pedido), max(dt_pedido) FROM desafio_estoque.silver.pedido_venda;  -- 2026-09-30 23:55:23 | 2026-09-30

-- 5) Normalização de cidade (antes eram 8 variações de Belém)
SELECT nm_cidade, count(*) FROM desafio_estoque.silver.parceiro WHERE nm_cidade LIKE 'BEL%M' GROUP BY 1;  -- 1 linha: BELEM | 2491

-- 6) SCD 2: versão vigente tem __END_AT nulo
SELECT count(*) FILTER (WHERE __END_AT IS NULL) AS vigentes, count(*) AS total FROM desafio_estoque.silver.fornecedor_produto;  -- 819 | 819

-- 7) Métricas das expectations da ÚLTIMA execução do pipeline (event log) — evidência do item 8.3
WITH ev AS (
  SELECT * FROM desafio_estoque.bronze.`event_log_2962f026_e09d_4ff1_bf16_843a6e1f322a`
),
ultima AS (
  SELECT origin.update_id FROM ev WHERE event_type = 'create_update' ORDER BY timestamp DESC LIMIT 1
)
SELECT
  replace(e.dataset, 'desafio_estoque.bronze.cdc_', '') AS tabela,
  e.name            AS expectation,
  e.passed_records  AS aprovadas,
  e.failed_records  AS reprovadas
FROM ev
LATERAL VIEW explode(from_json(
  details:flow_progress:data_quality:expectations,
  'array<struct<name string, dataset string, passed_records bigint, failed_records bigint>>')) x AS e
WHERE ev.event_type = 'flow_progress'
  AND ev.origin.update_id = (SELECT update_id FROM ultima)
ORDER BY reprovadas DESC, tabela, expectation;
-- esperado: movimento_estoque.data_no_periodo_valido = 88 ; movimento_estoque.quantidade_sem_sinal = 71 ;
--           todas as demais = 0
