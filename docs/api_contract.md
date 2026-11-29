# Contrato dos webhooks futuros

Este contrato destina-se às etapas B1 e B2. Os endpoints serão servidos pelo n8n e receberão e responderão `application/json`. Os IDs dos exemplos são ilustrativos.

## POST /webhook/appointments/cancel

Envie o ID do agendamento no corpo.

```json
{"appointment_id":15}
```

`appointment_id` deve ser um número inteiro JSON entre 1 e 9007199254740991, faixa segura para os números do n8n. A chamada usa o ID como parâmetro em `oftalmo.cancel_and_reoffer($1::bigint)`.

O cancelamento com oferta criada retorna HTTP 200.

```json
{"success":true,"appointment_id":15,"slot_id":8,"offer_id":21,"status":"offer_created"}
```

O cancelamento com vaga liberada sem candidato também retorna HTTP 200.

```json
{"success":true,"appointment_id":15,"slot_id":8,"offer_id":null,"status":"no_eligible_candidate"}
```

## POST /webhook/offers/respond

Envie o ID da oferta e a decisão no corpo.

```json
{"offer_id":21,"response":"accept"}
```

`offer_id` segue a mesma faixa de `appointment_id`. `response` aceita `accept` ou `reject`. O workflow futuro escolhe uma das consultas parametrizadas `oftalmo.accept_offer($1::bigint)` e `oftalmo.reject_offer($1::bigint)`.

O aceite retorna HTTP 200.

```json
{"success":true,"offer_id":21,"status":"accepted","appointment_id":49}
```

A recusa retorna HTTP 200.

```json
{"success":true,"offer_id":21,"status":"rejected","next_offer_id":22}
```

`next_offer_id` vem nulo quando a vaga permanece disponível sem reoferta.

## Mapeamento HTTP

| HTTP | Resultado |
| --- | --- |
| 200 OK | Operação efetivada, inclusive cancelamento sem candidato e recusa sem próxima oferta. |
| 400 Bad Request | JSON inválido, campo obrigatório ausente, ID inválido ou valor de `response` fora do contrato. Use `invalid_input`. Valide o corpo antes da chamada SQL. |
| 404 Not Found | `appointment_not_found` ou `offer_not_found`. |
| 409 Conflict | `appointment_not_scheduled`, `slot_not_occupied`, `slot_in_past`, `offer_not_pending`, `invalid_reservation` ou `patient_unavailable`. |
| 410 Gone | `offer_expired`. Preserve o resultado da transação caso a chamada tenha processado a expiração. |
| 500 Internal Server Error | Falha inesperada. Use `internal_error` e evite retornar detalhes da exceção SQL. |

Uma resposta de oferta vencida segue este formato.

```json
{"success":false,"offer_id":21,"error_code":"offer_expired"}
```
