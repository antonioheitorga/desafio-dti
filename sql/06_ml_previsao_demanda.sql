-- =====================================================================
-- sql/06_ml_previsao_demanda.sql
-- Unidade IV: previsão de demanda e consumo da previsão pelo resto da plataforma.
-- Rodar no SQL Editor, com o SQL warehouse (Serverless), UM PASSO POR VEZ.
-- Pré-requisito: pipeline rodado com os arquivos novos (ml.sql e resumo_mensal_cd).
-- =====================================================================


-- ---------------------------------------------------------------------
-- PASSO 0 · ai_forecast está disponível neste workspace? (série de brinquedo)
-- Esperado: 10 linhas com y_forecast, y_upper, y_lower.
-- Se der erro de função inexistente/preview: parar e usar o PLANO B (AutoML, README_ml.md).
-- ---------------------------------------------------------------------
SELECT * FROM ai_forecast(
  TABLE(SELECT date_add(DATE'2026-01-01', CAST(id AS INT)) AS ds, 10 + id % 7 AS y FROM range(60)),
  horizon  => DATE'2026-03-12',
  time_col => 'ds',
  value_col => 'y'
);


-- ---------------------------------------------------------------------
-- PASSO 1 · Checkpoint da série preparada pelo pipeline
-- Esperado: até 52 semanas por série (menos para produtos lançados no ano); nenhuma semana > dt_referencia;
-- pares (id_serie, dt_fim_semana) únicos.
-- ---------------------------------------------------------------------
SELECT count(DISTINCT id_serie)                 AS nr_series,
       count(*)                                 AS nr_linhas,
       min(dt_fim_semana)                       AS primeira_semana,
       max(dt_fim_semana)                       AS ultima_semana,
       max(dt_referencia)                       AS dt_referencia,
       round(100 * avg((qtd_demandada = 0)::int), 1) AS pc_semanas_zeradas
FROM desafio_estoque.ml.serie_demanda_semanal;

SELECT count(*) AS nr_linhas, n AS nr_semanas_por_serie
FROM (SELECT id_serie, count(*) AS n FROM desafio_estoque.ml.serie_demanda_semanal GROUP BY id_serie)
GROUP BY n;


-- ---------------------------------------------------------------------
-- PASSO 2 · BACKTEST: o modelo é melhor que a regra atual (média móvel)?
-- Fingimos que hoje é dt_referencia - 28: treinamos com o passado, prevemos
-- 4 semanas e comparamos com o que realmente aconteceu.
-- Baseline = a MESMA regra da gold: max(média 28d, média ~90d) × 7 por semana.
-- ---------------------------------------------------------------------
DECLARE OR REPLACE VARIABLE v_ref   DATE;
DECLARE OR REPLACE VARIABLE v_corte DATE;
SET VAR v_ref   = (SELECT max(dt_referencia) FROM desafio_estoque.ml.serie_demanda_semanal);
SET VAR v_corte = date_sub(v_ref, 28);

CREATE OR REPLACE TABLE desafio_estoque.ml.backtest_previsao
COMMENT 'ML · vendas · Backtest: previsão feita como se a data fosse dt_corte (dt_referencia - 28), comparada com a demanda real das 4 semanas seguintes. Uma linha por produto × CD × semana, com a previsão do modelo e a do baseline (média móvel da gold).'
TBLPROPERTIES ('camada' = 'ml', 'dominio' = 'vendas')
AS
WITH treino AS (
  SELECT id_serie, dt_fim_semana, qtd_demandada,
         count(*)           OVER (PARTITION BY id_serie) AS nr_semanas,
         max(qtd_demandada) OVER (PARTITION BY id_serie) AS qtd_max_semana
  FROM desafio_estoque.ml.serie_demanda_semanal
  WHERE dt_fim_semana <= v_corte
),
previsto AS (
  SELECT * FROM ai_forecast(
    TABLE(SELECT id_serie, dt_fim_semana, qtd_demandada FROM treino WHERE nr_semanas >= 8),
    horizon                   => date_add(v_corte, 29),
    time_col                  => 'dt_fim_semana',
    value_col                 => 'qtd_demandada',
    group_col                 => 'id_serie',
    prediction_interval_width => 0.8,
    parameters                => '{"global_floor": 0}'
  )
),
limites AS (
  SELECT id_serie, max(qtd_max_semana) AS qtd_max_semana FROM treino GROUP BY id_serie
),
baseline AS (
  SELECT id_serie,
         7 * greatest(sum(CASE WHEN dt_fim_semana > date_sub(v_corte, 28) THEN qtd_demandada ELSE 0 END) / 28.0,
                      sum(CASE WHEN dt_fim_semana > date_sub(v_corte, 91) THEN qtd_demandada ELSE 0 END) / 91.0)
           AS qtd_baseline_semana
  FROM treino
  GROUP BY id_serie
)
SELECT
  s.id_produto, s.id_cd, s.sg_cd, s.dt_fim_semana,
  v_corte                                   AS dt_corte,
  s.qtd_demandada                           AS qtd_real,
  -- salvaguardas (ADR 030): teto = 1,5 × maior semana do histórico; série com < 8 semanas usa a média móvel
  CASE WHEN p.id_serie IS NULL THEN b.qtd_baseline_semana
       ELSE least(greatest(p.qtd_demandada_forecast, 0), 1.5 * l.qtd_max_semana) END AS qtd_prevista_modelo,
  b.qtd_baseline_semana                     AS qtd_prevista_baseline,
  p.id_serie IS NOT NULL                    AS fl_previsto_pelo_modelo
