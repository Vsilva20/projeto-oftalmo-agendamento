[CmdletBinding()]
param([ValidateRange(5, 300)][int]$TimeoutSeconds = 60)

$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Docker CLI indisponível.' }
    docker info --format '{{.ServerVersion}}'
    if ($LASTEXITCODE -ne 0) { throw 'Abra o Docker Desktop e aguarde o engine.' }
    docker compose config --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Verifique o Compose e o arquivo .env local.' }
    $services = @(docker compose ps --all --services)
    if ($LASTEXITCODE -ne 0) { throw 'Não foi possível consultar os containers.' }
    if (@('postgres','n8n','streamlit' | Where-Object { $_ -notin $services }).Count) {
        throw 'Containers ainda não criados. Siga a primeira instalação no README.'
    }
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    docker compose start --wait --wait-timeout $TimeoutSeconds postgres n8n streamlit
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao iniciar os containers existentes.' }
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do {
        $running = @(docker compose ps --status running --services)
        $pg = docker compose exec -T postgres pg_isready -q -t 2 -h 127.0.0.1 -U healthtech -d oftalmologia
        $pgReady = $LASTEXITCODE -eq 0 -and $running -contains 'postgres'
        $n8n = curl.exe --noproxy '*' -fs --max-time 3 http://127.0.0.1:5678/healthz/readiness
        $n8nReady = $LASTEXITCODE -eq 0 -and $running -contains 'n8n'
        $streamlit = curl.exe --noproxy '*' -fs --max-time 3 http://127.0.0.1:8501/_stcore/health
        $streamlitReady = $LASTEXITCODE -eq 0 -and $running -contains 'streamlit'
        if ($pgReady -and $n8nReady -and $streamlitReady) {
            docker compose ps --all
            if ($LASTEXITCODE -ne 0) { throw 'Falha ao listar o estado final dos containers.' }
            Write-Host 'Pronto. Dashboard http://localhost:8501 · n8n http://localhost:5678'
            return
        }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    docker compose ps --all
    throw "Prazo excedido. PostgreSQL=$pgReady, n8n=$n8nReady, Streamlit=$streamlitReady."
} finally {
    Pop-Location
}
