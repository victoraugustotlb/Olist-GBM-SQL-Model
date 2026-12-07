# Previsão de Avaliações Ruins no E-commerce (Olist)

Modelo que estima, logo após a entrega, a probabilidade de um pedido receber uma avaliação ruim (`review_score <= 2`), para que a empresa possa agir antes de o cliente registrar a nota.

## Visão geral

| Item | Descrição |
|---|---|
| Alvo | `is_bad_review` (1 se `review_score <= 2`) |
| Momento da previsão | Após `order_delivered_customer_date` |
| Modelo | LightGBM (classificação binária) |
| Features | 31, calculadas na view `vw_olist_treino` |
| ROC-AUC  | **0,7168** (baseline: 0,6790) |
| Serviço | API REST com FastAPI (`/health` e `/prever`) |

**Stack:** PostgreSQL, Python, LightGBM, scikit-learn, pandas, psycopg, joblib, python-dotenv, FastAPI, Pydantic e Uvicorn.

## Estrutura do projeto

```text
.
├── api/
│   └── api.py              # API FastAPI para predição em tempo real
├── vw_olist_treino.sql     # View com a engenharia de features
├── GBM_Training.py         # Treino, avaliação e exportação do modelo
├── prever_pedidos.py       # Inferência em lote e exportação em CSV
├── requirements.txt        # Dependências Python
├── .env.example            # Modelo das variáveis de ambiente
├── .gitignore
└── README.md
```

> A API carrega `modelo_olist_lgbm.joblib` da pasta raiz do projeto (um nível acima de `api/`), então o treino precisa ter sido executado antes.

## Como executar

### Pré-requisitos

- Python 3
- PostgreSQL 14 ou superior (a view usa `ROUND` com 2 casas sobre o resultado de `EXTRACT`)
- Dados da Olist carregados nas tabelas:
  - `olist_orders`
  - `olist_order_items`
  - `olist_order_reviews`
  - `olist_products`
  - `olist_customers`
  - `olist_sellers`

### Banco com Docker (opcional)

Se você não tem o PostgreSQL instalado, suba um container (requer Docker em execução):

```bash
docker run --name olist-postgres -e POSTGRES_PASSWORD=SUA_SENHA_AQUI -e POSTGRES_DB=olist -p 5432:5432 -d postgres:16
```

- Use no `.env` a mesma senha definida em `POSTGRES_PASSWORD`.
- Se a porta 5432 já estiver ocupada, use `-p 5433:5432` e `DB_PORT=5433`.
- O banco é criado vazio: carregue os dados da Olist nas tabelas listadas acima antes de criar a view.
- Depois de parar o container, volte a ligá-lo com `docker start olist-postgres`.

### 1. Instalar as dependências

```bash
python -m venv .venv
source .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

### 2. Configurar o ambiente

Copie `.env.example` para `.env` e preencha com os dados do seu banco:

```bash
cp .env.example .env             # Windows: copy .env.example .env
```

```env
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=olist
DB_USER=postgres
DB_PASSWORD=SUA_SENHA_AQUI
```

### 3. Criar a view

```bash
psql -h 127.0.0.1 -U postgres -d olist -f vw_olist_treino.sql
```

Com o banco no Docker, não é preciso ter o `psql` instalado:

```bash
docker cp vw_olist_treino.sql olist-postgres:/tmp/
docker exec olist-postgres psql -U postgres -d olist -f /tmp/vw_olist_treino.sql
```

### 4. Treinar o modelo

```bash
python GBM_Training.py
```

O script lê a view, faz o split temporal, treina, imprime as métricas e a importância das features, e salva `modelo_olist_lgbm.joblib` (modelo, lista de features, colunas categóricas e limiar).

### 5. Gerar alertas

```bash
python predict_orders.py
```

Pontua os 20 pedidos mais recentes da view e salva `alertas_risco.csv`, ordenado pelo maior risco, com as colunas `order_id`, `categoria_principal`, `dias_diferenca_estimativa`, `prob_bad_review` e `alerta_risco`.

### 6. Subir a API (opcional)

Com o modelo treinado, inicie o servidor a partir da pasta raiz do projeto:

```bash
uvicorn api.api:app --reload
```

A API fica disponível em `http://127.0.0.1:8000`. A documentação interativa (Swagger UI) é gerada automaticamente em `http://127.0.0.1:8000/docs`.

## API

Serviço REST construído com **FastAPI** que expõe o modelo treinado para predição em tempo real, pedido a pedido. Ao iniciar, a API carrega uma única vez o artefato `modelo_olist_lgbm.joblib` (modelo, lista de features, colunas categóricas e limiar), o que evita reler o arquivo a cada requisição.

A entrada é validada com **Pydantic**: se algum campo obrigatório estiver ausente ou com tipo errado, a API responde com erro `422` antes de chegar ao modelo.