FROM desafio_estoque.ml.serie_demanda_semanal s
JOIN baseline b      ON b.id_serie = s.id_serie
JOIN limites l       ON l.id_serie = s.id_serie
LEFT JOIN previsto p ON p.id_serie = s.id_serie AND p.dt_fim_semana = s.dt_fim_semana
WHERE s.dt_fim_semana > v_corte;

-- Métricas (WAPE = erro absoluto total / demanda real total; viés > 0 = superestima)
CREATE OR REPLACE TABLE desafio_estoque.ml.metricas_previsao
COMMENT 'ML · vendas · Métricas do backtest por modelo e CD (TODOS = geral). WAPE (%) = soma do erro absoluto / soma da demanda real; MAE = erro absoluto médio por semana e série; viés (%) = (previsto - real) / real. Quanto menor o WAPE, melhor. Linha baseline = regra de média móvel usada na gold.'
TBLPROPERTIES ('camada' = 'ml', 'dominio' = 'vendas')
AS
WITH longo AS (
  SELECT 'ai_forecast_v1_teto' AS ds_modelo, sg_cd, id_produto, id_cd, qtd_real, qtd_prevista_modelo AS qtd_prevista, dt_corte
  FROM desafio_estoque.ml.backtest_previsao
  UNION ALL
  SELECT 'baseline_media_movel', sg_cd, id_produto, id_cd, qtd_real, qtd_prevista_baseline, dt_corte
  FROM desafio_estoque.ml.backtest_previsao
  UNION ALL
  -- previsão de PRODUÇÃO (ADR 031): média simples do modelo e da média móvel
  SELECT 'combinado_producao', sg_cd, id_produto, id_cd, qtd_real, (qtd_prevista_modelo + qtd_prevista_baseline) / 2, dt_corte
  FROM desafio_estoque.ml.backtest_previsao
)
SELECT
  ds_modelo,
  coalesce(sg_cd, 'TODOS')                                                AS sg_cd,
  count(DISTINCT id_produto, id_cd)                                       AS nr_series,
  round(100 * sum(abs(qtd_prevista - qtd_real)) / nullif(sum(qtd_real), 0), 1) AS pc_wape,
  round(avg(abs(qtd_prevista - qtd_real)), 2)                             AS qtd_mae_semana,
  round(100 * (sum(qtd_prevista) - sum(qtd_real)) / nullif(sum(qtd_real), 0), 1) AS pc_vies,
  max(dt_corte)                                                           AS dt_corte,
  current_timestamp()                                                     AS dh_execucao
FROM longo
GROUP BY GROUPING SETS ((ds_modelo, sg_cd), (ds_modelo));

SELECT * FROM desafio_estoque.ml.metricas_previsao ORDER BY sg_cd, ds_modelo;


