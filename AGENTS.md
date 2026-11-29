# Instruções para agentes de código

- Confirme a branch antes de editar. Trabalhe na `develop` e preserve a `main` como versão estável.
- Leia os arquivos existentes e a documentação antes de alterar o projeto.
- Limite o trabalho à etapa autorizada. Aguarde autorização para avançar a outra etapa.
- Preserve o Docker Compose e a arquitetura descrita em `docs/architecture.md`.
- Trate o PostgreSQL como fonte de verdade dos dados operacionais.
- Use o n8n para orquestrar operações de escrita. O SQLite interno do n8n guarda o estado do orquestrador.
- Use o Streamlit para leituras do PostgreSQL e para disparar webhooks do n8n quando uma operação de escrita for necessária.
- Use somente dados sintéticos. Mantenha dados reais de pacientes e segredos fora do repositório.
- Prefira a solução mais simples que atenda à etapa. Use caminhos relativos e evite dependências desnecessárias.
- Faça verificações estáticas no desktop. Execute containers no notebook quando autorizado.
- Registre alterações, testes executados e verificações pendentes em `docs/progress.md`.
