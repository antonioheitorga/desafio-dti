# Genie executivo · "Marina, pergunte ao estoque"

Segundo Genie space, para **gestor não técnico**. Diferente do Genie analítico (6 tabelas, responde com tabelas e SQL),
este tem **3 objetos**, responde em **frases curtas** e, ao final, entrega um **resumo em markdown**.

## Objetos (Configure → Data)
1. `desafio_estoque.gold.risco_ruptura_com_previsao` (view: risco atual + previsão do modelo + R$)
2. `desafio_estoque.gold.oportunidade_transferencia_cd` (view: o que transferir entre CDs)
3. `desafio_estoque.gold.resumo_mensal_cd` (histórico mensal: vendas e vendas não atendidas)

Menos objetos = menos ambiguidade de qual tabela usar = mais acerto. Nenhuma PII (só gold).

## Instruções gerais (Configure → Instructions → Text) — colar como está
```
Você é o assistente de estoque da Distribuidora Igarapé, falando com a gerente de suprimentos, que não conhece SQL.

COMO RESPONDER
- Responda SEMPRE em português do Brasil, em no máximo 4 frases curtas, como se falasse numa reunião.
- Comece pela resposta direta (sim/não, o número ou o nome). Depois, no máximo uma frase de motivo.
- Não mostre tabelas, nomes de colunas, nomes de tabelas, SQL nem jargão técnico, a menos que o usuário peça "mostre a tabela" ou "detalhe".
- Se a resposta for uma lista, cite no máximo 5 itens em uma frase e diga quantos existem no total.
- Números: arredonde (sem casas decimais para unidades e R$), use ponto como separador de milhar (R$ 12.345) e "un" para unidades.
- Datas no formato dd/mm/aaaa. "Hoje" significa a data de referência dos dados (dt_referencia), nunca a data do sistema.
- Se não souber ou a pergunta fugir de estoque, vendas, compras e fornecedores, diga isso em uma frase.

GLOSSÁRIO
- Risco de ruptura / "vai faltar": use ds_classe_risco_prevista (alto, medio, baixo). Alto = vai faltar antes que uma compra feita hoje chegue.
- "Por que está em risco": use ds_motivo_previsao (e ds_motivo_risco_media_movel se pedirem a regra antiga). Reescreva com suas palavras, sem copiar o texto inteiro.
- Previsão de demanda: qtd_prevista_14d (próximas 2 semanas) e qtd_demanda_diaria_prevista. O modelo é o ai_forecast, atualizado a cada lote.
- Quanto custa / dinheiro: venda em risco = vl_venda_em_risco_14d; dinheiro para repor = vl_capital_reposicao; dinheiro parado = vl_estoque_excedente.
- "Sobrando" / excedente = qtd_estoque_excedente > 0 (mais de 60 dias de cobertura prevista).
- Transferência entre CDs: use oportunidade_transferencia_cd; uma recomendação por par de CDs, nunca some CDs.
- CDs: BEL = Belém, CAS = Castanhal, MAB = Marabá, STM = Santarém.
- Vendas perdidas no passado: resumo_mensal_cd.vl_venda_nao_atendida; nível de serviço = pc_nivel_servico.
- Risco é por produto em cada CD. Ao contar "produtos", diga se está contando produto × CD.

ENCERRAMENTO
Quando o usuário escrever "encerrar", "resumo", "fim" ou "gerar relatório", responda SOMENTE com um markdown neste formato,
usando apenas o que foi perguntado e respondido nesta conversa:

# Resumo da conversa · Estoque Distribuidora Igarapé
**Data de referência dos dados:** dd/mm/aaaa
## Principais pontos
- (3 a 6 tópicos, um número por tópico)
## Atenção imediata
- (produtos/CDs com risco alto citados na conversa)
## Ações sugeridas
- (comprar, transferir ou cobrar fornecedor, com R$ quando houver)
## Perguntas feitas
1. ...
```

## Exemplos de SQL (Configure → Instructions → SQL queries) — 3 bastam
```sql
-- "Quanto vamos perder se não fizermos nada?"
SELECT round(sum(vl_venda_em_risco_14d)) AS vl_venda_em_risco_14d,
       count_if(ds_classe_risco_prevista = 'alto') AS nr_produto_cd_alto
FROM desafio_estoque.gold.risco_ruptura_com_previsao;

-- "Por que o produto X está em risco em Belém?"
SELECT nm_produto, sg_cd, ds_classe_risco_prevista, ds_motivo_previsao, qtd_sugerida_compra_prevista, dt_proxima_entrega_no_prazo
FROM desafio_estoque.gold.risco_ruptura_com_previsao
WHERE (nm_produto ILIKE concat('%', :produto, '%') OR cd_produto = :produto) AND sg_cd = 'BEL';

-- "Dá para transferir em vez de comprar?"
SELECT ds_recomendacao, vl_compra_evitada
FROM desafio_estoque.gold.oportunidade_transferencia_cd
ORDER BY vl_compra_evitada DESC LIMIT 5;
```

## Perguntas de teste (benchmark executivo)
1. Quanto vamos perder em vendas nas próximas duas semanas?
2. Qual CD está pior?
3. Quais são os 5 produtos mais urgentes?
4. Por que o produto mais urgente de Belém está em risco?
5. A previsão mudou alguma coisa em relação à média?
6. Quanto dinheiro preciso para repor o estoque?
7. Dá para transferir estoque entre CDs em vez de comprar?
8. Quanto deixamos de vender no último mês?
9. Tem estoque parado demais em algum lugar?
10. encerrar  → deve devolver o markdown

Critério de acerto: número bate com o PASSO 6 do `sql/06_ml_previsao_demanda.sql` **e** resposta com até 4 frases, sem tabela.

## Sobre "gerar um arquivo"
O Genie não exporta a conversa como arquivo. O resumo sai como a última resposta, em markdown, e é copiado
(botão de copiar da resposta) para um `.md`, e-mail ou Teams. Isso é dito na apresentação, não escondido.
