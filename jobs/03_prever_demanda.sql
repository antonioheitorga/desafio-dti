-- =====================================================================
-- jobs/03_prever_demanda.sql  ·  tarefa SQL do Job (inferência em lote)
-- Roda DEPOIS de checar_qualidade e ANTES de atualizar_dashboard.
-- Lê ml.serie_demanda_semanal (preparada pelo pipeline) e grava a previsão
-- das próximas 4 semanas em ml.previsao_demanda_semanal (tabela Delta).
-- Idempotente: apaga e regrava só a data de referência do lote, então um
-- Repair run não duplica nada. Lotes anteriores ficam (histórico de previsões).
-- ai_forecast: Public Preview (versão 1), exige SQL warehouse Serverless/Pro.
-- =====================================================================

DECLARE OR REPLACE VARIABLE v_ref DATE;
SET VAR v_ref = (SELECT max(dt_referencia) FROM desafio_estoque.ml.serie_demanda_semanal);

CREATE TABLE IF NOT EXISTS desafio_estoque.ml.previsao_demanda_semanal (
  dt_referencia     DATE      COMMENT 'Data de corte do lote usado para prever',
  id_produto        BIGINT    COMMENT 'Produto (variante)',
  id_cd             BIGINT    COMMENT 'Centro de distribuição',
  dt_fim_semana     DATE      COMMENT 'Último dia da semana prevista (semanas de 7 dias contadas a partir de dt_referencia)',
  qtd_prevista      DOUBLE    COMMENT 'Demanda prevista na semana (un), nunca negativa',
  qtd_prevista_min  DOUBLE    COMMENT 'Limite inferior do intervalo de 80%',
  qtd_prevista_max  DOUBLE    COMMENT 'Limite superior do intervalo de 80%',
  qtd_prevista_modelo      DOUBLE COMMENT 'Previsão do ai_forecast na semana, com salvaguardas (teto 1,5 × maior semana)',
  qtd_prevista_media_movel DOUBLE COMMENT 'Média móvel da semana (mesma regra da gold: max(média 28d, média 91d) × 7)',
  ds_modelo         STRING    COMMENT 'Modelo que gerou a previsão',
  dh_execucao       TIMESTAMP COMMENT 'Quando a previsão foi gerada'
)
COMMENT 'ML · vendas · Previsão de demanda semanal por produto e CD para as 4 semanas seguintes a cada lote. Gerada pela tarefa prever_demanda do job_estoque. qtd_prevista = COMBINAÇÃO (média simples) do ai_forecast com salvaguardas e da média móvel: no backtest, WAPE 45,3% e viés +0,9%, contra 51,2%/−6,7% do modelo sozinho e 44,3%/+8,5% da média (ADR 031). Uma "foto" por dt_referencia: permite comparar previsão com o realizado quando os lotes seguintes chegarem.'
TBLPROPERTIES ('camada' = 'ml', 'dominio' = 'vendas');

DELETE FROM desafio_estoque.ml.previsao_demanda_semanal WHERE dt_referencia = v_ref;

INSERT INTO desafio_estoque.ml.previsao_demanda_semanal
WITH serie AS (
  SELECT *, count(*) OVER (PARTITION BY id_serie) AS nr_semanas
  FROM desafio_estoque.ml.serie_demanda_semanal
),
info AS (
  SELECT id_serie, any_value(id_produto) AS id_produto, any_value(id_cd) AS id_cd,
         max(qtd_demandada) AS qtd_max_semana,
         -- média móvel semanal, mesma regra da gold (ADR 014)
         7 * greatest(sum(CASE WHEN dt_fim_semana > date_sub(v_ref, 28) THEN qtd_demandada ELSE 0 END) / 28.0,
                      sum(CASE WHEN dt_fim_semana > date_sub(v_ref, 91) THEN qtd_demandada ELSE 0 END) / 91.0) AS qtd_media_movel_semana
  FROM serie
  GROUP BY id_serie
),
modelo AS (
  SELECT f.id_serie, f.dt_fim_semana,
         -- salvaguarda (ADR 030): nunca negativa, nunca acima de 1,5 × a maior semana da própria série
         least(greatest(f.qtd_demandada_forecast, 0), 1.5 * i.qtd_max_semana) AS qtd_modelo,
         least(greatest(f.qtd_demandada_lower, 0),    1.5 * i.qtd_max_semana) AS qtd_modelo_min,
         least(greatest(f.qtd_demandada_upper, 0),    1.5 * i.qtd_max_semana) AS qtd_modelo_max
  FROM ai_forecast(
    TABLE(SELECT id_serie, dt_fim_semana, qtd_demandada FROM serie WHERE nr_semanas >= 8),  -- série curta: fica com a média móvel
    horizon                   => date_add(v_ref, 29),   -- exclusivo: 4 semanas (v_ref+7 ... v_ref+28)
    time_col                  => 'dt_fim_semana',
    value_col                 => 'qtd_demandada',
    group_col                 => 'id_serie',            -- coluna única "produto-CD" (ADR 029)
    prediction_interval_width => 0.8,
    parameters                => '{"global_floor": 0}'
  ) f
  JOIN info i ON i.id_serie = f.id_serie
)
SELECT
  v_ref,
  CAST(i.id_produto AS BIGINT),
  CAST(i.id_cd AS BIGINT),
  m.dt_fim_semana,
  (m.qtd_modelo     + i.qtd_media_movel_semana) / 2,   -- combinação (ADR 031)
  (m.qtd_modelo_min + i.qtd_media_movel_semana) / 2,
  (m.qtd_modelo_max + i.qtd_media_movel_semana) / 2,
  m.qtd_modelo,
  i.qtd_media_movel_semana,
  'combinado_ai_forecast_v1_media_movel',
  current_timestamp()
FROM modelo m
JOIN info i ON i.id_serie = m.id_serie;

-- checagem: falha a tarefa se a previsão saiu vazia
SELECT CASE WHEN count(*) = 0
            THEN raise_error('prever_demanda: nenhuma previsão gravada para ' || v_ref)
            ELSE count(*) END AS linhas_previstas
FROM desafio_estoque.ml.previsao_demanda_semanal
WHERE dt_referencia = v_ref;
