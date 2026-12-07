import joblib
import pandas as pd
from fastapi import FastAPI
from pydantic import BaseModel # Garante que o que entra no modelo está com o formato certo 
from pathlib import Path

# 1. Carrega o artefato uma vez na inicialização da API
BASE_DIR = Path(__file__).resolve().parent.parent  # "parent" busca o arquivo um nível acima
artefato = joblib.load(BASE_DIR / "modelo_olist_lgbm.joblib")
modelo = artefato["modelo"]
features = artefato["features"]
categoricas = artefato["categoricas"]
limiar = artefato["limiar"]

app = FastAPI(title="Olist Bad Review Risk API by Victor Augusto Borghi", version="1.0.1")


# Esse bloco define o que a API precisa conferir no JSON antes de rodar, confere os tipos e campos esperados 
class PedidoInput(BaseModel): 
    qtd_itens: int
    qtd_vendedores_distintos: int
    qtd_produtos_distintos: int
    valor_produtos: float
    valor_frete: float
    frete_medio_por_item: float
    preco_medio_por_item: float
    razao_frete_preco: float
    peso_total_g: float
    peso_medio_item_g: float
    volume_total_cm3: float
    volume_medio_item_cm3: float
    qtd_pedidos_anteriores_vendedor: int
    taxa_ruim_anterior_vendedor: float | None = None # Todos os campos none são opcionais, caso queira transformar outros em opcionais utilize a mesma sintaxe
    taxa_atraso_anterior_vendedor: float | None = None
    qtd_pedidos_anteriores_categoria: int
    taxa_ruim_anterior_categoria: float | None = None
    dias_limite_envio_medio: float
    horas_ate_aprovacao: float
    dias_ate_transportadora: float
    dias_transportadora_ate_cliente: float
    dias_prazo_estimado: float
    dias_ate_entrega: float
    dias_diferenca_estimativa: float
    atrasou_entrega: int
    dia_semana_compra: int
    hora_compra: int
    mesmo_estado: int
    uf_cliente: str
    uf_vendedor: str
    categoria_principal: str

# Cria um endpoint de verificação de saúde da API 
@app.get("/health")
def health(): # toda vez que alguém executa o HTTP do health essa função executa. GET
    return {"status": "ok", "limiar_ativo": limiar}

# Cria um endpoint POST, aqui ele efetivamente faz a predição 
@app.post("/prever")
def prever_risco(pedido: PedidoInput):
    df = pd.DataFrame([pedido.model_dump()]) # converte o objeto pydantic em um dicionario python e coloca o dentro de uma lista

    # Repete o pré processamento do GBM_Training.py para as colunas categorias
    for col in categoricas:
        df[col] = df[col].astype("category")

    prob = float(modelo.predict_proba(df[features])[0, 1]) #Calcula a probabilidade usando as features 

    # retorna o pedido da API 
    return {
        "prob_bad_review": round(prob, 4),
        "alerta_risco": int(prob >= limiar),
        "limiar_aplicado": limiar,
    }