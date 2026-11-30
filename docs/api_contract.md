# Contrato dos webhooks B1 e B2

Os endpoints de produção do n8n usam `http://localhost:5678` no notebook e `http://n8n:5678` na rede interna do Compose. Envie `Content-Type: application/json` com corpo de até 8192 bytes. Os endpoints respondem em JSON. Os IDs dos exemplos são ilustrativos.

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

`offer_id` segue a mesma faixa de `appointment_id`. `response` aceita `accept` ou `reject`. O workflow escolhe uma das consultas parametrizadas `oftalmo.accept_offer($1::bigint)` e `oftalmo.reject_offer($1::bigint)`.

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
| 400 Bad Request | Tipo de conteúdo inválido, corpo ausente, muito grande ou malformado, campo obrigatório ausente, ID inválido ou valor de `response` fora do contrato. Retorna `invalid_input` e uma `message` de validação. |
| 404 Not Found | `appointment_not_found` ou `offer_not_found`. |
| 409 Conflict | `appointment_not_scheduled`, `slot_not_occupied`, `slot_in_past`, `offer_not_pending`, `invalid_reservation` ou `patient_unavailable`. |
| 410 Gone | `offer_expired`. Preserve o resultado da transação caso a chamada tenha processado a expiração. |
| 500 Internal Server Error | Falha inesperada da operação SQL ou espera superior ao limite de bloqueio. Retorna `internal_error` sem detalhes da exceção. |

Uma resposta de oferta vencida segue este formato.

```json
{"success":false,"offer_id":21,"error_code":"offer_expired"}
```

As validações de corpo acontecem antes da chamada SQL. O Webhook recebe o corpo em binário para que o node Code trate JSON malformado com HTTP 400. As consultas usam parâmetros PostgreSQL e retornam o JSONB da função. A espera por bloqueio tem limite de 5 s e a instrução SQL tem limite de 10 s na transação da chamada.

A execução da demonstração e a importação estão no [README](../README.md). Os resultados observados estão no [registro de progresso](progress.md).
