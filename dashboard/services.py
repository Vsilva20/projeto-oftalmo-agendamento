"""Cliente dos webhooks de produção do n8n."""

import os

import requests

HTTP_MESSAGES = {
    400: "O serviço rejeitou os dados da operação.",
    404: "O registro solicitado não foi encontrado.",
    409: "O estado do registro mudou e a operação não pôde ser aplicada.",
    410: "O prazo de resposta da oferta terminou.",
    500: "O serviço encontrou uma falha ao processar a operação.",
}


class WebhookError(RuntimeError):
    def __init__(self, message, *, uncertain=False):
        super().__init__(message)
        self.uncertain = uncertain


def _base_url():
    return os.environ["N8N_BASE_URL"].rstrip("/")


def check_n8n():
    try:
        with requests.get(
            f"{_base_url()}/healthz", timeout=(3, 3), allow_redirects=False, stream=True
        ) as response:
            return response.status_code == 200
    except (KeyError, requests.RequestException):
        return False


def _post(path, payload):
    try:
        response = requests.post(
            f"{_base_url()}{path}", json=payload, timeout=(3, 18), allow_redirects=False
        )
    except KeyError as error:
        raise WebhookError("O serviço de automação precisa ser configurado.") from error
    except requests.Timeout as error:
        raise WebhookError("O serviço não respondeu no prazo.", uncertain=True) from error
    except requests.RequestException as error:
        raise WebhookError("A comunicação com o serviço foi interrompida.", uncertain=True) from error

    if response.status_code != 200:
        raise WebhookError(
            HTTP_MESSAGES.get(response.status_code, "O serviço retornou um código inesperado."),
            uncertain=response.status_code >= 500 or response.status_code < 400,
        )
    try:
        result = response.json()
    except ValueError as error:
        raise WebhookError("O serviço retornou uma resposta inválida.", uncertain=True) from error
    if not isinstance(result, dict) or result.get("success") is not True:
        raise WebhookError("O serviço retornou uma resposta inválida.", uncertain=True)
    return result


def cancel_appointment(appointment_id):
    result = _post("/webhook/appointments/cancel", {"appointment_id": appointment_id})
    offer_id = result.get("offer_id")
    valid_offer = type(offer_id) is int and offer_id > 0
    valid = (
        type(result.get("appointment_id")) is int
        and result["appointment_id"] == appointment_id
        and (
            (result.get("status") == "offer_created" and valid_offer)
            or (result.get("status") == "no_eligible_candidate" and offer_id is None)
        )
    )
    if not valid:
        raise WebhookError("O resultado do cancelamento não pôde ser confirmado.", uncertain=True)
    return result


def respond_to_offer(offer_id, response):
    """Envia a decisão e verifica a forma da confirmação da B2."""
    if response not in ("accept", "reject"):
        raise ValueError("A resposta da oferta deve ser accept ou reject.")

    result = _post("/webhook/offers/respond", {"offer_id": offer_id, "response": response})
    if response == "accept":
        appointment_id = result.get("appointment_id")
        valid = result.get("status") == "accepted" and type(appointment_id) is int and appointment_id > 0
    else:
        next_offer = result.get("next_offer_id")
        valid = result.get("status") == "rejected" and "next_offer_id" in result and (
            next_offer is None or (type(next_offer) is int and next_offer > 0 and next_offer != offer_id)
        )
    if not valid or type(result.get("offer_id")) is not int or result["offer_id"] != offer_id:
        raise WebhookError("O resultado da resposta não pôde ser confirmado.", uncertain=True)
    return result
