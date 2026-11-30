-- =====================================================================
-- pipelines/transformations/bronze.sql
-- Camada BRONZE: dado exatamente como chegou do ERP + metadados de ingestão.
-- Recurso: Lakeflow Declarative Pipeline (SQL), streaming tables com Auto Loader
--          (STREAM read_files): cada arquivo novo no Volume é lido UMA vez.
-- Origem:  /Volumes/desafio_estoque/raw/erp/carga=<AAAA-MM-DD>/<tabela>.parquet
-- Destino: desafio_estoque.bronze.<tabela>
-- =====================================================================

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.res_partner
COMMENT 'BRONZE · cadastros · Parceiros do ERP: clientes, fornecedores, contatos, funcionários e a própria empresa. Contém PII. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.res_partner', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'res_partner.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.res_users
COMMENT 'BRONZE · cadastros · Usuários do ERP (vendedores e compradores). login contém PII. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.res_users', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'res_users.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.res_country_state
COMMENT 'BRONZE · cadastros · Estados brasileiros. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.res_country_state', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'res_country_state.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.product_category
COMMENT 'BRONZE · cadastros · Hierarquia de categorias de produto. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.product_category', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'product_category.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.product_template
COMMENT 'BRONZE · cadastros · Modelo do produto: nome (JSON), categoria, tipo, unidade, marca. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.product_template', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'product_template.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.product_product
COMMENT 'BRONZE · cadastros · Variante do produto. Seu id é o product_id usado em todas as transações. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.product_product', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'product_product.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.product_supplierinfo
COMMENT 'BRONZE · cadastros · Fornecedores de cada produto: preço, lote mínimo e prazo de entrega (delay, dias). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.product_supplierinfo', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'product_supplierinfo.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.uom_uom
COMMENT 'BRONZE · cadastros · Unidades de medida (nome em JSON). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'cadastros', 'origem' = 'odoo.uom_uom', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'uom_uom.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.stock_warehouse
COMMENT 'BRONZE · estoque · Centros de distribuição (BEL, CAS, MAB, STM). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'estoque', 'origem' = 'odoo.stock_warehouse', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'stock_warehouse.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.stock_location
COMMENT 'BRONZE · estoque · Locais de estoque. usage define a natureza (internal, supplier, customer, inventory, view). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'estoque', 'origem' = 'odoo.stock_location', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'stock_location.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.stock_picking_type
COMMENT 'BRONZE · estoque · Tipos de operação (recebimento, entrega, transferência) por CD. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'estoque', 'origem' = 'odoo.stock_picking_type', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'stock_picking_type.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.stock_warehouse_orderpoint
COMMENT 'BRONZE · estoque · Regras de reposição do ERP (mínimo e máximo por produto e CD). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'estoque', 'origem' = 'odoo.stock_warehouse_orderpoint', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'stock_warehouse_orderpoint.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.stock_quant
COMMENT 'BRONZE · estoque · Foto do saldo físico e reservado por produto e local no corte do lote. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'estoque', 'origem' = 'odoo.stock_quant', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'stock_quant.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.stock_move
COMMENT 'BRONZE · estoque · Movimentações de estoque (quantidade sempre positiva; direção pela usage dos locais). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'estoque', 'origem' = 'odoo.stock_move', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'stock_move.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.purchase_order
COMMENT 'BRONZE · compras · Cabeçalho dos pedidos de compra e cotações. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'compras', 'origem' = 'odoo.purchase_order', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'purchase_order.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.purchase_order_line
COMMENT 'BRONZE · compras · Itens dos pedidos de compra: quantidade pedida, recebida e data prevista. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'compras', 'origem' = 'odoo.purchase_order_line', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'purchase_order_line.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.sale_order
COMMENT 'BRONZE · vendas · Cabeçalho dos pedidos de venda e cotações. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'vendas', 'origem' = 'odoo.sale_order', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'sale_order.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.sale_order_line
COMMENT 'BRONZE · vendas · Itens dos pedidos de venda: quantidade pedida e entregue. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'vendas', 'origem' = 'odoo.sale_order_line', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'sale_order_line.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.account_move
COMMENT 'BRONZE · financeiro · Faturas de fornecedor e pagamentos (contas a pagar). Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'financeiro', 'origem' = 'odoo.account_move', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'account_move.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.account_move_line
COMMENT 'BRONZE · financeiro · Parcelas e baixas das contas a pagar. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'financeiro', 'origem' = 'odoo.account_move_line', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'account_move_line.parquet'
);

CREATE OR REFRESH STREAMING TABLE desafio_estoque.bronze.account_payment_term
COMMENT 'BRONZE · financeiro · Condições de pagamento. Cópia fiel do ERP + colunas de ingestão (_arquivo_origem, _dt_modificacao_arquivo, _dt_ingestao, carga).'
TBLPROPERTIES ('camada' = 'bronze', 'dominio' = 'financeiro', 'origem' = 'odoo.account_payment_term', 'delta.feature.timestampNtz' = 'supported')
AS SELECT
  *,
  _metadata.file_path              AS _arquivo_origem,
  _metadata.file_modification_time AS _dt_modificacao_arquivo,
  current_timestamp()              AS _dt_ingestao
FROM STREAM read_files(
  '/Volumes/desafio_estoque/raw/erp/',
  format         => 'parquet',
  pathGlobFilter => 'account_payment_term.parquet'
);
