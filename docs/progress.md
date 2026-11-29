# Progresso do projeto

| Etapa | Escopo | Estado |
| --- | --- | --- |
| A1 | Infraestrutura | Concluída e validada no notebook |
| A2 | Banco de dados e motor de elegibilidade | Funcionalmente concluída para o MVP. Encerramento condicionado à confirmação do reset. |
| B1 | Automação de cancelamento | Próxima etapa, pendente de início |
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

## A2 — Banco de dados e motor de elegibilidade

- Schema operacional `oftalmo` com seis tabelas, restrições de integridade e view de indicadores.
- Funções transacionais de seleção, cancelamento, oferta, recusa, aceite e expiração. As mudanças de estado e os eventos são gravados na mesma transação.
- Seed determinístico com 150 pacientes fictícios, 100 vagas e 50 entradas na fila. Reset transacional e roteiro de demonstração com oferta para B e recuperação por C.
- Testes SQL T01–T16, roteiro de concorrência em duas sessões e contratos do banco e dos webhooks futuros.

### Verificações realizadas no desktop

- Conferência estática dos arquivos SQL e das assinaturas documentadas, da distribuição e dos IDs do seed e da cobertura dos casos T01–T16.
- Análise de sintaxe dos blocos PowerShell do README e conferência dos exemplos JSON e links locais.

### Resultados confirmados no notebook

- PostgreSQL 17.12 e n8n 2.49.8 operacionais, com consultas ao PostgreSQL pelo n8n validadas.
- Schema `oftalmo` criado com seis tabelas e as funções SQL operacionais. Dados sintéticos validados.
- Testes funcionais T01–T16 aprovados. Criação de ofertas e reserva de vagas validadas. A rejeição de operações em vagas indisponíveis foi observada.

### Pendências de encerramento

- **Reset do cenário.** A confirmação da restauração dos dados sintéticos após o reset é a condição para encerrar formalmente a A2. [Procedimento de reset](../README.md#restaurar-o-cenário-da-a2)
- **Concorrência.** Na execução parcial em duas sessões, `pg_catalog.pg_stat_activity` mostrou operações aguardando bloqueios consultivos, incluindo o reset. A validação completa foi adiada e segue sem aprovação. É uma pendência técnica não bloqueante para o MVP. [Roteiro de concorrência](../tests/test_concurrency.md) · [Recuperação de bloqueios](../README.md#recuperar-bloqueios-no-postgresql)
