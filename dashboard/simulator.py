"""Simulação local de conversas a partir de ofertas persistidas."""

from datetime import timedelta
from html import escape
from pathlib import Path

import pandas as pd
import streamlit as st

import database as db
import services
from components import OFFER_STATUS, TIMEZONE


def _when(value):
    return pd.Timestamp(value).tz_convert(TIMEZONE).strftime("%d/%m/%Y às %H:%M")


def _status(offer):
    if offer.status == "pending" and not offer.actionable:
        return "Pendente · prazo vencido"
    return OFFER_STATUS[offer.status]


def _respond(patient_id, offer_id, action):
    with st.spinner("Enviando resposta…"):
        try:
            receipt = services.respond_to_offer(offer_id, action)
        except services.WebhookError as error:
            receipt = error
    # A confirmação aparece após uma nova consulta ao PostgreSQL.
    st.session_state.setdefault("simulator_receipts", {})[(patient_id, offer_id)] = receipt
    st.rerun()


def _feedback(offer, receipts, refreshed, controls):
    key = (offer.patient_id, offer.id)
    receipt = receipts.get(key)
    if receipt is None:
        return False

    if isinstance(receipt, services.WebhookError):
        st.warning(str(receipt))
        needs_refresh = receipt.uncertain and offer.actionable
    else:
        confirmed = receipt["status"] == offer.status and (
            offer.status != "accepted" or str(receipt["appointment_id"]) == offer.appointment_id
        )
        if confirmed and receipt.get("next_offer_id") is not None:
            controls.success(f"Reoferta gerada · #{receipt['next_offer_id']}. Selecione outra conversa.")
        if not confirmed:
            st.warning("O estado retornado pelo serviço ainda precisa ser confirmado no banco.")
        needs_refresh = not confirmed and offer.actionable

    if needs_refresh and not refreshed:
        st.caption("Use Atualizar mensagens para verificar o resultado antes de responder novamente.")
        return True
    del receipts[key]
    return False


MONTHS = (
    "janeiro", "fevereiro", "março", "abril", "maio", "junho",
    "julho", "agosto", "setembro", "outubro", "novembro", "dezembro",
)

CHAT_HEADER = """
<header class="sim-chat-header">
    <span class="sim-chat-logo" aria-hidden="true">✚</span>
    <div class="sim-chat-identity">
        <strong>Central de Atendimento Oftalmo SCS</strong>
        <span>Atendimento automatizado</span>
    </div>
    <span class="sim-chat-tag">Simulação</span>
</header>
"""

CHAT_FOOTER = """
<footer class="sim-chat-footer">
    <span>Selecione uma das opções da mensagem para responder.</span>
</footer>
"""


def _date_separator(day, today):
    if day == today:
        label = "Hoje"
    elif day == today - timedelta(days=1):
        label = "Ontem"
    else:
        label = f"{day.day} de {MONTHS[day.month - 1]} de {day.year}"
    return f'<div class="sim-day"><time datetime="{day.isoformat()}">{label}</time></div>'


def _bubble(content, timestamp, *, sent=False):
    direction = "sent" if sent else "received"
    label = "Paciente" if sent else "Central de atendimento"
    mark = '<span class="sim-recorded" title="Resposta registrada" aria-label="Resposta registrada">✓</span>' if sent else ""
    return (
        f'<article class="sim-bubble sim-{direction}" aria-label="{label}">'
        f'{content}<div class="sim-message-time">'
        f'<time datetime="{timestamp.isoformat()}">{timestamp:%H:%M}</time>{mark}'
        '</div></article>'
    )


def _offer_message(patient_name, offer):
    slot_time = pd.Timestamp(offer.scheduled_at).tz_convert(TIMEZONE)
    question = "<p>Deseja antecipar seu atendimento?</p>" if offer.actionable else ""
    return f"""
    <div class="sim-offer-meta" data-offer-id="{int(offer.id)}">
        Oferta #{int(offer.id)} · {escape(_status(offer))}
    </div>
    <p>Olá, <strong>{escape(patient_name)}</strong>!</p>
    <p>Uma vaga de atendimento foi disponibilizada e você foi selecionado pela fila de espera.</p>
    <div class="sim-appointment">
        <strong>{escape(offer.procedure)}</strong>
        <span>{escape(offer.specialty)}</span>
        <span>Data {slot_time:%d/%m/%Y} <span aria-hidden="true">·</span> Horário {slot_time:%H}h{slot_time:%M}</span>
    </div>
    <p class="sim-validity">Oferta válida até {_when(offer.expires_at)}.</p>
    {question}
    """


