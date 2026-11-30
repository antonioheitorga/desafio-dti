-- =====================================================================
-- jobs/02_checar_qualidade.sql  ·  tarefa SQL do Job (roda depois do pipeline)
-- O pipeline TRANSFORMA e aplica as expectations; o Job DECIDE se o lote passa.
-- Lê o event log da última atualização do pipeline e calcula, por flow,
-- o % de linhas descartadas (DROP). Se algum passar de :limite_descarte (parâmetro
-- do Job, em %), a tarefa falha com raise_error -> Job falha -> notificação.
-- =====================================================================
WITH ev AS (
  SELECT * FROM desafio_estoque.bronze.`event_log_2962f026_e09d_4ff1_bf16_843a6e1f322a`
),
ultima AS (
  SELECT origin.update_id FROM ev WHERE event_type = 'create_update' ORDER BY timestamp DESC LIMIT 1
),
progresso AS (
  SELECT
    origin.flow_name                                                         AS flow,
    coalesce(details:flow_progress:data_quality:dropped_records::bigint, 0) AS descartadas,
    from_json(details:flow_progress:data_quality:expectations,
              'array<struct<name string, passed_records bigint, failed_records bigint>>') AS exps
  FROM ev
  WHERE event_type = 'flow_progress'
    AND origin.update_id = (SELECT update_id FROM ultima)
    AND details:flow_progress:data_quality IS NOT NULL
),
por_flow AS (
  SELECT
    flow,
    sum(descartadas)                                                         AS descartadas,
    -- total avaliado = aprovadas + reprovadas da 1ª expectation (todas avaliam as mesmas linhas)
    sum(exps[0].passed_records + exps[0].failed_records)                     AS avaliadas
  FROM progresso
  GROUP BY flow
),
resultado AS (
  SELECT flow, descartadas, avaliadas,
         round(100.0 * descartadas / nullif(avaliadas, 0), 2) AS pc_descarte
  FROM por_flow
)
SELECT
  flow, descartadas, avaliadas, pc_descarte,
  CAST(:limite_descarte AS DOUBLE) AS limite,
  CASE
    WHEN pc_descarte > CAST(:limite_descarte AS DOUBLE)
      THEN raise_error(concat('Lote reprovado: ', flow, ' descartou ', pc_descarte,
                              '% das linhas (limite ', :limite_descarte, '%).'))
    ELSE 'APROVADO'
  END AS situacao
FROM resultado
ORDER BY pc_descarte DESC;
