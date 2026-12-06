from pathlib import Path

import streamlit as st

from components import APP_NAME
from database import DatabaseUnavailable
from simulator import simulator
from views import agenda, diagnosis, history, offer_page, overview, queue

page = st.navigation(
    {
        "Gestão": [
            st.Page(overview, title="Visão geral", icon=":material/dashboard:", default=True),
            st.Page(agenda, title="Agenda", icon=":material/calendar_month:", url_path="agenda"),
            st.Page(queue, title="Fila de espera", icon=":material/groups:", url_path="fila"),
            st.Page(offer_page, title="Ofertas", icon=":material/local_activity:", url_path="ofertas"),
            st.Page(history, title="Histórico operacional", icon=":material/history:", url_path="historico"),
            st.Page(diagnosis, title="Diagnóstico", icon=":material/monitor_heart:", url_path="diagnostico"),
        ],
        "Atendimento simulado": [
            st.Page(simulator, title="Simulador do paciente", icon=":material/chat:", url_path="simulador"),
        ],
    },
    expanded=True,
)
st.set_page_config(
    page_title=f"{page.title} | {APP_NAME}",
    layout="wide",
    initial_sidebar_state="expanded",
)
with st.sidebar:
    st.image(
        Path(__file__).with_name("assets") / "esperia.png",
        width="stretch",
        alt=f"{APP_NAME} — Cada vaga encontra alguém.",
    )
    st.button("Atualizar dados", key="refresh_data", width="stretch")

st.caption("Ambiente demonstrativo — Dados fictícios")
try:
    page.run()
except DatabaseUnavailable:
    st.error("PostgreSQL indisponível. Verifique o diagnóstico e atualize os dados.")
