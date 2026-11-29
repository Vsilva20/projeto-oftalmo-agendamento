# HealthTech — Oftalmologia SCS

MVP acadêmico de Inteligência Artificial da USCS voltado à gestão de filas oftalmológicas de São Caetano do Sul. A demonstração pretende recuperar vagas liberadas por cancelamentos, identificar pacientes elegíveis, oferecer consultas e acompanhar indicadores operacionais.

A etapa A1 foi concluída com a validação no notebook do ambiente local com PostgreSQL, n8n e a tela de diagnóstico em Streamlit. A próxima etapa é A2, dedicada ao banco de dados. Todos os dados usados no projeto serão sintéticos.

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
├── database/
├── workflows/
├── dashboard/
│   ├── Dockerfile
│   ├── .dockerignore
│   ├── requirements.txt
│   └── app.py
├── tests/
└── docs/
    ├── architecture.md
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

## Colaboração Git

Use `develop` para implementação, testes e sincronização entre desktop e notebook. A branch `main` é a versão estável. Antes de editar, confirme a branch com `git branch --show-current`. No notebook, com a cópia de trabalho limpa e na `develop`, atualize com `git pull --ff-only origin develop`.

Versione o `.env.example` com os placeholders. Mantenha credenciais, volumes e arquivos locais fora do Git.

Consulte [a arquitetura](docs/architecture.md) e [o progresso](docs/progress.md).