def _outcome_messages(offer, timestamp):
    if offer.status == "accepted":
        reply = "<p>Sim, aceito a consulta.</p>"
        if offer.appointment_id:
            cancelled = (
                "<p>O agendamento foi cancelado depois da confirmação.</p>"
                if offer.appointment_status == "cancelled" else ""
            )
            outcome = (
                '<p class="sim-success"><span aria-hidden="true">✓</span> '
                '<strong>Consulta confirmada com sucesso!</strong></p>'
                f'<p>Seu atendimento foi agendado para {_when(offer.scheduled_at)}.</p>'
                f'<p class="sim-validity">Agendamento #{escape(str(offer.appointment_id))}</p>{cancelled}'
            )
        else:
            outcome = "<p>O aceite foi registrado. O agendamento ainda não está disponível.</p>"
    elif offer.status == "rejected":
        reply = "<p>Não poderei comparecer.</p>"
        outcome = (
            "<p><strong>Sua recusa foi registrada.</strong></p>"
            "<p>Você continuará na fila de espera, mantendo sua prioridade e data original de entrada.</p>"
        )
    else:
        return _bubble("<p>Oferta expirada. O encerramento foi registrado.</p>", timestamp)
    return _bubble(reply, timestamp, sent=True) + _bubble(outcome, timestamp)


def _controls(patients):
    st.markdown("##### Controle da simulação")
    patient_id = st.selectbox(
        "Paciente fictício", patients.index.tolist(), index=None, key="simulator_patient",
        format_func=lambda value: f"#{value} · {patients.at[value, 'name']}",
        placeholder="Busque por nome ou identificador",
        help="Pacientes com oferta válida aparecem primeiro.",
        disabled=patients.empty,
    )
    if patient_id is None:
        pending_ids = patients.index[patients["awaiting_response"].gt(0)]
        if len(pending_ids) > 0:
            st.caption("Aguardando resposta · " + " · ".join(f"#{value}" for value in pending_ids))
    refreshed = st.button("Atualizar mensagens", key="simulator_refresh", width="stretch")
    return patient_id, refreshed


def _patient_summary(patient_id, patient, pending_count):
    name = patient["name"]
    initials = "".join(part[0] for part in name.split()[:2]).upper() or "?"
    st.html(f"""
    <div class="sim-patient">
        <span class="sim-patient-avatar" aria-hidden="true">{escape(initials)}</span>
        <div>
            <strong>{escape(name)}</strong>
            <span>#{int(patient_id)} · {escape(patient.age_group)}</span>
        </div>
    </div>
    <div class="sim-patient-count">
        <span>Ofertas aguardando resposta</span><strong>{pending_count}</strong>
    </div>
    """)


def _quick_replies(patient_id, offer_id):
    key = f"simulator_{patient_id}_{offer_id}"
    with st.container(key=f"simulator_reply_{patient_id}_{offer_id}", gap=None):
        if st.button("Aceitar consulta", key=f"{key}_accept", width="stretch"):
            _respond(int(patient_id), int(offer_id), "accept")
        if st.button("Recusar oferta", key=f"{key}_reject", width="stretch"):
            _respond(int(patient_id), int(offer_id), "reject")


def _transcript(patient_name, offers, receipts, refreshed, reoffer_feedback):
    today = pd.Timestamp.now(tz=TIMEZONE).date()
    previous_day = None
    for offer in offers.itertuples(index=False):
        sent_at = pd.Timestamp(offer.sent_at).tz_convert(TIMEZONE)
        sent_day = sent_at.date()
        heading = _date_separator(sent_day, today) if sent_day != previous_day else ""
        st.html(heading + _bubble(_offer_message(patient_name, offer), sent_at))
        previous_day = sent_day

        blocked = _feedback(offer, receipts, refreshed, reoffer_feedback)
        if offer.actionable and not blocked:
            _quick_replies(offer.patient_id, offer.id)
        elif offer.status == "pending" and not offer.actionable:
            st.html('<p class="sim-summary-note">O prazo terminou. A oferta ainda consta como pendente no sistema.</p>')

        if offer.status != "pending":
            responded_at = pd.Timestamp(offer.responded_at).tz_convert(TIMEZONE)
            response_day = responded_at.date()
            heading = _date_separator(response_day, today) if response_day != previous_day else ""
            st.html(heading + _outcome_messages(offer, responded_at))
            previous_day = response_day


def simulator():
    st.html(Path(__file__).with_name("simulator.css"))
    st.title("Simulador do paciente")
    st.caption("Canal de comunicação simulado — sem integração real com WhatsApp.")

    patients = db.simulation_patients().set_index("id")
    control, conversation = st.columns([1, 3], gap="medium")
    with control, st.container(border=True, key="simulator_controls", gap="small"):
        patient_id, refreshed = _controls(patients)
        offers = db.patient_offers(int(patient_id)) if patient_id is not None else None
        if offers is not None:
            patient = patients.loc[patient_id]
            _patient_summary(patient_id, patient, int(offers["actionable"].sum()))
        reoffer_feedback = st.empty()

    with conversation, st.container(key="simulator_chat", gap=None):
        st.html(CHAT_HEADER)
        with st.container(height=530, border=False, key="simulator_transcript", gap="xsmall", autoscroll=True):
            if offers is None or offers.empty:
                message = (
                    "Selecione um paciente para visualizar a conversa."
                    if offers is None else "Nenhuma mensagem recebida até o momento."
                )
                st.html(f'<div class="sim-empty"><p>{message}</p></div>')
            else:
                receipts = st.session_state.get("simulator_receipts", {})
                _transcript(patient["name"], offers, receipts, refreshed, reoffer_feedback)
        st.html(CHAT_FOOTER)
