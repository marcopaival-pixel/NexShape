# Matriz de limites de recursos Docker — NexShape

Overlay Compose (mesclar com o stack base):

| Ambiente | Ficheiros |
|----------|-----------|
| Produção | `docker/compose.production.yaml` + `docker/compose.resource-limits.yaml` |
| Homologação staging-1 | `docker/compose.staging.yaml` + `docker/compose.staging.network-internal.yaml` + `docker/compose.staging.resource-limits.yaml` (+ `compose.staging.ingress.yaml` só com HTTPS manual) |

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
docker compose -p nexshape-staging-1 \
  -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  -f docker/compose.staging.resource-limits.yaml \
  --env-file docker/.env.staging config --format json \
  | python3 docker/staging/validate-compose-resource-limits.py /dev/stdin
```

## Orçamento global — VPS 2 vCPU / ~7,8 GiB RAM / 4 GiB swap

Consumidores **fora** do Compose NexShape: SO + Docker engine, Coolify, Traefik/proxy, scans de imagem, builds pontuais.

| Camada | Reserva recomendada | Notas |
|--------|---------------------|-------|
| SO + Docker | 512–768 MiB | Inclui page cache não reclamável de imediato |
| Coolify + Traefik | 512 MiB–1 GiB | Variável com número de apps |
| Headroom operacional | ≥512 MiB | Evita OOM global quando vários limites cgroup são atingidos em simultâneo |

**Soma dos limites máximos (7 serviços activos, sem profile `pulse`):** 512 + 768 + 512 + 1536 + 256 + 512 + 3072 ≈ **7168 MiB (7,0 GiB)**.  
Isto **excede** a RAM física útil quando Coolify/Traefik já consomem ~1–1,5 GiB. Os limites Compose são **tectos por container**, não RAM reservada de imediato — na prática MySQL + PHP-FPM dominam o uso.

### Ajuste recomendado (sem reduzir MySQL arbitrariamente)

| Acção | Variável | Valor sugerido | Justificativa |
|-------|----------|----------------|---------------|
| Manter | `MYSQL_MEMORY_LIMIT` | `3072M` | Alinha com `innodb_buffer_pool_size`; não cortar sem métricas InnoDB |
| Opcional host apertado | `PHP_MEMORY_LIMIT` | `1280M` | FPM workers; reduz pico simultâneo com MySQL |
| Opcional | `QUEUE_MEMORY_LIMIT` | `640M` | Menor paralelismo de jobs pesados |
| Validar na VPS | `HostConfig.MemorySwap` | igual a `Memory` nos workers | Evita crescimento ilimitado em swap por cgroup |
| Monitorizar | `docker stats` + teste 60 min | — | Confirmar que swap host não cresce de forma sustentada |

Procedimento de ajuste:

1. Medir `MemAvailable` e swap com stack estável (`test-scheduler-stability.sh` TSV `host_mem`).
2. `docker inspect` via `validate-docker-hostconfig.sh` em scheduler/mysql/php.
3. Alterar só variáveis no `docker/.env.staging`; **não** editar produção neste PR.
4. Reexecutar homologação C9 (≥60 min).

## MySQL

O limite de 3 GiB é proposta alinhada a VPS 8 GiB — **ajustar** `innodb_buffer_pool_size`, `max_connections` e buffers InnoDB no image/config MySQL **antes** de reduzir o teto do container.

## Pulse

Serviço opcional (`profiles: [pulse]`). Só subir com `PULSE_INGEST_DRIVER=redis` e `NEXSHAPE_PULSE_WORKER_ENABLED=true`. Com `storage` (default), **não** activar o profile.