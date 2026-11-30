-- =====================================================================
-- pipelines/transformations/silver.sql
-- Camada SILVER: dado tipado, com nomes de negócio em português, fuso de Belém,
-- deduplicado e com regras de qualidade declaradas (expectations).
--
-- Padrão usado em quase todas as tabelas (recurso nativo: AUTO CDC):
--   1) TEMPORARY VIEW v_*  -> lê a bronze em streaming e renomeia/tipa/corrige
--   2) STREAMING TABLE     -> destino, com as expectations e o COMMENT
--   3) FLOW AUTO CDC       -> upsert por chave (KEYS), na ordem do lote (SEQUENCE BY)
--
-- Por que AUTO CDC também nas tabelas de movimento: cada lote do ERP é uma FOTO dos
-- registros, e o mesmo id pode voltar no lote seguinte com outro estado
-- (ex.: movimento 'assigned' que vira 'done'; compra 'pending' que vira 'full').
-- Upsert por id resolve isso e, de quebra, elimina os ids duplicados do stock_move (Q1).
--
-- Exceção: saldo_estoque é MATERIALIZED VIEW (foto do último lote; um quant que some
-- no lote seguinte significa estoque zero e precisa sumir também).
--
-- Convenção de nomes: id_ (chave), cd_ (código), nm_ (nome), ds_ (descrição), tp_ (tipo),
-- st_ (estado), fl_ (flag), qtd_ (quantidade), vl_ (valor R$), pc_ (percentual),
-- dt_ (data local), dh_ (data e hora LOCAL America/Belem), *_utc (como veio do ERP).
-- Expectations: sem cláusula = WARN (só monitora, padrão); ON VIOLATION DROP ROW = linha inválida sai;
--               ON VIOLATION FAIL UPDATE = invalida a execução inteira.
-- =====================================================================


-- #####################################################################
-- CADASTROS (AUTO CDC, SCD tipo 1, exceto fornecedor_produto = SCD tipo 2)
-- #####################################################################

-- ---------- produto_variante (product_product) ----------
CREATE OR REPLACE TEMPORARY VIEW v_produto_variante AS
SELECT
  id                                                              AS id_produto,
  product_tmpl_id                                                 AS id_modelo,
  default_code                                                    AS cd_produto,
  barcode                                                         AS cd_barras_ean,
  from_json(standard_price, 'map<string,double>')['1']            AS vl_custo_atual,
  active                                                          AS fl_ativo,
  convert_timezone('UTC', 'America/Belem', create_date)           AS dh_criacao,
  write_date                                                      AS dh_alteracao_utc,
  carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.product_product);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.produto_variante (
  -- FAIL: sem id_produto não há como ligar vendas, compras e estoque. Invalida tudo.
  CONSTRAINT id_produto_preenchido EXPECT (id_produto IS NOT NULL) ON VIOLATION FAIL UPDATE,
  CONSTRAINT modelo_preenchido     EXPECT (id_modelo IS NOT NULL)  ON VIOLATION FAIL UPDATE
)
COMMENT 'SILVER · cadastros · Variante vendável do produto. id_produto é a chave usada em TODAS as transações (vendas, compras, estoque). Nome e categoria ficam em produto_modelo (junção por id_modelo; NUNCA juntar id_produto com id_modelo).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_produto_variante AS AUTO CDC INTO desafio_estoque.silver.produto_variante
FROM stream(v_produto_variante)
KEYS (id_produto)
SEQUENCE BY struct(carga, dh_alteracao_utc)
STORED AS SCD TYPE 1;

-- ---------- produto_modelo (product_template) ----------
CREATE OR REPLACE TEMPORARY VIEW v_produto_modelo AS
SELECT
  id                                                    AS id_modelo,
  get_json_object(name, '$.pt_BR')                     AS nm_produto,
  categ_id                                              AS id_categoria,
  type                                                  AS tp_produto,
  is_storable                                           AS fl_controla_estoque,
  list_price                                            AS vl_preco_venda_atual,
  uom_id                                                AS id_unidade,
  sale_ok                                               AS fl_vendavel,
  purchase_ok                                           AS fl_compravel,
  x_studio_marca                                        AS nm_marca,
  x_studio_validade_dias                                AS qtd_validade_dias,
  active                                                AS fl_ativo,
  write_date                                            AS dh_alteracao_utc,
  carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.product_template);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.produto_modelo (
  CONSTRAINT nome_preenchido EXPECT (nm_produto IS NOT NULL),
  CONSTRAINT tipo_valido     EXPECT (tp_produto IN ('consu', 'service', 'combo'))
)
COMMENT 'SILVER · cadastros · Modelo do produto: nome (pt_BR extraído do JSON), categoria, tipo (consu = mercadoria, service = serviço sem estoque), unidade e marca.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_produto_modelo AS AUTO CDC INTO desafio_estoque.silver.produto_modelo
FROM stream(v_produto_modelo)
KEYS (id_modelo)
SEQUENCE BY struct(carga, dh_alteracao_utc)
STORED AS SCD TYPE 1;

