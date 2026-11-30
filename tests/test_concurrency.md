# Teste de concorrência em duas sessões

A validação manual foi parcial. Houve espera por bloqueios consultivos, inclusive durante o reset. O teste controlado da B1 confirmou que uma espera controlada encerra com HTTP 500 em cerca de 5 s e que o endpoint volta a responder após o `ROLLBACK` da sessão bloqueadora. A execução completa deste roteiro segue pendente. Consulte o [procedimento de diagnóstico no README](../README.md#recuperar-bloqueios-no-postgresql).

Use o notebook com PostgreSQL em execução e o cenário inicial da A2 carregado. A vaga `97` já está disponível e seu agendamento de origem `97` está cancelado. Abra dois terminais PowerShell na raiz do repositório e execute o comando abaixo em ambos.

```powershell
docker compose exec -e 'PGOPTIONS=-c statement_timeout=25000 -c lock_timeout=20000 -c idle_in_transaction_session_timeout=60000' postgres psql -X -P pager=off -U healthtech -d oftalmologia -v ON_ERROR_STOP=1
```

Prepare as duas sessões antes de abrir a transação. O limite de espera pelo lock é 20 s. Se a sessão B atingir esse limite antes do `COMMIT` da A, encerre a transação da A com `ROLLBACK` e recomece o caso com o cenário inicial. Ao interromper um teste, execute `ROLLBACK` nas sessões com transações abertas e saia com `\q`.

## Duas operações na mesma vaga

1. Na sessão A, crie a oferta e mantenha a transação aberta.

   ```sql
   BEGIN ISOLATION LEVEL READ COMMITTED;
   SELECT oftalmo.create_slot_offer(97, 97);
   ```

   O resultado esperado é `success: true` e `status: "offer_created"`.

2. Na sessão B, execute a mesma operação. A chamada fica aguardando o fim da transação da sessão A.

   ```sql
   SELECT oftalmo.create_slot_offer(97, 97);
   ```

3. Na sessão A, execute `COMMIT;`. A sessão B deve retornar `success: false` e `error_code: "slot_not_available"`.
4. Verifique em qualquer sessão que a vaga está `reserved`, há exatamente uma oferta pendente e ela pertence à entrada de B, de ID `2`.

   ```sql
   SELECT s.status, count(o.id) AS ofertas_pendentes, min(o.waiting_list_id) AS entrada_selecionada
   FROM oftalmo.appointment_slots s
   LEFT JOIN oftalmo.slot_offers o ON o.slot_id = s.id AND o.status = 'pending'
   WHERE s.id = 97
   GROUP BY s.status;
   ```

## Duas vagas com o mesmo candidato preferido

Restaure o cenário com o reset documentado no [README](../README.md#restaurar-o-cenário-da-a2). Repita os passos, usando `oftalmo.create_slot_offer(97, 97)` na sessão A e `oftalmo.create_slot_offer(100, 100)` na sessão B. Após o `COMMIT` da sessão A, a sessão B também deve criar uma oferta. Como B já está reservado para a vaga `97`, a vaga `100` deve selecionar C.

```sql
SELECT slot_id, waiting_list_id, patient_id
FROM oftalmo.slot_offers
WHERE slot_id IN (97, 100) AND status = 'pending'
ORDER BY slot_id;
```

O resultado esperado contém `(97, 2, 102)` e `(100, 3, 103)`. Encerre as sessões com `\q` e restaure o cenário para a demonstração seguinte.
