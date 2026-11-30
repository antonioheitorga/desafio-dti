-- Validação dos números do dashboard contra a SILVER (item 10: "validação contra consultas nas silver").
-- Rodar no SQL Editor e comparar com os KPIs do dashboard sem filtros.

-- 1) Estoque disponível total (KPI) = soma direta da silver
SELECT sum(s.qtd_estoque_disponivel) AS estoque_disponivel_silver            -- 542.282,5
FROM desafio_estoque.silver.saldo_estoque s
JOIN desafio_estoque.silver.local_estoque l ON l.id_local = s.id_local AND l.tp_uso_local = 'internal';

-- 2) Produtos × CD "em ruptura" recalculados só com silver: estoque disponível <= 0 e houve venda nos últimos 90 dias
WITH ref AS (SELECT max(dt_referencia) AS dr FROM desafio_estoque.silver.saldo_estoque),
estq AS (
  SELECT s.id_produto, l.id_cd, sum(s.qtd_estoque_disponivel) AS disp
  FROM desafio_estoque.silver.saldo_estoque s
  JOIN desafio_estoque.silver.local_estoque l ON l.id_local = s.id_local AND l.tp_uso_local = 'internal'
  GROUP BY ALL),
vend AS (
  SELECT DISTINCT i.id_produto, pv.id_cd
  FROM desafio_estoque.silver.item_pedido_venda i
  JOIN desafio_estoque.silver.pedido_venda pv ON pv.id_pedido_venda = i.id_pedido_venda
  JOIN desafio_estoque.silver.produto_variante v ON v.id_produto = i.id_produto
  JOIN desafio_estoque.silver.produto_modelo m ON m.id_modelo = v.id_modelo AND m.fl_controla_estoque
  CROSS JOIN ref
  WHERE pv.fl_confirmado AND pv.dt_pedido > ref.dr - INTERVAL 90 DAYS AND pv.dt_pedido <= ref.dr)
SELECT count(*) AS em_ruptura_silver                                           -- 170 (= KPI "Em ruptura")
FROM vend LEFT JOIN estq USING (id_produto, id_cd)
WHERE coalesce(estq.disp, 0) <= 0;

-- 3) Compras atrasadas recalculadas na silver
SELECT count(*) AS compras_atrasadas_silver                                    -- 385
FROM desafio_estoque.silver.item_pedido_compra i
JOIN desafio_estoque.silver.pedido_compra pc ON pc.id_pedido_compra = i.id_pedido_compra
WHERE pc.fl_confirmado AND pc.st_recebimento IN ('pending', 'partial') AND i.qtd_saldo_a_receber > 0
  AND coalesce(i.dt_prevista_entrega, pc.dt_prevista_entrega) <= (SELECT max(dt_referencia) FROM desafio_estoque.silver.saldo_estoque);