-- ---------- categoria_produto (product_category) ----------
CREATE OR REPLACE TEMPORARY VIEW v_categoria_produto AS
SELECT
  id                  AS id_categoria,
  name                AS nm_categoria,
  complete_name       AS ds_caminho_categoria,
  parent_id           AS id_categoria_pai,
  parent_path         AS ds_caminho_ids,
  carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.product_category);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.categoria_produto
COMMENT 'SILVER · cadastros · Hierarquia de categorias. ds_caminho_categoria traz o caminho completo (ex.: Todos / Alimentos / Polpas de Frutas).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros');

CREATE FLOW cdc_categoria_produto AS AUTO CDC INTO desafio_estoque.silver.categoria_produto
FROM stream(v_categoria_produto)
KEYS (id_categoria)
SEQUENCE BY carga
STORED AS SCD TYPE 1;

-- ---------- fornecedor_produto (product_supplierinfo) — SCD TIPO 2 ----------
CREATE OR REPLACE TEMPORARY VIEW v_fornecedor_produto AS
SELECT
  id                  AS id_fornecedor_produto,
  partner_id          AS id_fornecedor,
  product_tmpl_id     AS id_modelo,
  product_id          AS id_produto,
  product_code        AS cd_produto_fornecedor,
  price               AS vl_preco_compra,
  min_qty             AS qtd_lote_minimo,
  delay               AS qtd_prazo_entrega_dias,
  sequence            AS nr_prioridade,
  date_start          AS dt_inicio_vigencia_erp,
  date_end            AS dt_fim_vigencia_erp,
  write_date          AS dh_alteracao_utc,
  carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.product_supplierinfo);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.fornecedor_produto (
  CONSTRAINT prazo_entrega_positivo EXPECT (qtd_prazo_entrega_dias > 0),
  CONSTRAINT preco_compra_positivo  EXPECT (vl_preco_compra > 0)
)
COMMENT 'SILVER · cadastros · Fornecedores de cada produto com preço, lote mínimo e PRAZO DE ENTREGA (lead time, dias). SCD tipo 2: cada mudança de preço, prazo, lote ou prioridade gera nova versão; versão vigente tem __END_AT nulo. nr_prioridade = 1 é o fornecedor principal.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'compras', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_fornecedor_produto AS AUTO CDC INTO desafio_estoque.silver.fornecedor_produto
FROM stream(v_fornecedor_produto)
KEYS (id_fornecedor_produto)
SEQUENCE BY struct(carga, dh_alteracao_utc)
COLUMNS * EXCEPT (_arquivo_origem)
STORED AS SCD TYPE 2
TRACK HISTORY ON id_fornecedor, vl_preco_compra, qtd_lote_minimo, qtd_prazo_entrega_dias, nr_prioridade;

