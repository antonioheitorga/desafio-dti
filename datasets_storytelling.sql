-- =====================================================================
-- dashboard/datasets_storytelling.sql
-- Datasets do dashboard "Distribuidora Igarapé · Estoque que vende"
-- Cada bloco = um dataset (aba Data do AI/BI Dashboard). Só lê a GOLD e ml.metricas.
-- =====================================================================

-- ds_mensal  (Cap. 1 · O problema) — 12 meses fechados até a referência
SELECT dt_mes, sg_cd, nm_cd, vl_pedido, vl_venda_nao_atendida, qtd_demandada, qtd_nao_atendida,
       pc_nivel_servico, nr_produtos_vendidos
FROM desafio_estoque.gold.resumo_mensal_cd
WHERE dt_mes >= add_months(date_trunc('MONTH', dt_referencia), -11);

-- ds_kpi_problema  (Cap. 1) — uma linha
SELECT
  round(sum(CASE WHEN dt_mes >= add_months(date_trunc('MONTH', dt_referencia), -2) THEN vl_venda_nao_atendida END)) AS vl_nao_atendida_3m,
  round(100 * sum(CASE WHEN dt_mes >= add_months(date_trunc('MONTH', dt_referencia), -2) THEN vl_venda_nao_atendida END)
            / sum(CASE WHEN dt_mes >= add_months(date_trunc('MONTH', dt_referencia), -2) THEN vl_pedido END), 1)   AS pc_faturamento_perdido_3m,
  round(100 * (1 - sum(CASE WHEN dt_mes >= add_months(date_trunc('MONTH', dt_referencia), -2) THEN qtd_nao_atendida END)
                 / sum(CASE WHEN dt_mes >= add_months(date_trunc('MONTH', dt_referencia), -2) THEN qtd_demandada END)), 1) AS pc_nivel_servico_3m,
  max(dt_referencia) AS dt_referencia
FROM desafio_estoque.gold.resumo_mensal_cd;

-- ds_risco  (Caps. 2, 4 e 5) — base de quase tudo; filtros globais CD/categoria/fornecedor
SELECT
  dt_referencia, cd_produto, nm_produto, nm_categoria, sg_cd, nm_cd, nm_fornecedor_principal,
  ds_classe_risco_media_movel, ds_classe_risco_prevista, nr_ordem_risco_previsto, ds_mudanca_classe,
  ds_motivo_previsao, ds_motivo_risco_media_movel,
  qtd_estoque_disponivel, qtd_cobertura_dias_prevista, qtd_demanda_diaria_prevista, qtd_demanda_diaria_media_movel,
  qtd_compra_aberta, qtd_compra_atrasada, dt_proxima_entrega_no_prazo, qtd_sugerida_compra_prevista,
  vl_venda_em_risco_14d, vl_capital_reposicao, vl_estoque_excedente,
  CASE WHEN ds_classe_risco_prevista = 'alto'  THEN 1 ELSE 0 END AS qtd_alto,
  CASE WHEN ds_classe_risco_prevista = 'medio' THEN 1 ELSE 0 END AS qtd_medio,
  CASE WHEN fl_em_ruptura THEN 1 ELSE 0 END                      AS qtd_em_ruptura,
  CASE WHEN ds_mudanca_classe = 'piorou com a previsão' THEN 1 ELSE 0 END AS qtd_piorou,
  CASE WHEN fl_depende_compra_atrasada AND ds_classe_risco_prevista <> 'baixo' THEN 1 ELSE 0 END AS qtd_risco_compra_atrasada,
  CASE WHEN fl_demanda_acelerando AND ds_classe_risco_prevista <> 'baixo' THEN 1 ELSE 0 END      AS qtd_risco_demanda_acelerando,
  CASE WHEN fl_sem_compra_aberta AND ds_classe_risco_prevista <> 'baixo' THEN 1 ELSE 0 END       AS qtd_risco_sem_compra
FROM desafio_estoque.gold.risco_ruptura_com_previsao;

-- ds_fornecedores  (Cap. 3 · Por quê) — quem nos deixa na mão
SELECT f.nm_fornecedor, f.qtd_atraso_medio_dias, f.pc_itens_no_prazo, f.nr_itens_atrasados_hoje,
       f.qtd_max_dias_atraso_hoje, coalesce(c.vl_atrasado, 0) AS vl_compra_atrasada,
       coalesce(r.nr_produto_cd_em_risco, 0) AS nr_produto_cd_em_risco
FROM desafio_estoque.gold.desempenho_fornecedor f
LEFT JOIN (SELECT id_fornecedor, round(sum(vl_a_receber)) AS vl_atrasado
           FROM desafio_estoque.gold.compras_abertas WHERE fl_atrasado GROUP BY id_fornecedor) c
       ON c.id_fornecedor = f.id_fornecedor
LEFT JOIN (SELECT id_fornecedor_principal, count(*) AS nr_produto_cd_em_risco
           FROM desafio_estoque.gold.risco_ruptura_com_previsao WHERE ds_classe_risco_prevista <> 'baixo'
           GROUP BY id_fornecedor_principal) r
       ON r.id_fornecedor_principal = f.id_fornecedor;

-- ds_serie_previsao  (Cap. 4 · O que vem aí) — 26 semanas reais + 4 previstas, por produto × CD
SELECT s.id_serie, p.cd_produto, p.nm_produto, p.nm_categoria, s.sg_cd,
       s.dt_fim_semana, 'Real' AS ds_tipo, s.qtd_demandada AS qtd, CAST(NULL AS DOUBLE) AS qtd_min, CAST(NULL AS DOUBLE) AS qtd_max
FROM desafio_estoque.ml.serie_demanda_semanal s
JOIN desafio_estoque.gold.dim_produto p ON p.id_produto = s.id_produto
WHERE s.dt_fim_semana > date_sub(s.dt_referencia, 182)
UNION ALL
SELECT concat(f.id_produto, '-', c.sg_cd), p.cd_produto, p.nm_produto, p.nm_categoria, c.sg_cd,
       f.dt_fim_semana, 'Previsto', f.qtd_prevista, f.qtd_prevista_min, f.qtd_prevista_max
FROM desafio_estoque.ml.previsao_demanda_semanal f
JOIN desafio_estoque.gold.dim_produto p ON p.id_produto = f.id_produto
JOIN desafio_estoque.silver.centro_distribuicao c ON c.id_cd = f.id_cd
WHERE f.dt_referencia = (SELECT max(dt_referencia) FROM desafio_estoque.ml.previsao_demanda_semanal);
-- obs.: o join com silver.centro_distribuicao é só para a sigla; se quiser gold-only,
-- troque por (SELECT DISTINCT id_cd, sg_cd FROM desafio_estoque.gold.fato_demanda_diaria).

-- ds_metricas_modelo  (Cap. 4) — o modelo é melhor que a regra?
SELECT ds_modelo, sg_cd, nr_series, pc_wape, qtd_mae_semana, pc_vies, dt_corte
FROM desafio_estoque.ml.metricas_previsao;

-- ds_transferencias  (Cap. 5 · O que fazer)
SELECT * FROM desafio_estoque.gold.oportunidade_transferencia_cd;