-- ---------------------------------------------------------------------
-- PASSO 3 · Primeira previsão "de produção"
-- Rode o arquivo jobs/03_prever_demanda.sql inteiro aqui (ou a tarefa no Job).
-- Checkpoint: 4 semanas por série, nenhuma negativa.
-- ---------------------------------------------------------------------
SELECT dt_referencia, count(DISTINCT id_produto, id_cd) AS nr_series, count(*) AS nr_linhas,
       min(dt_fim_semana) AS primeira, max(dt_fim_semana) AS ultima,
       count_if(qtd_prevista < 0) AS negativas, round(sum(qtd_prevista)) AS qtd_total_prevista_4sem
FROM desafio_estoque.ml.previsao_demanda_semanal
GROUP BY dt_referencia;


-- ---------------------------------------------------------------------
-- PASSO 4 · A previsão ALIMENTA a gold: risco_ruptura_com_previsao
-- View (e não MV no pipeline) porque a previsão é gravada pelo Job DEPOIS do pipeline;
-- a view sempre lê a previsão mais recente sem outro refresh (ADR 025).
-- A classe oficial continua sendo a da MV determinística; aqui ela aparece lado a lado
-- com a classe pela previsão, e a mudança entre as duas é explicada em texto.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW desafio_estoque.gold.risco_ruptura_com_previsao
COMMENT 'GOLD · estoque · Risco de ruptura por produto e CD recalculado com a DEMANDA PREVISTA (ml.previsao_demanda_semanal: combinação ai_forecast + média móvel, ADR 031; próximas 2 semanas = horizonte de 14 dias), ao lado da classe pela média móvel. Traz o impacto em R$ (venda em risco, capital para repor, estoque excedente) e o motivo em texto (ds_motivo_previsao). Séries sem previsão usam a média móvel (ds_fonte_demanda_previsto = media_movel).'
AS
WITH ult AS (
  SELECT max(dt_referencia) AS dt_previsao FROM desafio_estoque.ml.previsao_demanda_semanal
),
prev AS (
  SELECT p.id_produto, p.id_cd,
         sum(CASE WHEN p.dt_fim_semana <= date_add(p.dt_referencia, 14) THEN p.qtd_prevista END)     AS qtd_prevista_14d,
         sum(CASE WHEN p.dt_fim_semana <= date_add(p.dt_referencia, 14) THEN p.qtd_prevista_max END) AS qtd_prevista_14d_max,
         sum(p.qtd_prevista)                                                                        AS qtd_prevista_28d,
         max(p.ds_modelo)                                                                           AS ds_modelo
  FROM desafio_estoque.ml.previsao_demanda_semanal p
  JOIN ult u ON p.dt_referencia = u.dt_previsao
  GROUP BY p.id_produto, p.id_cd
),
base AS (
  SELECT
    r.*,
    d.vl_preco_venda_atual,
    coalesce(d.vl_preco_compra_principal, d.vl_custo_atual)                     AS vl_custo_unitario,
    p.qtd_prevista_14d, p.qtd_prevista_14d_max, p.qtd_prevista_28d,
    CASE WHEN p.qtd_prevista_14d IS NOT NULL THEN coalesce(p.ds_modelo, 'previsao_ml') ELSE 'media_movel' END AS ds_fonte_demanda_previsto,
    coalesce(p.qtd_prevista_14d / 14.0, r.qtd_demanda_diaria_base)               AS qtd_demanda_diaria_prevista
  FROM desafio_estoque.gold.risco_ruptura_produto_cd r
  LEFT JOIN prev p ON p.id_produto = r.id_produto AND p.id_cd = r.id_cd
  LEFT JOIN desafio_estoque.gold.dim_produto d ON d.id_produto = r.id_produto
),
calc AS (
  SELECT *,
    qtd_demanda_diaria_prevista * qtd_prazo_entrega_dias + qtd_estoque_seguranca                       AS qtd_ponto_reposicao_previsto,
    qtd_estoque_disponivel + qtd_compra_ate_prazo - qtd_demanda_diaria_prevista * qtd_prazo_entrega_dias AS qtd_estoque_projetado_prazo_previsto,
    qtd_estoque_disponivel + qtd_compra_ate_horizonte - qtd_demanda_diaria_prevista * qtd_horizonte_dias AS qtd_estoque_projetado_horizonte_previsto,
    qtd_estoque_disponivel / nullif(qtd_demanda_diaria_prevista, 0)                                   AS qtd_cobertura_dias_prevista,
    greatest(qtd_demanda_diaria_prevista * qtd_horizonte_dias - qtd_estoque_disponivel - qtd_compra_ate_horizonte, 0) AS qtd_falta_prevista_14d
  FROM base
),
classe AS (
  SELECT *,
    CASE
      WHEN qtd_demanda_diaria_prevista > 0
           AND (qtd_estoque_disponivel <= 0 OR qtd_estoque_projetado_prazo_previsto < 0)              THEN 'alto'
      WHEN qtd_demanda_diaria_prevista > 0
           AND (qtd_posicao_estoque < qtd_ponto_reposicao_previsto
                OR qtd_estoque_projetado_horizonte_previsto < qtd_estoque_seguranca)                  THEN 'medio'
      ELSE 'baixo'
    END AS ds_classe_risco_prevista
  FROM calc
),
final AS (
  SELECT *,
    CASE ds_classe_risco_prevista WHEN 'alto' THEN 1 WHEN 'medio' THEN 2 ELSE 3 END AS nr_ordem_risco_previsto,
    CASE WHEN ds_classe_risco_prevista <> 'baixo' THEN
      greatest(ceil(qtd_ponto_reposicao_previsto + qtd_demanda_diaria_prevista * qtd_horizonte_dias - qtd_posicao_estoque), qtd_lote_minimo)
    END AS qtd_sugerida_compra_prevista
  FROM classe
)
SELECT
  dt_referencia, id_produto, cd_produto, nm_produto, nm_categoria, nm_marca,
  id_cd, sg_cd, nm_cd, id_fornecedor_principal, nm_fornecedor_principal, qtd_prazo_entrega_dias,
  -- classe pela média móvel (oficial da MV) e pela previsão
  ds_classe_risco                             AS ds_classe_risco_media_movel,
  ds_classe_risco_prevista,
  nr_ordem_risco_previsto,
  CASE
    WHEN nr_ordem_risco_previsto < nr_ordem_risco THEN 'piorou com a previsão'
    WHEN nr_ordem_risco_previsto > nr_ordem_risco THEN 'melhorou com a previsão'
    ELSE 'igual'
  END                                         AS ds_mudanca_classe,
  ds_motivo_risco                             AS ds_motivo_risco_media_movel,
  concat(
    'A previsão (modelo + média) indica ', desafio_estoque.gold.fmt_numero_br(qtd_demanda_diaria_prevista * qtd_horizonte_dias, 0),
    ' un nos próximos ', qtd_horizonte_dias, ' dias (', desafio_estoque.gold.fmt_numero_br(qtd_demanda_diaria_prevista, 1), ' un/dia), ',
    CASE
      WHEN qtd_demanda_diaria_base = 0 THEN 'sem venda na média histórica'
      WHEN qtd_demanda_diaria_prevista > 1.1 * qtd_demanda_diaria_base THEN
        concat(desafio_estoque.gold.fmt_numero_br(100 * (qtd_demanda_diaria_prevista / qtd_demanda_diaria_base - 1), 0), '% ACIMA da média histórica')
      WHEN qtd_demanda_diaria_prevista < 0.9 * qtd_demanda_diaria_base THEN
        concat(desafio_estoque.gold.fmt_numero_br(100 * (1 - qtd_demanda_diaria_prevista / qtd_demanda_diaria_base), 0), '% abaixo da média histórica')
      ELSE 'em linha com a média histórica'
    END, '.',
    CASE WHEN qtd_falta_prevista_14d > 0 THEN
      concat(' Mesmo com as compras que chegam no período, faltam ', desafio_estoque.gold.fmt_numero_br(qtd_falta_prevista_14d, 0),
             ' un (cerca de R$ ', desafio_estoque.gold.fmt_numero_br(qtd_falta_prevista_14d * vl_preco_venda_atual, 0), ' em vendas).') END,
    CASE WHEN ds_fonte_demanda_previsto = 'media_movel' THEN ' (Sem série suficiente: usada a média móvel.)' END
  )                                           AS ds_motivo_previsao,
  ds_fonte_demanda_previsto,
  -- demanda
  round(qtd_demanda_diaria_base, 3)           AS qtd_demanda_diaria_media_movel,
  round(qtd_demanda_diaria_prevista, 3)       AS qtd_demanda_diaria_prevista,
  round(qtd_prevista_14d, 1)                  AS qtd_prevista_14d,
  round(qtd_prevista_14d_max, 1)              AS qtd_prevista_14d_max,
  round(qtd_prevista_28d, 1)                  AS qtd_prevista_28d,
  fl_demanda_acelerando,
  -- estoque e compras
  qtd_estoque_disponivel, qtd_compra_aberta, qtd_compra_atrasada, qtd_compra_ate_horizonte,
  dt_proxima_entrega_no_prazo, fl_depende_compra_atrasada, fl_sem_compra_aberta,
  fl_em_ruptura,
  round(qtd_estoque_seguranca, 1)                    AS qtd_estoque_seguranca,
  round(qtd_ponto_reposicao_previsto, 1)             AS qtd_ponto_reposicao_previsto,
  round(qtd_cobertura_dias_prevista, 1)              AS qtd_cobertura_dias_prevista,
  round(qtd_estoque_projetado_horizonte_previsto, 1) AS qtd_estoque_projetado_horizonte_previsto,
  round(qtd_falta_prevista_14d, 1)                   AS qtd_falta_prevista_14d,
  qtd_sugerida_compra_prevista,
  -- impacto financeiro (R$)
  vl_preco_venda_atual, vl_custo_unitario,
  round(qtd_falta_prevista_14d * vl_preco_venda_atual, 2)                                AS vl_venda_em_risco_14d,
  round(coalesce(qtd_sugerida_compra_prevista, 0) * vl_custo_unitario, 2)                AS vl_capital_reposicao,
  round(CASE WHEN qtd_cobertura_dias_prevista > 60
             THEN (qtd_estoque_disponivel - 60 * qtd_demanda_diaria_prevista) * vl_custo_unitario ELSE 0 END, 2) AS vl_estoque_excedente,
  CASE WHEN qtd_cobertura_dias_prevista > 60 OR (qtd_demanda_diaria_prevista = 0 AND qtd_estoque_disponivel > 0)
       THEN greatest(floor(qtd_estoque_disponivel - 60 * qtd_demanda_diaria_prevista), 0) ELSE 0 END AS qtd_estoque_excedente
