# Progresso do projeto

| Etapa | Escopo | Estado |
| --- | --- | --- |
| A1 | Infraestrutura | Implementada. Aguardando validação no notebook. |
| A2 | Banco de dados | Pendente |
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

### Validação pendente no notebook

- Executar `docker compose config --quiet` e `docker compose config --services`.
- Construir e iniciar os containers manualmente. Confirmar a saúde do PostgreSQL, o acesso ao editor do n8n e os status do Streamlit.
- Verificar a comunicação do n8n com o PostgreSQL e testar a recuperação do diagnóstico após a parada e a retomada dos serviços.

O procedimento está no [README](../README.md). Atualize o estado da A1 após a validação.
