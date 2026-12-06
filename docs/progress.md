# Progresso do projeto

| Etapa | Escopo | Estado |
| --- | --- | --- |
| A1 | Infraestrutura | Concluída e validada no notebook |
| A2 | Banco de dados e motor de elegibilidade | Validada para o MVP, com reset confirmado e roteiro completo de concorrência pendente |
| B1 | Automação de cancelamento | Concluída, publicada e validada por HTTP e PostgreSQL |
| B2 | Automação de respostas | Concluída, publicada e validada por HTTP e PostgreSQL |
| C1 | Dashboard | Concluída e validada no notebook |
| C2 | Simulador do paciente | Concluída e validada no notebook |
| D1 | Machine Learning (opcional) | Adiada para depois do MVP |
| E1 | Integração e demonstração | Concluída e pronta para apresentação |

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

As versões declaradas constam no [README](../README.md) e na configuração do projeto. Durante a validação da B1 e da B2, o notebook informou Docker Compose 5.7.1.

### Verificação de infraestrutura pendente

- Teste da recuperação da tela de diagnóstico após a parada e a retomada do n8n e do PostgreSQL. A missão validou a infraestrutura em execução.

## A2 — Banco de dados e motor de elegibilidade

- Schema operacional `oftalmo` com seis tabelas, restrições de integridade e view de indicadores.
- Funções transacionais de seleção, cancelamento, oferta, recusa, aceite e expiração. As mudanças de estado e os eventos são gravados na mesma transação.
- Seed determinístico com 150 pacientes fictícios, 100 vagas e 50 entradas na fila. Reset transacional e roteiro de demonstração com oferta para B e recuperação por C.
- Testes SQL T01–T16, roteiro de concorrência em duas sessões e contratos do banco e dos webhooks.

### Verificações realizadas no desktop

- Conferência estática dos arquivos SQL e das assinaturas documentadas, da distribuição e dos IDs do seed e da cobertura dos casos T01–T16.
- Análise de sintaxe dos blocos PowerShell do README e conferência dos exemplos JSON e links locais.

### Resultados confirmados no notebook

- PostgreSQL 17.12 e n8n 2.49.8 operacionais, com consultas ao PostgreSQL pelo n8n validadas.
- Schema `oftalmo` criado com seis tabelas e as funções SQL operacionais. Dados sintéticos validados.
- Testes funcionais T01–T16 aprovados. Criação de ofertas e reserva de vagas validadas. A rejeição de operações em vagas indisponíveis foi observada.

### Reset e concorrência

