"""Rótulos, apresentação e filtros compartilhados pelas páginas."""

import pandas as pd
import streamlit as st

APP_NAME = "ESPERIA"
TIMEZONE = "America/Sao_Paulo"
APPOINTMENT_STATUS = {
    "scheduled": "Agendado", "cancelled": "Cancelado",
    "completed": "Realizado", "no_show": "Não compareceu",
}
SLOT_STATUS = {"available": "Disponível", "reserved": "Reservada", "occupied": "Ocupada"}
QUEUE_STATUS = {"waiting": "Aguardando", "offered": "Oferta pendente", "scheduled": "Agendado"}
OFFER_STATUS = {"pending": "Pendente", "accepted": "Aceita", "rejected": "Recusada", "expired": "Expirada"}
PRIORITY = {1: "Normal", 2: "Alta", 3: "Preferencial"}
AVAILABILITY = {True: "Disponível", False: "Indisponível"}
EVENT_TYPE = {
    "appointment_cancelled": "Cancelamento", "slot_released": "Liberação de vaga",
    "candidate_selected": "Seleção de candidato", "offer_created": "Oferta criada",
    "offer_rejected": "Recusa", "offer_accepted": "Aceite", "offer_expired": "Expiração",
    "slot_recovered": "Recuperação de vaga", "no_eligible_candidate": "Sem candidato elegível",
}
ENTITY_TYPE = {"appointment": "Agendamento", "slot": "Vaga", "waiting_list": "Fila", "offer": "Oferta"}


def local_times(series):
    return pd.to_datetime(series, utc=True).dt.tz_convert(TIMEZONE)


def view_table(rows, columns, *, dates=(), labels=None, integers=()):
    if rows.empty:
        st.info("Nenhum registro encontrado para a seleção atual.")
        return
    display = rows[list(columns)].copy()
    for column in dates:
        display[column] = local_times(display[column]).dt.strftime("%d/%m/%Y %H:%M").fillna("—")
    for column, mapping in (labels or {}).items():
        display[column] = display[column].map(mapping)
    for column in integers:
        display[column] = display[column].astype("Int64")
    st.dataframe(display.rename(columns=columns), hide_index=True, width="stretch")


def filter_pick(rows, column, selected):
    return rows[rows[column].isin(selected)] if selected else rows


def date_filter(rows, column, key):
    if rows.empty:
        return rows
    dates = local_times(rows[column]).dt.date
    selected = st.date_input(
        "Período", value=(dates.min(), dates.max()), key=key, format="DD/MM/YYYY"
    )
    if len(selected) == 2:
        return rows[dates.between(*selected)]
    if len(selected) == 1:
        st.caption("Selecione também a data final para aplicar o período.")
    return rows


def number(value, decimals=0):
    return f"{value:,.{decimals}f}".replace(",", "_").replace(".", ",").replace("_", ".")
