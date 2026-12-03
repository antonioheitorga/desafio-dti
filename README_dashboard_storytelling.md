# Dashboard "Distribuidora Igarapé · Estoque que vende" (storytelling)

Substitui o dashboard técnico por uma narrativa em 5 capítulos, cada um uma **página** do AI/BI Dashboard.
Regra de ouro do storytelling: **cada página responde UMA pergunta**, abre com um texto curto (widget de texto)
que diz a conclusão, e os gráficos provam a frase. Números grandes no topo, detalhe embaixo.

Datasets: `dashboard/datasets_storytelling.sql` (6 datasets). Filtros globais (página "Filtros globais"):
`sg_cd`, `nm_categoria`, `nm_fornecedor_principal` → ligados a `ds_risco`, `ds_mensal`, `ds_serie_previsao`.

> Personagem fictício para a narração: **Marina, gerente de suprimentos da Distribuidora Igarapé** (4 CDs no Pará:
> Belém, Castanhal, Marabá e Santarém). Toda a história é contada do ponto de vista dela. Dados de demonstração.

---

## Capítulo 1 · "Estamos perdendo vendas por falta de estoque"
**Texto de abertura (widget Text, markdown):**
> ### 1. O problema
> Nos últimos 3 meses, clientes pediram e **não receberam** mercadoria que valia **R$ {vl_nao_atendida_3m}**.
> Não é falta de cliente: é falta de produto na prateleira certa, na hora certa.

| Widget | Dataset | Configuração |
|---|---|---|
| Counter "Vendas não atendidas (3 meses)" | ds_kpi_problema | `vl_nao_atendida_3m`, formato moeda R$ |
| Counter "% do faturamento perdido" | ds_kpi_problema | `pc_faturamento_perdido_3m`, sufixo % |
| Counter "Nível de serviço" | ds_kpi_problema | `pc_nivel_servico_3m`, sufixo % |
| Linha "Venda não atendida por mês" | ds_mensal | X = `dt_mes` (mensal), Y = SUM(`vl_venda_nao_atendida`), cor = `sg_cd` |
| Barra "Nível de serviço por CD" | ds_mensal | X = `sg_cd`, Y = AVG(`pc_nivel_servico`) (últimos meses) |

## Capítulo 2 · "Onde dói: Belém concentra o risco"  *(ajuste o título ao que os números mostrarem)*
> ### 2. Onde dói
> Hoje **203 combinações produto × CD** vão faltar antes que uma compra feita agora consiga chegar.
> **R$ 374 mil** em vendas das próximas 2 semanas estão em risco.

| Widget | Dataset | Configuração |
|---|---|---|
| Counter "Risco alto" | ds_risco | SUM(`qtd_alto`) |
| Counter "Já em ruptura" | ds_risco | SUM(`qtd_em_ruptura`) |
| Counter "Venda em risco (14 dias)" | ds_risco | SUM(`vl_venda_em_risco_14d`), R$ |
| Barra empilhada por CD | ds_risco | X = `sg_cd`, Y = SUM(`qtd_alto`), SUM(`qtd_medio`) |
| Barra horizontal "Top 10 categorias por venda em risco" | ds_risco | Y = `nm_categoria`, X = SUM(`vl_venda_em_risco_14d`), ordenar desc, limite 10 |
| Heatmap CD × categoria | ds_risco | X = `sg_cd`, Y = `nm_categoria`, cor = SUM(`qtd_alto`) |

## Capítulo 3 · "Por quê: fornecedores atrasam e a demanda acelera"
> ### 3. Por quê
> Três causas explicam o risco: **compras atrasadas** ({qtd_risco_compra_atrasada} casos), **demanda acelerando**
> ({qtd_risco_demanda_acelerando}) e **nenhuma compra em aberto** ({qtd_risco_sem_compra}).
> Poucos fornecedores concentram os atrasos.

| Widget | Dataset | Configuração |
|---|---|---|
| Barra "Causas do risco" | ds_risco | 3 medidas: SUM(`qtd_risco_compra_atrasada`), SUM(`qtd_risco_demanda_acelerando`), SUM(`qtd_risco_sem_compra`) |
| Dispersão "Pontualidade × atraso" | ds_fornecedores | X = `pc_itens_no_prazo`, Y = `qtd_atraso_medio_dias`, tamanho = `vl_compra_atrasada`, tooltip = `nm_fornecedor` |
| Tabela "Fornecedores que mais nos deixam na mão" | ds_fornecedores | ordenar por `vl_compra_atrasada` desc; colunas nome, itens atrasados hoje, maior atraso, R$ atrasado, produtos em risco |

