-- =====================================================================
-- pipelines/transformations/gold.sql
-- Camada GOLD: respostas de negócio. Todas são MATERIALIZED VIEWS, porque cada
-- resultado depende do conjunto inteiro (médias móveis, saldos, rankings), e não
-- só das linhas novas. O Lakeflow recalcula de forma incremental quando consegue.
--
-- Definições acordadas (ver docs/02_definicoes_metricas.md):
--   * Data de referência = data de corte do último lote (silver.saldo_estoque.dt_referencia),
--     NUNCA current_date(): o ERP só sabe o que aconteceu até o corte.
--   * Demanda = quantidade PEDIDA em vendas confirmadas (inclui o que faltou entregar).
--   * Grão do risco = produto × centro de distribuição.
--   * Horizonte de análise = 14 dias. Nível de serviço do estoque de segurança = 95% (z = 1,65).
-- =====================================================================


-- ---------------------------------------------------------------------
-- dim_produto: produto pronto para consumo (nome, categoria, fornecedor principal vigente)
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.dim_produto
COMMENT 'GOLD · cadastros · Um registro por produto (variante). Junta nome, categoria, marca e unidade do modelo com o FORNECEDOR PRINCIPAL vigente (menor nr_prioridade na versão atual do SCD 2) e seu prazo de entrega prometido.'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'cadastros')
AS
WITH fornecedor_vigente AS (
  SELECT
    id_modelo, id_fornecedor, qtd_prazo_entrega_dias, qtd_lote_minimo, vl_preco_compra,
    row_number() OVER (PARTITION BY id_modelo ORDER BY nr_prioridade, id_fornecedor_produto) AS nr_ordem
  FROM desafio_estoque.silver.fornecedor_produto
  WHERE __END_AT IS NULL
)
SELECT
  v.id_produto,
  v.cd_produto,
  m.nm_produto,
  c.nm_categoria,
  c.ds_caminho_categoria,
  m.nm_marca,
  u.nm_unidade,
  m.tp_produto,
  m.fl_controla_estoque,
  (v.fl_ativo AND m.fl_ativo)          AS fl_ativo,
  v.vl_custo_atual,
  m.vl_preco_venda_atual,
  m.qtd_validade_dias,
  f.id_fornecedor                      AS id_fornecedor_principal,
  p.nm_parceiro                        AS nm_fornecedor_principal,
  f.qtd_prazo_entrega_dias,
  f.qtd_lote_minimo,
  f.vl_preco_compra                    AS vl_preco_compra_principal
FROM desafio_estoque.silver.produto_variante v
JOIN desafio_estoque.silver.produto_modelo m        ON m.id_modelo = v.id_modelo
LEFT JOIN desafio_estoque.silver.categoria_produto c ON c.id_categoria = m.id_categoria
LEFT JOIN desafio_estoque.silver.unidade_medida u    ON u.id_unidade = m.id_unidade
LEFT JOIN fornecedor_vigente f                       ON f.id_modelo = v.id_modelo AND f.nr_ordem = 1
LEFT JOIN desafio_estoque.silver.parceiro p          ON p.id_parceiro = f.id_fornecedor;


-- ---------------------------------------------------------------------
-- fato_demanda_diaria: demanda por produto × CD × dia (base do giro e da previsão)
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.fato_demanda_diaria (
  CONSTRAINT demanda_positiva EXPECT (qtd_demandada > 0),
  CONSTRAINT cd_preenchido    EXPECT (id_cd IS NOT NULL)
)
COMMENT 'GOLD · vendas · Demanda diária por produto e CD: soma da quantidade PEDIDA em vendas confirmadas (st_pedido = sale), no dia local (America/Belem) do pedido. Só mercadorias com controle de estoque. Dias sem venda não têm linha (contam como zero nas médias).'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'vendas')
AS
SELECT
  i.id_produto,
  pv.id_cd,
  cd.sg_cd,
  cd.nm_cd,
  pv.dt_pedido                              AS dt_demanda,
  sum(i.qtd_pedida)                         AS qtd_demandada,
  sum(i.qtd_entregue)                       AS qtd_entregue,
  sum(i.qtd_nao_entregue)                   AS qtd_nao_entregue,
  count(DISTINCT pv.id_pedido_venda)        AS nr_pedidos,
  sum(CASE WHEN i.fl_bonificacao THEN i.qtd_pedida ELSE 0 END) AS qtd_bonificada,
  sum(i.vl_subtotal)                        AS vl_vendido