-- ---------- parceiro (res_partner) — ANONIMIZADO (LGPD, item 8.4) ----------
-- Regra exigida pela dti ("mascare ou anonimize na camada intermediária"):
--   * empresa (is_company): nome e CNPJ mantidos (não são dado pessoal; a gold usa o nome do fornecedor);
--   * pessoa física (consumidor final, contato, funcionário): nome trocado por "Pessoa <id>";
--   * documento: só o hash SHA-256 dos dígitos (permite achar cadastro duplicado sem expor o número);
--   * e-mail, telefone, logradouro, bairro, CEP e cargo: não passam para a silver.
-- O dado original fica apenas na bronze, de acesso restrito (sql/05_privacidade_e_catalogo.sql).
CREATE OR REPLACE TEMPORARY VIEW v_parceiro AS
SELECT
  id                                                       AS id_parceiro,
  CASE WHEN is_company THEN trim(name)
       ELSE concat('Pessoa ', id) END                      AS nm_parceiro,
  CASE WHEN is_company THEN complete_name
       ELSE concat('Pessoa ', id) END                      AS nm_parceiro_completo,
  type                                                     AS tp_contato,
  parent_id                                                AS id_empresa_pai,
  is_company                                               AS fl_pessoa_juridica,
  CASE WHEN nullif(regexp_replace(vat, '[^0-9]', ''), '') IS NULL THEN NULL
       ELSE sha2(regexp_replace(vat, '[^0-9]', ''), 256) END   AS cd_documento_hash,
  CASE WHEN nullif(regexp_replace(vat, '[^0-9]', ''), '') IS NULL THEN NULL
       WHEN length(regexp_replace(vat, '[^0-9]', '')) = 11 THEN 'CPF'
       WHEN length(regexp_replace(vat, '[^0-9]', '')) = 14 THEN 'CNPJ'
       ELSE 'INVALIDO' END                                 AS tp_documento,
  CASE WHEN is_company AND length(regexp_replace(vat, '[^0-9]', '')) = 14
       THEN regexp_replace(vat, '[^0-9]', '') END          AS nr_cnpj,
  nullif(trim(email), '') IS NOT NULL                      AS fl_possui_email,
  substr(CASE WHEN length(regexp_replace(phone, '[^0-9]', '')) > 11
                   AND regexp_replace(phone, '[^0-9]', '') LIKE '55%'
              THEN substr(regexp_replace(phone, '[^0-9]', ''), 3)
              ELSE regexp_replace(phone, '[^0-9]', '') END, 1, 2) AS nr_ddd,
  city                                                     AS nm_cidade_origem,
  translate(upper(regexp_replace(trim(city), '(?i)\\s*[-/]\\s*PA$', '')),
            'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ', 'AAAAAEEEEIIIIOOOOOUUUUC')  AS nm_cidade,
  state_id                                                 AS id_estado,
  ref                                                      AS cd_parceiro,
  customer_rank > 0                                        AS fl_cliente,
  supplier_rank > 0                                        AS fl_fornecedor,
  user_id                                                  AS id_vendedor_responsavel,
  x_studio_segmento                                        AS nm_segmento_cliente,
  active                                                   AS fl_ativo,
  convert_timezone('UTC', 'America/Belem', create_date)    AS dh_criacao,
  write_date                                               AS dh_alteracao_utc,
  carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.res_partner);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.parceiro (
  CONSTRAINT documento_valido       EXPECT (tp_documento IS NULL OR tp_documento <> 'INVALIDO'),
  CONSTRAINT documento_informado_pj EXPECT (NOT fl_pessoa_juridica OR cd_documento_hash IS NOT NULL),
  CONSTRAINT pessoa_fisica_anonima  EXPECT (fl_pessoa_juridica OR nm_parceiro = concat('Pessoa ', id_parceiro)) ON VIOLATION FAIL UPDATE
)
COMMENT 'SILVER · cadastros · Clientes, fornecedores, contatos e funcionários, ANONIMIZADOS: pessoa física aparece como "Pessoa <id>"; documento só como hash SHA-256 (cd_documento_hash, permite achar duplicados); e-mail, telefone, endereço e cargo não passam para esta camada. Empresas mantêm nome e CNPJ.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros', 'pii' = 'anonimizado', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_parceiro AS AUTO CDC INTO desafio_estoque.silver.parceiro
FROM stream(v_parceiro)
KEYS (id_parceiro)
SEQUENCE BY struct(carga, dh_alteracao_utc)
STORED AS SCD TYPE 1;

-- ---------- usuario (res_users) — login mascarado ----------
CREATE OR REPLACE TEMPORARY VIEW v_usuario AS
SELECT id AS id_usuario,
       concat(left(lower(trim(login)), 1), '***@', substring_index(lower(trim(login)), '@', -1)) AS ds_login_mascarado,
       partner_id AS id_parceiro,
       active AS fl_ativo, share AS fl_usuario_portal, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.res_users);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.usuario
COMMENT 'SILVER · cadastros · Usuários do ERP (vendedores e compradores). Login mascarado (primeira letra + domínio); o nome está em parceiro (id_parceiro), também anonimizado.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros', 'pii' = 'anonimizado');

CREATE FLOW cdc_usuario AS AUTO CDC INTO desafio_estoque.silver.usuario
FROM stream(v_usuario) KEYS (id_usuario) SEQUENCE BY carga STORED AS SCD TYPE 1;

-- ---------- unidade_medida, estado, condicao_pagamento ----------
CREATE OR REPLACE TEMPORARY VIEW v_unidade_medida AS
SELECT id AS id_unidade, get_json_object(name, '$.pt_BR') AS nm_unidade, rounding AS vl_arredondamento,
       relative_factor AS vl_fator_relativo, active AS fl_ativo, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.uom_uom);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.unidade_medida
