-- =====================================================================
-- dashboard/datasets.sql · AI/BI Dashboard "Risco de Ruptura" (Unidade III, item 10)
-- Cada bloco é UM dataset (aba Data do dashboard → + Create from SQL).
-- Os datasets só LEEM a gold: nenhuma regra de negócio é recalculada aqui.
-- Nomes de coluna iguais entre datasets (nm_categoria, sg_cd, nm_fornecedor_principal)
-- permitem que um mesmo filtro do dashboard atue em todos.
-- =====================================================================

-- ---------- ds_risco (dataset principal: KPIs, tabela, gráficos) ----------
SELECT
  dt_referencia,
  nm_produto, cd_produto, nm_categoria, nm_marca,
  sg_cd, nm_cd,
  nm_fornecedor_principal, qtd_prazo_entrega_dias,
  ds_classe_risco, nr_ordem_risco, ds_motivo_risco,
  qtd_estoque_disponivel, qtd_demanda_diaria_base, qtd_cobertura_dias,
  qtd_ponto_reposicao, qtd_compra_aberta, qtd_compra_atrasada, dt_proxima_entrega_no_prazo,
  qtd_sugerida_compra, qtd_giro_anualizado,
  -- colunas 0/1 para os contadores respeitarem os filtros
  CASE WHEN ds_classe_risco = 'alto'  THEN 1 ELSE 0 END AS qtd_risco_alto,
  CASE WHEN ds_classe_risco = 'medio' THEN 1 ELSE 0 END AS qtd_risco_medio,
  CASE WHEN fl_em_ruptura             THEN 1 ELSE 0 END AS qtd_em_ruptura,
  CASE WHEN fl_depende_compra_atrasada AND ds_classe_risco <> 'baixo' THEN 1 ELSE 0 END AS qtd_risco_com_compra_atrasada
FROM desafio_estoque.gold.risco_ruptura_produto_cd;

-- ---------- ds_compras_atrasadas ----------
SELECT
  c.cd_pedido_compra, c.sg_cd, c.nm_fornecedor AS nm_fornecedor_principal,
  p.nm_produto, p.nm_categoria,
  c.dt_prevista_entrega, c.qtd_dias_atraso, c.qtd_a_receber, c.vl_a_receber
FROM desafio_estoque.gold.compras_abertas c
JOIN desafio_estoque.gold.dim_produto p ON p.id_produto = c.id_produto
WHERE c.fl_atrasado;

-- ---------- ds_fornecedores ----------
SELECT
  nm_fornecedor AS nm_fornecedor_principal,
  nr_itens_recebidos, qtd_prazo_real_medio_dias, qtd_atraso_medio_dias,
  pc_itens_no_prazo, pc_itens_entrega_parcial, nr_itens_atrasados_hoje
FROM desafio_estoque.gold.desempenho_fornecedor
WHERE nr_itens_recebidos >= 20;   -- evita ranking distorcido por fornecedor com poucas entregas

-- ---------- ds_demanda_semanal (tendência das últimas 26 semanas; só gold) ----------
SELECT
  date_trunc('WEEK', d.dt_demanda) AS dt_semana,
  p.nm_categoria, d.sg_cd,
  sum(d.qtd_demandada)    AS qtd_demandada,
  sum(d.qtd_nao_entregue) AS qtd_nao_entregue
FROM desafio_estoque.gold.fato_demanda_diaria d
JOIN desafio_estoque.gold.dim_produto p ON p.id_produto = d.id_produto
WHERE d.dt_demanda > (SELECT max(dt_referencia) FROM desafio_estoque.gold.risco_ruptura_produto_cd) - INTERVAL 182 DAYS
GROUP BY ALL;

-- ---------- ds_fornecedores_menos_pontuais (gráfico de pontualidade) ----------
SELECT nm_fornecedor AS nm_fornecedor_principal, pc_itens_no_prazo, qtd_atraso_medio_dias, nr_itens_recebidos
FROM desafio_estoque.gold.desempenho_fornecedor
WHERE nr_itens_recebidos >= 20
ORDER BY pc_itens_no_prazo ASC
LIMIT 15;
