import joblib
import pandas as pd
import psycopg
from dotenv import load_dotenv
import os


# 1. Carrega o modelo e os metadados salvos
artefato = joblib.load("modelo_olist_lgbm.joblib")
modelo = artefato["modelo"]
features = artefato["features"]
categoricas = artefato["categoricas"]
limiar = artefato["limiar"]

# 2. Lê dados para pontuar (exemplo: pegando os 20 pedidos mais recentes da view)
load_dotenv()
conninfo = (
    f"host={os.getenv('DB_HOST', '127.0.0.1')} "
    f"port={os.getenv('DB_PORT', '5432')} "
    f"dbname={os.getenv('DB_NAME', 'olist')} "
    f"user={os.getenv('DB_USER', 'postgres')} "
    f"password={os.getenv('DB_PASSWORD')}"
)

with psycopg.connect(conninfo) as conn:
    df_novos = pd.read_sql(
        """
        SELECT *
        FROM vw_olist_treino
        ORDER BY order_purchase_timestamp DESC
        LIMIT 20
        """,
        conn,
    )

# 3. Garante a mesma tipagem categórica usada no treino
for col in categoricas:
    if col in df_novos.columns:
        df_novos[col] = df_novos[col].astype("category")

# 4. Gera probabilidade e alerta binário
X_novos = df_novos[features]
df_novos["prob_bad_review"] = modelo.predict_proba(X_novos)[:, 1].round(4)
df_novos["alerta_risco"] = (df_novos["prob_bad_review"] >= limiar).astype(int)

# 5. Exibe os resultados ordenados pelo maior risco
# 5. Exibe e salva os resultados ordenados pelo maior risco
resultado = df_novos[
    [
        "order_id",
        "categoria_principal",
        "dias_diferenca_estimativa",
        "prob_bad_review",
        "alerta_risco",
    ]
].sort_values("prob_bad_review", ascending=False)

arquivo_csv = "alertas_risco.csv"
resultado.to_csv(arquivo_csv, index=False, sep=";", decimal=",")

print(f"Limiar aplicado: {limiar:.2f}\n")
print(resultado.to_string(index=False))
print(f"\nCSV salvo em: {arquivo_csv}")