### Endpoints

| Método | Rota | Descrição |
|---|---|---|
| `GET` | `/health` | Verifica se a API está no ar e informa o limiar ativo |
| `POST` | `/prever` | Recebe as features de um pedido e retorna a probabilidade de avaliação ruim |

### `GET /health`

```bash
curl http://127.0.0.1:8000/health
```

```json
{
  "status": "ok",
  "limiar_ativo": 0.3
}
```

### `POST /prever`

Corpo da requisição: um JSON com as 31 features do pedido, as mesmas calculadas na view `vw_olist_treino` (veja [Engenharia de features](#engenharia-de-features)).

| Tipo | Campos |
|---|---|
| Inteiros | `qtd_itens`, `qtd_vendedores_distintos`, `qtd_produtos_distintos`, `qtd_pedidos_anteriores_vendedor`, `qtd_pedidos_anteriores_categoria`, `atrasou_entrega`, `dia_semana_compra`, `hora_compra`, `mesmo_estado` |
| Decimais | `valor_produtos`, `valor_frete`, `frete_medio_por_item`, `preco_medio_por_item`, `razao_frete_preco`, `peso_total_g`, `peso_medio_item_g`, `volume_total_cm3`, `volume_medio_item_cm3`, `dias_limite_envio_medio`, `horas_ate_aprovacao`, `dias_ate_transportadora`, `dias_transportadora_ate_cliente`, `dias_prazo_estimado`, `dias_ate_entrega`, `dias_diferenca_estimativa` |
| Texto | `uf_cliente`, `uf_vendedor`, `categoria_principal` |
| **Opcionais** (aceitam `null` ou podem ser omitidos) | `taxa_ruim_anterior_vendedor`, `taxa_atraso_anterior_vendedor`, `taxa_ruim_anterior_categoria` |

Os campos opcionais existem porque vendedores e categorias novos ainda não têm histórico; nesses casos o modelo recebe o valor ausente, como no treino.

**Exemplo de requisição:**

```bash
curl -X POST http://127.0.0.1:8000/prever \
  -H "Content-Type: application/json" \
  -d '{
    "qtd_itens": 1,
    "qtd_vendedores_distintos": 1,
    "qtd_produtos_distintos": 1,
    "valor_produtos": 89.90,
    "valor_frete": 15.50,
    "frete_medio_por_item": 15.50,
    "preco_medio_por_item": 89.90,
    "razao_frete_preco": 0.17,
    "peso_total_g": 850,
    "peso_medio_item_g": 850,
    "volume_total_cm3": 4200,
    "volume_medio_item_cm3": 4200,
    "qtd_pedidos_anteriores_vendedor": 120,
    "taxa_ruim_anterior_vendedor": 0.08,
    "taxa_atraso_anterior_vendedor": 0.05,
    "qtd_pedidos_anteriores_categoria": 5400,
    "taxa_ruim_anterior_categoria": 0.10,
    "dias_limite_envio_medio": 3,
    "horas_ate_aprovacao": 2.5,
    "dias_ate_transportadora": 2,
    "dias_transportadora_ate_cliente": 9,
    "dias_prazo_estimado": 18,
    "dias_ate_entrega": 12,
    "dias_diferenca_estimativa": -6,
    "atrasou_entrega": 0,
    "dia_semana_compra": 2,
    "hora_compra": 14,
    "mesmo_estado": 0,
    "uf_cliente": "SP",
    "uf_vendedor": "RJ",
    "categoria_principal": "cama_mesa_banho"
  }'
```

**Exemplo de resposta** (os valores são ilustrativos):

```json
{
  "prob_bad_review": 0.0712,
  "alerta_risco": 0,
  "limiar_aplicado": 0.3
}
```

| Campo | Descrição |
|---|---|
| `prob_bad_review` | Probabilidade (0 a 1) de o pedido receber `review_score <= 2`, arredondada em 4 casas |
| `alerta_risco` | `1` se `prob_bad_review >= limiar`, caso contrário `0` |
| `limiar_aplicado` | Limiar de decisão salvo no artefato do modelo (padrão: 0,30) |

### Pré-processamento na API

Para garantir o mesmo comportamento do treino, a API repete o tratamento feito em `GBM_Training.py`: as colunas categóricas (`uf_cliente`, `uf_vendedor` e `categoria_principal`) são convertidas para o tipo `category` e as colunas são entregues ao modelo na mesma ordem da lista `features` salva no artefato.

O limiar de decisão não é fixo na API: ele vem do artefato. Para alterá-lo, mude `LIMIAR_ESCOLHIDO` em `GBM_Training.py`, treine novamente e reinicie a API.

## Engenharia de features

| Grupo | Features |
|---|---|
| Composição do pedido | `qtd_itens`, `qtd_vendedores_distintos`, `qtd_produtos_distintos` |
| Valores | `valor_produtos`, `valor_frete`, `frete_medio_por_item`, `preco_medio_por_item`, `razao_frete_preco` |
| Peso e volume | `peso_total_g`, `peso_medio_item_g`, `volume_total_cm3`, `volume_medio_item_cm3` |
| Histórico do vendedor | `qtd_pedidos_anteriores_vendedor`, `taxa_ruim_anterior_vendedor`, `taxa_atraso_anterior_vendedor` |
| Histórico da categoria | `qtd_pedidos_anteriores_categoria`, `taxa_ruim_anterior_categoria` |
| Prazos e logística | `dias_limite_envio_medio`, `horas_ate_aprovacao`, `dias_ate_transportadora`, `dias_transportadora_ate_cliente`, `dias_prazo_estimado`, `dias_ate_entrega`, `dias_diferenca_estimativa`, `atrasou_entrega` |
| Momento da compra | `dia_semana_compra`, `hora_compra` |
| Localização e categoria | `mesmo_estado`, `uf_cliente`, `uf_vendedor`, `categoria_principal` |

### Controle de *data leakage*

As métricas históricas usam *window functions* ordenadas por data de compra (com `order_id` como desempate), excluindo o pedido atual:

```sql
ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
```

## Dados e validação

- **Total:** 95.824 pedidos entregues e avaliados
- **Treino:** 76.659 pedidos (80% mais antigos)
- **Teste:** 19.165 pedidos (20% mais recentes), sendo 17.312 da classe 0 e 1.853 da classe 1 (cerca de 9,7%)

## Modelo

```python
lgb.LGBMClassifier(
    n_estimators=200,
    learning_rate=0.05,
    num_leaves=15,
    min_child_samples=50,
    random_state=42,
    verbose=-1,
)
```

## Experimentos

### Estrutura das árvores (com histórico do vendedor)

| `num_leaves` | `min_child_samples` | ROC-AUC | Observação |
|---:|---:|---:|---|
| 15 | 50 | **0,7164** | Melhor equilíbrio entre capacidade e regularização |
| 15 | 100 | 0,7142 | Boa generalização, um pouco conservador |
| 31 | 20 | 0,7100 | Leve perda por sobreajuste |
| 63 | 50 | 0,7059 | Árvores complexas demais perdem desempenho |

### Taxa de aprendizado (com histórico do vendedor e da categoria)

| `learning_rate` | `n_estimators` | ROC-AUC | Observação |
|---:|---:|---:|---|
| 0,05 | 200 | **0,7168** | Configuração escolhida |
| 0,01 | 800 | 0,7166 | Muito próximo, com maior custo computacional |
| 0,03 | 350 | 0,7159 | Estável |
| 0,02 | 500 | 0,7159 | Estável |
| 0,05 | 300 | 0,7148 | Iterações extras começam a ajustar ruído |

## Limiar de decisão

| Limiar | Precision | Recall | F1 | Accuracy | Uso sugerido |
|---:|---:|---:|---:|---:|---|
| 0,50 | 0,629 | 0,154 | 0,247 | 0,909 | Intervenções manuais ou caras |
| **0,30** | 0,498 | 0,248 | 0,331 | 0,903 | Padrão do script: cerca de metade dos alertas é real |
| 0,25 | 0,443 | 0,276 | 0,340 | 0,896 | Meio-termo entre assertividade e cobertura |
| 0,20 | 0,382 | 0,326 | 0,352 | 0,884 | Ações automáticas ou baratas; maior recall e F1 testados |

Precision, recall e F1 referem-se à classe 1. Como as classes são desbalanceadas, a accuracy é pouco informativa: prever "nenhuma avaliação ruim" para todo o teste já daria cerca de 0,903.

Para mudar o limiar, altere `LIMIAR_ESCOLHIDO` em `GBM_Training.py` e execute o treino novamente.

## Importância das features (gain)

| # | Feature | Gain |
|---:|---|---:|
| 1 | `dias_diferenca_estimativa` | 100.723,05 |
| 2 | `qtd_itens` | 17.851,57 |
| 3 | `dias_ate_entrega` | 8.308,24 |
| 4 | `categoria_principal` | 7.910,20 |
| 5 | `taxa_ruim_anterior_vendedor` | 5.151,68 |
| 6 | `uf_cliente` | 3.407,43 |
| 7 | `qtd_vendedores_distintos` | 2.743,94 |
| 8 | `qtd_pedidos_anteriores_vendedor` | 1.911,86 |
| 9 | `dias_ate_transportadora` | 1.784,27 |
| 10 | `horas_ate_aprovacao` | 1.743,14 |
| 11 | `qtd_pedidos_anteriores_categoria` | 1.402,83 |
| 12 | `taxa_atraso_anterior_vendedor` | 1.145,87 |