# Rollback — stack Docker NexShape (Coolify)

## Quando usar

- Falha de healthcheck após troca da imagem MySQL.
- Scanner bloqueia novamente (improvável se tag endurecida).
- Erro de aplicação não relacionado a migração.

## Princípios

- **Preservar** o volume `nexshape-mysql`.
- **Não** executar `docker compose down -v` nem `docker volume prune`.
- **Não** alterar `MYSQL_ROOT_PASSWORD` / `DB_PASSWORD` sem plano de coordenação.

## Rollback rápido (aplicação)

1. No Coolify: redeploy do **commit anterior** conhecido estável (ex. antes da imagem MySQL customizada).
2. Ou definir variáveis para imagens pré-buildadas:

   ```env
   NEXSHAPE_IMAGE_TAG=<tag-anterior>
   NEXSHAPE_MYSQL_IMAGE=<registry>/nexshape-mysql:<tag-anterior>
   NEXSHAPE_PHP_IMAGE=...
   NEXSHAPE_WEB_IMAGE=...
   ```

3. Redeploy sem tocar volumes.

## Rollback de dados (último recurso)

Somente se o volume foi corrompido ou migração falhou:

1. Parar serviços que escrevem no banco (`php`, `queue`, `scheduler`).
2. Restaurar dump:

   ```bash
   docker compose -f docker/compose.production.yaml exec -T mysql \
     mysql -u root -p"$MYSQL_ROOT_PASSWORD" "${DB_DATABASE}" < backup-YYYYMMDD.sql
   ```

3. Subir stack e validar integridade.

## MySQL 8.4 custom → upstream

Não recomendado voltar a `mysql:8.4` puro em produção: reintroduz **118** achados e bloqueio Strict. Preferir corrigir a imagem endurecida.

## Validação pós-rollback

- `mysqladmin ping` no healthcheck.
- Contagem de tabelas / usuário admin login.
- Jobs recentes na fila Redis.