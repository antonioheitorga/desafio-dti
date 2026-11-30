# Perguntas do gestor de estoque (Unidade I, item 3) = benchmarks do Genie (item 12)

Cada pergunta tem o SQL de referência (resposta esperada). Cadastrar em **Benchmarks → Add benchmark**.

| # | Pergunta | SQL esperado |
|---|---|---|
| 1 | Quantos produtos estão em risco alto de ruptura? | `SELECT count(*) FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE ds_classe_risco = 'alto'` |
| 2 | Quais produtos já estão sem estoque em Belém? | `SELECT nm_produto FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE sg_cd = 'BEL' AND fl_em_ruptura` |
| 3 | Qual CD tem mais produtos em risco alto? | `SELECT sg_cd, count(*) n FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE ds_classe_risco = 'alto' GROUP BY sg_cd ORDER BY n DESC LIMIT 1` |
| 4 | Quais categorias concentram mais risco alto? | `SELECT nm_categoria, count(*) n FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE ds_classe_risco = 'alto' GROUP BY nm_categoria ORDER BY n DESC` |
| 5 | Qual o estoque disponível e a cobertura em dias do Leite Condensado Vila Nobre 395g em cada CD? | `SELECT sg_cd, qtd_estoque_disponivel, qtd_cobertura_dias FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE nm_produto ILIKE '%Leite Condensado Vila Nobre 395g%'` |
| 6 | Quanto devo comprar de Feijão Carioca Tipo 1 Primeira Mesa 1kg para Belém? | `SELECT qtd_sugerida_compra FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE nm_produto ILIKE '%Feijão Carioca Tipo 1 Primeira Mesa 1kg%' AND sg_cd = 'BEL'` |
| 7 | Por que o Sabonete em Barra Aveia Fresquinha 90g está em risco alto em Belém? | `SELECT ds_motivo_risco FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE nm_produto ILIKE '%Sabonete em Barra Aveia Fresquinha%' AND sg_cd = 'BEL'` |
| 8 | Por que o Copo Descartável Lumi 300ml está em risco se a sugestão de compra é pequena? | `SELECT ds_motivo_risco, qtd_compra_aberta, dt_proxima_entrega_no_prazo, qtd_sugerida_compra FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE nm_produto ILIKE '%Copo Descartável Lumi 300ml%' AND sg_cd = 'BEL'` |
| 9 | Quantos itens de compra estão atrasados? | `SELECT count(*) FROM desafio_estoque.gold.compras_abertas WHERE fl_atrasado` |
| 10 | Quais os 5 fornecedores com pior pontualidade? | `SELECT nm_fornecedor, pc_itens_no_prazo FROM desafio_estoque.gold.desempenho_fornecedor WHERE nr_itens_recebidos >= 20 ORDER BY pc_itens_no_prazo ASC LIMIT 5` |
| 11 | O que chega de compras nos próximos 7 dias? | `SELECT c.cd_pedido_compra, c.nm_fornecedor, c.sg_cd, c.dt_prevista_entrega, c.qtd_a_receber FROM desafio_estoque.gold.compras_abertas c WHERE NOT c.fl_atrasado AND c.dt_prevista_entrega <= date_add(c.dt_referencia, 7) ORDER BY c.dt_prevista_entrega` |
| 12 | Quanto devemos aos fornecedores e quanto está vencido? | `SELECT sum(vl_em_aberto), sum(vl_vencido) FROM desafio_estoque.gold.contas_pagar_fornecedor` |
| 13 | Quais produtos tiveram a demanda acelerando no último mês? | `SELECT nm_produto, sg_cd, qtd_demanda_media_28d, qtd_demanda_media_90d FROM desafio_estoque.gold.risco_ruptura_produto_cd WHERE fl_demanda_acelerando ORDER BY qtd_demanda_media_28d / qtd_demanda_media_90d DESC` |
| 14 | Quais produtos em falta em algum CD têm estoque sobrando em outro? | consulta "Onde tem estoque sobrando..." de `exemplos_sql.sql` |