## Capítulo 4 · "O que vem aí: o modelo de previsão"
> ### 4. O que vem aí
> Testamos um modelo de previsão (**ai_forecast**) contra a nossa regra de média móvel, nas 4 semanas que já aconteceram.
> Sozinho, o modelo errou mais (51% contra 44%) e tendia a prever **a menos** — perigoso para quem quer evitar falta.
> Combinando os dois, o erro empata (45%) e o viés some (+0,9%). É essa previsão combinada que roda a cada lote.
> Ela revela **47 combinações** que a média ainda não via como risco e tira **222 falsos alarmes**.

| Widget | Dataset | Configuração |
|---|---|---|
| Counter "Erro do modelo sozinho (WAPE)" | ds_metricas_modelo | filtro `ds_modelo = ai_forecast_v1_teto`, `sg_cd = TODOS` |
| Counter "Erro da previsão combinada (WAPE)" | ds_metricas_modelo | filtro `ds_modelo = combinado_producao`, `sg_cd = TODOS` |
| Counter "Erro da média móvel (WAPE)" | ds_metricas_modelo | filtro `ds_modelo = baseline_media_movel`, `sg_cd = TODOS` |
| Barra agrupada "WAPE por CD" | ds_metricas_modelo | X = `sg_cd`, Y = `pc_wape`, cor = `ds_modelo` |
| **Linha "Real × previsto"** | ds_serie_previsao | X = `dt_fim_semana`, Y = SUM(`qtd`), cor = `ds_tipo`; filtro de página **single-select** em `nm_produto` (+ `sg_cd`), valor padrão = um produto em risco alto |
| Tabela "Piorou com a previsão" | ds_risco | filtro `ds_mudanca_classe = piorou com a previsão`; colunas produto, CD, classe média móvel, classe prevista, `ds_motivo_previsao` |

## Capítulo 5 · "O que fazer: comprar, transferir, cobrar"
> ### 5. O que fazer
> 1. **Comprar**: a lista abaixo soma **R$ 1,1 milhão** em reposição sugerida.
> 2. **Transferir antes de comprar**: 163 oportunidades de mover estoque de um CD com sobra para um CD em falta evitam **R$ 32,6 mil** em compras.
> 3. **Liberar caixa**: R$ 92 mil estão parados em estoque acima de 60 dias de cobertura.
> 4. **Cobrar** os fornecedores do capítulo 3.

| Widget | Dataset | Configuração |
|---|---|---|
| Counter "Capital para repor" | ds_risco | SUM(`vl_capital_reposicao`) |
| Counter "Compra evitada com transferência" | ds_transferencias | SUM(`vl_compra_evitada`) |
| Counter "Dinheiro parado (estoque > 60 dias)" | ds_risco | SUM(`vl_estoque_excedente`) |
| Tabela "Lista de compras" | ds_risco | filtro classe prevista ≠ baixo; ordem `nr_ordem_risco_previsto`, `vl_venda_em_risco_14d` desc; colunas produto, CD, fornecedor, qtd sugerida, R$, próxima entrega, motivo |
| Tabela "Transferências recomendadas" | ds_transferencias | `ds_recomendacao`, `qtd_transferivel`, `vl_compra_evitada` |

---

### Detalhes que fazem diferença na apresentação
- Título de cada página começa com o número do capítulo (1 a 5): a banca segue a ordem.
- Os `{valores}` do texto: escreva os números reais depois de rodar os checkpoints (o widget de texto é estático).
  Só os counters são dinâmicos — por isso cada frase tem um counter que a prova logo abaixo.
- Cores consistentes: alto = vermelho, médio = âmbar, baixo = cinza (Widget → Color → por valor).
- Formato R$: Format → Currency → BRL; números com separador de milhar.
- Publicar com credenciais incorporadas (Share data permission) e manter a tarefa `atualizar_dashboard` no Job.
- Validação: os counters de R$ devem bater com o PASSO 6c do `sql/06_ml_previsao_demanda.sql`.