- **Reset do cenário.** A restauração foi confirmada no notebook durante a validação da B1/B2. [Procedimento de reset](../README.md#restaurar-o-cenário-da-a2)
- **Concorrência.** Na execução parcial em duas sessões, `pg_catalog.pg_stat_activity` mostrou operações aguardando bloqueios consultivos, incluindo o reset. A validação completa foi adiada e segue sem aprovação. É uma pendência técnica não bloqueante para o MVP. [Roteiro de concorrência](../tests/test_concurrency.md) · [Recuperação de bloqueios](../README.md#recuperar-bloqueios-no-postgresql)

## B1 e B2 — Validação no notebook em 29–30/11/2026

A `develop` estava limpa em `4e0b9c1` no início. O Docker Engine reportou 29.9.3, o Compose 5.7.1, o PostgreSQL 17.12 e o n8n 2.49.8. O Streamlit 1.67.0 executou em Python 3.12.16. `docker compose config --quiet`, `docker compose config --services`, `docker compose ps --all`, `pg_isready` e os healthchecks HTTP do n8n (/healthz e /healthz/readiness) e do Streamlit passaram. PostgreSQL sem porta publicada e n8n/Streamlit em loopback.

### Diagnóstico e correções

- O endpoint B2 devolveu HTTP 404 de rota inexistente. `n8n list:workflow` e `n8n export:workflow` confirmaram que a B2 existia no n8n local apenas como rascunho, com `activeVersionId` nulo. Esse era o impedimento confirmado para chamar a URL de produção. O rascunho e a versão publicada da B1 diferiam no nome do IF. As ramificações, os parâmetros PostgreSQL e as respostas continuavam equivalentes. As duas definições estavam sem dados fixados.
- Os logs mostraram consultas anteriores esperando `pg_advisory_xact_lock(83201, 2)` perto de um encerramento de conexões. Na inspeção inicial com `pg_stat_activity`, `pg_locks` e `pg_blocking_pids`, não havia transação aberta nem sessão bloqueadora. A B1 original respondeu em 0,38 s, criou a oferta 12 para o paciente 102 e gravou quatro eventos. Não foi possível atribuir o timeout histórico de 30 s a uma sessão específica. O teste controlado depois confirmou que uma transação aberta pode produzir a mesma espera. O PostgreSQL registrou cancelamento da instrução por lock timeout.
- A B1 original devolveu `invalid_appointment_id` para ID textual e HTTP 422 nativo do n8n para JSON malformado. A B1 e o rascunho B2 retornavam 409 para qualquer erro de negócio. Ambos passaram a receber o corpo como binário, validar o JSON no Code e mapear os erros no Respond to Webhook. As chamadas SQL continuam parametrizadas e qualificadas com `oftalmo`. Os limites locais da chamada são 5 s por bloqueio e 10 s por instrução. Os IFs e a referência PostgreSQL existente foram preservados.
- Antes de importar, foram exportados os dois rascunhos e a versão publicada da B1 para `/home/node/.n8n/oftalmo-b1-b2-backup-20261129/`, no volume do n8n. As correções foram importadas e publicadas pela CLI nos IDs existentes. Os exports finais foram obtidos com `--published` e comparados com as definições testadas. O conteúdo foi verificado com as referências da credencial, sem exportar valores secretos. Os arquivos locais conferem por SHA-256 com os exports revisados.

### Testes e estado observado

| Verificação | Resultado observado |
| --- | --- |
| `tests/test_business_rules.sql` com `psql -X -P pager=off -v ON_ERROR_STOP=1`, `PGOPTIONS` e `ROLLBACK` | T01–T16 passaram no notebook. O teste cobre `cancel_and_reoffer`, `create_slot_offer`, `reject_offer`, `accept_offer` e `expire_offer`. |
| Execução anterior ao reset | B1 gerou a oferta 12. A B2 publicada recusou a oferta 12, retornou a 13 e aceitou a 13, criando o agendamento 105 para o paciente 103. |
| Expiração antes do reset | A B1 criou a oferta sintética 14 para a vaga 4. O teste ajustou somente o prazo dessa oferta no PostgreSQL. A B2 respondeu HTTP 410 `offer_expired` e confirmou no banco oferta `expired`, vaga `available`, retorno do candidato à fila e evento de expiração. |
| Reset autorizado com `reset_demo.sql` e `seed.sql` | `COMMIT` confirmado. Pacientes, vagas, agendamentos, entradas na fila, ofertas e eventos em `150/100/90/50/0/0`. |
| `tests/test_workflows.ps1` nas URLs de produção após o reset | PASS. IDs textuais, JSON malformado e decisão inválida retornaram 400 `invalid_input`. Registros inexistentes retornaram 404 `appointment_not_found` ou `offer_not_found`. A reexecução com o cenário consumido retornou `FAIL` e código 1 antes de chamar qualquer webhook. |
| Cancelamento, recusa e aceite após o reset | HTTP 200 `offer_created` com oferta 1, HTTP 200 `rejected` com `next_offer_id=2`, HTTP 200 `accepted` com `appointment_id=101`. |
| Duplicatas após o reset | HTTP 409 `appointment_not_scheduled` e HTTP 409 `offer_not_pending`. Sem novos registros operacionais. |
| PostgreSQL após o fluxo | Oferta 1 do paciente 102 em `rejected`; oferta 2 do paciente 103 em `accepted`; vaga 1 em `occupied`; agendamento 1 em `cancelled`; agendamento 101 em `scheduled`, vinculado à oferta 2. O paciente 102 ficou em `waiting` e o 103 em `scheduled`. Prioridades e datas de entrada foram preservadas. Dez eventos, zero ofertas pendentes, 49 pacientes na fila ativa e os dois indicadores de recuperação em 1. |
| Espera controlada seguida de `ROLLBACK` | Uma sessão SQL de teste adquiriu o lock com prazo limitado e foi observada em `pg_locks`. B1 respondeu HTTP 500 `internal_error` em 5,12 s. Após o encerramento normal, B1 voltou a retornar HTTP 409 para a mesma duplicata, e `pg_locks` não mostrou locks consultivos ou esperas. |

| Workflow publicado | ID | Versão testada |
| --- | --- | --- |
| [B1 — Cancelamento e reoferta](../workflows/cancelamento.json) | `W4RC9646IEz6JAY5` | `71b32756-de00-4d62-ae05-8dc0efbfaedf` |
| [B2 — Resposta do paciente](../workflows/resposta_paciente.json) | `vR1T6GiRTqoCfzmL` | `d129d159-be1a-4185-94e8-e83545346d76` |

### Arquivos e pendências

- [README](../README.md#restaurar-o-cenário-da-a2), linhas 167, 191, 219 e 229, cobre reset, recuperação de bloqueios, teste HTTP e importação. O [contrato HTTP](api_contract.md#mapeamento-http), linha 51, e o [contrato do banco](database_contract.md#transações-e-concorrência), linha 78, descrevem as respostas e os limites transacionais.
- [Teste PowerShell](../tests/test_workflows.ps1), linhas 22, 73 e 125, executa HTTP, captura a oferta e verifica o resultado SQL. O [roteiro de concorrência A2](../tests/test_concurrency.md), linha 7, passou a usar limites de espera. O roteiro completo segue pendente.
- Os [exports da B1](../workflows/cancelamento.json) e [da B2](../workflows/resposta_paciente.json) registram as versões efetivamente testadas. Os limites transacionais aparecem na linha 39 da B1 e nas linhas 107 e 132 da B2.
- Em 30/11/2026, o desenvolvedor conferiu Overview → Executions no n8n e confirmou que nenhuma execução da B1 ou da B2 estava em `Running` ou `Waiting`. Na captura enviada, todas as execuções visíveis da B1 e da B2 aparecem como `Success`.
- B1 e B2 estão concluídas para o cenário do MVP. O banco ficou com a demonstração validada e pronta para leitura pela C1, que aguarda autorização.

## C1 — Dashboard administrativo

Validação no notebook em 30/11/2026, na branch `develop`. O dashboard está disponível em `http://localhost:8501`.

- As seis páginas são Visão geral, Agenda, Fila de espera, Ofertas, Histórico operacional e Diagnóstico. A navegação usa `st.navigation`, o tema é claro e os horários são exibidos em `America/Sao_Paulo`. O aviso de dados fictícios aparece em todas as páginas.
- A visão geral usa `oftalmo.operational_indicators` e uma consulta de agendamentos com horário futuro. Exibe recuperações acumuladas, vagas recuperadas ainda ocupadas, absenteísmo histórico do cenário sintético, consultas futuras, fila ativa, capacidade e ofertas pendentes. Os três gráficos usam os registros do PostgreSQL.
- As conexões PostgreSQL são de curta duração e operam em modo somente leitura. O cancelamento usa a URL de produção da B1. O cliente HTTP da B2 está disponível para a futura C2. O dashboard distingue uma oferta pendente com prazo vencido sem atualizar o estado do banco.
- Foram declarados pandas 3.1.1, já presente como dependência transitiva, e Plotly 6.7.0. O notebook executou `docker compose up -d --build --no-deps streamlit` com autorização.

### Testes no notebook

| Verificação | Resultado |
| --- | --- |
| Infraestrutura e navegação | Healthchecks HTTP 200 para Streamlit e n8n. Diagnóstico com PostgreSQL conectado. As seis páginas foram abertas no navegador, com inspeção visual da visão geral em 1920 × 1080. |
| Leituras e interface | `tests/test_dashboard.py` passou com AppTest e PostgreSQL real. Conferiu KPIs, três gráficos, filtros, ordem da fila, estados vazios, horário local, detalhes de eventos e transação de leitura. Um teste adicional conferiu intervalo, ID, procedimento, disponibilidade, estado da fila e a exibição de uma oferta pendente vencida simulada. `pg_stat_activity` mostrou zero sessões ociosas em transação. |
| Falhas HTTP | Respostas 400, 404, 409, 410, 500, JSON inválido, falha de conexão e timeout foram simulados no teste. O timeout exigiu nova leitura e não repetiu o POST. Os dois webhooks de produção devolveram HTTP 400 para IDs textuais, em verificações sem alteração de dados. |
| Cancelamento real | Após confirmação no AppTest, a Agenda cancelou o agendamento sintético 4 via B1. O PostgreSQL confirmou a vaga 4 reservada, a oferta 3 pendente para o paciente 102, a entrada correspondente em `offered` e quatro novos eventos. A Agenda mostrou o cancelamento e a Visão geral exibiu 39 consultas futuras, uma vaga reservada e uma oferta pendente. |
| Correção durante a validação | O primeiro teste detectou um rótulo de entidade aplicado à tabela resumida de atividade. A correção separou os rótulos da visão geral e do histórico. Os testes e a navegação foram repetidos com sucesso. |

A oferta 3 foi mantida no cenário sintético, sem reset. O roteiro completo de concorrência da A2 permanece pendente. A C2 é a próxima etapa e aguarda autorização.

## C2 — Simulador do paciente

Concluída e validada no notebook em 30/11/2026, na branch `develop`. A navegação nativa do Streamlit agora inclui **Atendimento simulado**, separado das seis páginas da C1. A página usa o mesmo tema e dispõe o seletor e os controles à esquerda, com a conversa à direita. A inspeção no navegador foi feita em 1920 × 1080.

- `dashboard/simulator.py` reconstrói oferta, recusa, aceite e expiração com `st.chat_message`. O histórico vem do banco e a confirmação do atendimento usa o agendamento vinculado à oferta. O controle pode mostrar o ID da reoferta, e cada conversa exibe apenas as ofertas do paciente selecionado.
- `dashboard/database.py` lista pacientes e conta pendências válidas em `oftalmo.patients` e `oftalmo.slot_offers`. A leitura parametrizada por paciente liga ofertas a `oftalmo.appointment_slots`, `oftalmo.waiting_list` e ao agendamento criado pela oferta, ligado por `oftalmo.appointments.source_offer_id`.
- `dashboard/services.py` valida a estrutura da resposta de `POST /webhook/offers/respond` usando a URL interna configurada. Em caso de timeout ou resposta incerta, o usuário precisa atualizar as mensagens antes de tentar novamente. Uma pendência vencida é identificada na leitura e uma expiração persistida é exibida como encerrada.
- `dashboard/app.py` registrou a rota e `Dockerfile` e `.dockerignore` incluem o novo módulo para builds futuros. A validação usou o bind mount existente e as dependências da C1.

### Testes no notebook

| Testes | Evidência observada |
| --- | --- |
| C2-T01 a T04 | Navegação aberta no navegador. AppTest verificou seleção, conversa sem ofertas, procedimento, data e prazo da oferta real. |
| C2-T05 a T07 | A recusa da oferta 3 pela página chamou a B2. O paciente 102 voltou à fila com prioridade e data de entrada preservadas. A oferta 5 apareceu para o paciente 104. |
| C2-T08 a T13 | O aceite autorizado da oferta 5 pela página chamou a B2 e criou o agendamento 102. A confirmação reapareceu ao abrir outra sessão, as ações foram removidas e o seletor isolou as conversas. |
| C2-T14 | AppTest simulou pendência vencida, expiração registrada e HTTP 410. As ações desapareceram nos dois estados vencidos. Também foram testados timeout sem repetição de POST e resposta com ID divergente. |
| C2-T15 e T16 | A Visão geral exibiu duas recuperações acumuladas. A suíte da C1 passou para as seis páginas. PostgreSQL confirmou vaga 4 ocupada, paciente 104 agendado e os eventos de recusa, reoferta, aceite e recuperação. |

O primeiro teste real passou pela recusa e interrompeu ao procurar a reoferta para 103, que já estava agendado na vaga 1. O PostgreSQL escolheu 104 conforme a fila atual. Após autorização específica, o teste foi retomado pelo aceite da oferta 5. O teste reutilizável `tests/test_simulator.py` passou a separar as duas operações e identifica a reoferta com os IDs persistidos.

A vaga 1 permaneceu com a recuperação anterior e a vaga 4 ficou recuperada pelo paciente 104. No encerramento, o banco mostrava duas vagas recuperadas ocupadas, 48 pacientes na fila ativa e uma oferta pendente na vaga 6. O Streamlit respondeu HTTP 200. Houve um erro transitório de importação durante a edição com recarga automática, seguido de AppTest e navegação aprovados e sem novas exceções nos logs. O cenário foi mantido sem reset. O teste completo de concorrência da A2 segue pendente. A E1 é a próxima etapa obrigatória. D1 permanece opcional.

## C2.1 — Refinamento visual do simulador

Validado no notebook em 30/11/2026, na branch `develop`. O simulador usa duas áreas, com controle compacto e conversa em destaque. A conversa ganhou cabeçalho próprio, padrão local no fundo, balões distintos por remetente, horários, separadores de datas e rodapé informativo. Os botões nativos aparecem em sequência abaixo da oferta válida. O estado vazio permanece dentro da conversa.

- `dashboard/simulator.py` renderiza HTML controlado com os valores do PostgreSQL escapados e horários em `America/Sao_Paulo`. `dashboard/simulator.css` limita o estilo às chaves dos containers do simulador. `dashboard/Dockerfile` e `dashboard/.dockerignore` incluem o CSS para builds futuros. O teste usou o bind mount existente.
- `tests/test_simulator.py` verifica o HTML exibido e as duas ações nativas. AppTest validou os payloads de aceite e recusa com transporte simulado, além de seleção, histórico, expiração, HTTP 410, timeout e remoção das ações depois da resposta. A suíte das seis páginas administrativas também passou.
- A inspeção no navegador em 1920 × 1080 mostrou a oferta válida 4 do paciente 108, o aceite registrado da oferta 5, duas recusas do paciente 102 e a conversa vazia do paciente 101. A Agenda foi aberta depois da inspeção e permaneceu com o tema institucional. As capturas de oferta e aceite foram exibidas durante a verificação.
- O cliente existente chamou a B2 publicada com duas respostas duplicadas na oferta 5 já encerrada. Ambas retornaram conflito, com estado, eventos e indicadores iguais antes e depois da verificação. O Streamlit respondeu HTTP 200. Sem reset ou nova resposta persistida.

O histórico usa um container rolável nativo. Como o Streamlit renderiza cada botão em seu próprio elemento, o conjunto de respostas rápidas fica em um bloco irmão do balão, estilizado para parecer parte da mesma oferta. A etapa E1 aguarda autorização.

## E1 — Homologação final

Homologação concluída em 30/11/2026 no notebook, na branch `develop`. O fluxo da apresentação foi executado em duas bases restauradas, primeiro por HTTP e depois pela interface Streamlit com AppTest. O reset final deixou o ambiente no início do roteiro.

| Critérios | Resultado observado |
| --- | --- |
| Docker Compose, PostgreSQL, n8n e Streamlit | PASS. Engine 29.9.3, Compose 5.7.1, PostgreSQL saudável e healthchecks HTTP 200. n8n e Streamlit no loopback, PostgreSQL na rede interna e dois volumes nomeados. Variáveis obrigatórias verificadas sem exibir valores secretos. O Git ignora o `.env`. |
| Regras SQL e bloqueios | PASS. Seis tabelas, oito funções, view de indicadores, restrições e 22 índices no schema. T01–T16 passaram com `ROLLBACK`, `ON_ERROR_STOP=1` e timeouts. A inspeção encontrou zero transações indevidamente abertas e zero locks consultivos ou em espera. |
| B1 e B2 publicadas, funcionais e versionadas | PASS. Os exports publicados corresponderam aos JSONs da `develop` antes e depois do stop/start. `tests/test_workflows.ps1` validou HTTP 200, 400, 404 e 409 e confirmou o estado no banco. Usou ofertas 11 e 12 e agendamento 105, pois os testes SQL avançaram as identidades ao executar. |
| Dashboard e simulador | PASS. `test_dashboard.py` e `test_simulator.py` passaram. Os testes cobriram filtros, gráficos com dados do banco, diagnóstico, histórico, isolamento entre pacientes, expiração, HTTP 410, falha operacional e timeout sem repetição. Os casos 410 e 500 foram simulados na interface. |
| Fluxo ponta a ponta e indicadores | PASS pela interface com AppTest. A Agenda cancelou o agendamento 1 via B1. O paciente 102 recusou a oferta 1 e manteve a prioridade e a data de entrada. O 103 aceitou a oferta 2 via B2 e recebeu o agendamento 101. A vaga 1 ficou ocupada, com uma recuperação, 49 pacientes em fila ativa, zero ofertas pendentes e dez eventos. |
| Persistência e acesso ao n8n | PASS. O stop/start preservou os mesmos containers e o estado de ofertas, agenda e eventos. Os dois webhooks responderam aos conflitos esperados depois da retomada, confirmando a conexão PostgreSQL do n8n. O desenvolvedor confirmou que a conta continuava acessível e que não havia execuções `Running` ou `Waiting`. |
| Scripts, documentação e reset reproduzível | PASS. `scripts/start_demo.ps1` aguarda os serviços existentes e `scripts/reset_demo.ps1` pede confirmação e verifica o banco. [README](../README.md), [arquitetura](architecture.md) e [roteiro](demo_script.md) atualizados. |
| Cenário inicial e prontidão | PASS. Reset final confirmado com 150 pacientes, 100 vagas, 90 agendamentos, 50 entradas na fila, zero ofertas, eventos e recuperações. O agendamento 1 está futuro e a vaga 1 ocupada. AppTest confirmou os indicadores iniciais e a conversa vazia. |

Limites da liberação acadêmica. O roteiro completo de concorrência segue pendente. As ofertas vencidas são identificadas pela interface e a B2 trata uma tentativa de resposta fora do prazo. A expiração periódica e Machine Learning ficaram fora do MVP. O projeto usa dados sintéticos, critérios experimentais e comunicação simulada em ambiente local. A validação não se estende a produção ou eficácia clínica.

## Identidade visual ESPERIA

Em 05/12/2026, a marca ESPERIA foi aplicada ao título das abas, à visão geral e à central do simulador. A barra lateral usa a imagem original fornecida, com texto alternativo, e o tema adota o verde-petróleo nos controles principais. A imagem também faz parte do build do Streamlit.

No desktop foram conferidos a sintaxe Python, o arquivo PNG, sua inclusão no build e o contraste do novo verde-petróleo com branco. A verificação visual no navegador e o AppTest do dashboard permanecem pendentes no notebook.
