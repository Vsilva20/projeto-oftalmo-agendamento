# HealthTech — Oftalmologia SCS

MVP acadêmico de Inteligência Artificial da USCS voltado à gestão de filas oftalmológicas de São Caetano do Sul. A demonstração pretende recuperar vagas liberadas por cancelamentos, identificar pacientes elegíveis, oferecer consultas e acompanhar indicadores operacionais.

A1 e A2 foram validadas no notebook, incluindo o reset do cenário. B1 e B2 estão publicadas no n8n local e passaram pelo teste HTTP com confirmação no PostgreSQL. A execução completa do roteiro de concorrência da A2 segue pendente. A C1 foi validada no notebook com seis páginas e cancelamento via B1. A C2 foi validada no notebook com recusa, reoferta e aceite pelo simulador. A E1 homologou o fluxo completo e deixou o cenário inicial pronto para apresentação. O projeto usa dados sintéticos.

## Stack

| Componente | Versão |
| --- | --- |
| Docker Compose | Plugin do Docker Desktop, 5.7.1 no notebook validado |
| PostgreSQL | Imagem oficial [`postgres:17.12`](https://hub.docker.com/_/postgres/tags?name=17.12) |
| n8n self-hosted | Imagem oficial estável [`n8nio/n8n:2.49.8-debian`](https://hub.docker.com/layers/n8nio/n8n/2.49.8-debian/images/sha256-14aad5fd1a79683b4a650a80bb26fca4f99411a0feb4b0029d6fe3629fb9207f), com SQLite interno |
| Python | Imagem oficial [`python:3.12.16-slim`](https://hub.docker.com/_/python/tags?name=3.12.16-slim) |
| Dependências Python | Streamlit 1.67.0, psycopg 3.3.9 com extra `binary`, requests 2.34.2, pandas 3.1.1 e Plotly 6.7.0 |

## Pré-requisitos

- Desktop de desenvolvimento com Git, PowerShell e editor de código. As verificações locais são estáticas.
- Notebook Windows com WSL2, Docker Desktop em execução no modo de containers Linux e o plugin Docker Compose. Verifique com `docker compose version`.
- Acesso à internet no notebook para baixar as imagens e instalar as dependências no primeiro build. A execução da demonstração usa os serviços locais.

## Estrutura

```text
.
├── docker-compose.yml
├── .env                 # local, ignorado pelo Git
├── .env.example
├── .gitignore
├── README.md
├── AGENTS.md
├── database/            # schema, funções, população e reset da A2
├── workflows/
├── dashboard/
│   ├── Dockerfile
│   ├── .dockerignore
│   ├── requirements.txt
│   ├── app.py           # navegação
│   ├── views.py         # seis páginas administrativas
│   ├── simulator.py     # conversa simulada do paciente
│   ├── components.py   # filtros e apresentação
│   ├── database.py     # leituras do PostgreSQL
│   ├── services.py     # cliente HTTP do n8n
│   └── .streamlit/     # tema e exibição de erros
├── tests/               # regras SQL, webhooks HTTP e roteiro de concorrência
└── docs/
    ├── architecture.md
    ├── api_contract.md
    ├── database_contract.md
    └── progress.md
```

## Configuração no notebook

Abra o PowerShell na raiz do repositório na branch `develop`. Crie o `.env` local com uma senha e uma chave independentes. O bloco preserva um arquivo existente e gera os dois valores a partir de 32 bytes aleatórios cada.

```powershell
if (-not (Test-Path -LiteralPath .env)) {
    function New-LocalSecret {
        $bytes = New-Object byte[] 32
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        return [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
    }

    $settings = Get-Content -Raw -LiteralPath .env.example
    $settings = $settings.Replace('POSTGRES_PASSWORD=CHANGE_ME', "POSTGRES_PASSWORD=$(New-LocalSecret)")
    $settings = $settings.Replace('N8N_ENCRYPTION_KEY=CHANGE_ME', "N8N_ENCRYPTION_KEY=$(New-LocalSecret)")
    New-Item -ItemType File -Path .env -Value $settings -ErrorAction Stop | Out-Null
}
```

| Variáveis | Uso |
| --- | --- |
| `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD` | Inicialização do PostgreSQL e conexão do Streamlit |
| `N8N_ENCRYPTION_KEY` | Chave usada pelo n8n para criptografar as credenciais |
| `TZ` | Fuso horário do n8n e dos seus workflows |
| `DB_HOST`, `DB_PORT` | Endereço interno do PostgreSQL, `postgres:5432` |
| `N8N_BASE_URL` | Endereço HTTP interno do n8n, `http://n8n:5678` |

Cada máquina mantém seu próprio `.env`. Preserve os valores associados aos volumes em uso. Alterar a senha no arquivo após a inicialização do volume exige atualizar a credencial no próprio PostgreSQL. O n8n precisa da chave original para acessar as credenciais já criptografadas.

## Inicialização e operação

Na primeira instalação, execute no notebook. O primeiro comando deve terminar sem erros e o segundo deve listar `postgres`, `n8n` e `streamlit`. Só então inicie os serviços.

```powershell
docker compose config --quiet
docker compose config --services
docker compose up -d --build
docker compose ps
```

| Serviço | Acesso |
| --- | --- |
| n8n | [http://localhost:5678](http://localhost:5678). Crie a conta de proprietário no primeiro acesso. |
| Streamlit | [http://localhost:8501](http://localhost:8501) |
| PostgreSQL | `postgres:5432`, pela rede do Compose |

Use `docker compose stop` para parar, `docker compose start` para retomar e `docker compose restart` para reiniciar os containers existentes. Após mudar o Compose ou o `.env`, reaplique a configuração com `docker compose up -d`. Após mudar as dependências, execute `docker compose up -d --build --no-deps streamlit`. Alterações de código em `dashboard/` são carregadas a partir da pasta montada.

## Executar um ambiente já instalado

Na raiz do projeto, rode `./scripts/start_demo.ps1`. Ele inicia os containers existentes e aguarda os healthchecks. Para a apresentação, siga o [roteiro da demonstração](docs/demo_script.md). Ao encerrar, use `docker compose stop` para preservar os volumes.

## Dashboard da C1

Abra [http://localhost:8501](http://localhost:8501). A barra lateral oferece **Atualizar dados**, seis páginas de gestão e o simulador da C2. As datas são apresentadas no horário de São Paulo.

| Página | Uso |
| --- | --- |
| Visão geral | Indicadores, três gráficos e eventos recentes. Distingue recuperações acumuladas de vagas recuperadas ainda ocupadas. |
| Agenda | Capacidade futura por estado, filtros de agendamento e cancelamento com confirmação. |
| Fila de espera | Prioridade, tempo de espera, disponibilidade para antecipação e filtros. |
| Ofertas | Estados persistidos, prazos, respostas e indicação de prazo vencido em ofertas ainda pendentes. |
| Histórico operacional | Eventos por tipo e período, com seleção dos detalhes operacionais. |
| Diagnóstico | Verificação do Streamlit, PostgreSQL e n8n. |

Em **Agenda**, selecione uma consulta futura e confirme o cancelamento. A interface envia o ID ao webhook B1 e lê novamente o estado do PostgreSQL. Se o resultado ficar indeterminado, consulte a agenda com **Atualizar dados** antes de confirmar outra tentativa. As outras páginas consultam dados atuais ao abrir ou atualizar.

Para atualizar somente a imagem do dashboard após mudança de dependência, use:

```powershell
docker compose up -d --build --no-deps streamlit
```

Para testar as páginas, os filtros e o tratamento de falhas no notebook:

```powershell
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
Get-Content -Encoding utf8 -Raw .\tests\test_dashboard.py | docker compose exec -T streamlit python -
```

O teste padrão usa PostgreSQL em somente leitura e simula as falhas HTTP. A opção `--cancel-appointment ID` após `python -` aciona o webhook publicado e modifica o cenário sintético. Use essa opção somente com autorização explícita e um ID válido da agenda.

## Simulador do paciente da C2

No painel local, abra **Atendimento simulado → Simulador do paciente**. Use o seletor para buscar um paciente fictício por nome ou ID. Pacientes com ofertas válidas aparecem primeiro. Na conversa, confira o procedimento, o horário da consulta e o prazo da oferta antes de usar **Aceitar consulta** ou **Recusar oferta**. A página relê o banco após a resposta. Use **Atualizar mensagens** para conferir o estado atual, inclusive após timeout.

A conversa é uma representação dos registros do PostgreSQL, sem envio de mensagens externas. Ações aparecem somente enquanto a oferta está pendente e dentro do prazo. Uma oferta ainda pendente com prazo vencido e uma oferta com expiração registrada aparecem com textos distintos. O ID de uma eventual reoferta aparece no controle da simulação, fora da conversa anterior.

### Demonstrar a recusa e o aceite

1. Confira se o agendamento 1 está agendado e a vaga 1 ainda faz parte do cenário inicial. Use o [procedimento de reset](#restaurar-o-cenário-da-a2) somente com autorização, se precisar reproduzir esse cenário.
2. Na **Agenda**, cancele o agendamento 1 e anote o ID da oferta exibida. No cenário inicial, a oferta vai para o paciente fictício 102.
3. No **Simulador do paciente**, selecione 102 e recuse a oferta. Anote o ID da reoferta exibido no controle da simulação. No cenário inicial, a B2 escolhe o paciente 103.
4. Troque pelo paciente que recebeu a reoferta e aceite. Confira a confirmação e o ID do novo agendamento.
5. Em **Visão geral**, **Agenda**, **Fila de espera** e **Histórico operacional**, confirme a recuperação da vaga, o novo agendamento, a situação da fila e os eventos.

Os IDs de ofertas e agendamentos são gerados no banco. Em um cenário já usado, consulte os estados atuais e siga a seleção feita pelo backend. A validação da C2 usou a vaga 4 e a reoferta foi para o paciente 104 porque o 103 já estava agendado na vaga 1.

### Testar a C2 no notebook

```powershell
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
Get-Content -Encoding utf8 -Raw .\tests\test_simulator.py | docker compose exec -T streamlit python -
```

O teste padrão lê o banco e simula falhas HTTP no AppTest. As opções `--reject OFERTA PACIENTE VAGA` e `--accept OFERTA PACIENTE VAGA`, após `python -`, acionam a B2 de produção e alteram o cenário sintético. Execute cada operação somente com autorização e os IDs atuais do banco.

## Validação manual e diagnóstico

1. Em `docker compose ps`, confirme que o PostgreSQL aparece como `healthy` e que os outros dois serviços estão em execução. Confirme que as portas 5678 e 8501 estão publicadas em `127.0.0.1` e que o PostgreSQL está sem porta publicada.
2. Verifique o endpoint HTTP no PowerShell. O resultado esperado é `200`.

   ```powershell
   (Invoke-WebRequest -UseBasicParsing http://localhost:5678/healthz).StatusCode
   ```

3. Abra **Diagnóstico** no Streamlit e confirme os três status de sucesso. O diagnóstico consulta `SELECT 1` no PostgreSQL e acessa `/healthz` do n8n pela rede interna. Use **Verificar novamente as conexões** para repetir os testes.
4. Valide o caminho de rede do n8n até o PostgreSQL com um teste TCP. O resultado esperado é `PostgreSQL acessível via TCP`. A verificação de autenticação e consulta SQL é feita pelo Streamlit no passo anterior.

   ```powershell
   docker compose exec n8n node -e "const socket = require('node:net').connect(5432, 'postgres'); socket.setTimeout(5000); socket.on('connect', () => { console.log('PostgreSQL acessível via TCP'); socket.end(); }); socket.on('timeout', () => socket.destroy(new Error('Tempo limite excedido')));"
   ```

5. Execute `docker compose stop n8n` e clique no botão do Streamlit. O diagnóstico do n8n deve mostrar uma mensagem controlada e o PostgreSQL deve continuar conectado. Execute `docker compose start n8n` e verifique novamente após o retorno do serviço. Para testar o PostgreSQL, repita com `docker compose stop postgres` e `docker compose start postgres`. Aguarde o estado `healthy` antes da nova tentativa.
6. Se um serviço falhar ao iniciar ou uma porta estiver ocupada, consulte `docker compose ps` e `docker compose logs --tail 100 postgres n8n streamlit`. Se o PostgreSQL estiver saudável e a consulta falhar, confira as variáveis do `.env` e a credencial já inicializada no volume.

## Aplicar a A2 no notebook

Na raiz do repositório, com o container `postgres` em execução, copie os scripts para o container e aplique-os na ordem abaixo. Os arquivos são copiados para preservar o UTF-8 e permitir que o `psql` resolva caminhos relativos no reset. A primeira aplicação cria o schema `oftalmo` no banco existente. Para repor dados em um schema já criado, use o reset.

```powershell
$scripts = @(
    './database/schema.sql',
    './database/functions.sql',
    './database/seed.sql',
    './database/reset_demo.sql',
    './tests/test_business_rules.sql'
)

docker compose exec -T postgres mkdir -p /tmp/oftalmo-a2
if ($LASTEXITCODE -ne 0) { throw 'Falha ao preparar o diretório no container' }
foreach ($script in $scripts) {
    docker compose cp $script 'postgres:/tmp/oftalmo-a2/'
    if ($LASTEXITCODE -ne 0) { throw "Falha ao copiar $script" }
}

foreach ($script in @('schema.sql', 'functions.sql', 'seed.sql', 'test_business_rules.sql')) {
    docker compose exec -T postgres psql -X -U healthtech -d oftalmologia -v ON_ERROR_STOP=1 -f "/tmp/oftalmo-a2/$script"
    if ($LASTEXITCODE -ne 0) { throw "Falha ao executar $script" }
}
```

O seed exige tabelas vazias e insere 150 pacientes fictícios, 100 vagas e 50 entradas na fila. Os testes T01–T16 exigem o cenário inicial. As mudanças de dados são revertidas ao final de cada grupo de testes. Como identidades podem avançar mesmo com `ROLLBACK`, obtenha os IDs gerados nos resultados das funções. Para repetir apenas os testes com o cenário inicial e os arquivos já copiados, use o comando abaixo. O teste de concorrência usa [duas sessões do PostgreSQL](tests/test_concurrency.md).

```powershell
docker compose exec -T postgres psql -X -U healthtech -d oftalmologia -v ON_ERROR_STOP=1 -f /tmp/oftalmo-a2/test_business_rules.sql
```

### Demonstrar cancelamento, recusa e aceite

Com o cenário inicial, execute o bloco abaixo. Ele cancela o agendamento `1` na vaga `1`, recusa a oferta de B (paciente `102`) e aceita a de C (paciente `103`). As variáveis do `psql` capturam os IDs gerados.

```powershell
@'
BEGIN;
SELECT (oftalmo.cancel_and_reoffer(1)->>'offer_id')::bigint AS offer_b \gset
SELECT (oftalmo.reject_offer(:offer_b)->>'next_offer_id')::bigint AS offer_c \gset
SELECT oftalmo.accept_offer(:offer_c) AS accepted_offer;
SELECT id, patient_id, status, source_offer_id FROM oftalmo.appointments WHERE slot_id = 1 ORDER BY id;
SELECT id, patient_id, priority, entered_at, status FROM oftalmo.waiting_list WHERE id IN (2, 3) ORDER BY id;
SELECT recoveries_total, recovered_slots_occupied FROM oftalmo.operational_indicators;
COMMIT;
'@ | docker compose exec -T postgres psql -X -U healthtech -d oftalmologia -v ON_ERROR_STOP=1
```

O agendamento `1` deve continuar `cancelled`, com um novo agendamento `scheduled` para C. B segue na fila com prioridade 2 e a data de entrada original. Os dois indicadores de recuperação devem valer 1.

### Restaurar o cenário da A2

No ambiente já instalado, use `./scripts/reset_demo.ps1` após verificar no n8n que não há execuções em andamento. O script pede confirmação, confere transações e bloqueios no PostgreSQL e valida o estado inicial. Os comandos SQL abaixo documentam o procedimento manual.


O reset substitui os dados operacionais do schema `oftalmo` pelos dados sintéticos iniciais. Execute-o após autorização e com os webhooks sem chamadas em andamento. O `psql` usa `\ir seed.sql` para ler o seed na mesma pasta do script de reset. Os dois arquivos devem estar em `/tmp/oftalmo-a2` no container, conforme os comandos de cópia acima.

```powershell
docker compose exec -T -e 'PGOPTIONS=-c statement_timeout=12000 -c lock_timeout=5000' postgres psql -X -P pager=off -U healthtech -d oftalmologia -v ON_ERROR_STOP=1 -f /tmp/oftalmo-a2/reset_demo.sql
```

Para confirmar o reset, consulte as contagens e os indicadores. Em ordem, as tabelas devem ter 150 pacientes, 100 vagas, 90 agendamentos, 50 entradas na fila, zero ofertas e zero eventos.

```powershell
@'
SELECT (SELECT count(*) FROM oftalmo.patients) AS patients,
       (SELECT count(*) FROM oftalmo.appointment_slots) AS appointment_slots,
       (SELECT count(*) FROM oftalmo.appointments) AS appointments,
       (SELECT count(*) FROM oftalmo.waiting_list) AS waiting_list,
       (SELECT count(*) FROM oftalmo.slot_offers) AS slot_offers,
       (SELECT count(*) FROM oftalmo.events) AS events;
SELECT * FROM oftalmo.operational_indicators;
'@ | docker compose exec -T -e 'PGOPTIONS=-c statement_timeout=6000 -c lock_timeout=2500' postgres psql -X -P pager=off -U healthtech -d oftalmologia -v ON_ERROR_STOP=1
```

O cenário restaurado deve apresentar 40 consultas agendadas, 35 realizadas, 10 com `no_show`, 5 canceladas, 15 vagas futuras disponíveis e 50 pacientes na fila ativa. Os contadores de reservas, ofertas e recuperações devem voltar a zero.

### Recuperar bloqueios no PostgreSQL

Se um webhook ou o reset ficar aguardando, abra um PowerShell na raiz do repositório e execute o diagnóstico em uma sessão não interativa com prazo limitado. Procure `idle in transaction`, a idade da transação, os PIDs bloqueadores e os locks consultivos concedidos ou em espera.

```powershell
@'
SELECT pid, application_name, state, clock_timestamp() - xact_start AS transaction_age,
       wait_event_type, wait_event, pg_blocking_pids(pid) AS blockers
FROM pg_stat_activity
WHERE datname = current_database() AND pid <> pg_backend_pid()
ORDER BY xact_start NULLS LAST;

SELECT pid, classid, objid, objsubid, mode, granted, waitstart
FROM pg_locks
WHERE locktype = 'advisory' AND classid = 83201 AND objid = 2 AND objsubid = 2;
'@ | docker compose exec -T -e 'PGOPTIONS=-c statement_timeout=6000' postgres psql -X -P pager=off -U healthtech -d oftalmologia -v ON_ERROR_STOP=1
```

O lock `(83201, 2)` é adquirido antes das alterações e liberado no `COMMIT`, no `ROLLBACK` ou ao encerrar a conexão. Se a sessão bloqueadora for uma transação de teste sob seu controle, finalize-a com `ROLLBACK`. Caso contrário, identifique o impacto e obtenha autorização antes de encerrar a sessão ou reiniciar qualquer serviço. Se um restart do PostgreSQL for autorizado e necessário, aguarde o healthcheck e consulte os locks novamente antes de reexecutar a operação.

```powershell
docker compose restart postgres
docker compose ps postgres
docker compose exec -T postgres pg_isready -t 3 -h 127.0.0.1 -U healthtech -d oftalmologia
```

Após um timeout do cliente, confira o estado no banco ou no histórico do n8n antes de repetir a chamada. Os webhooks limitam a espera por locks a 5 s e a execução da instrução SQL a 10 s. Durante o teste controlado, o webhook devolveu HTTP 500 com `internal_error` em 5,12 s e voltou a responder HTTP 409 ao cancelamento duplicado após o `ROLLBACK` da sessão de teste. [Bloqueios explícitos no PostgreSQL 17](https://www.postgresql.org/docs/17/explicit-locking.html)

### Validar B1 e B2 pelas URLs de produção

Com a A2 aplicada, os workflows publicados e o cenário inicial carregado, rode o script na raiz do repositório.

```powershell
.\tests\test_workflows.ps1
```

O teste usa o agendamento `1` e captura os IDs devolvidos pelo n8n. Confere entradas inválidas, registros inexistentes, cancelamento, recusa, aceite e duplicatas. Em cada transição consulta o PostgreSQL para validar a vaga, os candidatos, a fila, os eventos e os indicadores. O script para na primeira falha, usa timeouts e deixa a vaga recuperada no banco. Para repetir, restaure explicitamente [o cenário da A2](#restaurar-o-cenário-da-a2). Consulte o [contrato HTTP](docs/api_contract.md).

### Importar e publicar B1 e B2

Em uma instância nova com a A2 aplicada, importe [cancelamento.json](workflows/cancelamento.json) e [resposta_paciente.json](workflows/resposta_paciente.json) pelo editor do n8n ou pela CLI oficial. Se a instância já tiver esses webhooks, faça backup dos rascunhos e das versões publicadas e mantenha o ID registrado para cada caminho. A importação pela CLI com o mesmo ID atualiza o workflow existente e o deixa despublicado até o comando de publicação.

No notebook validado, os IDs da B1 e da B2 são `W4RC9646IEz6JAY5` e `vR1T6GiRTqoCfzmL`. Para importar por CLI em uma instalação onde esses IDs são os corretos, execute o bloco abaixo na raiz do repositório.

```powershell
docker compose cp ./workflows/cancelamento.json n8n:/tmp/oftalmo-cancelamento.json
docker compose cp ./workflows/resposta_paciente.json n8n:/tmp/oftalmo-resposta-paciente.json
docker compose exec -T n8n n8n import:workflow --input=/tmp/oftalmo-cancelamento.json
docker compose exec -T n8n n8n import:workflow --input=/tmp/oftalmo-resposta-paciente.json
```

Antes de publicar, confirme em cada node Postgres que a credencial local existente aponta para `postgres:5432`, banco `oftalmologia`, usuário `healthtech`. Os JSONs carregam apenas a referência à credencial. Se o ID da credencial for diferente na instância de destino, selecione a credencial já configurada no editor. Publique pelo editor ou rode os comandos abaixo com os IDs da instância de destino. Aguarde a aplicação pelo n8n e confira as URLs de produção.

```powershell
docker compose exec -T n8n n8n publish:workflow --id=W4RC9646IEz6JAY5
docker compose exec -T n8n n8n publish:workflow --id=vR1T6GiRTqoCfzmL
docker compose exec -T n8n n8n export:workflow --id=W4RC9646IEz6JAY5 --published --output=/tmp/oftalmo-b1-publicado.json
docker compose exec -T n8n n8n export:workflow --id=vR1T6GiRTqoCfzmL --published --output=/tmp/oftalmo-b2-publicado.json
```

Os backups do notebook foram guardados no volume do n8n em `/home/node/.n8n/oftalmo-b1-b2-backup-20261129/`. [CLI oficial do n8n](https://docs.n8n.io/hosting/cli-commands/)

Consulte o [contrato do banco](docs/database_contract.md) para estados, funções, indicadores e expiração de ofertas.

## Limitações do MVP

O projeto é uma prova de conceito acadêmica executada localmente com dados exclusivamente sintéticos. A comunicação do paciente é simulada, sem integração com WhatsApp ou sistemas municipais. A elegibilidade usa regras e as prioridades são experimentais. Machine Learning e automação periódica de expiração ficaram fora do MVP. O roteiro completo de concorrência da A2 permanece pendente. A validação cobre a demonstração acadêmica. Requisitos completos de produção e eficácia clínica estão fora dessa validação.

## Colaboração Git

Use `develop` para implementação, testes e sincronização entre desktop e notebook. A branch `main` é a versão estável. Antes de editar, confirme a branch com `git branch --show-current`. No notebook, com a cópia de trabalho limpa e na `develop`, atualize com `git pull --ff-only origin develop`.

Versione o `.env.example` com os placeholders. Mantenha credenciais, volumes e arquivos locais fora do Git.

Consulte [a arquitetura](docs/architecture.md) e [o progresso](docs/progress.md).