COMMENT 'SILVER · cadastros · Unidades de medida (nome pt_BR extraído do JSON).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros');
CREATE FLOW cdc_unidade_medida AS AUTO CDC INTO desafio_estoque.silver.unidade_medida
FROM stream(v_unidade_medida) KEYS (id_unidade) SEQUENCE BY carga STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_estado AS
SELECT id AS id_estado, name AS nm_estado, code AS sg_estado, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.res_country_state);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.estado
COMMENT 'SILVER · cadastros · Estados brasileiros.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'cadastros');
CREATE FLOW cdc_estado AS AUTO CDC INTO desafio_estoque.silver.estado
FROM stream(v_estado) KEYS (id_estado) SEQUENCE BY carga STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_condicao_pagamento AS
SELECT id AS id_condicao_pagamento, get_json_object(name, '$.pt_BR') AS nm_condicao_pagamento,
       active AS fl_ativo, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.account_payment_term);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.condicao_pagamento
COMMENT 'SILVER · financeiro · Condições de pagamento (Imediato, 28 dias, 30/60/90...).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'financeiro');
CREATE FLOW cdc_condicao_pagamento AS AUTO CDC INTO desafio_estoque.silver.condicao_pagamento
FROM stream(v_condicao_pagamento) KEYS (id_condicao_pagamento) SEQUENCE BY carga STORED AS SCD TYPE 1;


-- #####################################################################
-- ESTRUTURA DE ESTOQUE (AUTO CDC, SCD tipo 1)
-- #####################################################################

CREATE OR REPLACE TEMPORARY VIEW v_centro_distribuicao AS
SELECT id AS id_cd, name AS nm_cd, code AS sg_cd, lot_stock_id AS id_local_estoque,
       view_location_id AS id_local_agrupador, active AS fl_ativo, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.stock_warehouse);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.centro_distribuicao
COMMENT 'SILVER · estoque · Centros de distribuição: Belém (BEL), Castanhal (CAS), Marabá (MAB), Santarém (STM).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'estoque');
CREATE FLOW cdc_centro_distribuicao AS AUTO CDC INTO desafio_estoque.silver.centro_distribuicao
FROM stream(v_centro_distribuicao) KEYS (id_cd) SEQUENCE BY carga STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_local_estoque AS
SELECT id AS id_local, name AS nm_local, complete_name AS nm_local_completo, usage AS tp_uso_local,
       location_id AS id_local_pai, warehouse_id AS id_cd, active AS fl_ativo, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.stock_location);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.local_estoque (
  CONSTRAINT uso_valido EXPECT (tp_uso_local IN ('internal', 'supplier', 'customer', 'inventory', 'view', 'transit', 'production'))
)
COMMENT 'SILVER · estoque · Locais. tp_uso_local define a natureza: internal = estoque físico de um CD (id_cd preenchido); supplier = fornecedores; customer = clientes; inventory = ajustes e perdas; view = agrupador.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'estoque');
CREATE FLOW cdc_local_estoque AS AUTO CDC INTO desafio_estoque.silver.local_estoque
FROM stream(v_local_estoque) KEYS (id_local) SEQUENCE BY carga STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_tipo_operacao AS
SELECT id AS id_tipo_operacao, get_json_object(name, '$.pt_BR') AS nm_tipo_operacao, code AS tp_operacao,
       sequence_code AS cd_sequencia, warehouse_id AS id_cd, default_location_src_id AS id_local_origem_padrao,
       default_location_dest_id AS id_local_destino_padrao, active AS fl_ativo, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.stock_picking_type);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.tipo_operacao
COMMENT 'SILVER · estoque · Tipos de operação (incoming = recebimento, outgoing = entrega, internal = transferência) e o CD de cada um. É por aqui que se descobre o CD de um pedido de compra.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'estoque');
CREATE FLOW cdc_tipo_operacao AS AUTO CDC INTO desafio_estoque.silver.tipo_operacao
FROM stream(v_tipo_operacao) KEYS (id_tipo_operacao) SEQUENCE BY carga STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_regra_reposicao AS
SELECT id AS id_regra_reposicao, name AS cd_regra_reposicao, product_id AS id_produto, warehouse_id AS id_cd,
       location_id AS id_local, product_min_qty AS qtd_minima, product_max_qty AS qtd_maxima,
       qty_multiple AS qtd_multipla_compra, trigger AS tp_gatilho, active AS fl_ativo,
       convert_timezone('UTC', 'America/Belem', write_date) AS dh_ultima_revisao,
       write_date AS dh_alteracao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.stock_warehouse_orderpoint);
CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.regra_reposicao (
  CONSTRAINT minimo_ate_maximo EXPECT (qtd_minima <= qtd_maxima),
  CONSTRAINT minimo_nao_negativo EXPECT (qtd_minima >= 0)
)
COMMENT 'SILVER · estoque · Regras de reposição configuradas no ERP (mínimo e máximo por produto e CD). Serve de comparação com o ponto de reposição calculado na gold.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'estoque', 'delta.feature.timestampNtz' = 'supported');
CREATE FLOW cdc_regra_reposicao AS AUTO CDC INTO desafio_estoque.silver.regra_reposicao
FROM stream(v_regra_reposicao) KEYS (id_regra_reposicao) SEQUENCE BY struct(carga, dh_alteracao_utc) STORED AS SCD TYPE 1;


-- #####################################################################
-- MOVIMENTAÇÕES DE ESTOQUE (núcleo)
-- #####################################################################

CREATE OR REPLACE TEMPORARY VIEW v_movimento_estoque AS
SELECT
  id_movimento, cd_documento_estoque, cd_documento_origem, id_produto,
  qtd_movimentada, qtd_demandada, fl_qtd_negativa_origem, id_unidade,
  id_local_origem, id_local_destino, id_tipo_operacao, st_movimento,
  dh_movimento_utc_origem,
  fl_data_corrigida,
  convert_timezone('UTC', 'America/Belem', dh_movimento_utc)          AS dh_movimento,
  to_date(convert_timezone('UTC', 'America/Belem', dh_movimento_utc)) AS dt_movimento,
  convert_timezone('UTC', 'America/Belem', dh_prazo_utc)              AS dh_prazo,
  id_item_compra, id_item_venda, id_cd_informado, vl_unitario, fl_ajuste_inventario,
  dh_alteracao_utc, carga, _arquivo_origem