FROM final;


-- Transferência entre CDs: o mesmo produto falta num CD e sobra em outro
CREATE OR REPLACE VIEW desafio_estoque.gold.oportunidade_transferencia_cd
COMMENT 'GOLD · estoque · Pares (CD em falta, CD com sobra) do MESMO produto, pela demanda prevista. CD em falta = classe prevista alto ou medio. CD com sobra = estoque acima de 60 dias de cobertura prevista (qtd_estoque_excedente). qtd_transferivel = menor entre a sobra e a compra sugerida no CD em falta. Uma linha por par; não somar CDs.'
AS
SELECT
  f.dt_referencia,
  f.id_produto, f.cd_produto, f.nm_produto, f.nm_categoria,
  f.sg_cd                                   AS sg_cd_em_falta,
  f.ds_classe_risco_prevista                AS ds_classe_risco_em_falta,
  s.sg_cd                                   AS sg_cd_com_sobra,
  s.qtd_estoque_excedente                   AS qtd_sobra,
  f.qtd_sugerida_compra_prevista            AS qtd_necessaria,
  least(s.qtd_estoque_excedente, f.qtd_sugerida_compra_prevista) AS qtd_transferivel,
  round(least(s.qtd_estoque_excedente, f.qtd_sugerida_compra_prevista) * f.vl_custo_unitario, 2) AS vl_compra_evitada,
  concat('Transferir ', desafio_estoque.gold.fmt_numero_br(least(s.qtd_estoque_excedente, f.qtd_sugerida_compra_prevista), 0),
         ' un de ', s.sg_cd, ' (sobra de ', desafio_estoque.gold.fmt_numero_br(s.qtd_estoque_excedente, 0), ' un) para ', f.sg_cd,
         ' (risco ', f.ds_classe_risco_prevista, ') evita comprar R$ ',
         desafio_estoque.gold.fmt_numero_br(least(s.qtd_estoque_excedente, f.qtd_sugerida_compra_prevista) * f.vl_custo_unitario, 0), '.') AS ds_recomendacao
