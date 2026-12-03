<div align="center">

# 📦 Giro de Estoque e Ruptura

### Lakehouse no Databricks que antecipa **quais produtos vão faltar, em qual centro de distribuição, e o que fazer**

*Desafio dti digital × Databricks · CESUPA 2026.2*

<br>

![Databricks](https://img.shields.io/badge/Databricks-Free_Edition-FF3621?style=for-the-badge&logo=databricks&logoColor=white)
![SQL](https://img.shields.io/badge/SQL-Lakeflow_Declarative-4479A1?style=for-the-badge&logo=databricks&logoColor=white)
![Python](https://img.shields.io/badge/Python-Notebook-3776AB?style=for-the-badge&logo=python&logoColor=white)
![Delta Lake](https://img.shields.io/badge/Delta_Lake-Unity_Catalog-00ADD4?style=for-the-badge&logo=delta&logoColor=white)

![Status](https://img.shields.io/badge/status-concluído-success?style=flat-square)
![LGPD](https://img.shields.io/badge/LGPD-PII_anonimizada-blueviolet?style=flat-square)
![ADRs](https://img.shields.io/badge/ADRs-31_decisões-informational?style=flat-square)
![Dados](https://img.shields.io/badge/dados-100%25_fictícios-lightgrey?style=flat-square)

[Visão geral](#-visão-geral) •
[Resultados](#-resultados) •
[Arquitetura](#%EF%B8%8F-arquitetura) •
[Previsão de demanda](#-previsão-de-demanda) •
[Como executar](#-como-executar) •
[Documentação](#-documentação)

</div>

---

## 📋 Sumário

- [Visão geral](#-visão-geral)
- [Resultados](#-resultados)
- [Arquitetura](#%EF%B8%8F-arquitetura)
- [O que cada camada resolve](#-o-que-cada-camada-resolve)
- [Orquestração](#-orquestração)
- [Previsão de demanda](#-previsão-de-demanda)
- [Consumo: Dashboard e Genie](#-consumo-dashboard-e-genie)
- [Agente Genie: Analista de Estoque](#-agente-genie-analista-de-estoque)
- [Privacidade (LGPD)](#-privacidade-lgpd)
- [Stack](#-stack)
- [Estrutura do repositório](#-estrutura-do-repositório)
- [Como executar](#-como-executar)
- [Documentação](#-documentação)
- [Autores](#-autores)

---

## 🎯 Visão geral

A **Distribuidora Igarapé** é uma atacadista paraense fictícia com **4 centros de distribuição** (Belém, Castanhal, Marabá e Santarém). A partir de uma extração do seu ERP (formato **Odoo 19**, jan/2023 a 30/09/2026), este projeto responde a uma pergunta de negócio:

> **Quais produtos apresentam risco de ruptura nas próximas semanas, em cada centro de distribuição, considerando o giro histórico, o estoque atual e as compras em aberto?**

Para isso, construí um lakehouse completo usando apenas recursos nativos do Databricks:

- ✅ **Ingestão incremental** de lotes do ERP com Auto Loader
- ✅ **Pipeline medalhão** (bronze → silver → gold) em SQL declarativo, com expectations de qualidade
- ✅ **Classe de risco explicável** por produto × CD, com motivo em texto e quantidade sugerida de compra
- ✅ **Orquestração orientada a eventos**, que barra lotes ruins antes de chegarem ao dashboard
- ✅ **Previsão de demanda** com `ai_forecast`, validada por backtest contra a regra atual
- ✅ **Dashboard AI/BI** em formato storytelling e **assistentes Genie** (operacional, executivo e um agente de análise)
- ✅ **Anonimização de PII** na camada intermediária, conforme a LGPD

> [!NOTE]
> **Todos os dados são fictícios** e foram fornecidos pela dti. Os arquivos de dados **não fazem parte deste repositório**: ficam em um Volume do Unity Catalog.

---

## 📊 Resultados

Lote de referência: **30/09/2026**

<div align="center">

| 🔢 Produto × CD avaliados | 🔴 Risco alto | 🟠 Risco médio | 🟢 Risco baixo |
|:---:|:---:|:---:|:---:|
| **2.039** | **209**<br><sub>170 já sem estoque</sub> | **631** | **1.199** |

| 🧾 Itens de compra em aberto | ⏰ Atrasados | 🏭 Fornecedores |
|:---:|:---:|:---:|
| **1.357** | **385** | **58** |

</div>

**Destaques da análise:**

- 🔍 **106 de 613 produtos** parecem seguros quando o estoque é somado na empresa, mas estão em falta em algum CD. Por isso o risco é calculado por **produto × CD**.
- 🧹 A silver eliminou **2.565 ids duplicados**, corrigiu **88 datas absurdas** e **71 sinais trocados**, e descartou **90 movimentos sem produto**. Tudo medido no event log.
- 📈 A previsão combinada reduziu o **viés de +8,5% para +0,9%** em relação à média móvel, com WAPE praticamente igual (veja [Previsão de demanda](#-previsão-de-demanda)).

---

## 🏗️ Arquitetura

```mermaid
flowchart LR
    ERP[("🗄️ ERP Odoo<br/>Parquet")] --> VOL["📁 Volume UC<br/><code>raw/erp/carga=AAAA-MM-DD/</code>"]

    subgraph PIPE["⚙️ Lakeflow Declarative Pipeline · pipeline_estoque"]
        direction LR
        B["🥉 Bronze<br/>21 streaming tables<br/>Auto Loader"]
        S["🥈 Silver<br/>20 streaming tables + 1 MV<br/>AUTO CDC · 36 expectations"]
        G["🥇 Gold<br/>7 materialized views"]
        M["🤖 ML<br/>serie_demanda_semanal"]
        B --> S --> G --> M
    end

    VOL --> B
    M --> F["🔮 prever_demanda<br/>ai_forecast"]
    F --> V["👁️ Views gold<br/>risco com previsão"]
    G --> V

    V --> D["📊 AI/BI Dashboard"]
    V --> GE["💬 Genie"]
```

| Camada | Recurso nativo | Destaques |
|---|---|---|
| **Raw** | Volume do Unity Catalog | Uma pasta por lote; Parquet exatamente como veio do ERP |
| **Bronze** | Streaming tables + Auto Loader | Incremental de verdade (a 2ª execução escreve 0 linhas); `_arquivo_origem` liga a linhagem ao arquivo |
| **Silver** | AUTO CDC + expectations | SCD 1 nos cadastros e movimentos, SCD 2 em `fornecedor_produto`; fuso `America/Belem`; nomes em português |
| **Gold** | Materialized views | Risco, compras abertas, demanda diária, fornecedores, contas a pagar e resumo mensal em R$ |
| **ML** | MV + tarefa SQL do Job | Série semanal sem buracos → previsão das próximas 4 semanas, uma "foto" por lote |
| **Consumo** | AI/BI Dashboard, Genie | Lê apenas a gold; dashboard validado contra a silver |

---

## 🧩 O que cada camada resolve

<details>
<summary><b>🥉 Bronze: fidelidade à origem</b></summary>

<br>

- 21 streaming tables com `read_files` (Auto Loader), uma por tabela do ERP
- Nomes do Odoo preservados (em inglês) para rastreabilidade com o dicionário da dti
- `timestampNtz` sem conversão: o Odoo grava em UTC sem fuso
- Colunas técnicas de linhagem: arquivo de origem e data de ingestão

</details>

<details>
<summary><b>🥈 Silver: qualidade e padronização</b></summary>

<br>

- **AUTO CDC** também nas tabelas de movimento: cada lote é uma foto, e o mesmo id volta com outro estado
- **36 expectations** com `WARN`, `DROP` e `FAIL`, conforme a gravidade de cada problema
- Quantidades negativas viram `abs()` + flag (o valor absoluto confere com `qty_delivered`)
- Conversão de fuso para `America/Belem` e nomes de colunas em português
- PII anonimizada aqui (veja [Privacidade](#-privacidade-lgpd))

</details>

<details>
<summary><b>🥇 Gold: métricas de negócio prontas para consumo</b></summary>

<br>

A tabela central é `gold.risco_ruptura_produto_cd`:

| Métrica | Fórmula |
|---|---|
| Demanda diária base | maior valor entre as médias de 28 e 90 dias (conservador) |
| Estoque de segurança | z (95% → 1,65) × desvio diário × √prazo |
| Ponto de reposição | demanda base × prazo + estoque de segurança |
| Estoque projetado | disponível + compras que chegam no prazo − demanda base × prazo |
| Quantidade sugerida | máx(ponto de reposição + demanda × 14 − posição de estoque, lote mínimo) |

**Classe de risco:**

| Classe | Regra | Leitura para o gestor |
|---|---|---|
| 🔴 **Alto** | estoque disponível ≤ 0 **ou** projetado no prazo < 0 | já faltou, ou vai faltar antes que uma compra feita hoje chegue |
| 🟠 **Médio** | posição < ponto de reposição **ou** projetado no horizonte < estoque de segurança | ainda dá tempo, mas precisa comprar agora |
| 🟢 **Baixo** | demais casos | sem ação |

Cada motivo também existe isolado em colunas `fl_*`, e `ds_motivo_risco` traz a explicação em texto com os números.

</details>

---

## 🔄 Orquestração

O **pipeline transforma**; o **Job decide quando roda e se o lote passa**.

```mermaid
flowchart LR
    T(["📥 Chegada de arquivo<br/>no Volume"]) --> R["receber_lote"]
    R --> C{"lote_novo?"}
    C -- "false" --> X(["⏹️ fim"])
    C -- "true" --> P["atualizar_pipeline"]
    P --> Q["checar_qualidade<br/><sub>descarte ≤ 5%</sub>"]
    Q --> F["prever_demanda"]
    F --> D["atualizar_dashboard"]
    Q -. "❌ lote reprovado" .-> E(["📧 alerta + Repair run"])
```

- **If/else** a partir de um task value (`novo_lote`)
- **Retries** nas tarefas sujeitas a falhas transitórias do serverless
- **`checar_qualidade`** lê o event log e falha com `raise_error` se algum flow descartar mais que `limite_descarte`
- **Repair run testado** com um lote propositalmente ruim (40% dos movimentos sem produto): o Job falha, a origem corrige, e o reparo reexecuta só as tarefas necessárias

---

## 🔮 Previsão de demanda

A previsão roda com `ai_forecast` em uma **tarefa SQL do Job**, já que a função exige SQL warehouse e não roda dentro do pipeline. O pipeline só prepara a série (`ml.serie_demanda_semanal`): semanas fechadas na data de referência, zeros explícitos e início na primeira semana com venda.

**Backtest de 4 semanas** contra a regra atual (média móvel da gold):

| Modelo | WAPE | Viés |
|---|:---:|:---:|
| `ai_forecast` puro | 51,2% | −6,7% |
| Média móvel (baseline) | **44,3%** | +8,5% |
| **Combinado (produção)** | 45,3% | **+0,9%** |

> [!IMPORTANT]
> O modelo sozinho perdeu em todos os CDs e errava **para menos**, o que é perigoso quando o objetivo é evitar ruptura. A combinação empata no WAPE e praticamente zera o viés. Mesmo assim, a **classe oficial de risco continua pela média móvel**, que é auditável. A previsão aparece lado a lado em `gold.risco_ruptura_com_previsao`.

Salvaguardas aplicadas: teto de 1,5 × a maior semana da série, e séries com menos de 8 semanas ficam com a média móvel. O teto levou o WAPE geral de 6.752% para 52,9%, e cortar os zeros anteriores ao lançamento dos produtos levou a 51,2% (ADR 030).

---

## 📈 Consumo: Dashboard e Genie

### 📊 Dashboards

Todos os dashboards são **AI/BI Dashboards** que leem apenas a camada gold e são atualizados pelo Job a cada lote.

| Dashboard | Páginas | Foco |
|---|---|---|
| **Risco de Ruptura** | Visão geral · Compras e fornecedores · Demanda | Versão técnica original ([`Risco de Ruptura.lvdash.json`](dashboard/Risco%20de%20Ruptura.lvdash.json)) |
| **Risco de Ruptura · Melhorado** | Visão Geral · Compras e fornecedores · Demanda | Prioridade de reposição por produto × CD, com motivo e quantidade a comprar |
| **Risco de Ruptura · Atualizado** | Visão Geral · Fornecedores · CDs e Demanda | Ações recomendadas ordenadas por risco e giro, com risco médio na mesma lista |
| **Estoque que vende** (storytelling) | 5 capítulos | O problema, onde dói, por quê, o que vem aí (previsão) e o que fazer ([guia](dashboard/README_dashboard_storytelling.md)) |

As versões Melhorado e Atualizado abrem com os mesmos indicadores: **170** em ruptura agora, **209** em risco alto, **631** em risco médio e **169** em risco com compra atrasada.

<details>
<summary><b>🖼️ Ver prints</b></summary>

<br>

**Risco de Ruptura · Melhorado**

![Dashboard Risco de Ruptura Melhorado](docs/img/dashboard-risco-melhorado.png)

**Risco de Ruptura · Atualizado**

![Dashboard Risco de Ruptura Atualizado](docs/img/dashboard-risco-atualizado.png)

</details>

### 💬 Genie e demais produtos

| Produto | Descrição |
|---|---|
| **💬 Genie "Assistente de Estoque"** | Restrito às tabelas gold, com glossário, consultas de exemplo e **14 perguntas de benchmark** |
| **💬 Genie executivo** | 3 objetos e respostas curtas, com resumo final em markdown para o gestor |
| **🤖 Agente "Analista de Estoque"** | Genie em modo Agent que cruza a regra atual (média móvel da gold) com a previsão do modelo de ML ([detalhes abaixo](#-agente-genie-analista-de-estoque)) |

O dashboard foi **validado contra a silver** (170 combinações sem estoque / 385 compras atrasadas / 542.282,5 unidades em estoque disponível) com as consultas de `dashboard/validacao_dashboard.sql`.

---

## 🤖 Agente Genie: Analista de Estoque

Um espaço Genie em modo **Agent** que conversa com o gestor em linguagem natural sobre risco de ruptura, **previsão de demanda do modelo de ML**, compras e fornecedores. É a ponte entre o modelo e quem toma a decisão: o gestor não precisa abrir tabelas nem saber SQL.

> *"Responde em linguagem natural sobre risco de ruptura, previsão de demanda (modelo de ML), compras e fornecedores da Distribuidora Igarapé. Digite **encerrar** para receber o relatório da conversa."*

### Como o agente decide de onde tirar a resposta

```mermaid
flowchart LR
    U(["🧑‍💼 Pergunta do gestor"]) --> A{"🤖 Agente"}
    A -- "Por que está em risco?<br/>Quanto comprar?" --> R["risco_ruptura_produto_cd<br/><sub>regra atual</sub>"]
    A -- "Vai faltar?<br/>Dá para transferir?" --> P["risco_ruptura_com_previsao<br/>oportunidade_transferencia_cd<br/><sub>previsão combinada</sub>"]
    A -- "Fornecedores" --> F["desempenho_fornecedor<br/>compras_abertas"]
    R --> S["💬 Conclusão + números<br/>+ recomendação prática"]
    P --> S
    F --> S
    A -- "encerrar" --> REL["📝 Relatório em Markdown"]
```

O agente tem acesso a **8 tabelas da camada gold** e a nenhuma tabela com dados pessoais:

| Tema | Tabelas |
|---|---|
| Risco atual (média móvel da gold) | `risco_ruptura_produto_cd` |
| Previsão (ai_forecast + média móvel) | `risco_ruptura_com_previsao`, `oportunidade_transferencia_cd` |
| Demanda e produtos | `fato_demanda_diaria`, `dim_produto` |
| Compras e fornecedores | `compras_abertas`, `desempenho_fornecedor`, `contas_pagar_fornecedor` |

### Modelo de ML × regra atual

O ponto central do agente é **comparar a demanda prevista pelo modelo com a regra atual**, calculada na gold a partir dos dados do ERP (maior entre as médias móveis de 28 e 90 dias) e traduzir a diferença em ação. A diferença varia por produto, CD e data, então o agente não assume uma direção fixa: ele calcula a diferença como **(modelo ÷ regra atual − 1)** e interpreta pelo número.

| Situação | Leitura | Ação sugerida |
|---|---|---|
| 📈 Modelo **maior** que a regra atual | A regra atual está **subestimando** a demanda | Risco de faltar produto → **comprar mais** |
| 📉 Modelo **menor** que a regra atual | A regra atual está **superestimando** a demanda | Risco de estoque parado → **comprar menos** |

Para perguntas sobre o futuro ("vai faltar?", "próximas semanas"), o agente usa `risco_ruptura_com_previsao`: o risco por produto × CD recalculado com a **demanda prevista** (combinação do `ai_forecast` com a média móvel, ADR 031), ao lado da classe oficial, com o impacto em R$ e o motivo em texto. Quando um CD está em falta e outro tem sobra do mesmo produto, `oportunidade_transferencia_cd` sugere a **transferência entre CDs** antes de uma nova compra.

<details>
<summary><b>📏 Regras que o agente segue</b></summary>

<br>

- **Data de referência:** "hoje" e "agora" significam a data de corte do ERP (`dt_referencia`), nunca a data do sistema
- **Grão:** risco sempre por produto **e** por CD; sem CD na pergunta, considera os quatro
- **Explicação do risco:** cita estoque disponível, demanda diária, prazo de entrega e compra em aberto
- **Quanto comprar:** usa a quantidade sugerida de compra da gold
- **Busca de produto:** por trecho do nome, sem precisar do código
- **Ordenação:** riscos mais graves primeiro, depois maior demanda
- **Fornecedores:** histórico (atraso médio, % no prazo) separado do que está pendente agora
- **Glossário embutido:** CD, ruptura, cobertura, giro e lead time têm a mesma definição da gold

</details>

<details>
<summary><b>💬 Estilo de resposta</b></summary>

<br>

- Começa com a **conclusão em 1 ou 2 frases** e depois explica em texto corrido, como um analista falando com o gestor
- Números sempre no **formato brasileiro** (1.250 unidades · 3,5 dias · R$ 12.430,00)
- Evita tabelas: só quando pedido ou com mais de 5 itens, e mesmo assim mostra só as 5 linhas principais
- Não expõe nomes técnicos de colunas
- Toda resposta com risco termina com uma **recomendação prática** (ex.: *"Sugiro comprar 800 unidades hoje para o CD BEL"*)

</details>

### Perguntas sugeridas

- 🔮 *Quais produtos o modelo prevê que vão faltar nas próximas duas semanas?*
- ⚖️ *Compare a demanda prevista pelo modelo com a regra atual.*
- 🏬 *Me resume a situação do CD Belém.*
- 🚚 *Quais fornecedores mais atrasam e o que tenho pendente com eles?*

### Relatório de encerramento

Ao receber **"encerrar"**, **"resumo final"** ou **"gerar relatório"**, o agente não consulta dados novos e devolve um relatório em Markdown pronto para copiar:

```markdown
# Relatório da conversa – Distribuidora Igarapé
**Data de referência dos dados:** 30/09/2026

## Perguntas e respostas
### <pergunta>
<resposta resumida em 2 a 4 frases, com os números principais>

## Principais riscos identificados
## Ações recomendadas
- <produto> · <CD> · <ação>
```

---

## 🔒 Privacidade (LGPD)

Mesmo com dados fictícios, campos que simulam dados pessoais são tratados como PII:

- **Anonimizados na silver** (transformação, não apenas máscara na leitura): pessoa física vira `Pessoa <id>`, documento vira hash SHA-256 (duplicados continuam detectáveis), contato e endereço não passam
- **Expectation `FAIL`** garante que nenhuma pessoa física saia com nome
- **`GRANT` por camada**: consumidores leem só a gold; a bronze, com o dado original, só o dono
- **Tags `pii = true`** por coluna no Unity Catalog
- Genie e dashboard **nunca** acessam tabelas com PII

---

## 🛠️ Stack

| Categoria | Tecnologia |
|---|---|
| Plataforma | Databricks Free Edition (serverless) |
| Governança | Unity Catalog (catálogo, Volumes, tags, GRANTs) |
| Armazenamento | Delta Lake |
| Transformação | Lakeflow Declarative Pipelines (SQL), Auto Loader, AUTO CDC |
| Orquestração | Lakeflow Jobs (gatilho por chegada de arquivo) |
| Machine Learning | `ai_forecast` (Databricks SQL AI Functions) |
| Visualização | AI/BI Dashboards, AI/BI Genie |

---

## 📁 Estrutura do repositório

```
desafio-dti/
├── 📂 pipelines/transformations/   # Código do pipeline: Bronze, Silver, Gold e ML (SQL)
├── 📂 jobs/                        # Tarefas do Job e guia de criação
│   ├── 01_receber_lote.py          #   detecta lote novo (notebook)
│   ├── 02_checar_qualidade.sql     #   barra lotes com descarte acima do limite
│   └── 03_prever_demanda.sql       #   inferência com ai_forecast
├── 📂 sql/                         # Setup do catálogo, funções, privacidade, ML e checkpoints
├── 📂 dashboard/                   # Datasets, layout (.lvdash.json) e validação
├── 📂 genie/                       # Instruções, exemplos SQL e benchmarks
└── 📂 docs/                        # Inventário, métricas e registro de decisões (ADR)
```

---

## 🚀 Como executar

> [!WARNING]
> Os dados foram cedidos pela dti **exclusivamente para a disciplina** e não são públicos: eles não estão neste repositório e não podem ser solicitados. O passo a passo abaixo serve para quem tem acesso a eles e como documentação da ordem em que o ambiente foi montado.

### Pré-requisitos

- Conta no [Databricks Free Edition](https://www.databricks.com/learn/free-edition)
- Acesso aos arquivos Parquet do ERP da disciplina

### Passo a passo

| # | Etapa | Arquivo |
|:---:|---|---|
| 1 | Criar catálogo, schemas e Volume | `sql/00_setup_catalogo.sql` |
| 2 | Subir os Parquet em `/Volumes/desafio_estoque/raw/erp/carga=2026-09-30/` | — |
| 3 | Criar a função de formatação usada pela gold | `sql/04_funcoes_gold.sql` |
| 4 | Criar o pipeline `pipeline_estoque` com os arquivos de `pipelines/transformations/` e rodar | `Bronze.sql` · `Silver.sql` · `Gold.sql` · `Ml.sql` |
| 5 | Conferir cada camada com os valores esperados | `sql/01_…` · `02_…` · `03_checkpoint_gold.sql` |
| 6 | Aplicar privacidade e metadados do catálogo | `sql/05_privacidade_e_catalogo.sql` |
| 7 | Rodar o backtest e criar as views com previsão | `sql/06_ml_previsao_demanda.sql` |
| 8 | Criar o Job `job_estoque` | [`jobs/README_job.md`](jobs/README_job.md) |
| 9 | Criar o dashboard | [`dashboard/README_dashboard_storytelling.md`](dashboard/README_dashboard_storytelling.md) |
| 10 | Criar os espaços Genie | [`genie/README_genie.md`](genie/README_genie.md) · [`genie/README_genie_executivo.md`](genie/README_genie_executivo.md) |

> [!TIP]
> Deixe o gatilho de chegada de arquivo **pausado** fora das demonstrações para economizar a cota diária do Free Edition. No dia a dia, use **Run now**.

---

## 📚 Documentação

| Documento | Conteúdo |
|---|---|
| [📋 Inventário e qualidade dos dados](docs/01_inventario_e_qualidade.md) | Tabelas por módulo, armadilhas da origem e problemas que viraram expectations |
| [📐 Definições de negócio e métricas](docs/02_definicoes_metricas.md) | Pergunta central, decisões, fórmulas e regras de classe de risco |
| [🧭 Registro de decisões (ADR)](docs/03_decisoes_adr.md) | 31 decisões de arquitetura com motivo e consequência |
| [⚙️ Guia do Job](jobs/README_job.md) | Criação passo a passo, checkpoints e teste de Repair run |
| [❓ Benchmarks do Genie](genie/benchmarks.md) | Perguntas do gestor de estoque usadas para avaliar o assistente |

---

## 👥 Autores

<table>
  <tr>
    <td align="center">
      <a href="https://github.com/antonioheitorga">
        <img src="https://github.com/antonioheitorga.png" width="100px;" alt="Foto de perfil"/><br>
        <sub><b>@antonioheitorga</b></sub>
      </a>
    </td>
    <td align="center">
      <a href="https://github.com/paulorsf29">
        <img src="https://github.com/paulorsf29.png" width="100px;" alt="Foto de perfil"/><br>
        <sub><b>@paulorsf29</b></sub>
      </a>
    </td>
    <td align="center">
      <a href="https://github.com/Rafael-V-N">
        <img src="https://github.com/Rafael-V-N.png" width="100px;" alt="Foto de perfil"/><br>
        <sub><b>@Rafael-V-N</b></sub>
      </a>
    </td>
    <td align="center">
      <a href="https://github.com/11Vdamas">
        <img src="https://github.com/11Vdamas.png" width="100px;" alt="Foto de perfil"/><br>
        <sub><b>@11Vdamas</b></sub>
      </a>
    </td>
  </tr>
</table>

<div align="center">

<sub>Desenvolvido para o desafio **dti digital × Databricks** · CESUPA 2026.2</sub>

</div>