FROM desafio_estoque.silver.item_pedido_venda i
JOIN desafio_estoque.silver.pedido_venda pv     ON pv.id_pedido_venda = i.id_pedido_venda
JOIN desafio_estoque.silver.produto_variante v  ON v.id_produto = i.id_produto
JOIN desafio_estoque.silver.produto_modelo m    ON m.id_modelo = v.id_modelo
JOIN desafio_estoque.silver.centro_distribuicao cd ON cd.id_cd = pv.id_cd
WHERE pv.fl_confirmado
  AND m.fl_controla_estoque
GROUP BY i.id_produto, pv.id_cd, cd.sg_cd, cd.nm_cd, pv.dt_pedido;


-- ---------------------------------------------------------------------
-- compras_abertas: o que ainda vai chegar, quando, e o que já está atrasado
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.compras_abertas (
  CONSTRAINT saldo_positivo  EXPECT (qtd_a_receber > 0),
  CONSTRAINT cd_identificado EXPECT (id_cd IS NOT NULL)
)
COMMENT 'GOLD · compras · Itens de compra EM ABERTO na data de referência: pedido confirmado (purchase/done), st_recebimento pending ou partial, e saldo a receber > 0. Pedidos encerrados como "full" com recebimento a menos NÃO entram (Q5). fl_atrasado = data prevista de entrega já passou.'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'compras')
AS
WITH ref AS (SELECT max(dt_referencia) AS dt_referencia FROM desafio_estoque.silver.saldo_estoque)
SELECT
  i.id_item_compra,
  pc.id_pedido_compra,
  pc.cd_pedido_compra,
  i.id_produto,
  t.id_cd,
  cd.sg_cd,
  pc.id_fornecedor,
  pa.nm_parceiro                                                   AS nm_fornecedor,
  pc.dt_pedido,
  coalesce(i.dt_prevista_entrega, pc.dt_prevista_entrega)          AS dt_prevista_entrega,
  i.qtd_pedida,
  i.qtd_recebida,
  i.qtd_saldo_a_receber                                            AS qtd_a_receber,
  i.qtd_saldo_a_receber * i.vl_unitario                            AS vl_a_receber,
  pc.st_recebimento,
  coalesce(i.dt_prevista_entrega, pc.dt_prevista_entrega) <= r.dt_referencia AS fl_atrasado,
  greatest(datediff(r.dt_referencia, coalesce(i.dt_prevista_entrega, pc.dt_prevista_entrega)), 0) AS qtd_dias_atraso,
  r.dt_referencia
FROM desafio_estoque.silver.item_pedido_compra i
JOIN desafio_estoque.silver.pedido_compra pc        ON pc.id_pedido_compra = i.id_pedido_compra
LEFT JOIN desafio_estoque.silver.tipo_operacao t    ON t.id_tipo_operacao = pc.id_tipo_operacao
LEFT JOIN desafio_estoque.silver.centro_distribuicao cd ON cd.id_cd = t.id_cd
LEFT JOIN desafio_estoque.silver.parceiro pa        ON pa.id_parceiro = pc.id_fornecedor
CROSS JOIN ref r
WHERE pc.fl_confirmado
  AND pc.st_recebimento IN ('pending', 'partial')
  AND i.qtd_saldo_a_receber > 0;


