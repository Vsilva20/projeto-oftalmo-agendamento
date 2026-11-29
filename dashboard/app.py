import os

import psycopg
import requests
import streamlit as st


def check_postgres() -> bool:
    try:
        with psycopg.connect(
            host=os.environ["DB_HOST"],
            port=os.environ["DB_PORT"],
            dbname=os.environ["POSTGRES_DB"],
            user=os.environ["POSTGRES_USER"],
            password=os.environ["POSTGRES_PASSWORD"],
            connect_timeout=3,
            options="-c statement_timeout=3000",
        ) as connection:
            return connection.execute("SELECT 1").fetchone() == (1,)
    except (KeyError, psycopg.Error):
        return False


def check_n8n() -> bool:
    try:
        base_url = os.environ["N8N_BASE_URL"].rstrip("/")
        with requests.get(
            f"{base_url}/healthz", timeout=(3, 3), allow_redirects=False, stream=True
        ) as response:
            return response.status_code == 200
    except (KeyError, requests.RequestException):
        return False


st.set_page_config(page_title="HealthTech — Oftalmologia SCS")
st.title("HealthTech — Oftalmologia SCS")
st.subheader("Ambiente de desenvolvimento")
st.success("Streamlit em execução.")

# O clique executa o script novamente e refaz as duas verificações.
st.button("Verificar novamente as conexões")

if check_postgres():
    st.success("PostgreSQL conectado.")
else:
    st.error("PostgreSQL indisponível. Verifique o serviço e a configuração do banco.")

if check_n8n():
    st.success("n8n respondeu ao teste HTTP.")
else:
    st.error("n8n indisponível. Verifique o serviço e tente novamente.")
