# Matriz de limites de recursos Docker — NexShape

Overlay Compose (mesclar com o stack base):

| Ambiente | Ficheiros |
|----------|-----------|
| Produção | `docker/compose.production.yaml` + `docker/compose.resource-limits.yaml` |
| Homologação staging-1 | `docker/compose.staging.yaml` + `docker/compose.staging.resource-limits.yaml` |

Coolify: adicionar o segundo ficheiro na lista **Docker Compose** do recurso (mesma base directory `docker/`).

## Valores iniciais (pós-incidente 2026-12-30)

| Serviço | CPU máx. | RAM máx. | PIDs máx. | RAM reserva |
|---------|----------|----------|-----------|-------------|
| scheduler | 0,5 | 512 MiB | 64 | 128 MiB |
| queue | 1,0 | 768 MiB | 128 | 192 MiB |
| reverb | 0,5 | 512 MiB | 64 | 128 MiB |
| pulse (profile) | 0,25 | 256 MiB | 32 | 64 MiB |
| php (FPM) | 1,5 | 1536 MiB | 256 | 512 MiB |
| web (nginx) | 0,5 | 256 MiB | 128 | 64 MiB |
| redis | 0,5 | 512 MiB | 256 | 128 MiB |
| mysql | 1,5 | 3072 MiB | 512 | 1024 MiB |

Todas as chaves são sobrepostas por variáveis (`SCHEDULER_MEMORY_LIMIT`, `MYSQL_CPU_LIMIT`, …).

## Verificar aplicação no Engine

```bash
CID=$(docker compose -p nexshape-staging-1 ps -q scheduler)
bash docker/staging/validate-docker-hostconfig.sh "$CID" 64 512
```

Valores esperados: `Memory` ≈ 536870912 (512 MiB), `PidsLimit` = 64, `Init=true` nos workers (scheduler/queue/reverb/pulse).

Validação CI/lab (config efetiva):

```bash
docker compose -f docker/compose.staging.yaml -f docker/compose.staging.resource-limits.yaml \
  --env-file docker/.env.staging config --format json \
  | python3 docker/staging/validate-compose-resource-limits.py /dev/stdin
```

## MySQL

O limite de 3 GiB é proposta alinhada a VPS 8 GiB — **ajustar** `innodb_buffer_pool_size` e outras variáveis no `docker/mysql` antes de reduzir o teto do container.

## Pulse

Serviço opcional (`profiles: [pulse]`). Só subir com `PULSE_INGEST_DRIVER=redis` e `NEXSHAPE_PULSE_WORKER_ENABLED=true`. Com `storage` (default), **não** activar o profile.