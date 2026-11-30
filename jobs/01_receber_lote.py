# Databricks notebook source
# MAGIC %md
# MAGIC # receber_lote
# MAGIC Primeira tarefa do Job `job_estoque`. **Não transforma dado** (isso é papel do pipeline).
# MAGIC Só responde: *existe arquivo no Volume que a bronze ainda não ingeriu?*
# MAGIC
# MAGIC Publica os task values lidos pelo If/else:
# MAGIC - `novo_lote` = `"true"` / `"false"`
# MAGIC - `qtd_arquivos_novos`, `cargas_pendentes`
# MAGIC
# MAGIC Falha (e o Job para) se encontrar arquivo com nome de tabela desconhecida: lote fora do padrão.

# COMMAND ----------

VOLUME = "/Volumes/desafio_estoque/raw/erp"
TABELAS_ESPERADAS = {
    "res_partner", "res_users", "res_country_state", "product_category", "product_template",
    "product_product", "product_supplierinfo", "uom_uom", "stock_warehouse", "stock_location",
    "stock_picking_type", "stock_warehouse_orderpoint", "stock_quant", "stock_move",
    "purchase_order", "purchase_order_line", "sale_order", "sale_order_line",
    "account_move", "account_move_line", "account_payment_term",
}

# COMMAND ----------

# 1) Lista as pastas de lote (carga=AAAA-MM-DD) e os arquivos de cada uma
arquivos = []
for pasta in dbutils.fs.ls(VOLUME):
    if not pasta.name.startswith("carga="):
        continue
    for f in dbutils.fs.ls(pasta.path):
        if f.name.endswith(".parquet"):
            caminho = f.path.replace("dbfs:", "")
            arquivos.append((pasta.name.strip("/"), f.name[:-8], caminho))

# 2) Valida o padrão: só tabelas conhecidas
desconhecidas = sorted({t for _, t, _ in arquivos if t not in TABELAS_ESPERADAS})
if desconhecidas:
    raise ValueError(f"Lote fora do padrão: arquivos de tabelas desconhecidas {desconhecidas}")

# 3) Quais arquivos ainda não estão na bronze? (comparação pelo caminho de origem gravado na ingestão)
pendentes = []
for carga, tabela, caminho in arquivos:
    ja_ingerido = spark.sql(
        f"SELECT count(*) AS n FROM desafio_estoque.bronze.{tabela} WHERE _arquivo_origem = :caminho LIMIT 1",
        args={"caminho": caminho},
    ).first()["n"] > 0
    if not ja_ingerido:
        pendentes.append((carga, tabela))

# COMMAND ----------

novo_lote = len(pendentes) > 0
cargas = sorted({c for c, _ in pendentes})

dbutils.jobs.taskValues.set(key="novo_lote", value="true" if novo_lote else "false")
dbutils.jobs.taskValues.set(key="qtd_arquivos_novos", value=len(pendentes))
dbutils.jobs.taskValues.set(key="cargas_pendentes", value=",".join(cargas))

print(f"Arquivos no Volume: {len(arquivos)} | pendentes: {len(pendentes)} | lotes: {cargas or '-'}")
for c, t in pendentes:
    print(f"  novo: {c}/{t}.parquet")
