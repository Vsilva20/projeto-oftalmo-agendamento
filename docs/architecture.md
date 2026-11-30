# Arquitetura técnica

O ambiente A1 é executado no notebook por Docker Compose. Os três serviços compartilham a rede padrão do projeto e resolvem os nomes `postgres` e `n8n` pelo DNS do Docker.

| Componente | Responsabilidade | Persistência |
| --- | --- | --- |
| PostgreSQL | Fonte de verdade dos dados operacionais. O schema `oftalmo` contém pacientes sintéticos, filas, vagas, agendamentos, ofertas e eventos. | `postgres_data` em `/var/lib/postgresql/data` |
| n8n | Orquestrador das operações de escrita. Pode acessar o banco pela rede do Compose quando um workflow configurar a credencial PostgreSQL. | `n8n_data` em `/home/node/.n8n` |
| Streamlit | Dashboard administrativo da C1. Lê o PostgreSQL e solicita cancelamentos via B1 e respostas simuladas de ofertas via B2. | Código local montado em `/app`, em modo somente leitura no container |

O SQLite interno do n8n armazena workflows, configurações e credenciais do orquestrador. Dados operacionais de saúde serão armazenados exclusivamente no PostgreSQL. O n8n usa a variável `N8N_ENCRYPTION_KEY` para criptografar as suas credenciais.

## Comunicação

| Origem | Destino | Uso |
| --- | --- | --- |
| Navegador | `http://localhost:5678` | Editor do n8n com conta local |
| Navegador | `http://localhost:8501` | Dashboard e diagnóstico |
| Streamlit | `postgres:5432` | Consultas de leitura do dashboard e `SELECT 1` no diagnóstico |
| Streamlit | `http://n8n:5678/healthz` | Verificação de comunicação HTTP |
| Streamlit | `http://n8n:5678/webhook/appointments/cancel` | Cancelamento confirmado na agenda |
| Streamlit | `http://n8n:5678/webhook/offers/respond` | Aceite ou recusa no simulador local |
| n8n | `postgres:5432` | Funções de escrita da B1 e da B2 |

O Compose publica apenas as portas do n8n e do Streamlit em `127.0.0.1`. O PostgreSQL fica acessível aos containers pela rede do projeto. O Streamlit aguarda o PostgreSQL responder ao `pg_isready` antes de iniciar. As verificações na página usam timeouts e exibem mensagens controladas em caso de falha.

## Camada operacional da A2

As funções do PostgreSQL concentram a seleção de candidatos e as transições de cancelamento, oferta, recusa, aceite e expiração. O histórico guarda o agendamento original cancelado e vincula a recuperação a uma oferta aceita. Os eventos são gravados na mesma transação das mudanças operacionais.

Um bloqueio consultivo transacional compartilhado serializa operações de escrita, com bloqueios de linha nas entidades alteradas. O MVP prioriza consistência e passa a executar uma operação crítica por vez, inclusive para vagas diferentes. Restrições relacionais e índices únicos completam essa proteção. O reset usa o mesmo bloqueio e repõe apenas os dados sintéticos das seis tabelas do MVP.

O n8n consome os retornos JSONB das funções da B1 e da B2. O Streamlit usa a view de indicadores e uma consulta específica para contar apenas agendamentos futuros. A instalação sobre o PostgreSQL existente é manual por `psql`. Consulte o [README](../README.md), o [contrato do banco](database_contract.md) e o [contrato dos webhooks](api_contract.md).

## Dashboard administrativo

`app.py` registra seis páginas administrativas e o simulador com a navegação nativa do Streamlit. `views.py` usa `components.py` para rótulos, filtros e horários locais. `database.py` abre conexões de curta duração em modo somente leitura, com timeout e schema qualificado. `services.py` concentra o cliente HTTP de produção e o diagnóstico. O simulador usa o cliente da B2.

As páginas consultam o estado do banco em cada carregamento e rerun. Após um cancelamento, o Streamlit refaz as consultas. Se a requisição falhar sem confirmar o resultado, o Streamlit verifica o status no PostgreSQL e exige uma atualização antes de permitir nova tentativa.

## Simulação de atendimento

`simulator.py` reconstrói a conversa com as ofertas e o agendamento vinculado ao paciente selecionado. O cliente B2 valida a resposta e a página relê as tabelas operacionais antes de exibir a confirmação. A conversa é uma visualização local do PostgreSQL. A reoferta e a gravação de respostas continuam a cargo da B2 e das funções do banco.

## Operação da demonstração

Os volumes nomeados conservam os dados do PostgreSQL e as configurações, credenciais e workflows do n8n. O script de inicialização usa os containers instalados. O reset executa os scripts SQL operacionais com limites de espera e repõe o cenário sintético. Consulte o [roteiro da demonstração](demo_script.md).
