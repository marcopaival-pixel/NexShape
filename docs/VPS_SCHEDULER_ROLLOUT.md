# Procedimento VPS — correcção Scheduler / Pulse

**Pré-requisitos:** branch com correção merged; imagens PHP/Nginx buildadas com novo SHA; backup de `docker/.env.staging` (homolog) ou variáveis Coolify (prod).

## Homologação (staging-1)

1. **Parar scheduler** (alívio imediato se ainda em crise):
   ```bash
   docker compose -f docker/compose.staging.yaml --env-file docker/.env.staging -p nexshape-staging-1 stop scheduler
   ```
2. Confirmar `PULSE_INGEST_DRIVER=storage` e `NEXSHAPE_PULSE_WORKER_ENABLED=false` em `docker/.env.staging`.
3. Actualizar tags `NEXSHAPE_PHP_IMAGE` / web para o SHA da correção.
4. Subir stack **com limites**:
   ```bash
   docker compose \
     -f docker/compose.staging.yaml \
     -f docker/compose.staging.resource-limits.yaml \
     --env-file docker/.env.staging \
     -p nexshape-staging-1 \
     up -d
   ```
5. **Não** usar `COMPOSE_PROFILES=pulse` com ingest `storage`.
6. Validar:
   ```bash
   docker compose -p nexshape-staging-1 exec scheduler php artisan schedule:list | grep -i pulse
   # não deve listar pulse:work
   bash docker/staging/test-scheduler-stability.sh 60 60
   ```
7. Registar evidências em `NEXSHAPE_STAGING_EVIDENCE/` (TSV do script + `docker stats`).

## Produção (Coolify)

1. Cadastrar segundo Compose file: `compose.resource-limits.yaml`.
2. Variáveis: `PULSE_INGEST_DRIVER=storage`, `NEXSHAPE_PULSE_WORKER_ENABLED=false` (salvo decisão explícita por redis ingest).
3. Deploy nova imagem PHP; **não** alterar `APP_KEY`, volumes MySQL, ou domínios.
4. Monitorar container `scheduler` 60+ min após deploy.

## Rollback

1. `docker compose stop scheduler` se OOM repetir.
2. Reverter `NEXSHAPE_PHP_IMAGE` para tag anterior documentada na allowlist.
3. Remover overlay de limites se suspeita de regressão (improvável).
4. **Não** `docker prune`, **não** apagar volumes.

## Checklist homologação (actualizar após GO)

- [ ] C9 Filas/schedule: `schedule:list` sem `pulse:work`; estabilidade 60 min documentada
- [ ] Limites Docker verificados com `docker inspect` (`docs/DOCKER_RESOURCE_LIMITS.md`)