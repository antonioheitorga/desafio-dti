# Inventário da base e achados de qualidade (Unidade I, item 1)

Base: extração do ERP (formato Odoo 19 Community) da **Distribuidora Igarapé Ltda.**, fictícia.
Período 01/01/2023 a 30/09/2026 23h59 (Belém). 4 CDs: BEL, CAS, MAB, STM. 21 tabelas em Parquet.
Perfil feito em 07/11/2026 com DuckDB sobre os arquivos originais.

## Tabelas por módulo

| Módulo | Tabela | Linhas | Papel no projeto |
|---|---|---:|---|
| Cadastros | product_product | 678 | variante (id usado em TODAS as transações) |
| | product_template | 669 | nome (JSON), categoria, tipo, unidade |
| | product_category | 18 | hierarquia (complete_name) |
| | product_supplierinfo | 819 | **lead time (`delay`, 1–22 dias, média 9)**, fornecedor principal (`sequence`) |
| | res_partner | 9.767 | clientes, fornecedores, contatos (PII) |
| | res_users | 29 | vendedores/compradores (`login` = PII) |
| | uom_uom, res_country_state | 6 / 27 | apoio |
| Estoque | stock_move | 1.718.091 | **núcleo**: movimentações, demanda realizada |
| | stock_quant | 1.919 | saldo físico e reservado no corte |
| | stock_warehouse_orderpoint | 2.011 | min/max do ERP (comparar com nosso ponto de reposição) |
| | stock_location / stock_warehouse / stock_picking_type | 15 / 4 / 12 | natureza do local (`usage`) e CD |
| Compras | purchase_order / purchase_order_line | 54.246 / 145.997 | compras abertas, `date_planned`, atrasos |
| Vendas | sale_order / sale_order_line | 248.073 / 1.565.341 | demanda pedida (giro) |
| Financeiro | account_move / account_move_line / account_payment_term | 227.422 / 267.769 / 9 | contas a pagar (opcional) |

## Armadilhas confirmadas (já descritas no dicionário da dti)

- `product_id` é `product_product.id`. **572 ids de product_product coincidem com um id de template diferente**: o join errado com `product_template.id` não dá erro e gera números errados.
- Timestamps em UTC: converter para `America/Belem` antes de agrupar por dia. Ex.: o último pedido aparece como 01/10/2026 02h55 UTC (30/09 23h55 local).
- Textos em JSON (`name` de template, uom, picking_type, payment_term) → usar `pt_BR`. Custo `standard_price` em JSON `{"1": x}`.
- Cotações não são vendas/compras: SO `draft/sent` = 2.692; PO `draft/sent` = 533.
- `stock_move` só altera estoque com `state='done'` (1.626.311 de 1.718.091).
- 3 produtos de serviço (frete etc.) aparecem em vendas mas não têm estoque.
- 2.476 linhas `line_note` em sale_order_line (sem produto).
- 2.963 linhas de mercadoria com `price_unit = 0` (bonificação: conta como saída de estoque, não como receita).

## Problemas de qualidade encontrados (viram expectations na silver)

| # | Tabela | Problema | Medida | Tratamento proposto |
|---|---|---|---:|---|
| Q1 | stock_move | **ids duplicados** (cópias exatas) | 2.565 ids | deduplicar por `id` na silver |
| Q2 | stock_move | `date` absurda em movimentos done (anos 1970, 2052, 2062, 2206); `create_date` está correta | 88 (26 antes de 2023, 62 depois do corte) | expectation `warn` + corrigir: usar `create_date` quando `date` fora de [31/12/2022, corte] |
| Q3 | stock_move | `quantity` negativa em movimentos done (o padrão do Odoo é sempre positiva) | 71 | `abs()` + `fl_qtd_negativa_origem`: nas 58 vendas, o valor absoluto bate com `qty_delivered` da linha de venda (sinal trocado, venda real) |
| Q4 | stock_quant × stock_move | saldo do quant ≠ soma dos moves done | 71 pares produto×local; 4 sem os moves de Q3 | o saldo atual vem do `stock_quant` (foto oficial do ERP); divergência documentada |
| Q5 | purchase_order_line | **linhas com `qty_received < product_qty` em pedidos com `receipt_status='full'`** (fornecedor entregou a menos e o pedido foi encerrado) | 4.449 linhas | NÃO contar como compra aberta; usar para medir entrega parcial do fornecedor |
| Q6 | res_partner | CPF/CNPJ duplicado (só dígitos) | 104 documentos | sinalizar possível cliente duplicado |
| Q7 | res_partner | nome de cliente repetido | 1.103 nomes | idem (nem todos são duplicata real) |
| Q8 | res_partner | cidade em formatos variados (Belém, BELEM, Belém-PA, "Belém ", …) | 8 variações só para Belém | normalizar (trim, sem acento, remover "-PA") |
| Q9 | res_partner | telefone e CNPJ em formatos mistos | — | normalizar só dígitos (antes do mascaramento) |
| Q11 | stock_move | **`product_id` nulo** (67 vendas, 11 compras recebidas, 6 canceladas, 6 ajustes). Não apareceu no perfil inicial porque `NOT IN` ignora NULL; foi a expectation `produto_preenchido` do pipeline que pegou | 90 movimentos (≈4,4 mil unidades de 60 mi movimentadas, 0,005%) | `DROP ROW` na silver. Recuperar pelo código no `name` foi descartado: 11 códigos de produto se repetem entre variantes arquivadas e a recuperação erraria em 3 casos |
| Q10 | sale_order_line | entrega menor que o pedido em vendas confirmadas | 66.871 linhas | sinal de ruptura histórica (útil como alvo/explicação) |

Sem problemas: sem duplicidade de PK nas demais tabelas, sem linhas de venda órfãs, unidades consistentes entre venda e produto, total de PO bate com a soma das linhas.

## Fatos que mudam o desenho das métricas

- **Compras abertas reais no corte:** pedidos `purchase` com `receipt_status in ('pending','partial')`. São 1.357 linhas, das quais 385 já estão atrasadas (`date_planned` < corte).
- **Demanda:** duas visões possíveis. (a) Pedida, de `sale_order_line.product_uom_qty` em SO `sale`, que inclui o que faltou. (b) Entregue, de `stock_move` internal→customer done menos devoluções. A demanda que o vendedor nem registrou não aparece em nenhuma (limitação a declarar).
- **Fluxos done no stock_move:** internal→customer 1,42 mi (vendas) · supplier→internal 145 mil (compras) · internal→inventory 43 mil (perdas/ajuste) · inventory→internal 9,7 mil (ajuste/saldo inicial) · customer→internal 5,6 mil (devoluções).
- **CD:** usar `stock_location.warehouse_id` do local interno do movimento (o `warehouse_id` do move vem incompleto); para PO, `picking_type_id → stock_picking_type.warehouse_id`.
- **Data de referência** de todo cálculo = 30/09/2026 (não `current_date()`).
- Volume de vendas recente: ~40–47 mil linhas/mês.
