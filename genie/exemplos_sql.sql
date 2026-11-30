-- Consultas de exemplo para o Genie (Instructions → SQL queries). O título é o comentário.

-- Quais produtos estão em risco alto de ruptura?
SELECT nm_produto, sg_cd, qtd_estoque_disponivel, qtd_cobertura_dias, qtd_prazo_entrega_dias, qtd_sugerida_compra, ds_motivo_risco
FROM desafio_estoque.gold.risco_ruptura_produto_cd
WHERE ds_classe_risco = 'alto'
ORDER BY qtd_demanda_diaria_base DESC;

-- Por que o produto X está em risco?
SELECT nm_produto, sg_cd, ds_classe_risco, ds_motivo_risco, qtd_estoque_disponivel, qtd_demanda_diaria_base,
       qtd_prazo_entrega_dias, nm_fornecedor_principal, qtd_compra_aberta, dt_proxima_entrega_no_prazo
FROM desafio_estoque.gold.risco_ruptura_produto_cd
WHERE nm_produto ILIKE concat('%', :produto, '%')   -- parâmetro do Genie
ORDER BY nr_ordem_risco, sg_cd;

-- Quais compras estão atrasadas e de quais fornecedores?
SELECT c.cd_pedido_compra, c.nm_fornecedor, p.nm_produto, c.sg_cd, c.dt_prevista_entrega, c.qtd_dias_atraso, c.qtd_a_receber
FROM desafio_estoque.gold.compras_abertas c
JOIN desafio_estoque.gold.dim_produto p ON p.id_produto = c.id_produto
WHERE c.fl_atrasado
ORDER BY c.qtd_dias_atraso DESC;

-- Quais fornecedores mais atrasam?
SELECT nm_fornecedor, nr_itens_recebidos, pc_itens_no_prazo, qtd_atraso_medio_dias, pc_itens_entrega_parcial, nr_itens_atrasados_hoje
FROM desafio_estoque.gold.desempenho_fornecedor
WHERE nr_itens_recebidos >= 20
ORDER BY pc_itens_no_prazo ASC
LIMIT 10;

-- Onde tem estoque sobrando de um produto que falta em outro CD?
SELECT f.nm_produto, f.sg_cd AS cd_em_falta, s.sg_cd AS cd_com_sobra,
       s.qtd_estoque_disponivel AS estoque_cd_com_sobra, s.qtd_cobertura_dias AS cobertura_cd_com_sobra
FROM desafio_estoque.gold.risco_ruptura_produto_cd f
JOIN desafio_estoque.gold.risco_ruptura_produto_cd s
  ON s.id_produto = f.id_produto AND s.id_cd <> f.id_cd
WHERE f.ds_classe_risco = 'alto' AND s.ds_classe_risco = 'baixo' AND s.qtd_cobertura_dias > 60
ORDER BY f.qtd_demanda_diaria_base DESC;
