-- Checkpoint do item 6 (gold). Rodar depois do "Run pipeline".
-- Valores esperados calculados de forma independente (DuckDB sobre os Parquet originais).

-- 1) Tamanho das tabelas
SELECT 'dim_produto' t, count(*) n FROM desafio_estoque.gold.dim_produto                       -- 678
UNION ALL SELECT 'fato_demanda_diaria', count(*) FROM desafio_estoque.gold.fato_demanda_diaria  -- 823379
UNION ALL SELECT 'compras_abertas', count(*) FROM desafio_estoque.gold.compras_abertas          -- 1357
UNION ALL SELECT 'risco_ruptura_produto_cd', count(*) FROM desafio_estoque.gold.risco_ruptura_produto_cd  -- 2039
ORDER BY 1;

-- 2) Compras abertas: atrasadas e fornecedores envolvidos
SELECT count(*) AS itens, count_if(fl_atrasado) AS atrasados, count(DISTINCT id_fornecedor) AS fornecedores
FROM desafio_estoque.gold.compras_abertas;                          -- 1357 | 385 | 58

-- 3) Distribuição do risco
SELECT ds_classe_risco, count(*) AS produtos_cd, count_if(fl_em_ruptura) AS ja_em_ruptura
FROM desafio_estoque.gold.risco_ruptura_produto_cd
GROUP BY 1 ORDER BY 1;                                              -- alto 209 (170) | baixo 1199 (0) | medio 631 (0)

-- 4) O exemplo do sabonete: mesma mercadoria, risco diferente em cada CD
SELECT sg_cd, ds_classe_risco, qtd_estoque_disponivel, qtd_demanda_diaria_base, qtd_cobertura_dias, ds_motivo_risco
FROM desafio_estoque.gold.risco_ruptura_produto_cd
WHERE nm_produto LIKE 'Sabonete em Barra Aveia Fresquinha%'
ORDER BY sg_cd;                                                     -- BEL alto | CAS alto | MAB medio | STM baixo

-- 5) Todo risco alto/médio tem motivo em texto (pré-requisito do Genie)
SELECT count(*) FROM desafio_estoque.gold.risco_ruptura_produto_cd
WHERE ds_classe_risco <> 'baixo' AND ds_motivo_risco IS NULL;       -- 0

-- 6) Prova cruzada silver x gold: estoque disponível total bate com a silver
SELECT
  (SELECT sum(qtd_estoque_disponivel) FROM desafio_estoque.gold.risco_ruptura_produto_cd) AS gold,
  (SELECT sum(s.qtd_estoque_disponivel) FROM desafio_estoque.silver.saldo_estoque s
     JOIN desafio_estoque.silver.local_estoque l ON l.id_local = s.id_local AND l.tp_uso_local = 'internal') AS silver;  -- iguais

-- 7) Amostra para leitura: os 10 riscos altos de maior demanda
SELECT nm_produto, sg_cd, qtd_estoque_disponivel, qtd_demanda_diaria_base, qtd_prazo_entrega_dias, qtd_sugerida_compra, ds_motivo_risco
FROM desafio_estoque.gold.risco_ruptura_produto_cd
WHERE ds_classe_risco = 'alto'
ORDER BY qtd_demanda_diaria_base DESC
LIMIT 10;
