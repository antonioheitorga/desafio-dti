# AI/BI Dashboard "Risco de Ruptura" (Unidade III, item 10)

**Recurso nativo:** AI/BI Dashboard (Lakeview), lendo só a gold, publicado e atualizado pelo Job.

## Criar
1. Barra lateral **Dashboards → Create dashboard**. Renomeie para **Risco de Ruptura**.
2. Aba **Data → + Create from SQL**: crie os 4 datasets de `datasets.sql`, com os nomes `ds_risco`, `ds_compras_atrasadas`, `ds_fornecedores`, `ds_demanda_semanal`.
3. Aba do canvas: monte as páginas abaixo (**Add a visualization** e escolha dataset, tipo e campos).

## Página 1 — Visão geral
**Filtros (topo, faixa de 4):** `Multiple values` em `nm_categoria`, `sg_cd`, `nm_fornecedor_principal`; `Single value` em `ds_classe_risco`. Em cada filtro, em **Fields**, ligue o campo de mesmo nome de todos os datasets que o tenham (é isso que faz o filtro valer para a página toda).

**KPIs (Counter, dataset ds_risco):**
| KPI | Valor | Esperado sem filtro |
|---|---|---:|
| Em ruptura agora | SUM(qtd_em_ruptura) | 170 |
| Risco alto | SUM(qtd_risco_alto) | 209 |
| Risco médio | SUM(qtd_risco_medio) | 631 |
| Risco que depende de compra atrasada | SUM(qtd_risco_com_compra_atrasada) | — |
| Data de referência | MAX(dt_referencia) | 30/09/2026 |

**Gráficos:**
- **Bar** (ds_risco): X = `sg_cd`, Y = SUM(`qtd_risco_alto`) e SUM(`qtd_risco_medio`), empilhado. *Onde está o problema.*
- **Bar horizontal** (ds_risco): Y = `nm_categoria`, X = SUM(`qtd_risco_alto`), ordenado desc, top 10.
- **Table** (ds_risco) — **a peça principal**: filtro de widget `ds_classe_risco` em (alto, medio); colunas `nm_produto`, `sg_cd`, `ds_classe_risco`, `qtd_estoque_disponivel`, `qtd_cobertura_dias`, `qtd_prazo_entrega_dias`, `qtd_sugerida_compra`, `dt_proxima_entrega_no_prazo`, `ds_motivo_risco`; ordenar por `nr_ordem_risco` asc e `qtd_demanda_diaria_base` desc. Em `ds_classe_risco`, formatação condicional: alto = vermelho, médio = âmbar.

## Página 2 — Compras e fornecedores
- **Table** (ds_compras_atrasadas): pedido, fornecedor, produto, CD, data prevista, dias de atraso, quantidade; ordenar por `qtd_dias_atraso` desc.
- **Bar horizontal** (ds_fornecedores): Y = fornecedor, X = `pc_itens_no_prazo` (asc: os piores primeiro), top 15.
- **Scatter** (ds_fornecedores): X = `qtd_atraso_medio_dias`, Y = `pc_itens_entrega_parcial`, tooltip = fornecedor. *Quem atrasa e quem entrega a menos.*

## Página 3 — Demanda
- **Line** (ds_demanda_semanal): X = `dt_semana`, Y = SUM(`qtd_demandada`), cor = `sg_cd`.
- **Line** (ds_demanda_semanal): X = `dt_semana`, Y = SUM(`qtd_nao_entregue`). *Demanda perdida por falta de estoque.*

## Publicar e ligar ao Job
1. **Publish** (com credenciais embutidas, para quem abrir ver os dados).
2. No `job_estoque`: **+ Add task → Dashboard**, nome `atualizar_dashboard`, dashboard **Risco de Ruptura**, warehouse **Serverless Starter Warehouse**, Depends on `checar_qualidade`. O dashboard só é atualizado quando o lote foi aprovado.

## Checkpoint
Sem filtros, os KPIs devem bater com `validacao_dashboard.sql` (consultas direto na **silver**): 170 em ruptura, 542.282,5 de estoque disponível, 385 compras atrasadas.
