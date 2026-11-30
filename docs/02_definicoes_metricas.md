# Definições de negócio e métricas (Unidade I, item 2)

**Pergunta central:** quais produtos apresentam risco de ruptura nas próximas semanas, em cada centro de distribuição, considerando o giro histórico, o estoque atual e as compras em aberto?

## Decisões

| Decisão | Escolha | Motivo |
|---|---|---|
| Data de referência | data de corte do último lote (`saldo_estoque.dt_referencia`, hoje 30/09/2026) | o ERP só conhece o que aconteceu até o corte; `current_date()` daria resultados errados |
| Demanda | quantidade **pedida** em vendas confirmadas (`st_pedido = sale`) | a quantidade entregue esconde a demanda perdida justamente quando houve ruptura |
| Grão do risco | produto × CD | estoque de um CD não atende outro no mesmo dia; somar esconde rupturas locais (ex.: sabonete com 31 dias de cobertura na empresa e 0 em Belém). 106 de 613 produtos estão nessa situação |
| Horizonte | 14 dias | "próximas semanas"; parâmetro único na gold |
| Nível de serviço | 95% (z = 1,65) | padrão de mercado para estoque de segurança |
| Fuso | America/Belem | o Odoo grava em UTC |

## Métricas (gold.risco_ruptura_produto_cd)

| Métrica | Fórmula |
|---|---|
| Demanda média diária 28d / 90d | soma da demanda na janela ÷ 28 (ou 90); dias sem venda contam como zero |
| Demanda diária base | maior valor entre média 28d e 90d (conservador). Na Unidade IV, substituída pela previsão do modelo |
| Desvio da demanda diária | desvio padrão populacional da demanda diária nos últimos 90 dias (com zeros) |
| Estoque disponível | físico − reservado, somando os locais internos do CD (`stock_quant` do último lote) |
| Cobertura (dias) | estoque disponível ÷ demanda diária base |
| Giro anualizado | (quantidade entregue em 90 dias × 365/90) ÷ estoque físico atual. Limitação: usa o estoque atual como aproximação do estoque médio |
| Compras em aberto | itens de pedidos confirmados com recebimento `pending`/`partial` e saldo a receber > 0 |
| Compra atrasada | compra em aberto com data prevista ≤ data de referência |
| Prazo de entrega (lead time) | `delay` do fornecedor principal vigente (SCD 2, menor prioridade) |
| Estoque de segurança | z × desvio diário × √prazo |
| Ponto de reposição | demanda base × prazo + estoque de segurança |
| Posição de estoque | estoque disponível + compras em aberto |
| Estoque projetado no prazo | disponível + compras que chegam até (referência + prazo) − demanda base × prazo |
| Estoque projetado no horizonte | disponível + compras que chegam até (referência + 14) − demanda base × 14 |
| Quantidade sugerida de compra | máx(ponto de reposição + demanda × 14 − posição de estoque, lote mínimo), só para risco alto/médio |

## Classe de risco

| Classe | Regra | Leitura para o gestor |
|---|---|---|
| **alto** | demanda > 0 e (estoque disponível ≤ 0 **ou** estoque projetado no prazo < 0) | já faltou, ou vai faltar antes que uma compra feita hoje consiga chegar |
| **médio** | demanda > 0 e (posição de estoque < ponto de reposição **ou** projetado no horizonte < estoque de segurança) | ainda dá tempo, mas precisa comprar agora |
| **baixo** | demais casos | sem ação |

Cada motivo também existe isolado em uma coluna `fl_*`, e `ds_motivo_risco` traz a explicação em texto com os números, para o dashboard e o Genie.

## Resultado no lote de 30/09/2026 (esperado)

2.039 combinações produto × CD: **209 alto** (170 já sem estoque), **631 médio**, **1.199 baixo**. 1.357 itens de compra em aberto, 385 atrasados, de 58 fornecedores.