FROM (
  SELECT
    id                     AS id_movimento,
    reference              AS cd_documento_estoque,
    origin                 AS cd_documento_origem,
    product_id             AS id_produto,
    abs(quantity)          AS qtd_movimentada,       -- Q3: sinal trocado na origem (ver ADR)
    product_uom_qty        AS qtd_demandada,
    quantity < 0           AS fl_qtd_negativa_origem,
    product_uom            AS id_unidade,
    location_id            AS id_local_origem,
    location_dest_id       AS id_local_destino,
    picking_type_id        AS id_tipo_operacao,
    state                  AS st_movimento,
    date                   AS dh_movimento_utc_origem,
    -- Q2: data concluída fora do período possível -> usa a data de criação do registro
    (state = 'done' AND (date < TIMESTAMP_NTZ'2022-12-31 00:00:00'
                         OR date > CAST(carga AS TIMESTAMP_NTZ) + INTERVAL 27 HOURS)) AS fl_data_corrigida,
    CASE WHEN state = 'done' AND (date < TIMESTAMP_NTZ'2022-12-31 00:00:00'
                                  OR date > CAST(carga AS TIMESTAMP_NTZ) + INTERVAL 27 HOURS)
         THEN create_date ELSE date END AS dh_movimento_utc,
    date_deadline          AS dh_prazo_utc,
    purchase_line_id       AS id_item_compra,
    sale_line_id           AS id_item_venda,
    warehouse_id           AS id_cd_informado,
    price_unit             AS vl_unitario,
    is_inventory           AS fl_ajuste_inventario,
    write_date             AS dh_alteracao_utc,
    carga, _arquivo_origem
  FROM STREAM(desafio_estoque.bronze.stock_move)
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.movimento_estoque (
  -- DROP: movimento sem produto ou sem locais não pode ser atribuído a nada
  CONSTRAINT produto_preenchido      EXPECT (id_produto IS NOT NULL)                                ON VIOLATION DROP ROW,
  CONSTRAINT locais_preenchidos      EXPECT (id_local_origem IS NOT NULL AND id_local_destino IS NOT NULL) ON VIOLATION DROP ROW,
  -- WARN: problemas corrigidos na própria silver; a expectation mede quantos houve (Q2, Q3)
  CONSTRAINT data_no_periodo_valido  EXPECT (NOT fl_data_corrigida),
  CONSTRAINT quantidade_sem_sinal    EXPECT (NOT fl_qtd_negativa_origem),
  CONSTRAINT estado_valido           EXPECT (st_movimento IN ('draft','waiting','confirmed','partially_available','assigned','done','cancel'))
)
COMMENT 'SILVER · estoque · Movimentações de estoque, uma linha por movimento (ids duplicados da origem eliminados pelo AUTO CDC). qtd_movimentada é sempre positiva; a direção vem do tp_uso_local dos locais (supplier->internal = compra recebida; internal->customer = venda entregue; customer->internal = devolução; internal<->inventory = ajuste/perda). Só st_movimento = done alterou o estoque. Datas em America/Belem; fl_data_corrigida e fl_qtd_negativa_origem marcam correções da origem.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'estoque', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_movimento_estoque AS AUTO CDC INTO desafio_estoque.silver.movimento_estoque
FROM stream(v_movimento_estoque)
KEYS (id_movimento)
SEQUENCE BY struct(carga, dh_alteracao_utc)
STORED AS SCD TYPE 1;

-- ---------- saldo_estoque (stock_quant) — MATERIALIZED VIEW ----------
CREATE OR REFRESH MATERIALIZED VIEW desafio_estoque.silver.saldo_estoque (
  CONSTRAINT saldo_nao_negativo     EXPECT (qtd_estoque_fisico >= 0),
  CONSTRAINT reserva_ate_o_saldo    EXPECT (qtd_reservada <= qtd_estoque_fisico)
)
COMMENT 'SILVER · estoque · Foto do saldo por produto e local no ÚLTIMO lote recebido (dt_referencia). Produto sem linha aqui tem estoque zero. qtd_estoque_disponivel = físico - reservado. Materialized view (e não streaming) porque depende só do lote mais recente.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'estoque', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  id                                                     AS id_saldo,
  product_id                                             AS id_produto,
  location_id                                            AS id_local,
  quantity                                               AS qtd_estoque_fisico,
  reserved_quantity                                      AS qtd_reservada,
  quantity - reserved_quantity                           AS qtd_estoque_disponivel,
  convert_timezone('UTC', 'America/Belem', in_date)      AS dh_entrada,
  inventory_date                                         AS dt_proximo_inventario,
  carga                                                  AS dt_referencia
FROM desafio_estoque.bronze.stock_quant
WHERE carga = (SELECT max(carga) FROM desafio_estoque.bronze.stock_quant);


-- #####################################################################
-- COMPRAS
-- #####################################################################

CREATE OR REPLACE TEMPORARY VIEW v_pedido_compra AS
SELECT
  id AS id_pedido_compra, name AS cd_pedido_compra, partner_id AS id_fornecedor, partner_ref AS cd_referencia_fornecedor,
  state AS st_pedido,
  state IN ('purchase', 'done') AS fl_confirmado,
  convert_timezone('UTC', 'America/Belem', date_order)   AS dh_pedido,
  to_date(convert_timezone('UTC', 'America/Belem', date_order)) AS dt_pedido,
  convert_timezone('UTC', 'America/Belem', date_approve) AS dh_confirmacao,
  convert_timezone('UTC', 'America/Belem', date_planned) AS dh_prevista_entrega,
  to_date(convert_timezone('UTC', 'America/Belem', date_planned)) AS dt_prevista_entrega,
  user_id AS id_comprador, picking_type_id AS id_tipo_operacao, payment_term_id AS id_condicao_pagamento,
  origin AS cd_origem, notes AS ds_observacao,
  amount_untaxed AS vl_sem_impostos, amount_tax AS vl_impostos, amount_total AS vl_total,
  receipt_status AS st_recebimento, invoice_status AS st_faturamento,
  write_date AS dh_alteracao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.purchase_order);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.pedido_compra (
  CONSTRAINT fornecedor_preenchido     EXPECT (id_fornecedor IS NOT NULL)        ON VIOLATION DROP ROW,
  CONSTRAINT estado_valido             EXPECT (st_pedido IN ('draft','sent','to approve','purchase','done','cancel')),
  CONSTRAINT previsao_entrega_informada EXPECT (NOT fl_confirmado OR dh_prevista_entrega IS NOT NULL)
)
COMMENT 'SILVER · compras · Pedidos de compra. fl_confirmado = pedido de fato (purchase/done); draft/sent são cotações. st_recebimento: pending, partial, full. ATENÇÃO: pedido com st_recebimento = full pode ter itens recebidos a menos (fornecedor entregou parcial e o pedido foi encerrado) — isso NÃO é compra em aberto.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'compras', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_pedido_compra AS AUTO CDC INTO desafio_estoque.silver.pedido_compra
FROM stream(v_pedido_compra) KEYS (id_pedido_compra) SEQUENCE BY struct(carga, dh_alteracao_utc) STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_item_pedido_compra AS
SELECT
  id AS id_item_compra, order_id AS id_pedido_compra, sequence AS nr_sequencia, product_id AS id_produto,
  name AS ds_item, product_qty AS qtd_pedida, product_uom AS id_unidade,
  qty_received AS qtd_recebida, qty_invoiced AS qtd_faturada,
  greatest(product_qty - qty_received, 0) AS qtd_saldo_a_receber,
  price_unit AS vl_unitario, price_subtotal AS vl_subtotal, price_tax AS vl_impostos, price_total AS vl_total,
  convert_timezone('UTC', 'America/Belem', date_planned) AS dh_prevista_entrega,
  to_date(convert_timezone('UTC', 'America/Belem', date_planned)) AS dt_prevista_entrega,
  orderpoint_id AS id_regra_reposicao, state AS st_item,
  write_date AS dh_alteracao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.purchase_order_line)