-- ---------------------------------------------------------------------
-- desempenho_fornecedor: quem atrasa e quem entrega parcial
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.desempenho_fornecedor
COMMENT 'GOLD · compras · Histórico de entrega por fornecedor (itens de pedidos confirmados com algum recebimento). Prazo real = dias entre a confirmação do pedido e o primeiro recebimento. Atraso = dias entre a data prevista e o primeiro recebimento. pc_itens_entrega_parcial = itens encerrados recebendo menos que o pedido.'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'compras')
AS
WITH ref AS (SELECT max(dt_referencia) AS dt_referencia FROM desafio_estoque.silver.saldo_estoque),
recebimento AS (
  SELECT m.id_item_compra, min(m.dt_movimento) AS dt_primeiro_recebimento
  FROM desafio_estoque.silver.movimento_estoque m
  JOIN desafio_estoque.silver.local_estoque lo ON lo.id_local = m.id_local_origem AND lo.tp_uso_local = 'supplier'
  WHERE m.st_movimento = 'done' AND m.id_item_compra IS NOT NULL
  GROUP BY m.id_item_compra
),
itens AS (
  SELECT
    pc.id_fornecedor,
    i.id_item_compra,
    to_date(pc.dh_confirmacao)                                   AS dt_confirmacao,
    coalesce(i.dt_prevista_entrega, pc.dt_prevista_entrega)      AS dt_prevista,
    r.dt_primeiro_recebimento,
    pc.st_recebimento,
    i.qtd_pedida, i.qtd_recebida
  FROM desafio_estoque.silver.item_pedido_compra i
  JOIN desafio_estoque.silver.pedido_compra pc ON pc.id_pedido_compra = i.id_pedido_compra
  LEFT JOIN recebimento r ON r.id_item_compra = i.id_item_compra
  WHERE pc.fl_confirmado
),
abertos AS (
  SELECT id_fornecedor, count(*) AS nr_itens_abertos, sum(fl_atrasado::int) AS nr_itens_atrasados_hoje,
         max(qtd_dias_atraso) AS qtd_max_dias_atraso_hoje
  FROM desafio_estoque.gold.compras_abertas GROUP BY id_fornecedor
)
SELECT
  i.id_fornecedor,
  pa.nm_parceiro                                                                      AS nm_fornecedor,
  count(*)                                                                            AS nr_itens_comprados,
  count(i.dt_primeiro_recebimento)                                                    AS nr_itens_recebidos,
  round(avg(datediff(i.dt_primeiro_recebimento, i.dt_confirmacao)), 1)               AS qtd_prazo_real_medio_dias,
  round(avg(greatest(datediff(i.dt_primeiro_recebimento, i.dt_prevista), 0)), 1)     AS qtd_atraso_medio_dias,
  round(100 * avg(CASE WHEN i.dt_primeiro_recebimento IS NOT NULL
                       THEN (i.dt_primeiro_recebimento <= i.dt_prevista)::int END), 1) AS pc_itens_no_prazo,
  round(100 * avg(CASE WHEN i.st_recebimento = 'full'
                       THEN (i.qtd_recebida < i.qtd_pedida)::int END), 1)             AS pc_itens_entrega_parcial,
  coalesce(a.nr_itens_abertos, 0)                                                     AS nr_itens_abertos,
  coalesce(a.nr_itens_atrasados_hoje, 0)                                              AS nr_itens_atrasados_hoje,
  coalesce(a.qtd_max_dias_atraso_hoje, 0)                                             AS qtd_max_dias_atraso_hoje,
  max(r.dt_referencia)                                                                AS dt_referencia
FROM itens i
LEFT JOIN desafio_estoque.silver.parceiro pa ON pa.id_parceiro = i.id_fornecedor
LEFT JOIN abertos a ON a.id_fornecedor = i.id_fornecedor
CROSS JOIN ref r
GROUP BY i.id_fornecedor, pa.nm_parceiro, a.nr_itens_abertos, a.nr_itens_atrasados_hoje, a.qtd_max_dias_atraso_hoje;


