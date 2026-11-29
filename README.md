# HealthTech — Oftalmologia SCS

MVP acadêmico de Inteligência Artificial da USCS voltado à gestão de filas oftalmológicas de São Caetano do Sul. A demonstração pretende recuperar vagas liberadas por cancelamentos, identificar pacientes elegíveis, oferecer consultas e acompanhar indicadores operacionais.

A etapa A1 foi concluída no notebook. A A2, que implementa a camada operacional e o motor de elegibilidade no PostgreSQL, está funcionalmente concluída para o MVP. Seu encerramento depende da confirmação do reset. B1 é a próxima etapa. Todos os dados usados no projeto serão sintéticos.

## Stack

| Componente | Versão |
| --- | --- |
| Docker Compose | v2, fornecido pelo Docker Desktop |
| PostgreSQL | Imagem oficial [`postgres:17.12`](https://hub.docker.com/_/postgres/tags?name=17.12) |
| n8n self-hosted | Imagem oficial estável [`n8nio/n8n:2.49.8-debian`](https://hub.docker.com/layers/n8nio/n8n/2.49.8-debian/images/sha256-14aad5fd1a79683b4a650a80bb26fca4f99411a0feb4b0029d6fe3629fb9207f), com SQLite interno |
| Python | Imagem oficial [`python:3.12.16-slim`](https://hub.docker.com/_/python/tags?name=3.12.16-slim) |
| Dependências Python | Streamlit 1.67.0, psycopg 3.3.9 com extra `binary` e requests 2.34.2 |

## Pré-requisitos

- Desktop de desenvolvimento com Git, PowerShell e editor de código. As verificações locais são estáticas.
- Notebook Windows com WSL2, Docker Desktop em execução no modo de containers Linux e Docker Compose v2. Verifique com `docker compose version`.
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
│   └── app.py
├── tests/               # regras de negócio e roteiro de concorrência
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

Execute no notebook. O primeiro comando deve terminar sem erros e o segundo deve listar `postgres`, `n8n` e `streamlit`. Só então inicie os serviços.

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

Use `docker compose stop` para parar, `docker compose start` para retomar e `docker compose restart` para reiniciar os containers existentes. Após mudar o Compose ou o `.env`, reaplique a configuração com `docker compose up -d`. Após mudar as dependências, execute `docker compose up -d --build streamlit`. Alterações em `dashboard/app.py` são carregadas a partir da pasta montada.

## Validação manual e diagnóstico

1. Em `docker compose ps`, confirme que o PostgreSQL aparece como `healthy` e que os outros dois serviços estão em execução. Confirme que as portas 5678 e 8501 estão publicadas em `127.0.0.1` e que o PostgreSQL está sem porta publicada.
2. Verifique o endpoint HTTP no PowerShell. O resultado esperado é `200`.

   ```powershell
   (Invoke-WebRequest -UseBasicParsing http://localhost:5678/healthz).StatusCode
   ```

3. Abra o Streamlit e confirme os três status de sucesso. O diagnóstico consulta `SELECT 1` no PostgreSQL e acessa `/healthz` do n8n pela rede interna. Use **Verificar novamente as conexões** para repetir os testes.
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

O reset substitui os dados operacionais do schema `oftalmo` pelos dados sintéticos iniciais. O `psql` usa `\ir seed.sql` para ler o seed na mesma pasta do script de reset. Os dois arquivos devem estar em `/tmp/oftalmo-a2` no container, conforme os comandos de cópia acima.

```powershell
docker compose exec -T postgres psql -X -U healthtech -d oftalmologia -v ON_ERROR_STOP=1 -f /tmp/oftalmo-a2/reset_demo.sql
```

Para confirmar o reset, verifique se o script terminou com sucesso e consulte os indicadores.

```powershell
docker compose exec -T postgres psql -X -U healthtech -d oftalmologia -v ON_ERROR_STOP=1 -c 'SELECT * FROM oftalmo.operational_indicators;'
```

O cenário restaurado deve apresentar 40 consultas agendadas, 35 realizadas, 10 com `no_show`, 5 canceladas, 15 vagas futuras disponíveis e 50 pacientes na fila ativa. Os contadores de reservas, ofertas e recuperações devem voltar a zero.

### Recuperar bloqueios no PostgreSQL

Se o reset ou outra operação ficar aguardando, use uma segunda sessão `psql` no notebook para identificar as sessões bloqueadas e os PIDs que as bloqueiam. Os objetos de diagnóstico pertencem ao schema do sistema `pg_catalog`.

```sql
SELECT pid, wait_event, pg_catalog.pg_blocking_pids(pid) AS pids_bloqueadores
FROM pg_catalog.pg_stat_activity
WHERE datname = pg_catalog.current_database() AND wait_event_type = 'Lock'
ORDER BY pid;
```

Na sessão que detém o bloqueio, encerre a transação de teste com `ROLLBACK;` se ainda tiver acesso a ela. Se o bloqueio persistir e for necessário interromper temporariamente o acesso ao banco local, reinicie apenas o serviço `postgres`.

```powershell
docker compose restart postgres
docker compose ps postgres
```

O restart encerra as conexões, reverte transações ainda não confirmadas e libera seus bloqueios. O volume `postgres_data` conserva os dados confirmados. Aguarde o estado `healthy`, reconecte o `psql` e execute novamente o reset se for a operação que ficou interrompida. Confirme o resultado pelos indicadores acima. [Docker Compose restart](https://docs.docker.com/reference/cli/docker/compose/restart/) · [Bloqueios explícitos no PostgreSQL 17](https://www.postgresql.org/docs/17/explicit-locking.html)

Consulte o [contrato do banco](docs/database_contract.md) para estados, funções, indicadores e expiração de ofertas, e o [contrato dos webhooks](docs/api_contract.md) para as próximas automações.

## Colaboração Git

Use `develop` para implementação, testes e sincronização entre desktop e notebook. A branch `main` é a versão estável. Antes de editar, confirme a branch com `git branch --show-current`. No notebook, com a cópia de trabalho limpa e na `develop`, atualize com `git pull --ff-only origin develop`.

Versione o `.env.example` com os placeholders. Mantenha credenciais, volumes e arquivos locais fora do Git.

Consulte [a arquitetura](docs/architecture.md) e [o progresso](docs/progress.md).
