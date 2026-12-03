-- =====================================================================
-- pipelines/transformations/ml.sql
-- Preparação de dados para ML DENTRO do pipeline (é transformação, então é declarativa).
-- O pipeline só PREPARA a série; quem PREVÊ é a tarefa prever_demanda do Job
-- (ai_forecast exige SQL warehouse, não roda dentro do pipeline). Ver ADR 024.
-- =====================================================================

-- ---------------------------------------------------------------------
-- serie_demanda_semanal: série completa (sem buracos) por produto × CD × semana
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.ml.serie_demanda_semanal (
  -- FAIL: semana incompleta ou quantidade negativa invalidam o treino inteiro
  CONSTRAINT semana_fechada      EXPECT (dt_fim_semana <= dt_referencia) ON VIOLATION FAIL UPDATE,
  CONSTRAINT qtd_nao_negativa    EXPECT (qtd_demandada >= 0)            ON VIOLATION FAIL UPDATE
)
COMMENT 'ML · vendas · Série semanal de demanda (quantidade PEDIDA em vendas confirmadas) por produto e CD, últimas 52 semanas. Semanas terminam na data de referência (semana 0 = dt_referencia-6 a dt_referencia), então todas estão fechadas. Semanas sem venda entram com ZERO (ai_forecast não preenche buracos sozinho), mas a série só começa na 1ª semana com venda (produto lançado no meio do ano não tem zeros antes do lançamento). Só séries com venda nas últimas 26 semanas. Entrada do modelo de previsão (tarefa prever_demanda do Job) e alternativa para o AutoML Forecasting (id_serie).'
TBLPROPERTIES ('camada' = 'ml', 'dominio' = 'vendas')
AS
WITH ref AS (
  SELECT max(dt_referencia) AS dt_referencia FROM desafio_estoque.silver.saldo_estoque
),
vendas AS (
  -- 1º calcula a semana de cada dia, 2º agrega: uma linha por produto × CD × semana
  SELECT id_produto, id_cd, sg_cd, dt_fim_semana, sum(qtd_demandada) AS qtd_demandada
  FROM (
    SELECT
      d.id_produto, d.id_cd, d.sg_cd, d.qtd_demandada,
      date_sub(r.dt_referencia, CAST(7 * floor(datediff(r.dt_referencia, d.dt_demanda) / 7) AS INT)) AS dt_fim_semana
    FROM desafio_estoque.gold.fato_demanda_diaria d
    CROSS JOIN ref r
    WHERE d.dt_demanda > date_sub(r.dt_referencia, 364) AND d.dt_demanda <= r.dt_referencia
  )
  GROUP BY id_produto, id_cd, sg_cd, dt_fim_semana
),
series AS (
  -- uma linha por produto × CD com venda nas últimas 26 semanas; guarda a 1ª semana com venda
  SELECT v.id_produto, v.id_cd, v.sg_cd, min(v.dt_fim_semana) AS dt_primeira_semana_venda
  FROM vendas v
  CROSS JOIN ref r
  GROUP BY v.id_produto, v.id_cd, v.sg_cd, r.dt_referencia
  HAVING max(v.dt_fim_semana) > date_sub(r.dt_referencia, 182)
),
semanas AS (
  SELECT date_sub(r.dt_referencia, 7 * k) AS dt_fim_semana, r.dt_referencia
  FROM ref r
  CROSS JOIN (SELECT explode(sequence(0, 51)) AS k)
)
SELECT
  concat(s.id_produto, '-', s.sg_cd)       AS id_serie,
  s.id_produto,
  s.id_cd,
  s.sg_cd,
  w.dt_fim_semana,
  coalesce(v.qtd_demandada, 0)             AS qtd_demandada,
  s.dt_primeira_semana_venda,
  w.dt_referencia
FROM series s
CROSS JOIN semanas w
LEFT JOIN vendas v
  ON v.id_produto = s.id_produto AND v.id_cd = s.id_cd AND v.dt_fim_semana = w.dt_fim_semana
-- zeros ANTES da 1ª venda não são demanda zero: o produto ainda não era vendido (lançamento). Ver ADR 030.
WHERE w.dt_fim_semana >= s.dt_primeira_semana_venda;