-- ---------------------------------------------------------------------
-- contas_pagar_fornecedor: quanto devemos e quanto está vencido (financeiro leve)
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.contas_pagar_fornecedor
COMMENT 'GOLD · financeiro · Parcelas de fornecedor em aberto na data de referência (lançamentos confirmados). vl_vencido = parcelas com vencimento anterior à data de referência.'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'financeiro')
AS
WITH ref AS (SELECT max(dt_referencia) AS dt_referencia FROM desafio_estoque.silver.saldo_estoque)
SELECT
  p.id_fornecedor,
  pa.nm_parceiro                                                                 AS nm_fornecedor,
  count(*)                                                                       AS nr_parcelas_abertas,
  round(sum(p.vl_em_aberto), 2)                                                  AS vl_em_aberto,
  round(sum(CASE WHEN p.dt_vencimento < r.dt_referencia THEN p.vl_em_aberto ELSE 0 END), 2) AS vl_vencido,
  count_if(p.dt_vencimento < r.dt_referencia)                                    AS nr_parcelas_vencidas,
  min(p.dt_vencimento)                                                           AS dt_vencimento_mais_antigo,
  r.dt_referencia
FROM desafio_estoque.silver.parcela_pagar p
LEFT JOIN desafio_estoque.silver.parceiro pa ON pa.id_parceiro = p.id_fornecedor
CROSS JOIN ref r
WHERE p.fl_parcela AND p.vl_em_aberto > 0 AND p.st_lancamento = 'posted'
GROUP BY p.id_fornecedor, pa.nm_parceiro, r.dt_referencia;


