import lightgbm as lgb
import pandas as pd
import psycopg
from sklearn.metrics import classification_report, confusion_matrix, roc_auc_score
import joblib
import os
from dotenv import load_dotenv

# Configuração do limiar de decisão (ex.: 0.50, 0.30, 0.25 ou 0.20)
LIMIAR_ESCOLHIDO = 0.30

# 1. Conexão com o PostgreSQL e leitura da VIEW
load_dotenv()  

conninfo = (
    f"host={os.getenv('DB_HOST', '127.0.0.1')} "
    f"port={os.getenv('DB_PORT', '5432')} "
    f"dbname={os.getenv('DB_NAME', 'olist')} "
    f"user={os.getenv('DB_USER', 'postgres')} "
    f"password={os.getenv('DB_PASSWORD')}"
)

with psycopg.connect(conninfo) as conn:
    df = pd.read_sql("SELECT * FROM vw_olist_treino", conn)

print(f"Linhas carregadas: {len(df)}")

# 2. Ordenação temporal e conversão de colunas categóricas
if "order_purchase_timestamp" in df.columns:
    df = df.sort_values("order_purchase_timestamp").reset_index(drop=True)

categoricas = ["uf_cliente", "uf_vendedor", "categoria_principal"]
for col in categoricas:
    if col in df.columns:
        df[col] = df[col].astype("category")

# 3. Split temporal 80/20
corte = int(len(df) * 0.8)
treino = df.iloc[:corte]
teste = df.iloc[corte:]

# Features do modelo 

features = [
    "qtd_itens",
    "qtd_vendedores_distintos",
    "qtd_produtos_distintos",
    "valor_produtos",
    "valor_frete",
    "frete_medio_por_item",
    "preco_medio_por_item",
    "razao_frete_preco",
    "peso_total_g",
    "peso_medio_item_g",
    "volume_total_cm3",
    "volume_medio_item_cm3",
    "qtd_pedidos_anteriores_vendedor",
    "taxa_ruim_anterior_vendedor",
    "taxa_atraso_anterior_vendedor",
    "qtd_pedidos_anteriores_categoria",
    "taxa_ruim_anterior_categoria",
    "dias_limite_envio_medio",
    "horas_ate_aprovacao",
    "dias_ate_transportadora",
    "dias_transportadora_ate_cliente",
    "dias_prazo_estimado",
    "dias_ate_entrega",
    "dias_diferenca_estimativa",
    "atrasou_entrega",
    "dia_semana_compra",
    "hora_compra",
    "mesmo_estado",
    "uf_cliente",
    "uf_vendedor",
    "categoria_principal",
]
alvo = "is_bad_review"

X_train, y_train = treino[features], treino[alvo]
X_test, y_test = teste[features], teste[alvo]

# 4. Treino final com a configuração vencedora (ROC-AUC: 0.7168)
modelo = lgb.LGBMClassifier(
    n_estimators=200,
    learning_rate=0.05,
    num_leaves=15,
    min_child_samples=50,
    random_state=42,
    verbose=-1,
)
modelo.fit(X_train, y_train)

probabilidades = modelo.predict_proba(X_test)[:, 1]
auc = roc_auc_score(y_test, probabilidades)
print(f"\nROC-AUC final no teste: {auc:.4f}")

# 5. Avaliação no limiar escolhido
previsoes = (probabilidades >= LIMIAR_ESCOLHIDO).astype(int)
tn, fp, fn, tp = confusion_matrix(y_test, previsoes).ravel()

print(f"\n=== Avaliação no limiar {LIMIAR_ESCOLHIDO:.2f} ===")
print(classification_report(y_test, previsoes, digits=3))
print(
    f"Alertas disparados: {tp + fp} | "
    f"Acertos reais (TP): {tp} | "
    f"Falsos alarmes (FP): {fp} | "
    f"Avaliações ruins perdidas (FN): {fn}"
)

# 6. Importância por GAIN
importancia_gain = pd.Series(
    modelo.booster_.feature_importance(importance_type="gain"),
    index=features,
).sort_values(ascending=False)

print("\nImportância por GAIN:")
print(importancia_gain)

artefato_modelo = {
    "modelo": modelo,
    "features": features,
    "categoricas": categoricas,
    "limiar": LIMIAR_ESCOLHIDO,
}

joblib.dump(artefato_modelo, "modelo_olist_lgbm.joblib")
print("\nModelo salvo com sucesso em: modelo_olist_lgbm.joblib")