FROM desafio_estoque.gold.risco_ruptura_com_previsao f
JOIN desafio_estoque.gold.risco_ruptura_com_previsao s
  ON s.id_produto = f.id_produto AND s.id_cd <> f.id_cd
WHERE f.ds_classe_risco_prevista IN ('alto', 'medio')
  AND f.qtd_sugerida_compra_prevista > 0
  AND s.qtd_estoque_excedente > 0;


-- ---------------------------------------------------------------------
-- PASSO 5 · Governança dos objetos novos (mesmo padrão do 05_privacidade_e_catalogo.sql)
-- ---------------------------------------------------------------------
ALTER VIEW  desafio_estoque.gold.risco_ruptura_com_previsao        SET TAGS ('dominio' = 'estoque', 'origem_ml' = 'ai_forecast');
ALTER VIEW  desafio_estoque.gold.oportunidade_transferencia_cd SET TAGS ('dominio' = 'estoque', 'origem_ml' = 'ai_forecast');
ALTER TABLE desafio_estoque.ml.previsao_demanda_semanal        SET TAGS ('dominio' = 'vendas', 'tipo' = 'previsao_ml');
ALTER TABLE desafio_estoque.ml.metricas_previsao               SET TAGS ('dominio' = 'vendas', 'tipo' = 'metrica_modelo');

