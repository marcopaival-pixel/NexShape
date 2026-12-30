# MySQL pós-OOM — verificação segura (staging/produção)

**Não** executar `mysqlcheck --repair`, `innodb_force_recovery` > 0, nem migrations automáticas sem revisão humana.

## 1. Logs

```bash
docker compose -p nexshape-staging-1 logs --tail=200 mysql
docker logs "$(docker compose -p nexshape-staging-1 ps -q mysql)" 2>&1 | tail -n 100
```

Procurar: `InnoDB: Database was not shut down normally`, `OOM`, `killed`, `corrupt`.

## 2. Recuperação InnoDB (read-only)

```bash
docker compose -p nexshape-staging-1 exec -T mysql mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "
  SHOW ENGINE INNODB STATUS\G
" | head -n 80
```

Se o servidor subiu e `mysqladmin ping` OK, o crash recovery automático já correu no arranque.

## 3. Utilizador da aplicação

```bash
bash docker/staging/staging-ops.sh validate
# ou manual:
docker compose ... exec -T mysql mysql -h 127.0.0.1 -u"$DB_USERNAME" -p"$DB_PASSWORD" -Nse "SELECT 1" "$DB_DATABASE"
```

## 4. Tabelas e contagens (sanidade)

```bash
docker compose ... exec -T php php artisan migrate:status
docker compose ... exec -T mysql mysql -u... -p... -Nse "
  SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_DATABASE}';
"
```

Comparar com baseline conhecido (homolog: seeders; prod: inventário documentado).

## 5. Migrations

```bash
docker compose ... exec -T php php artisan migrate:status
```

**Não** correr `migrate` adicional como “reparo” pós-OOM sem diff revisto.

## 6. Backup após estabilização

Somente com scheduler estável e MySQL healthy ≥30 min:

```bash
docker compose ... exec -T php php artisan backup:run --only-db --no-interaction
```

Staging: destino `local` / volume; confirmar ficheiro em `storage/app`.

### Integridade do ficheiro (SHA256 + restore isolado)

```bash
# Caminho do zip gerado (Spatie) — ajustar glob
BACKUP="$(ls -t storage/app/NexShape/*.zip 2>/dev/null | head -1)"
sha256sum "$BACKUP" | tee "${BACKUP}.sha256"

# Restore de comprovação — container MySQL descartável, NÃO o volume staging
docker run --rm -v "$(pwd)/storage/app:/backup:ro" mysql:8 bash -c 'echo smoke'
```

Validar o backup num ambiente **isolado** (novo volume ou máquina de teste). **Não** executar `mysqlcheck --repair` nem `innodb_force_recovery` como rotina.

## 7. Se MySQL não arrancar

1. Manter **scheduler parado** (`docker compose stop scheduler`).
2. Preservar volume — **não** `docker volume rm`.
3. Escalar com snapshot/volume backup existente (fora do âmbito automático deste runbook).