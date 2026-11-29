# Arquitetura técnica

O ambiente A1 é executado no notebook por Docker Compose. Os três serviços compartilham a rede padrão do projeto e resolvem os nomes `postgres` e `n8n` pelo DNS do Docker.

| Componente | Responsabilidade | Persistência |
| --- | --- | --- |
| PostgreSQL | Fonte de verdade dos dados operacionais. Nas próximas etapas, armazenará pacientes sintéticos, filas, vagas, agendamentos, ofertas e eventos. | `postgres_data` em `/var/lib/postgresql/data` |
| n8n | Orquestrador das operações de escrita. Pode acessar o banco pela rede do Compose quando um workflow configurar a credencial PostgreSQL. | `n8n_data` em `/home/node/.n8n` |
| Streamlit | Tela de diagnóstico na A1. A arquitetura prevê leituras do PostgreSQL e webhooks do n8n para solicitar escritas nas próximas etapas. | Código local montado em `/app`, em modo somente leitura no container |

O SQLite interno do n8n armazena workflows, configurações e credenciais do orquestrador. Dados operacionais de saúde serão armazenados exclusivamente no PostgreSQL. O n8n usa a variável `N8N_ENCRYPTION_KEY` para criptografar as suas credenciais.

## Comunicação

| Origem | Destino | Uso |
| --- | --- | --- |
| Navegador | `http://localhost:5678` | Editor do n8n com conta local |
| Navegador | `http://localhost:8501` | Diagnóstico Streamlit |
| Streamlit | `postgres:5432` | Conexão autenticada e consulta `SELECT 1` |
| Streamlit | `http://n8n:5678/healthz` | Verificação de comunicação HTTP |
| n8n | `postgres:5432` | Caminho de rede para futuras automações |

O Compose publica apenas as portas do n8n e do Streamlit em `127.0.0.1`. O PostgreSQL fica acessível aos containers pela rede do projeto. O Streamlit aguarda o PostgreSQL responder ao `pg_isready` antes de iniciar. As verificações na página usam timeouts e exibem mensagens controladas em caso de falha.

As etapas de validação estão no [README](../README.md). Os dados da demonstração serão sintéticos.
