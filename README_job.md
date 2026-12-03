# Job `job_estoque` (Unidade II, item 8)

**Recurso nativo:** Lakeflow Jobs. O pipeline transforma; o Job decide **quando** roda e **se o lote passa**.

```
receber_lote (notebook) ──► lote_novo? (If/else)
                               ├─ true ──► atualizar_pipeline (Pipeline) ──► checar_qualidade (SQL) ──► atualizar_dashboard (Dashboard)*
                               └─ false ─► (fim: nada a fazer)
Gatilho: chegada de arquivo em /Volumes/desafio_estoque/raw/erp/  (PAUSADO fora das demos)
Parâmetro do Job: limite_descarte = 5   (% máximo de linhas descartadas por flow)
* adicionar depois que o dashboard existir
```

## Antes: importar os arquivos para o workspace
Em **Workspace → projeto_dti → jobs** (crie a pasta), use **⋮ → Import** e importe:
- `01_receber_lote.py` (vira notebook, por causa do cabeçalho `# Databricks notebook source`)
- `02_checar_qualidade.sql` (fica como arquivo SQL)

## Criar o Job (UI)
1. Barra lateral **Jobs & Pipelines → Create → Job**. Nome: `job_estoque`.
2. **Tarefa 1 — `receber_lote`**: Type **Notebook**, Source **Workspace**, Path `projeto_dti/jobs/01_receber_lote`, Compute **Serverless**.
3. **Tarefa 2 — `lote_novo`**: **+ Add task → If/else condition**, Depends on `receber_lote`.
   Condição: `{{tasks.receber_lote.values.novo_lote}}`  **==**  `true`
4. **Tarefa 3 — `atualizar_pipeline`**: selecione `lote_novo` no grafo → **Add task** → Type **Pipeline**, Pipeline `pipeline_estoque`. Depends on deve ficar **`lote_novo (true)`**.
   Em **Retries**: 1 tentativa, intervalo 2 min (falha transitória de serverless não derruba o Job).
5. **Tarefa 4 — `checar_qualidade`**: Type **SQL**, SQL task **File**, Path `projeto_dti/jobs/02_checar_qualidade.sql`, SQL warehouse **Serverless Starter Warehouse**. Depends on `atualizar_pipeline`.
6. **Job parameters** (painel direito → **Edit parameters**): `limite_descarte` = `5`. É empurrado automaticamente para a tarefa SQL, que lê `:limite_descarte`.
7. **Job notifications**: **On Failure** → seu e-mail.
8. **Schedules & Triggers → Add trigger → File arrival**, Storage location `/Volumes/desafio_estoque/raw/erp/`. Salve e **Pause** (cota do Free Edition). Só despause na demo.

## Checkpoint 1 — execução sem lote novo
**Run now**. Esperado: `receber_lote` imprime `pendentes: 0`; `lote_novo` = **false**; `atualizar_pipeline` e `checar_qualidade` aparecem como **Excluded**; Job **Succeeded**.

## Checkpoint 2 — lote ruim + Repair run (evidência da proposta)
Arquivos prontos em `teste_lote_ruim/`. São 100 movimentos **cancelados** (não alteram estoque, demanda nem risco), ids 9000001–9000100.

1. No Volume `raw/erp`, crie a pasta `carga=2026-10-01` e suba `teste_lote_ruim/carga=2026-10-01/stock_move.parquet` (40 dos 100 sem produto).
2. **Run now**. Esperado:
   - `receber_lote`: `pendentes: 1`, `lote_novo` = true
   - `atualizar_pipeline`: **sucesso** (a expectation `produto_preenchido ... DROP ROW` descarta as 40 linhas; o pipeline faz o papel dele)
   - `checar_qualidade`: **FALHA** com `Lote reprovado: cdc_movimento_estoque descartou 40.0% das linhas (limite 5%)`
   - Job **Failed** + e-mail de falha
3. A "origem" corrige: crie `carga=2026-10-02` e suba `teste_lote_ruim/carga=2026-10-02/stock_move.parquet` (os 40 movimentos, agora com produto).
4. Na execução que falhou: **Repair run** → marque **`atualizar_pipeline`** e **`checar_qualidade`** → **Repair run**.
   Esperado: o pipeline ingere só o arquivo novo, o AUTO CDC grava os 40 ids, `checar_qualidade` mede 0% → **APROVADO**; a execução fica **Succeeded** com o histórico das duas tentativas.

Prints para a banca: grafo do Job, a falha com a mensagem do `raise_error`, a tela do Repair, e a execução reparada.

Conferência final:
```sql
SELECT count(*) FROM desafio_estoque.silver.movimento_estoque WHERE id_movimento BETWEEN 9000001 AND 9000100;  -- 100
```

## Nova tarefa: prever_demanda (Unidade IV)
Jobs & Pipelines → `job_estoque` → Tasks → **+ Add task** → **SQL** → tipo **File**
- Task name: `prever_demanda`
- Path: `desafio-dti/jobs/03_prever_demanda.sql` (Git folder)
- SQL warehouse: o warehouse serverless do workspace
- Depends on: `checar_qualidade`
- Retries: 1 (intervalo 2 min) — a tarefa é idempotente (DELETE + INSERT da mesma data de referência)
Depois: abra `atualizar_dashboard` e troque **Depends on** para `prever_demanda`.

Ordem final: receber_lote → lote_novo (if/else) → atualizar_pipeline → checar_qualidade → **prever_demanda** → atualizar_dashboard
