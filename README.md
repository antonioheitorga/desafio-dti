# Giro de Estoque e Ruptura — Desafio dti Digital × Databricks (CESUPA 2026.2)

Lakehouse no **Databricks Free Edition** que responde: **quais produtos vão faltar nas próximas semanas, em cada centro de distribuição, e o que fazer?**
Fonte: extração do ERP (formato Odoo 19) da *Distribuidora Igarapé*, atacadista paraense fictícia — 4 CDs (Belém, Castanhal, Marabá, Santarém), jan/2023 a 30/09/2026.

> **Dados 100% fictícios**, fornecidos pela dti. Mesmo assim, campos que simulam dado pessoal (nome, CPF/CNPJ, e-mail, telefone, endereço) são tratados como PII: ficam só na silver, marcados com `pii = true`, e nunca chegam à gold, ao dashboard ou ao Genie. Nenhum dado real é usado ou deve ser colocado neste projeto. Os arquivos de dados não fazem parte do repositório.

## Arquitetura

```
ERP (Parquet) ─► Volume UC  /Volumes/desafio_estoque/raw/erp/carga=AAAA-MM-DD/<tabela>.parquet
                     │
     Lakeflow Declarative Pipeline (SQL)  — pipeline_estoque
       bronze  21 streaming tables  (Auto Loader: read_files + arquivo de origem + data de ingestão)
       silver  20 streaming tables via AUTO CDC (SCD 1; SCD 2 em fornecedor_produto) + 1 MV
               35 expectations (WARN / DROP / FAIL), fuso America/Belem, nomes em português
       gold    6 materialized views  (risco, compras abertas, demanda, fornecedores, contas a pagar)
                     │
     Lakeflow Job  job_estoque   (gatilho: chegada de arquivo no Volume)
       receber_lote ─► lote_novo? ─► atualizar_pipeline ─► checar_qualidade ─► atualizar_dashboard
                     │
     AI/BI Dashboard "Risco de Ruptura"   ·   Genie "Assistente de Estoque"
```

## O que cada camada resolve

| Camada | Recurso nativo | Destaques |
|---|---|---|
| Raw | Volume do Unity Catalog | Uma pasta por lote; Parquet como veio do ERP |
| Bronze | Streaming tables + Auto Loader | Incremental de verdade (2ª execução escreve 0 linhas); `_arquivo_origem` liga a linhagem ao arquivo |
| Silver | AUTO CDC + expectations | 2.565 ids duplicados eliminados; 88 datas absurdas corrigidas; 71 sinais corrigidos; 90 movimentos sem produto descartados — tudo medido no event log |
| Gold | Materialized views | Classe de risco por produto × CD com motivo em texto, quantidade sugerida e próxima entrega |
| Orquestração | Lakeflow Jobs | If/else por task value, retries, checagem de qualidade com `raise_error`, Repair run testado com lote ruim |
| Consumo | AI/BI Dashboard, Genie | Dashboard validado contra a silver (170 / 385 / 542.282,5); Genie com glossário, exemplos e benchmarks |

## Resultado no lote de 30/09/2026

2.039 combinações produto × CD · **209 risco alto** (170 já sem estoque) · 631 médio · 1.357 itens de compra em aberto, **385 atrasados**.

## Estrutura do repositório

| Pasta | Conteúdo |
|---|---|
| `pipelines/transformations/` | `bronze.sql`, `silver.sql`, `gold.sql` — código do pipeline |
| `jobs/` | `01_receber_lote` (notebook), `02_checar_qualidade.sql`, guia do Job |
| `sql/` | Setup do catálogo, função `fmt_numero_br` e checkpoints de cada camada (com valores esperados) |
| `dashboard/` | Datasets, layout e consultas de validação contra a silver |
| `genie/` | Instruções, consultas de exemplo e as 14 perguntas de benchmark |
| `docs/` | Inventário e qualidade da origem, definições das métricas, registro de decisões (ADR) |

## Como reproduzir

1. `sql/00_setup_catalogo.sql` → catálogo, schemas e Volume.
2. Subir os Parquet em `/Volumes/desafio_estoque/raw/erp/carga=2026-09-30/`.
3. `sql/04_funcoes_gold.sql` → função usada pela gold.
4. Criar o pipeline `pipeline_estoque` com os três arquivos de `pipelines/transformations/` e rodar.
5. Conferir com `sql/01_…`, `02_…`, `03_checkpoint_gold.sql`.
6. Criar o Job conforme `jobs/README_job.md`, o dashboard conforme `dashboard/README_dashboard.md` e o Genie conforme `genie/README_genie.md`.

## Documentação

- [Inventário e qualidade dos dados](docs/01_inventario_e_qualidade.md)
- [Definições de negócio e métricas](docs/02_definicoes_metricas.md)
- [Registro de decisões (ADR)](docs/03_decisoes_adr.md)