-- ---------------------------------------------------------------------
-- risco_ruptura_produto_cd: A PERGUNTA CENTRAL DO PROJETO
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.risco_ruptura_produto_cd (
  CONSTRAINT classe_valida        EXPECT (ds_classe_risco IN ('alto', 'medio', 'baixo')),
  CONSTRAINT risco_tem_motivo     EXPECT (ds_classe_risco = 'baixo' OR ds_motivo_risco IS NOT NULL),
  CONSTRAINT fornecedor_definido  EXPECT (id_fornecedor_principal IS NOT NULL)
)
COMMENT 'GOLD · estoque · Risco de ruptura por produto e CD na data de referência. Classe ALTO = já sem estoque ou vai faltar antes que uma compra feita hoje consiga chegar; MÉDIO = posição de estoque abaixo do ponto de reposição ou estoque projetado no horizonte abaixo do estoque de segurança; BAIXO = demais. ds_motivo_risco explica a classe em texto; as colunas fl_* trazem cada motivo isolado. Regras determinísticas; a demanda prevista pelo modelo substituirá a média na Unidade IV.'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'estoque')
AS
WITH ref AS (
  SELECT max(dt_referencia) AS dt_referencia, 14 AS qtd_horizonte_dias, 1.65 AS vl_z_nivel_servico
  FROM desafio_estoque.silver.saldo_estoque
),
estoque AS (
  SELECT s.id_produto, l.id_cd,
         sum(s.qtd_estoque_fisico) AS qtd_estoque_fisico,
         sum(s.qtd_reservada) AS qtd_reservada,
         sum(s.qtd_estoque_disponivel) AS qtd_estoque_disponivel
  FROM desafio_estoque.silver.saldo_estoque s
  JOIN desafio_estoque.silver.local_estoque l ON l.id_local = s.id_local AND l.tp_uso_local = 'internal'
  GROUP BY s.id_produto, l.id_cd
),
demanda AS (
  SELECT d.id_produto, d.id_cd,
         sum(CASE WHEN d.dt_demanda > date_sub(r.dt_referencia, 28) THEN d.qtd_demandada ELSE 0 END) / 28.0 AS qtd_demanda_media_28d,
         sum(d.qtd_demandada) / 90.0                              AS qtd_demanda_media_90d,
         sum(d.qtd_demandada * d.qtd_demandada) / 90.0            AS qtd_momento2_90d,
         sum(d.qtd_entregue)                                      AS qtd_entregue_90d,
         sum(d.qtd_nao_entregue)                                  AS qtd_nao_entregue_90d
  FROM desafio_estoque.gold.fato_demanda_diaria d
  CROSS JOIN ref r
  WHERE d.dt_demanda > date_sub(r.dt_referencia, 90) AND d.dt_demanda <= r.dt_referencia
  GROUP BY d.id_produto, d.id_cd
),
compras AS (
  SELECT c.id_produto, c.id_cd,
         sum(c.qtd_a_receber)                                                                AS qtd_compra_aberta,
         sum(CASE WHEN c.fl_atrasado THEN c.qtd_a_receber ELSE 0 END)                         AS qtd_compra_atrasada,
         sum(CASE WHEN c.dt_prevista_entrega <= date_add(r.dt_referencia, r.qtd_horizonte_dias)
                  THEN c.qtd_a_receber ELSE 0 END)                                           AS qtd_compra_ate_horizonte,
         sum(CASE WHEN c.dt_prevista_entrega <= date_add(r.dt_referencia, coalesce(p.qtd_prazo_entrega_dias, 0))
                  THEN c.qtd_a_receber ELSE 0 END)                                           AS qtd_compra_ate_prazo,
         min(c.dt_prevista_entrega)                                                          AS dt_proxima_entrega,
         min(CASE WHEN NOT c.fl_atrasado THEN c.dt_prevista_entrega END)                     AS dt_proxima_entrega_no_prazo,
         max(c.qtd_dias_atraso)                                                              AS qtd_max_dias_atraso_compra
  FROM desafio_estoque.gold.compras_abertas c
  CROSS JOIN ref r
  LEFT JOIN desafio_estoque.gold.dim_produto p ON p.id_produto = c.id_produto
  GROUP BY c.id_produto, c.id_cd
),
chaves AS (
  SELECT id_produto, id_cd FROM estoque
  UNION SELECT id_produto, id_cd FROM demanda
  UNION SELECT id_produto, id_cd FROM compras
),
base AS (
  SELECT
    k.id_produto, k.id_cd, cd.sg_cd, cd.nm_cd,
    p.cd_produto, p.nm_produto, p.nm_categoria, p.ds_caminho_categoria, p.nm_marca,
    p.id_fornecedor_principal, p.nm_fornecedor_principal,
    coalesce(p.qtd_prazo_entrega_dias, 0)                         AS qtd_prazo_entrega_dias,
    coalesce(p.qtd_lote_minimo, 0)                                AS qtd_lote_minimo,
    coalesce(e.qtd_estoque_fisico, 0)                             AS qtd_estoque_fisico,
    coalesce(e.qtd_reservada, 0)                                  AS qtd_reservada,
    coalesce(e.qtd_estoque_disponivel, 0)                         AS qtd_estoque_disponivel,
    coalesce(d.qtd_demanda_media_28d, 0)                          AS qtd_demanda_media_28d,
    coalesce(d.qtd_demanda_media_90d, 0)                          AS qtd_demanda_media_90d,
    sqrt(greatest(coalesce(d.qtd_momento2_90d, 0) - pow(coalesce(d.qtd_demanda_media_90d, 0), 2), 0)) AS qtd_desvio_demanda_90d,
    coalesce(d.qtd_entregue_90d, 0)                               AS qtd_entregue_90d,
    coalesce(d.qtd_nao_entregue_90d, 0)                           AS qtd_nao_entregue_90d,
    coalesce(c.qtd_compra_aberta, 0)                              AS qtd_compra_aberta,
    coalesce(c.qtd_compra_atrasada, 0)                            AS qtd_compra_atrasada,
    coalesce(c.qtd_compra_ate_horizonte, 0)                       AS qtd_compra_ate_horizonte,
    coalesce(c.qtd_compra_ate_prazo, 0)                           AS qtd_compra_ate_prazo,
    c.dt_proxima_entrega,
    c.dt_proxima_entrega_no_prazo,
    coalesce(c.qtd_max_dias_atraso_compra, 0)                     AS qtd_max_dias_atraso_compra,
    r.dt_referencia, r.qtd_horizonte_dias, r.vl_z_nivel_servico
  FROM chaves k
  CROSS JOIN ref r
  JOIN desafio_estoque.gold.dim_produto p              ON p.id_produto = k.id_produto AND p.fl_controla_estoque
  JOIN desafio_estoque.silver.centro_distribuicao cd   ON cd.id_cd = k.id_cd
  LEFT JOIN estoque e  ON e.id_produto = k.id_produto AND e.id_cd = k.id_cd
  LEFT JOIN demanda d  ON d.id_produto = k.id_produto AND d.id_cd = k.id_cd
  LEFT JOIN compras c  ON c.id_produto = k.id_produto AND c.id_cd = k.id_cd
),
metricas AS (
  SELECT *,
    -- demanda base: a maior entre 28 e 90 dias (conservador: perder uma ruptura custa mais que um alarme a mais)
    greatest(qtd_demanda_media_28d, qtd_demanda_media_90d)                         AS qtd_demanda_diaria_base,
    vl_z_nivel_servico * qtd_desvio_demanda_90d * sqrt(qtd_prazo_entrega_dias)     AS qtd_estoque_seguranca
  FROM base
),
calculo AS (
  SELECT *,
    qtd_demanda_diaria_base * qtd_prazo_entrega_dias + qtd_estoque_seguranca              AS qtd_ponto_reposicao,
    qtd_estoque_disponivel + qtd_compra_aberta                                            AS qtd_posicao_estoque,
    qtd_estoque_disponivel / nullif(qtd_demanda_diaria_base, 0)                           AS qtd_cobertura_dias,
    qtd_estoque_disponivel + qtd_compra_ate_prazo
      - qtd_demanda_diaria_base * qtd_prazo_entrega_dias                                  AS qtd_estoque_projetado_prazo,
    qtd_estoque_disponivel + qtd_compra_ate_horizonte
      - qtd_demanda_diaria_base * qtd_horizonte_dias                                      AS qtd_estoque_projetado_horizonte,
    (qtd_entregue_90d * 365.0 / 90) / nullif(qtd_estoque_fisico, 0)                       AS qtd_giro_anualizado
  FROM metricas
),
flags AS (
  SELECT *,
    qtd_demanda_diaria_base > 0 AND qtd_estoque_disponivel <= 0                                   AS fl_em_ruptura,
    qtd_demanda_diaria_base > 0 AND qtd_estoque_projetado_prazo < 0                               AS fl_falta_antes_reposicao,
    qtd_demanda_diaria_base > 0 AND qtd_posicao_estoque < qtd_ponto_reposicao                     AS fl_abaixo_ponto_reposicao,
    qtd_demanda_diaria_base > 0 AND qtd_estoque_projetado_horizonte < qtd_estoque_seguranca       AS fl_projetado_abaixo_seguranca,
    qtd_compra_atrasada > 0                                                                       AS fl_depende_compra_atrasada,
    qtd_compra_aberta = 0                                                                         AS fl_sem_compra_aberta,
    qtd_demanda_media_90d > 0 AND qtd_demanda_media_28d > 1.2 * qtd_demanda_media_90d             AS fl_demanda_acelerando,
    qtd_nao_entregue_90d > 0                                                                      AS fl_teve_falta_recente
  FROM calculo
),
classe AS (
  SELECT *,
    CASE
      WHEN fl_em_ruptura OR fl_falta_antes_reposicao                  THEN 'alto'
      WHEN fl_abaixo_ponto_reposicao OR fl_projetado_abaixo_seguranca THEN 'medio'
      ELSE 'baixo'
    END AS ds_classe_risco
  FROM flags
)
SELECT
  dt_referencia,
  id_produto, cd_produto, nm_produto, nm_categoria, ds_caminho_categoria, nm_marca,
  id_cd, sg_cd, nm_cd,
  id_fornecedor_principal, nm_fornecedor_principal, qtd_prazo_entrega_dias, qtd_lote_minimo,
  ds_classe_risco,
  CASE ds_classe_risco WHEN 'alto' THEN 1 WHEN 'medio' THEN 2 ELSE 3 END              AS nr_ordem_risco,
  nullif(concat_ws(' ',
    CASE WHEN fl_em_ruptura THEN
      concat('Sem estoque disponível no CD ', sg_cd, ', que vende em média ', desafio_estoque.gold.fmt_numero_br(qtd_demanda_diaria_base, 1), ' un/dia.') END,
    CASE WHEN fl_falta_antes_reposicao AND NOT fl_em_ruptura THEN
      concat('O estoque disponível cobre ', desafio_estoque.gold.fmt_numero_br(qtd_cobertura_dias, 1), ' dias, menos que o prazo de entrega de ',
             qtd_prazo_entrega_dias, ' dias do fornecedor ', coalesce(nm_fornecedor_principal, '(sem fornecedor)'),
             ', mesmo contando as compras que chegam nesse prazo.') END,
    CASE WHEN fl_abaixo_ponto_reposicao AND NOT fl_falta_antes_reposicao AND NOT fl_em_ruptura THEN
      concat('Estoque disponível + compras em aberto (', desafio_estoque.gold.fmt_numero_br(qtd_posicao_estoque, 0),
             ' un) abaixo do ponto de reposição (', desafio_estoque.gold.fmt_numero_br(qtd_ponto_reposicao, 0), ' un).') END,
    CASE WHEN fl_projetado_abaixo_seguranca AND ds_classe_risco = 'medio' AND NOT fl_abaixo_ponto_reposicao THEN
      concat('Em ', qtd_horizonte_dias, ' dias o estoque projetado (', desafio_estoque.gold.fmt_numero_br(qtd_estoque_projetado_horizonte, 0),
             ' un) fica abaixo do estoque de segurança (', desafio_estoque.gold.fmt_numero_br(qtd_estoque_seguranca, 0), ' un).') END,
    CASE WHEN fl_depende_compra_atrasada AND ds_classe_risco <> 'baixo' THEN
      concat('Há ', desafio_estoque.gold.fmt_numero_br(qtd_compra_atrasada, 0), ' un em compra atrasada (até ', qtd_max_dias_atraso_compra, ' dias de atraso).') END,
    CASE WHEN qtd_compra_aberta > qtd_compra_atrasada AND ds_classe_risco <> 'baixo' THEN
      concat('Há ', desafio_estoque.gold.fmt_numero_br(qtd_compra_aberta - qtd_compra_atrasada, 0),
             ' un em compras no prazo; próxima entrega prevista para ', date_format(dt_proxima_entrega_no_prazo, 'dd/MM/yyyy'), '.') END,
    CASE WHEN fl_sem_compra_aberta AND ds_classe_risco <> 'baixo' THEN 'Nenhuma compra em aberto para este produto neste CD.' END,
    CASE WHEN fl_demanda_acelerando AND ds_classe_risco <> 'baixo' THEN
      concat('A demanda dos últimos 28 dias está ', desafio_estoque.gold.fmt_numero_br(100 * (qtd_demanda_media_28d / qtd_demanda_media_90d - 1), 0),
             '% acima da média de 90 dias.') END
  ), '')                                                                               AS ds_motivo_risco,
  -- quantidade sugerida: repor até ponto de reposição + demanda do horizonte, respeitando o lote mínimo
  CASE WHEN ds_classe_risco <> 'baixo' THEN
    greatest(ceil(qtd_ponto_reposicao + qtd_demanda_diaria_base * qtd_horizonte_dias - qtd_posicao_estoque), qtd_lote_minimo)
  END                                                                                  AS qtd_sugerida_compra,
  -- estoque
  qtd_estoque_fisico, qtd_reservada, qtd_estoque_disponivel,
  -- demanda
  round(qtd_demanda_media_28d, 3) AS qtd_demanda_media_28d,
  round(qtd_demanda_media_90d, 3) AS qtd_demanda_media_90d,
  round(qtd_demanda_diaria_base, 3) AS qtd_demanda_diaria_base,
  'media_movel' AS ds_fonte_demanda,
  round(qtd_desvio_demanda_90d, 3) AS qtd_desvio_demanda_90d,
  qtd_entregue_90d, qtd_nao_entregue_90d,
  -- compras
  qtd_compra_aberta, qtd_compra_atrasada, qtd_compra_ate_prazo, qtd_compra_ate_horizonte, dt_proxima_entrega, dt_proxima_entrega_no_prazo,
  -- métricas de decisão
  round(qtd_cobertura_dias, 1)              AS qtd_cobertura_dias,
  round(qtd_estoque_seguranca, 1)           AS qtd_estoque_seguranca,
  round(qtd_ponto_reposicao, 1)             AS qtd_ponto_reposicao,
  qtd_posicao_estoque,
  round(qtd_estoque_projetado_prazo, 1)     AS qtd_estoque_projetado_prazo,
  round(qtd_estoque_projetado_horizonte, 1) AS qtd_estoque_projetado_horizonte,
  round(qtd_giro_anualizado, 2)             AS qtd_giro_anualizado,
  qtd_horizonte_dias,
  -- motivos isolados
  fl_em_ruptura, fl_falta_antes_reposicao, fl_abaixo_ponto_reposicao, fl_projetado_abaixo_seguranca,
  fl_depende_compra_atrasada, fl_sem_compra_aberta, fl_demanda_acelerando, fl_teve_falta_recente
