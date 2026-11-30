# Registro de decisões (ADR)

Formato curto: contexto → decisão → consequência.

| # | Decisão | Por quê | Consequência |
|---|---|---|---|
| 001 | Catálogo próprio `desafio_estoque` (e não `workspace`) | Isola o projeto; o Free Edition permitiu `CREATE CATALOG` | Schemas `raw`, `bronze`, `silver`, `gold`, `ml` dentro dele |
| 002 | Volume com uma pasta por **lote** (`erp/carga=AAAA-MM-DD/<tabela>.parquet`) | Upload simples (um lote = uma pasta) e lote reconhecido como coluna `carga` | Bronze filtra por nome de arquivo (`pathGlobFilter`); gatilho de chegada de arquivo vigia a raiz `erp/` |
| 003 | Bronze com nomes do Odoo (inglês); nomes em português a partir da silver | Bronze espelha a origem | Rastreabilidade direta com o dicionário da dti |
| 004 | `timestampNtz` habilitado na bronze, sem converter datas | Fidelidade à origem (Odoo grava UTC sem fuso) | Conversão para `America/Belem` acontece só na silver |
| 005 | AUTO CDC também nas tabelas de movimento, não só nos cadastros | Cada lote é uma foto; o mesmo id volta com outro estado | Upsert por id resolve mudanças de estado e elimina os 2.565 ids duplicados |
| 006 | AUTO CDC sobre snapshots, sem `FROM SNAPSHOT` | A variante de snapshot é só Python; o Odoo arquiva em vez de apagar | Exclusões não são propagadas; aceitável porque não há exclusão física na origem |
| 007 | `saldo_estoque` como materialized view do último lote | Saldo que some no lote seguinte = estoque zero | Não usa CDC; sempre a foto mais recente |
| 008 | SCD 2 só em `fornecedor_produto` | Prazo e preço de fornecedor entram no ponto de reposição | Histórico de versões com `__START_AT`/`__END_AT` |
| 009 | Quantidade negativa no `stock_move`: `abs()` + flag, não descarte | Nas 58 vendas, o valor absoluto bate com `qty_delivered` (sinal trocado) | Demanda real preservada; expectation `WARN` mede os 71 casos |
| 010 | Movimento sem produto: `DROP`, sem recuperação | Código no texto se repete entre variantes arquivadas (erraria 3 casos) | 90 linhas descartadas (0,005% do volume), registradas no event log |
| 011 | Demanda = quantidade **pedida** em vendas confirmadas | A entregue esconde a demanda perdida justamente na ruptura | Risco não subestimado onde já faltou estoque |
| 012 | Risco por **produto × CD** | Estoque de um CD não atende outro no mesmo dia | 106 de 613 produtos parecem seguros somados e estão em falta em algum CD |
| 013 | Data de referência = corte do lote, nunca `current_date()` | O ERP só conhece o que houve até o corte | Gold, dashboard e Genie usam `dt_referencia` |
| 014 | Demanda base = maior entre médias de 28 e 90 dias | Perder uma ruptura custa mais que um alarme a mais | Classe de risco conservadora |
| 015 | Motivo do risco em texto (`ds_motivo_risco`) + flags por motivo na gold | Dashboard e Genie leem a explicação pronta, verificável | Genie não deduz regra; só consulta colunas |
| 016 | Função UC `gold.fmt_numero_br` para números no padrão brasileiro | Mesma formatação em pipeline, dashboard e Genie | Regra num lugar só |
| 017 | Pipeline transforma; Job decide (`checar_qualidade` lê o event log e falha acima de `limite_descarte`) | Separação de responsabilidades | Lote ruim é barrado antes do dashboard; correção via Repair run |
| 018 | Gatilho de chegada de arquivo **pausado** fora das demos | Cota diária do Free Edition | Run now no dia a dia; Resume na demo |
| 019 | Gold autossuficiente (`sg_cd`/`nm_cd` em `fato_demanda_diaria`) | Consumidores não devem descer à silver | Genie e dashboard leem só gold |
| 020 | Genie restrito às 6 tabelas gold | Menos tabelas = mais acerto; nenhuma PII exposta | `parceiro` e `usuario` fora do alcance do assistente |
| 021 | Dados pessoais anonimizados **na silver** (transformação), não só mascarados na leitura | Requisito da dti: "mascare ou anonimize na camada intermediária"; todos os 102 parceiros usados em compras e financeiro são empresas | Pessoa física vira "Pessoa &lt;id&gt;", documento vira hash SHA-256 (duplicados seguem detectáveis), contato e endereço não passam; expectation `FAIL` garante que nenhuma pessoa física saia com nome |
| 022 | Acesso por camada com `GRANT`: consumidores leem só a gold; bronze (dado original) só o dono | Menor privilégio; dashboard e Genie já leem só gold | PII original fica isolada na bronze, marcada com tags `pii` por coluna |
| 023 | Column masks do UC (`MASK`) não aplicadas por ora | Máscara em tabela que o próprio pipeline lê também mascara a leitura do pipeline e exige declarar o schema completo da tabela; risco de quebrar a gold antes da apresentação | Próximo passo: mask na bronze `res_partner` com exceção para o usuário do pipeline, após teste isolado |