WHERE display_type IS NULL;   -- linhas de seção/nota não são itens

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.item_pedido_compra (
  CONSTRAINT produto_preenchido      EXPECT (id_produto IS NOT NULL)  ON VIOLATION DROP ROW,
  CONSTRAINT quantidade_positiva     EXPECT (qtd_pedida > 0)          ON VIOLATION DROP ROW,
  CONSTRAINT recebido_nao_negativo   EXPECT (qtd_recebida >= 0),
  CONSTRAINT preco_nao_negativo      EXPECT (vl_unitario >= 0)
)
COMMENT 'SILVER · compras · Itens dos pedidos de compra. qtd_saldo_a_receber = pedida - recebida (bruto). Só é compra EM ABERTO se o pedido estiver confirmado e com st_recebimento pending ou partial (regra aplicada na gold).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'compras', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_item_pedido_compra AS AUTO CDC INTO desafio_estoque.silver.item_pedido_compra
FROM stream(v_item_pedido_compra) KEYS (id_item_compra) SEQUENCE BY struct(carga, dh_alteracao_utc) STORED AS SCD TYPE 1;


-- #####################################################################
-- VENDAS
-- #####################################################################

CREATE OR REPLACE TEMPORARY VIEW v_pedido_venda AS
SELECT
  id AS id_pedido_venda, name AS cd_pedido_venda, partner_id AS id_cliente, state AS st_pedido,
  state = 'sale' AS fl_confirmado,
  convert_timezone('UTC', 'America/Belem', date_order) AS dh_pedido,
  to_date(convert_timezone('UTC', 'America/Belem', date_order)) AS dt_pedido,
  user_id AS id_vendedor, warehouse_id AS id_cd,
  amount_untaxed AS vl_sem_impostos, amount_tax AS vl_impostos, amount_total AS vl_total,
  invoice_status AS st_faturamento, delivery_status AS st_entrega,
  convert_timezone('UTC', 'America/Belem', commitment_date) AS dh_compromisso_entrega,
  client_order_ref AS cd_referencia_cliente, x_studio_canal_venda AS nm_canal_venda,
  write_date AS dh_alteracao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.sale_order);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.pedido_venda (
  CONSTRAINT cliente_preenchido EXPECT (id_cliente IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT cd_preenchido      EXPECT (id_cd IS NOT NULL),
  CONSTRAINT estado_valido      EXPECT (st_pedido IN ('draft','sent','sale','cancel'))
)
COMMENT 'SILVER · vendas · Pedidos de venda. fl_confirmado = venda de fato (sale); draft/sent são cotações. dt_pedido no fuso de Belém. id_cd = CD que atende o pedido.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'vendas', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_pedido_venda AS AUTO CDC INTO desafio_estoque.silver.pedido_venda
FROM stream(v_pedido_venda) KEYS (id_pedido_venda) SEQUENCE BY struct(carga, dh_alteracao_utc) STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_item_pedido_venda AS
SELECT
  id AS id_item_venda, order_id AS id_pedido_venda, sequence AS nr_sequencia, product_id AS id_produto,
  name AS ds_item, product_uom_qty AS qtd_pedida, qty_delivered AS qtd_entregue, qty_invoiced AS qtd_faturada,
  greatest(product_uom_qty - qty_delivered, 0) AS qtd_nao_entregue,
  product_uom AS id_unidade, price_unit AS vl_unitario, discount AS pc_desconto,
  price_subtotal AS vl_subtotal, price_tax AS vl_impostos, price_total AS vl_total,
  price_unit = 0 AS fl_bonificacao,
  state AS st_item, write_date AS dh_alteracao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.sale_order_line)
