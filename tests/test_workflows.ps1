[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-Check {
    param([bool]$Condition, [string]$Description)

    if (-not $Condition) { throw $Description }
    Write-Host "PASS $Description"
}

function Read-Database {
    param([string]$Query)

    $output = $Query | docker compose exec -T -e PGCONNECT_TIMEOUT=5 -e 'PGOPTIONS=-c statement_timeout=8000 -c lock_timeout=3000' postgres psql -X -P pager=off -A -t -U healthtech -d oftalmologia -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Falha na consulta de verificacao do PostgreSQL.' }
    return (($output -join [Environment]::NewLine) | ConvertFrom-Json)
}

function Invoke-Webhook {
    param([string]$Path, [string]$Json, [int]$ExpectedStatus)

    $lines = @($Json | curl.exe --noproxy '*' --max-time 20 --silent --show-error --write-out '\n%{http_code}\n' -H 'Content-Type: application/json' --data-binary '@-' "http://127.0.0.1:5678/webhook/$Path")
    if ($LASTEXITCODE -ne 0 -or $lines.Count -lt 2) { throw "Falha de transporte em POST $Path." }
    $status = [int]$lines[-1]
    $body = $lines[0..($lines.Count - 2)] -join [Environment]::NewLine
    Write-Host "POST $Path -> HTTP $status $body"
    Assert-Check ($status -eq $ExpectedStatus) "HTTP $ExpectedStatus em $Path"
    return ($body | ConvertFrom-Json)
}

$locationPushed = $false
try {
    Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
    $locationPushed = $true

    docker compose exec -T postgres pg_isready -t 3 -h 127.0.0.1 -U healthtech -d oftalmologia
    Assert-Check ($LASTEXITCODE -eq 0) 'PostgreSQL disponivel'
    $health = curl.exe --noproxy '*' --max-time 5 --silent --show-error --fail http://127.0.0.1:5678/healthz
    Assert-Check ($LASTEXITCODE -eq 0 -and ($health | ConvertFrom-Json).status -ceq 'ok') 'n8n disponivel'

    $initial = Read-Database @'
SELECT json_build_object(
    'ready', (SELECT status = 'scheduled' AND slot_id = 1 FROM oftalmo.appointments WHERE id = 1)
        AND (SELECT status = 'occupied' AND scheduled_at > statement_timestamp()
             FROM oftalmo.appointment_slots WHERE id = 1)
        AND (SELECT count(*) = 2 FROM oftalmo.waiting_list
             WHERE (id, patient_id) IN ((2, 102), (3, 103)) AND status = 'waiting' AND priority = 2)
        AND (SELECT count(*) = 0 FROM oftalmo.slot_offers)
        AND (SELECT count(*) = 0 FROM oftalmo.events),
    'b_entered_at', (SELECT entered_at FROM oftalmo.waiting_list WHERE id = 2),
    'c_entered_at', (SELECT entered_at FROM oftalmo.waiting_list WHERE id = 3),
    'missing_appointment_id', (SELECT max(id) + 1 FROM oftalmo.appointments),
    'recoveries_total', recoveries_total,
    'recovered_slots_occupied', recovered_slots_occupied,
    'patients_waiting_active', patients_waiting_active
) FROM oftalmo.operational_indicators;
'@
    Assert-Check ($initial.ready -eq $true) 'Cenario sintetico inicial. Consulte o procedimento de reset se esta verificacao falhar'

    $invalid = Invoke-Webhook 'appointments/cancel' '{"appointment_id":"1"}' 400
    Assert-Check ($invalid.success -eq $false -and $invalid.error_code -ceq 'invalid_input') 'B1 rejeita ID textual'
    $null = Invoke-Webhook 'appointments/cancel' '{"appointment_id":' 400

    $missing = Invoke-Webhook 'appointments/cancel' (@{ appointment_id = $initial.missing_appointment_id } | ConvertTo-Json -Compress) 404
    Assert-Check ($missing.success -eq $false -and $missing.error_code -ceq 'appointment_not_found') 'B1 distingue agendamento inexistente'

    $cancel = Invoke-Webhook 'appointments/cancel' '{"appointment_id":1}' 200
    Assert-Check ($cancel.success -eq $true -and $cancel.status -ceq 'offer_created' -and
        $cancel.appointment_id -eq 1 -and $cancel.slot_id -eq 1 -and $cancel.offer_id -gt 0) 'B1 retorna a oferta da vaga 1'
    $firstOffer = [long]$cancel.offer_id

    $reserved = Read-Database @"
SELECT json_build_object(
    'ok', (SELECT status = 'cancelled' AND cancelled_at IS NOT NULL FROM oftalmo.appointments WHERE id = 1)
        AND (SELECT status = 'reserved' FROM oftalmo.appointment_slots WHERE id = 1)
        AND (SELECT status = 'pending' AND slot_id = 1 AND patient_id = 102 AND source_appointment_id = 1
             FROM oftalmo.slot_offers WHERE id = $firstOffer)
        AND (SELECT status = 'offered' FROM oftalmo.waiting_list WHERE id = 2)
        AND (SELECT array_agg(event_type ORDER BY id) =
             ARRAY['appointment_cancelled', 'slot_released', 'candidate_selected', 'offer_created'] FROM oftalmo.events),
    'missing_offer_id', (SELECT max(id) + 1 FROM oftalmo.slot_offers)
);
"@
    Assert-Check ($reserved.ok -eq $true) 'Banco confirma cancelamento, reserva, oferta ao paciente 102 e quatro eventos'

    $duplicate = Invoke-Webhook 'appointments/cancel' '{"appointment_id":1}' 409
    Assert-Check ($duplicate.success -eq $false -and $duplicate.error_code -ceq 'appointment_not_scheduled') 'B1 rejeita cancelamento duplicado'

    $invalid = Invoke-Webhook 'offers/respond' (@{ offer_id = "$firstOffer"; response = 'reject' } | ConvertTo-Json -Compress) 400
    Assert-Check ($invalid.success -eq $false -and $invalid.error_code -ceq 'invalid_input') 'B2 rejeita ID textual'
    $invalid = Invoke-Webhook 'offers/respond' (@{ offer_id = $firstOffer; response = 'maybe' } | ConvertTo-Json -Compress) 400
    Assert-Check ($invalid.success -eq $false -and $invalid.error_code -ceq 'invalid_input') 'B2 rejeita resposta invalida'
    $null = Invoke-Webhook 'offers/respond' '{"offer_id":' 400

    $missing = Invoke-Webhook 'offers/respond' (@{ offer_id = $reserved.missing_offer_id; response = 'accept' } | ConvertTo-Json -Compress) 404
    Assert-Check ($missing.success -eq $false -and $missing.error_code -ceq 'offer_not_found') 'B2 distingue oferta inexistente'

    $reject = Invoke-Webhook 'offers/respond' (@{ offer_id = $firstOffer; response = 'reject' } | ConvertTo-Json -Compress) 200
    Assert-Check ($reject.success -eq $true -and $reject.status -ceq 'rejected' -and $reject.offer_id -eq $firstOffer -and
        $reject.next_offer_id -gt 0 -and $reject.next_offer_id -ne $firstOffer) 'B2 recusa e retorna uma nova oferta'
    $secondOffer = [long]$reject.next_offer_id

    $reoffered = Read-Database @"
SELECT json_build_object(
    'ok', (SELECT status = 'rejected' AND responded_at IS NOT NULL FROM oftalmo.slot_offers WHERE id = $firstOffer)
        AND (SELECT status = 'pending' AND slot_id = 1 AND patient_id = 103 AND source_appointment_id = 1
             FROM oftalmo.slot_offers WHERE id = $secondOffer)
        AND (SELECT status = 'reserved' FROM oftalmo.appointment_slots WHERE id = 1)
        AND (SELECT status = 'offered' FROM oftalmo.waiting_list WHERE id = 3)
);
"@
    Assert-Check ($reoffered.ok -eq $true) 'Banco confirma a recusa e a reserva para o paciente 103'

    $accept = Invoke-Webhook 'offers/respond' (@{ offer_id = $secondOffer; response = 'accept' } | ConvertTo-Json -Compress) 200
    Assert-Check ($accept.success -eq $true -and $accept.status -ceq 'accepted' -and $accept.offer_id -eq $secondOffer -and
        $accept.appointment_id -gt 0 -and $accept.appointment_id -ne 1) 'B2 aceita e retorna o novo agendamento'
    $newAppointment = [long]$accept.appointment_id

    $duplicate = Invoke-Webhook 'offers/respond' (@{ offer_id = $secondOffer; response = 'accept' } | ConvertTo-Json -Compress) 409
    Assert-Check ($duplicate.success -eq $false -and $duplicate.error_code -ceq 'offer_not_pending') 'B2 rejeita aceite duplicado'

    $final = Read-Database @"
SELECT json_build_object(
    'offers_and_appointments_ok',
        (SELECT count(*) = 2 FROM oftalmo.slot_offers)
        AND (SELECT status = 'rejected' FROM oftalmo.slot_offers WHERE id = $firstOffer)
        AND (SELECT status = 'accepted' AND responded_at IS NOT NULL FROM oftalmo.slot_offers WHERE id = $secondOffer)
        AND (SELECT status = 'occupied' FROM oftalmo.appointment_slots WHERE id = 1)
        AND (SELECT status = 'cancelled' FROM oftalmo.appointments WHERE id = 1)
        AND (SELECT count(*) = 2 FROM oftalmo.appointments WHERE slot_id = 1)
        AND (SELECT status = 'scheduled' AND slot_id = 1 AND patient_id = 103 AND source_offer_id = $secondOffer
             FROM oftalmo.appointments WHERE id = $newAppointment),
    'waiting_list_ok',
        (SELECT status = 'waiting' AND priority = 2 FROM oftalmo.waiting_list WHERE id = 2)
        AND (SELECT w.status = 'scheduled' AND w.priority = 2 AND w.scheduled_at = s.scheduled_at
             FROM oftalmo.waiting_list w JOIN oftalmo.appointment_slots s ON s.id = 1 WHERE w.id = 3),
    'b_entered_at', (SELECT entered_at FROM oftalmo.waiting_list WHERE id = 2),
    'c_entered_at', (SELECT entered_at FROM oftalmo.waiting_list WHERE id = 3),
    'events_ok',
        (SELECT array_agg(event_type ORDER BY id) = ARRAY[
            'appointment_cancelled', 'slot_released', 'candidate_selected', 'offer_created', 'offer_rejected',
            'slot_released', 'candidate_selected', 'offer_created', 'offer_accepted', 'slot_recovered'
        ] FROM oftalmo.events)
        AND EXISTS (SELECT 1 FROM oftalmo.events WHERE event_type = 'slot_recovered' AND entity_id = 1
                    AND payload @> jsonb_build_object('offer_id', $secondOffer, 'appointment_id', $newAppointment)),
    'recoveries_total', recoveries_total,
    'recovered_slots_occupied', recovered_slots_occupied,
    'patients_waiting_active', patients_waiting_active,
    'offers_ok', offers_pending = 0 AND offers_accepted = 1 AND offers_rejected = 1
) FROM oftalmo.operational_indicators;
"@
    Assert-Check ($final.offers_and_appointments_ok -eq $true) 'Banco confirma as duas ofertas e o novo agendamento da vaga 1'
    Assert-Check ($final.waiting_list_ok -eq $true -and $final.b_entered_at -ceq $initial.b_entered_at -and
        $final.c_entered_at -ceq $initial.c_entered_at) 'Fila preserva prioridades e datas de entrada'
    Assert-Check ($final.events_ok -eq $true) 'Dez eventos registrados com o vinculo da recuperacao'
    Assert-Check ($final.recoveries_total -eq ($initial.recoveries_total + 1) -and
        $final.recovered_slots_occupied -eq ($initial.recovered_slots_occupied + 1) -and
        $final.patients_waiting_active -eq ($initial.patients_waiting_active - 1) -and
        $final.offers_ok -eq $true) 'Indicadores confirmam a recuperacao e a reducao da fila ativa'

    Write-Host "PASS B1 e B2. Ofertas $firstOffer e $secondOffer. Agendamento $newAppointment."
} catch {
    [Console]::Error.WriteLine("FAIL $($_.Exception.Message)")
    exit 1
} finally {
    if ($locationPushed) { Pop-Location }
}
