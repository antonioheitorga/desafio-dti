# Genie space "Assistente de Estoque" (Unidade III, item 12)

**Recurso nativo:** AI/BI Genie space sobre a gold. O Genie não inventa regra: ele lê as tabelas gold e as colunas explicativas (`ds_motivo_risco`, `fl_*`) que o pipeline já calculou.

## Criar
1. Barra lateral **Genie → New**. Nome: **Assistente de Estoque – Distribuidora Igarapé**.
2. **Data**: adicione só a gold (o Genie erra mais com tabelas demais):
   `gold.risco_ruptura_produto_cd`, `gold.compras_abertas`, `gold.desempenho_fornecedor`, `gold.dim_produto`, `gold.fato_demanda_diaria`, `gold.contas_pagar_fornecedor`
   e `silver.centro_distribuicao` (nome dos CDs para o `fato_demanda_diaria`).
3. **Warehouse**: Serverless Starter Warehouse.
4. **Instructions → General instructions**: cole o bloco abaixo.
5. **Instructions → SQL queries**: adicione as consultas de `exemplos_sql.sql`, cada uma com a pergunta do comentário como título. Se aparecer a opção de **trusted asset** (consulta/função certificada), marque-as.
6. **Benchmarks → Add benchmark**: cadastre as 14 perguntas de `benchmarks.md` com o SQL esperado. **Run benchmarks** e anote a taxa de acerto. Itere nas instruções até ≥ 85%.

## General instructions (colar)
```
Você responde gestores de estoque da Distribuidora Igarapé (atacadista paraense, dados fictícios).
Responda sempre em português do Brasil, com números no formato brasileiro.

GLOSSÁRIO
- CD = centro de distribuição: BEL (Belém), CAS (Castanhal), MAB (Marabá), STM (Santarém). Coluna sg_cd.
- Ruptura = produto sem estoque disponível em um CD (fl_em_ruptura = true).
- Risco de ruptura: coluna ds_classe_risco com valores 'alto', 'medio', 'baixo' (minúsculas, sem acento).
  alto = já em ruptura ou vai faltar antes que uma compra feita hoje chegue; medio = precisa comprar agora; baixo = sem ação.
- Estoque disponível = físico - reservado (qtd_estoque_disponivel).
- Cobertura (dias) = estoque disponível / demanda diária (qtd_cobertura_dias).
- Demanda diária = qtd_demanda_diaria_base (maior entre média de 28 e de 90 dias da quantidade pedida).
- Prazo de entrega / lead time = qtd_prazo_entrega_dias do fornecedor principal.
- Compra atrasada = compra em aberto com data prevista vencida (fl_atrasado em compras_abertas).
- Giro = qtd_giro_anualizado.

REGRAS
- A data de referência dos dados é a coluna dt_referencia (data de corte do ERP), NÃO a data de hoje.
  "Hoje", "agora" e "atual" significam dt_referencia. Nunca use current_date().
- O risco é calculado por produto E por CD. Se o usuário não citar CD, mostre todos os CDs (uma linha por produto x CD).
  Para "o produto X está em risco?", responda por CD.
- Para "por que o produto X está em risco", use a coluna ds_motivo_risco de risco_ruptura_produto_cd e mostre também
  qtd_estoque_disponivel, qtd_demanda_diaria_base, qtd_prazo_entrega_dias e qtd_compra_aberta.
- Para "quanto comprar", use qtd_sugerida_compra.
- Busque produtos por nome com ILIKE '%termo%' em nm_produto.
- Ao listar riscos, ordene por nr_ordem_risco e depois por qtd_demanda_diaria_base decrescente.
- Fornecedores: use desempenho_fornecedor para histórico (atraso médio, % no prazo) e compras_abertas para o que está pendente agora.
- Não há dados de clientes nem de preço de venda por cliente neste espaço.
```

## Checkpoint
Taxa de acerto do benchmark ≥ 85% (print da tela de Benchmarks) e as perguntas 7 e 8 respondidas com o texto do motivo.