FROM classe;


-- ---------------------------------------------------------------------
-- resumo_mensal_cd: o "capítulo 1" da história (quanto a falta de estoque já custou)
-- ---------------------------------------------------------------------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.gold.resumo_mensal_cd (
  CONSTRAINT nivel_servico_valido EXPECT (pc_nivel_servico BETWEEN 0 AND 100)
)
COMMENT 'GOLD · vendas · Uma linha por mês e CD. vl_pedido = valor pedido em vendas confirmadas. Venda não atendida = quantidade pedida e não entregue × preço praticado na própria venda, só para pedidos com mais de 7 dias na data de referência (os recentes ainda podem ser entregues). pc_nivel_servico = % da quantidade pedida (pedidos maduros) que foi entregue.'
TBLPROPERTIES ('camada' = 'gold', 'dominio' = 'vendas')
AS
WITH ref AS (SELECT max(dt_referencia) AS dt_referencia FROM desafio_estoque.silver.saldo_estoque),
base AS (
  SELECT d.*,
         d.dt_demanda <= date_sub(r.dt_referencia, 7) AS fl_pedido_maduro,
         r.dt_referencia
  FROM desafio_estoque.gold.fato_demanda_diaria d
  CROSS JOIN ref r
  WHERE d.dt_demanda <= r.dt_referencia
)
SELECT
  CAST(date_trunc('MONTH', dt_demanda) AS DATE)                                          AS dt_mes,
  id_cd, sg_cd, nm_cd,
  count(DISTINCT id_produto)                                                             AS nr_produtos_vendidos,
  sum(nr_pedidos)                                                                        AS nr_pedidos,
  sum(qtd_demandada)                                                                     AS qtd_demandada,
  sum(qtd_entregue)                                                                      AS qtd_entregue,
  round(sum(vl_vendido), 2)                                                              AS vl_pedido,
  sum(CASE WHEN fl_pedido_maduro THEN qtd_nao_entregue ELSE 0 END)                       AS qtd_nao_atendida,
  round(sum(CASE WHEN fl_pedido_maduro
                 THEN qtd_nao_entregue * vl_vendido / nullif(qtd_demandada, 0) ELSE 0 END), 2) AS vl_venda_nao_atendida,
  round(100 * (1 - sum(CASE WHEN fl_pedido_maduro THEN qtd_nao_entregue ELSE 0 END)
                 / nullif(sum(CASE WHEN fl_pedido_maduro THEN qtd_demandada ELSE 0 END), 0)), 1) AS pc_nivel_servico,
  max(dt_referencia)                                                                     AS dt_referencia
FROM base
GROUP BY ALL;
