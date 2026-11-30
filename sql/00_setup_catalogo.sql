-- =====================================================================
-- 00_setup_catalogo.sql  ·  Unidade II, item 5
-- Catálogo, schemas por camada e Volume de arquivos brutos.
-- Rodar no SQL Editor (SQL warehouse serverless).
-- =====================================================================

-- 1) Catálogo próprio do projeto.
--    Se der erro de permissão/storage no Free Edition, NÃO rode este bloco:
--    use o catálogo `workspace` e troque `desafio_estoque` por `workspace`
--    em todo o restante (ver ADR-001).
CREATE CATALOG IF NOT EXISTS desafio_estoque
  COMMENT 'Desafio dti Digital x Databricks (CESUPA 2026.2) - Giro de estoque e ruptura da Distribuidora Igarapé (dados fictícios, formato Odoo 19).';

USE CATALOG desafio_estoque;

-- 2) Schemas por camada (arquitetura medalhão) + ML
CREATE SCHEMA IF NOT EXISTS raw
  COMMENT 'Pouso dos arquivos exportados do ERP (Volume). Nenhuma tabela aqui.';
CREATE SCHEMA IF NOT EXISTS bronze
  COMMENT 'Dados como chegaram do ERP + arquivo de origem e data de ingestão. Streaming tables do pipeline.';
CREATE SCHEMA IF NOT EXISTS silver
  COMMENT 'Dados tipados, deduplicados, com fuso America/Belem, PII mascarada e expectations de qualidade.';
CREATE SCHEMA IF NOT EXISTS gold
  COMMENT 'Tabelas de negócio: giro, cobertura, compras abertas, risco de ruptura. Fonte do dashboard e do Genie.';
CREATE SCHEMA IF NOT EXISTS ml
  COMMENT 'Tabelas de treino, modelos registrados e previsões de demanda.';

-- 3) Volume gerenciado para os arquivos brutos
--    Estrutura: /Volumes/desafio_estoque/raw/erp/<tabela>/carga=<AAAA-MM-DD>/<tabela>.parquet
CREATE VOLUME IF NOT EXISTS raw.erp
  COMMENT 'Exportações do ERP em Parquet, uma pasta por tabela e uma subpasta por lote (carga=data de corte).';

-- 4) Tags de governança nos schemas
ALTER SCHEMA bronze SET TAGS ('camada' = 'bronze');
ALTER SCHEMA silver SET TAGS ('camada' = 'silver');
ALTER SCHEMA gold   SET TAGS ('camada' = 'gold');
ALTER SCHEMA ml     SET TAGS ('camada' = 'ml');