WHERE display_type IS NULL;   -- linhas 'line_note' são observações, não itens

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.item_pedido_venda (
  CONSTRAINT produto_preenchido      EXPECT (id_produto IS NOT NULL)            ON VIOLATION DROP ROW,
  CONSTRAINT quantidade_positiva     EXPECT (qtd_pedida > 0)                    ON VIOLATION DROP ROW,
  CONSTRAINT entregue_ate_o_pedido   EXPECT (qtd_entregue <= qtd_pedida),
  CONSTRAINT desconto_entre_0_e_100  EXPECT (pc_desconto BETWEEN 0 AND 100)
)
COMMENT 'SILVER · vendas · Itens dos pedidos de venda (sem linhas de observação). qtd_pedida = demanda registrada; qtd_entregue = atendido (já descontadas devoluções); qtd_nao_entregue > 0 indica possível falta de estoque. fl_bonificacao = item sem preço (sai do estoque, não gera receita).'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'vendas', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_item_pedido_venda AS AUTO CDC INTO desafio_estoque.silver.item_pedido_venda
FROM stream(v_item_pedido_venda) KEYS (id_item_venda) SEQUENCE BY struct(carga, dh_alteracao_utc) STORED AS SCD TYPE 1;


-- #####################################################################
-- FINANCEIRO (contas a pagar — leve)
-- #####################################################################

CREATE OR REPLACE TEMPORARY VIEW v_lancamento_financeiro AS
SELECT
  id AS id_lancamento, name AS cd_lancamento, move_type AS tp_lancamento, state AS st_lancamento,
  partner_id AS id_fornecedor, ref AS nr_nota_fiscal, date AS dt_lancamento,
  invoice_date AS dt_fatura, invoice_date_due AS dt_vencimento, invoice_origin AS cd_pedido_compra,
  invoice_payment_term_id AS id_condicao_pagamento,
  amount_untaxed AS vl_sem_impostos, amount_tax AS vl_impostos, amount_total AS vl_total,
  amount_residual AS vl_saldo_aberto, payment_state AS st_pagamento,
  write_date AS dh_alteracao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.account_move);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.lancamento_financeiro (
  CONSTRAINT tipo_valido      EXPECT (tp_lancamento IN ('in_invoice', 'in_refund', 'entry')),
  CONSTRAINT saldo_ate_total  EXPECT (vl_saldo_aberto <= vl_total)
)
COMMENT 'SILVER · financeiro · Faturas de fornecedor (tp_lancamento = in_invoice: título a pagar) e pagamentos (entry). vl_saldo_aberto = quanto ainda falta pagar. Rascunhos (st_lancamento = draft) ainda não têm número.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'financeiro', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_lancamento_financeiro AS AUTO CDC INTO desafio_estoque.silver.lancamento_financeiro
FROM stream(v_lancamento_financeiro) KEYS (id_lancamento) SEQUENCE BY struct(carga, dh_alteracao_utc) STORED AS SCD TYPE 1;

CREATE OR REPLACE TEMPORARY VIEW v_parcela_pagar AS
SELECT
  id AS id_parcela, move_id AS id_lancamento, move_name AS cd_lancamento, partner_id AS id_fornecedor,
  account_type AS tp_conta, name AS ds_parcela, date AS dt_lancamento, date_maturity AS dt_vencimento,
  debit AS vl_debito, credit AS vl_credito, balance AS vl_saldo_contabil,
  amount_residual AS vl_residual_contabil,   -- como na origem (negativo = em aberto, convenção do Odoo)
  abs(amount_residual) AS vl_em_aberto,      -- versão positiva, para leitura de negócio
  credit > 0 AS fl_parcela,
  debit > 0  AS fl_baixa,
  reconciled AS fl_conciliado, matching_number AS cd_conciliacao, parent_state AS st_lancamento,
  create_date AS dh_criacao_utc, carga, _arquivo_origem
FROM STREAM(desafio_estoque.bronze.account_move_line);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.silver.parcela_pagar (
  CONSTRAINT debito_ou_credito EXPECT (vl_debito = 0 OR vl_credito = 0)
)
COMMENT 'SILVER · financeiro · Parcelas (fl_parcela, crédito) e baixas/pagamentos (fl_baixa, débito) da conta de fornecedores. vl_em_aberto = saldo a pagar da parcela (positivo). Parcela vencida = vl_em_aberto > 0 e dt_vencimento < data de referência.'
TBLPROPERTIES ('camada' = 'silver', 'dominio' = 'financeiro', 'delta.feature.timestampNtz' = 'supported');

CREATE FLOW cdc_parcela_pagar AS AUTO CDC INTO desafio_estoque.silver.parcela_pagar
FROM stream(v_parcela_pagar) KEYS (id_parcela) SEQUENCE BY struct(carga, dh_criacao_utc) STORED AS SCD TYPE 1;
