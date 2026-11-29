# Progresso do projeto

| Etapa | Escopo | Estado |
| --- | --- | --- |
| A1 | Infraestrutura | Concluída e validada no notebook |
| A2 | Banco de dados | Próxima etapa, pendente de início |
| B1 | Automação de cancelamento | Pendente |
| B2 | Automação de respostas | Pendente |
| C1 | Dashboard | Pendente |
| C2 | Simulador do paciente | Pendente |
| D1 | Machine Learning (opcional) | Pendente |
| E1 | Integração e demonstração | Pendente |

## A1 — Infraestrutura

- Configuração do Compose com PostgreSQL, n8n e Streamlit, volumes nomeados e portas do navegador limitadas ao loopback.
- Diagnóstico Streamlit com consulta `SELECT 1` e requisição HTTP a `/healthz` do n8n.
- Modelo de ambiente, regras do Git, estrutura para as próximas etapas e documentação de instalação e validação.

### Verificações realizadas no desktop

- Branch `develop` confirmada.
- Versões das três imagens conferidas no Docker Hub.
- YAML analisado com `js-yaml`. Serviços, portas, volumes, variáveis e dependência de inicialização verificados estaticamente.
- Sintaxe de `dashboard/app.py` analisada com a gramática do Python 3.12 e compilada em memória com o Python 3.15 disponível no desktop.
- Geração das duas credenciais locais e regras de exclusão do Git verificadas sem exibir os valores.

### Validação manual confirmada pelo desenvolvedor

- Docker Compose executado com sucesso no notebook. PostgreSQL operacional com estado `healthy`. n8n e Streamlit operacionais.
- Conta administrativa local e credencial PostgreSQL configuradas no n8n. Um workflow de teste SQL executou com sucesso.
- Comunicação entre PostgreSQL, n8n e Streamlit validada.
- Persistência dos workflows e das credenciais do n8n validada.

### Versões registradas no projeto

| Tecnologia | Versão declarada |
| --- | --- |
| Docker Compose | v2 |
| PostgreSQL | `postgres:17.12` |
| n8n | `n8nio/n8n:2.49.8-debian` |
| Python | `python:3.12.16-slim` |
| Streamlit | 1.67.0 |
| psycopg | 3.3.9 com extra `binary` |
| requests | 2.34.2 |

As versões acima constam no [README](../README.md) e na configuração do projeto. A versão exata do Docker Compose instalado no notebook segue pendente de confirmação.

### Verificações específicas pendentes de confirmação

- Execução individual de `docker compose config --quiet` e `docker compose config --services`.
- Conferência das portas publicadas e chamada direta a `http://localhost:5678/healthz` a partir do notebook.
- Teste da recuperação do diagnóstico após a parada e a retomada do n8n e do PostgreSQL.