-- Consumidores leem a gold (as views leem ml.* com os direitos do DONO da view,
-- então não é preciso dar acesso ao schema ml para quem só consome).
GRANT SELECT ON VIEW desafio_estoque.gold.risco_ruptura_com_previsao        TO `account users`;
GRANT SELECT ON VIEW desafio_estoque.gold.oportunidade_transferencia_cd TO `account users`;


-- ---------------------------------------------------------------------
-- PASSO 6 · Checkpoints da gold prevista
-- ---------------------------------------------------------------------
-- 6a. Mesma quantidade de linhas da gold determinística (esperado: 2.039 e 2.039)
SELECT (SELECT count(*) FROM desafio_estoque.gold.risco_ruptura_produto_cd) AS linhas_media_movel,
       (SELECT count(*) FROM desafio_estoque.gold.risco_ruptura_com_previsao)   AS linhas_previsto;

-- 6b. Matriz de mudança de classe (média móvel × previsão)
SELECT ds_classe_risco_media_movel, ds_classe_risco_prevista, count(*) AS nr_produto_cd
FROM desafio_estoque.gold.risco_ruptura_com_previsao
GROUP BY ALL ORDER BY 1, 2;

-- 6c. Números da história (R$)
SELECT round(sum(vl_venda_em_risco_14d))  AS vl_venda_em_risco_14d,
       round(sum(vl_capital_reposicao))   AS vl_capital_reposicao,
       round(sum(vl_estoque_excedente))   AS vl_estoque_excedente,
       count_if(ds_classe_risco_prevista = 'alto') AS nr_alto_previsto
FROM desafio_estoque.gold.risco_ruptura_com_previsao;

SELECT count(*) AS nr_pares, round(sum(vl_compra_evitada)) AS vl_compra_evitada
FROM desafio_estoque.gold.oportunidade_transferencia_cd;


-- ---------------------------------------------------------------------
-- PASSO 7 · Consulta do SQL ALERT (a previsão alimenta os alertas)
-- Alerta dispara quando nr_novos_alto > 0: produtos que a média ainda não marca
-- como alto, mas a previsão marca.
-- ---------------------------------------------------------------------
SELECT count(*) AS nr_novos_alto,
       concat_ws('; ', slice(collect_list(concat(cd_produto, ' (', sg_cd, ')')), 1, 10)) AS exemplos
FROM desafio_estoque.gold.risco_ruptura_com_previsao
WHERE ds_classe_risco_prevista = 'alto' AND ds_classe_risco_media_movel <> 'alto';


-- ---------------------------------------------------------------------
-- PASSO 8 · Evidência de DELTA LAKE (para a banca)
-- ---------------------------------------------------------------------
DESCRIBE DETAIL desafio_estoque.ml.previsao_demanda_semanal;      -- format = delta
DESCRIBE HISTORY desafio_estoque.ml.previsao_demanda_semanal;     -- versões: CREATE, DELETE, WRITE...
DESCRIBE DETAIL desafio_estoque.silver.movimento_estoque;         -- streaming table também é Delta
-- Time travel: a previsão como estava na versão 1
-- SELECT count(*) FROM desafio_estoque.ml.previsao_demanda_semanal VERSION AS OF 1;
