# Roteiro de demonstração da ESPERIA

## Antes da apresentação

1. Abra o Docker Desktop e aguarde o engine.
2. Na raiz do projeto, execute `./scripts/start_demo.ps1`. Para um ambiente ainda não criado, siga a [primeira instalação](../README.md#inicialização-e-operação).
3. Abra [o dashboard](http://localhost:8501) e confira os três serviços em **Diagnóstico**.
4. Se o cenário já tiver sido utilizado, verifique no n8n em **Overview → Executions** que não há execuções em `Running` ou `Waiting`. Feche as ações em andamento e execute `./scripts/reset_demo.ps1`. Digite `RESTAURAR` para confirmar. O script verifica o PostgreSQL, aplica o reset e valida as contagens.
5. Abra **Visão geral**. O cenário inicial tem 150 pacientes, 100 vagas, 90 agendamentos, 50 fichas na fila, zero ofertas, zero eventos e zero recuperações. Na tela, confira 40 consultas futuras, 50 pacientes na fila ativa, 15 vagas futuras disponíveis e zero vagas reservadas.

## Apresentar o fluxo

| Passo | O que mostrar |
| --- | --- |
| 1. Abrir **Agenda** | Localize o agendamento **1**, da vaga **1**, e confirme que está agendado no futuro. Selecione-o no controle de cancelamento, marque a confirmação e clique em **Cancelar agendamento**. |
| 2. Conferir a oferta | A Agenda mostra o cancelamento e o ID da oferta criada. Na **Agenda**, confira a vaga 1 reservada. Em **Ofertas**, confira o candidato **102**. |
| 3. Recusar como paciente 102 | Em **Atendimento simulado → Simulador do paciente**, busque **102**, abra a mensagem e clique em **Recusar oferta**. Mostre a confirmação e o registro de reoferta no controle lateral. |
| 4. Aceitar como paciente 103 | Troque para **103**, confira a reoferta e clique em **Aceitar consulta**. Mostre a confirmação e o ID do novo agendamento. Use os IDs exibidos naquela execução. |
| 5. Voltar ao painel | Na **Visão geral**, confira **1 recuperação acumulada**, **1 vaga recuperada ocupada**, **49 pacientes na fila ativa** e **0 ofertas pendentes**. Mantenha a taxa histórica no contexto do cenário sintético. |
| 6. Mostrar a trilha | Na **Agenda**, o agendamento 1 aparece cancelado e o novo atendimento está agendado. Na **Fila**, o 102 voltou a aguardar com a mesma prioridade e data de entrada, e o 103 está agendado. Nas **Ofertas**, a primeira aparece recusada e a segunda aceita. No **Histórico operacional**, destaque cancelamento, seleção, criação, recusa, aceite e recuperação. O roteiro produz dez eventos. |

## Recuperar e repetir

- Em caso de falha de conexão ou timeout, use **Atualizar dados** ou **Atualizar mensagens** antes de repetir a ação. Confira a Agenda, Ofertas e Histórico para identificar efeitos já persistidos.
- Em caso de oferta vencida, use **Atualizar mensagens** e confira o estado. Para reapresentar o roteiro desde o início, execute o reset com autorização e sem execuções em andamento.
- Se os serviços estiverem parados, execute `./scripts/start_demo.ps1`. Para diagnosticar, use `docker compose ps --all` e `docker compose logs --tail 50 postgres n8n streamlit`. Para bloqueios, siga o [procedimento de recuperação](../README.md#recuperar-bloqueios-no-postgresql).
- As suítes SQL e HTTP são para homologação. `./tests/test_workflows.ps1` consome o cenário inicial. Execute o reset antes de reapresentar.
- Após a apresentação, encerre com `docker compose stop`. Os dados e workflows ficam nos volumes do projeto.
