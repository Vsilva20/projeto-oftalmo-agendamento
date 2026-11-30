[CmdletBinding()]
param([switch]$Confirmado)

$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    docker compose config --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Configuração do Compose inválida.' }

    $psqlArgs = @(
        'compose','exec','-T','-e',
        'PGOPTIONS=-c lock_timeout=3000 -c statement_timeout=15000 -c idle_in_transaction_session_timeout=15000',
        'postgres','psql','-X','-P','pager=off','-At','-v','ON_ERROR_STOP=1','-U','healthtech','-d','oftalmologia'
    )
    $identity = @'
SELECT current_database() = 'oftalmologia' AND current_user = 'healthtech'
   AND to_regclass('oftalmo.operational_indicators') IS NOT NULL
   AND (SELECT count(*) = 6 FROM information_schema.tables
        WHERE table_schema = 'oftalmo' AND table_type = 'BASE TABLE');
'@ | docker @psqlArgs
    if ($LASTEXITCODE -ne 0 -or $identity -cne 't') { throw 'Ambiente de demonstração não reconhecido.' }

    if (-not $Confirmado) {
        Write-Host 'Confira Overview > Executions no n8n e feche ou pause interações com os webhooks.'
        Write-Host 'O reset substitui os dados operacionais pelas seis tabelas do cenário sintético inicial.'
        $answer = Read-Host 'Sem Running ou Waiting e de acordo com o reset? Digite RESTAURAR'
        if ($answer -cne 'RESTAURAR') { throw 'Reset cancelado.' }
    }

    $directory = '/tmp/oftalmo-demo-' + [Guid]::NewGuid().ToString('N')
    docker compose exec -T postgres mkdir -m 700 $directory
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao preparar os scripts no container.' }
    foreach ($file in @('reset_demo.sql','seed.sql')) {
        docker compose cp "./database/$file" "postgres:$directory/$file"
        if ($LASTEXITCODE -ne 0) { throw "Falha ao copiar $file." }
    }

    $quiet = @'
SELECT NOT EXISTS (
    SELECT 1 FROM pg_stat_activity
    WHERE datname = current_database() AND pid <> pg_backend_pid()
      AND backend_type = 'client backend' AND (state = 'active' OR xact_start IS NOT NULL)
) AND NOT EXISTS (
    SELECT 1 FROM pg_locks
    WHERE database = (SELECT oid FROM pg_database WHERE datname = current_database())
      AND (NOT granted OR (locktype = 'advisory' AND classid = 83201 AND objid = 2 AND objsubid = 2))
);
'@ | docker @psqlArgs
    if ($LASTEXITCODE -ne 0 -or $quiet -cne 't') { throw 'Há atividade ou bloqueios no banco. O reset foi interrompido.' }

    docker @psqlArgs -f "$directory/reset_demo.sql"
    if ($LASTEXITCODE -ne 0) { throw 'O reset falhou. Verifique a causa antes de repetir.' }
    $result = @'
SELECT (SELECT count(*) FROM oftalmo.patients), (SELECT count(*) FROM oftalmo.appointment_slots),
       (SELECT count(*) FROM oftalmo.appointments), (SELECT count(*) FROM oftalmo.waiting_list),
       (SELECT count(*) FROM oftalmo.slot_offers), (SELECT count(*) FROM oftalmo.events),
       recoveries_total, recovered_slots_occupied,
       EXISTS (SELECT 1 FROM oftalmo.appointments a JOIN oftalmo.appointment_slots s ON s.id = a.slot_id
               WHERE a.id = 1 AND s.id = 1 AND a.status = 'scheduled' AND s.status = 'occupied'
                 AND s.scheduled_at > statement_timestamp())
FROM oftalmo.operational_indicators;
'@ | docker @psqlArgs
    if ($LASTEXITCODE -ne 0 -or $result -cne '150|100|90|50|0|0|0|0|t') {
        throw "O reset terminou, mas o cenário inicial não confere. Resultado: $result"
    }
    Write-Host 'Cenário restaurado. 150 pacientes, 100 vagas, 90 agendamentos, 50 entradas na fila, zero ofertas, eventos e recuperações. Agendamento 1 futuro.'
} finally {
    Pop-Location
}
