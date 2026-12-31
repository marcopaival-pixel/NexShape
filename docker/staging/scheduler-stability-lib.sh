#!/usr/bin/env bash
# Biblioteca — teste de estabilidade do scheduler (sourced por test-scheduler-stability.sh e selftests).
# Não executar directamente.
set -euo pipefail

# --- Configuração (sobrescrevível via env antes do source) ---
STABILITY_FLOOR_DURATION_MIN="${STABILITY_FLOOR_DURATION_MIN:-5}"
STABILITY_FULL_HOMOLOGATION_MIN_MIN="${STABILITY_FULL_HOMOLOGATION_MIN_MIN:-60}"
# Alias legado: duração mínima para modalidade "full" / homologação completa.
STABILITY_MIN_DURATION_MIN="${STABILITY_MIN_DURATION_MIN:-$STABILITY_FULL_HOMOLOGATION_MIN_MIN}"
STABILITY_DEFAULT_INTERVAL_SEC="${STABILITY_DEFAULT_INTERVAL_SEC:-60}"
STABILITY_RUN_DURATION_MIN="${STABILITY_RUN_DURATION_MIN:-60}"
STABILITY_RUN_INTERVAL_SEC="${STABILITY_RUN_INTERVAL_SEC:-60}"
STABILITY_RUN_MODALITY="${STABILITY_RUN_MODALITY:-full}"
STABILITY_WARMUP_SAMPLES="${STABILITY_WARMUP_SAMPLES:-3}"
STABILITY_SCHEDULER_MEM_MIB_MAX="${STABILITY_SCHEDULER_MEM_MIB_MAX:-400}"
STABILITY_SCHEDULER_MEM_SPIKE_MIB="${STABILITY_SCHEDULER_MEM_SPIKE_MIB:-448}"
STABILITY_SCHEDULER_MEM_SPIKE_MAX_SAMPLES="${STABILITY_SCHEDULER_MEM_SPIKE_MAX_SAMPLES:-2}"
STABILITY_SCHEDULER_PIDS_MAX="${STABILITY_SCHEDULER_PIDS_MAX:-32}"
STABILITY_SCHEDULER_PIDS_SPIKE="${STABILITY_SCHEDULER_PIDS_SPIKE:-40}"
STABILITY_SCHEDULER_PIDS_SPIKE_MAX_SAMPLES="${STABILITY_SCHEDULER_PIDS_SPIKE_MAX_SAMPLES:-2}"
STABILITY_SCHEDULE_RUN_PEAK_MAX="${STABILITY_SCHEDULE_RUN_PEAK_MAX:-3}"
STABILITY_SCHEDULE_RUN_PEAK_MAX_SAMPLES="${STABILITY_SCHEDULE_RUN_PEAK_MAX_SAMPLES:-2}"
STABILITY_SCHEDULE_WORK_EXACT="${STABILITY_SCHEDULE_WORK_EXACT:-1}"
STABILITY_DOCKER_TIMEOUT_SEC="${STABILITY_DOCKER_TIMEOUT_SEC:-45}"
STABILITY_QUEUE_RECOVERY_MAX_SEC="${STABILITY_QUEUE_RECOVERY_MAX_SEC:-120}"
STABILITY_NETWORK_NAME="${STABILITY_NETWORK_NAME:-nexshape-staging-1-net}"
STABILITY_REQUIRED_SERVICES=(web php queue scheduler reverb mysql redis)
STABILITY_PROCESS_COUNT_METHOD="proc_argv_exe"
_STABILITY_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STABILITY_COUNT_ARTISAN_SH="${STABILITY_COUNT_ARTISAN_SH:-${_STABILITY_LIB_DIR}/stability-count-artisan.sh}"
STABILITY_THREAD_COUNT_SH="${STABILITY_THREAD_COUNT_SH:-${_STABILITY_LIB_DIR}/stability-thread-count.sh}"

STABILITY_STATUS_PASS=0
STABILITY_STATUS_FAIL=1
STABILITY_STATUS_INTERRUPTED=2
STABILITY_STATUS_INCONCLUSIVE=3

stability_modality_from_duration() {
    local duration_min="${1:?duration_min}"
    if ! [[ "$duration_min" =~ ^[0-9]+$ ]]; then
        printf 'invalid\n'
        return 1
    fi
    if [ "$duration_min" -ge "$STABILITY_FULL_HOMOLOGATION_MIN_MIN" ]; then
        printf 'full\n'
    elif [ "$duration_min" -ge 30 ]; then
        printf 'intermediate\n'
    elif [ "$duration_min" -ge "$STABILITY_FLOOR_DURATION_MIN" ]; then
        printf 'quick\n'
    else
        printf 'invalid\n'
        return 1
    fi
    return 0
}

stability_modality_label_pt() {
    case "$(stability_modality_from_duration "${1:?}")" in
        quick) printf 'rapido (5–29 min)' ;;
        intermediate) printf 'intermediario (30–59 min)' ;;
        full) printf 'completo (>=60 min)' ;;
        *) printf 'invalido' ;;
    esac
}

stability_expected_sample_total() {
    local duration_min="${1:?}"
    local interval_sec="${2:?}"
    echo $((duration_min * 60 / interval_sec))
}

stability_min_useful_samples() {
    local duration_min="${1:?}"
    local interval_sec="${2:?}"
    local total min
    total="$(stability_expected_sample_total "$duration_min" "$interval_sec")"
    min=$((total - STABILITY_WARMUP_SAMPLES))
    if [ "$min" -lt 1 ]; then
        min=1
    fi
    echo "$min"
}

stability_validate_args() {
    local duration_min="${1:?duration_min}"
    local interval_sec="${2:?interval_sec}"
    local expected_samples modality

    if ! [[ "$duration_min" =~ ^[0-9]+$ ]] || [ "$duration_min" -lt "$STABILITY_FLOOR_DURATION_MIN" ]; then
        echo "ERRO: duração mínima ${STABILITY_FLOOR_DURATION_MIN} minutos (recebido: ${duration_min})" >&2
        return 2
    fi
    if ! [[ "$interval_sec" =~ ^[0-9]+$ ]] || [ "$interval_sec" -lt 5 ]; then
        echo "ERRO: intervalo inválido (mínimo 5 s): ${interval_sec}" >&2
        return 2
    fi
    if [ "$interval_sec" -ne "$STABILITY_DEFAULT_INTERVAL_SEC" ]; then
        echo "AVISO: intervalo recomendado ${STABILITY_DEFAULT_INTERVAL_SEC} s (usando ${interval_sec})" >&2
    fi
    expected_samples="$(stability_expected_sample_total "$duration_min" "$interval_sec")"
    if [ "$expected_samples" -lt 1 ]; then
        echo "ERRO: combinação duração/intervalo gera zero amostras (${duration_min} min / ${interval_sec} s)" >&2
        return 2
    fi
    modality="$(stability_modality_from_duration "$duration_min")" || {
        echo "ERRO: modalidade inválida para ${duration_min} min" >&2
        return 2
    }
    STABILITY_RUN_DURATION_MIN="$duration_min"
    STABILITY_RUN_INTERVAL_SEC="$interval_sec"
    STABILITY_RUN_MODALITY="$modality"
    if [ "$modality" != full ]; then
        echo "AVISO: modalidade=${modality} (${duration_min} min) não equivale à homologação completa de ${STABILITY_FULL_HOMOLOGATION_MIN_MIN} min" >&2
    fi
    return 0
}

stability_docker_timeout() {
    local secs="$1"
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout --signal=TERM "${secs}" "$@"
    else
        "$@"
    fi
}

stability_oom_baseline_count() {
    if [ ! -r /var/log/dmesg ] && ! dmesg >/dev/null 2>&1; then
        echo "NA"
        return 0
    fi
    local n
    n="$(dmesg 2>/dev/null | grep -ciE 'out of memory|oom-kill|Killed process' || true)"
    printf '%s' "$n"
}

stability_oom_delta() {
    local baseline="$1"
    local now
    now="$(stability_oom_baseline_count)"
    if [ "$baseline" = NA ] || [ "$now" = NA ]; then
        echo "NA"
        return 0
    fi
    echo $((now - baseline))
}

stability_mem_mib_from_stats() {
    local cid="$1"
    local raw
    raw="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker stats --no-stream --format '{{.MemUsage}}' "$cid" 2>/dev/null || echo "")"
    if [ -z "$raw" ]; then
        echo "NA"
        return 0
    fi
    printf '%s' "$raw" | awk -F' / ' '{
        v=$1
        gsub(/ /,"",v)
        if (v ~ /GiB/) { sub(/GiB/,"",v); printf "%.0f", v*1024; exit }
        if (v ~ /MiB/) { sub(/MiB/,"",v); printf "%.0f", v; exit }
        if (v ~ /KiB/) { sub(/KiB/,"",v); printf "%.0f", v/1024; exit }
        if (v ~ /B$/) { sub(/B/,"",v); printf "%.0f", v/1024/1024; exit }
        print "NA"
    }'
}

stability_cpu_pct_from_stats() {
    local cid="$1"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker stats --no-stream --format '{{.CPUPerc}}' "$cid" 2>/dev/null | tr -d '% ' || echo "NA"
}

stability_count_artisan() {
    local cid="$1"
    local needle="$2"
    local n
    if [ ! -r "$STABILITY_COUNT_ARTISAN_SH" ]; then
        echo "NA"
        return 0
    fi
    n="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker exec -i -e "STABILITY_ARTISAN_NEEDLE=${needle}" "$cid" sh -s <"$STABILITY_COUNT_ARTISAN_SH" 2>/dev/null || echo "ERR")"
    n="$(printf '%s' "$n" | tr -d '[:space:]')"
    if [ "$n" = ERR ] || [ "$n" = NA ] || ! [[ "$n" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    echo "$n"
}

stability_count_artisan_local() {
    local needle="$1"
    local n
    if [ ! -x "$STABILITY_COUNT_ARTISAN_SH" ] && [ ! -r "$STABILITY_COUNT_ARTISAN_SH" ]; then
        echo "NA"
        return 0
    fi
    n="$(STABILITY_PROC_ROOT="${STABILITY_PROC_ROOT:-/proc}" sh "$STABILITY_COUNT_ARTISAN_SH" "$needle" 2>/dev/null || echo ERR)"
    n="$(printf '%s' "$n" | tr -d '[:space:]')"
    if [ "$n" = ERR ] || ! [[ "$n" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    echo "$n"
}

stability_pids_in_container() {
    local cid="$1"
    local n err
    err=0
    n="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker exec "$cid" sh -c \
        'c=0; e=0; for d in /proc/[0-9]*; do
          [ -d "$d" ] || continue
          c=$((c+1))
          [ -r "$d/status" ] || e=$((e+1))
        done
        if [ "$c" -eq 0 ]; then echo ERR; exit 0; fi
        if [ "$e" -gt 0 ]; then echo ERR; exit 0; fi
        echo "$c"' 2>/dev/null)" || err=1
    n="$(printf '%s' "$n" | tr -d '[:space:]')"
    if [ "$err" -ne 0 ] || [ "$n" = ERR ] || ! [[ "$n" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    echo "$n"
}

stability_threads_in_container() {
    local cid="$1"
    local n
    if [ ! -r "$STABILITY_THREAD_COUNT_SH" ]; then
        echo "NA"
        return 0
    fi
    n="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker exec -i "$cid" sh -s <"$STABILITY_THREAD_COUNT_SH" 2>/dev/null || echo "ERR")"
    n="$(printf '%s' "$n" | tr -d '[:space:]')"
    if [ "$n" = ERR ] || ! [[ "$n" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    echo "$n"
}

stability_normalize_health() {
    local raw="${1:-}"
    raw="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
    case "$raw" in
        healthy|"") printf 'healthy' ;;
        starting*) printf 'starting' ;;
        restarting*) printf 'restarting' ;;
        unhealthy*) printf 'unhealthy' ;;
        *exited*) printf 'exited' ;;
        *) printf 'unknown' ;;
    esac
}

stability_compose_service_id() {
    local -n compose_ref="$1"
    local service="$2"
    local cid
    cid="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        "${compose_ref[@]}" ps -q "$service" 2>/dev/null || true)"
    cid="$(printf '%s' "$cid" | head -n1 | tr -d '[:space:]')"
    printf '%s' "$cid"
}

stability_pulse_container_count() {
    local project="$1"
    local n
    n="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker ps -q \
        --filter "label=com.docker.compose.project=${project}" \
        --filter "label=com.docker.compose.service=pulse" 2>/dev/null | wc -l | tr -d '[:space:]')"
    if ! [[ "$n" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    echo "$n"
}

stability_host_mem_snapshot() {
    if [ -r /proc/meminfo ]; then
        awk '/^MemAvailable:/ {printf "avail_kib=%s", $2}
             /^SwapFree:/ {printf " swap_free_kib=%s", $2; exit}' /proc/meminfo
        return 0
    fi
    echo "avail_kib=NA swap_free_kib=NA"
}

stability_record_hostconfig_json() {
    local cid="$1"
    local out="$2"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker inspect "$cid" \
        --format '{{json .HostConfig}}' >"$out" 2>/dev/null || return 1
}

stability_verify_backend_internal() {
    local internal
    internal="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker network inspect "$STABILITY_NETWORK_NAME" --format '{{.Internal}}' 2>/dev/null || echo "NA")"
  if [ "$internal" != true ]; then
        echo "rede ${STABILITY_NETWORK_NAME} internal=${internal} (esperado true)"
        return 1
    fi
    return 0
}

stability_service_health_rows() {
    local -n compose_ref="$1"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        "${compose_ref[@]}" ps --format '{{.Service}}\t{{.Health}}\t{{.Status}}' 2>/dev/null \
        | grep -v '^SERVICE' || true
}

stability_restart_count() {
    local cid="$1"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker inspect "$cid" --format '{{.RestartCount}}' 2>/dev/null || echo "NA"
}

stability_container_started_epoch() {
    local cid="$1"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker inspect "$cid" --format '{{.State.StartedAt}}' 2>/dev/null \
        | python3 -c 'import sys,datetime; s=sys.stdin.read().strip();
s=s.replace("Z","+00:00");
print(int(datetime.datetime.fromisoformat(s).timestamp()) if s else 0)' 2>/dev/null || echo "0"
}

stability_inspect_json() {
    local cid="$1"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker inspect "$cid" 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print(json.dumps(d[0] if d else {}))' 2>/dev/null
}

stability_laravel_redis_prefix() {
    local env_file="${1:-}"
    python3 "${_STABILITY_LIB_DIR}/stability_redis_prefix.py" "$env_file" 2>/dev/null || echo ""
}

stability_queue_heartbeat_ts() {
    local redis_cid="$1"
    local password="${2:-}"
    local env_file="${3:-}"
    local logical_key="nexshape:worker:heartbeat:queue"
    local prefix full_key raw keys
    if [ -z "$redis_cid" ]; then
        echo "NA"
        return 0
    fi
    prefix="$(stability_laravel_redis_prefix "$env_file")"
    if [ -n "$prefix" ]; then
        full_key="${prefix}${logical_key}"
    else
        full_key="$logical_key"
    fi
    _redis_cli() {
        if [ -n "$password" ]; then
            stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker exec "$redis_cid" \
                redis-cli -a "$password" --no-auth-warning "$@" 2>/dev/null
        else
            stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker exec "$redis_cid" \
                redis-cli "$@" 2>/dev/null
        fi
    }
    raw="$(_redis_cli GET "$full_key" || echo "")"
    raw="$(printf '%s' "$raw" | tr -d '[:space:]')"
    if [ -z "$raw" ] || ! [[ "$raw" =~ ^[0-9]+$ ]]; then
        keys="$(_redis_cli --scan --pattern "*${logical_key}" | head -n1 | tr -d '[:space:]' || true)"
        if [ -n "$keys" ]; then
            raw="$(_redis_cli GET "$keys" || echo "")"
            raw="$(printf '%s' "$raw" | tr -d '[:space:]')"
        fi
    fi
    if [ -z "$raw" ] || ! [[ "$raw" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    echo "$raw"
}

# Uma amostra de coleta (pré-voo / diagnóstico). Imprime pares field=value.
stability_collect_sample_fields() {
    local sched_cid="$1"
    local redis_cid="$2"
    local env_file="$3"
    local redis_password="$4"
    local project="$5"
    local needle_sw="schedule:work"
    local needle_sr="schedule:run"
    local needle_pw="pulse:work"
    local mem cpu pids threads sw sr pw pulse_n q_hb host_mem

    mem="$(stability_mem_mib_from_stats "$sched_cid")"
    cpu="$(stability_cpu_pct_from_stats "$sched_cid")"
    pids="$(stability_pids_in_container "$sched_cid")"
    threads="$(stability_threads_in_container "$sched_cid")"
    sw="$(stability_count_artisan "$sched_cid" "$needle_sw")"
    sr="$(stability_count_artisan "$sched_cid" "$needle_sr")"
    pw="$(stability_count_artisan "$sched_cid" "$needle_pw")"
    pulse_n="$(stability_pulse_container_count "$project")"
    q_hb="$(stability_queue_heartbeat_ts "$redis_cid" "$redis_password" "$env_file")"
    host_mem="$(stability_host_mem_snapshot)"

    printf 'mem=%s cpu=%s pids=%s threads=%s schedule_work=%s schedule_run=%s pulse_work=%s pulse_containers=%s queue_heartbeat_ts=%s host_mem=%s\n' \
        "$mem" "$cpu" "$pids" "$threads" "$sw" "$sr" "$pw" "$pulse_n" "$q_hb" "$host_mem"
}

# Lista campos NA/ERR de uma amostra (stderr-safe). Args: mem cpu pids threads sw sr pw ...
stability_collection_error_fields() {
    local mem="$1" cpu="$2" pids="$3" threads="$4" schedule_work="$5" schedule_run="$6" pulse_work="$7"
    local -a vals=("$mem" "$cpu" "$pids" "$threads" "$schedule_work" "$schedule_run" "$pulse_work")
    local labels=(mem cpu pids threads schedule_work schedule_run pulse_work)
    local i label val
    local -a bad=()
    for i in "${!labels[@]}"; do
        label="${labels[$i]}"
        val="${vals[$i]}"
        if [ "$val" = NA ] || [ "$val" = ERR ]; then
            bad+=("$label")
        fi
    done
    if [ "${#bad[@]}" -eq 0 ]; then
        printf '-'
    else
        local IFS=,
        printf '%s' "${bad[*]}"
    fi
}

# Pré-voo obrigatório antes do cronómetro do teste. Exit 0 = OK, 1 = falha de coleta/saúde.
stability_run_preflight() {
    local -n compose_ref="$1"
    local project="$2"
    local env_file="$3"
    local redis_password="$4"
    local pulse_driver="$5"
    local sched_cid redis_cid queue_cid
    local sw sr pw preflight_fail=0
    local oom_base events_tmp ev_pid ev_lines
    local -a required_services=("${STABILITY_REQUIRED_SERVICES[@]}")

    echo "=== Pré-voo coleta (scheduler stability) ==="

    echo "containers (${#required_services[@]} serviços):"
    for svc in "${required_services[@]}"; do
        cid="$(stability_compose_service_id compose_ref "$svc")"
        if [ -z "$cid" ]; then
            echo "  ${svc}: FALHA — ausente"
            preflight_fail=1
            continue
        fi
        short="${cid:0:12}"
        health="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
            docker inspect "$cid" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' 2>/dev/null || echo NA)"
        echo "  ${svc}: id=${short} health=${health}"
    done

    sched_cid="$(stability_compose_service_id compose_ref scheduler)"
    redis_cid="$(stability_compose_service_id compose_ref redis)"
    queue_cid="$(stability_compose_service_id compose_ref queue)"

    if [ -z "$sched_cid" ]; then
        echo "scheduler: FALHA — container ausente"
        return 1
    fi

    sw="$(stability_count_artisan "$sched_cid" 'schedule:work')"
    sr="$(stability_count_artisan "$sched_cid" 'schedule:run')"
    pw="$(stability_count_artisan "$sched_cid" 'pulse:work')"
    echo -n "schedule:work (exactamente 1): "
    if [ "$sw" = "$STABILITY_SCHEDULE_WORK_EXACT" ]; then
        echo "OK (${sw})"
    else
        echo "FALHA (valor=${sw:-NA}, método=${STABILITY_PROCESS_COUNT_METHOD})"
        preflight_fail=1
    fi
    echo "schedule:run: ${sr:-NA} | pulse:work: ${pw:-NA} (driver=${pulse_driver})"

    sample_out="$(stability_collect_sample_fields "$sched_cid" "$redis_cid" "$env_file" "$redis_password" "$project")"
    echo "amostra coleta: ${sample_out}"
    while IFS='=' read -r key val; do
        [ -z "${key:-}" ] && continue
        case "$key" in
            mem|pids|threads|schedule_work|schedule_run|pulse_work|queue_heartbeat_ts)
                if [ "$val" = NA ] || [ "$val" = ERR ]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val}"
                    preflight_fail=1
                elif ! [[ "$val" =~ ^[0-9]+$ ]]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val} (não inteiro)"
                    preflight_fail=1
                fi
                ;;
            cpu)
                if [ "$val" = NA ] || [ "$val" = ERR ]; then
                    echo "  coleta obrigatória FALHA: cpu=${val}"
                    preflight_fail=1
                elif ! [[ "$val" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
                    echo "  coleta obrigatória FALHA: cpu=${val} (não numérico)"
                    preflight_fail=1
                fi
                ;;
        esac
    done <<EOF
$sample_out
EOF

    echo -n "docker events (5s): "
    events_tmp="$(mktemp)"
    ev_pid="$(stability_event_monitor_start "$project" "$events_tmp")"
    sleep 5
    stability_event_monitor_stop "$ev_pid"
    ev_lines="$(wc -l <"$events_tmp" | tr -d '[:space:]')"
    rm -f "$events_tmp"
    echo "${ev_lines} linha(s) capturadas (stream activo)"

    echo -n "OOM kernel baseline: "
    oom_base="$(stability_oom_baseline_count)"
    echo "$oom_base"

    if [ -n "$sched_cid" ]; then
        echo -n "scheduler limites HostConfig: "
        if stability_record_hostconfig_json "$sched_cid" /dev/null; then
            echo "inspect OK"
        else
            echo "FALHA inspect"
            preflight_fail=1
        fi
    fi

    echo -n "rede backend internal: "
    if stability_verify_backend_internal 2>/dev/null; then
        echo "OK"
    else
        echo "FALHA"
        preflight_fail=1
    fi

    if [ "$preflight_fail" -ne 0 ]; then
        echo "=== Pré-voo: FALHA — corrigir coleta antes do teste prolongado ==="
        return 1
    fi
    echo "=== Pré-voo: OK ==="
    return 0
}

stability_event_monitor_start() {
    local project="$1"
    local outfile="$2"
    : >"$outfile"
    docker events --format '{{json .}}' \
        --filter "type=container" \
        --filter "label=com.docker.compose.project=${project}" >>"$outfile" 2>/dev/null &
    printf '%s' "$!"
}

stability_event_monitor_stop() {
    local pid="${1:-}"
    [ -z "$pid" ] && return 0
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
}

stability_dedupe_reasons() {
    local -n arr_ref="$1"
    local -A seen=()
    local -a out=()
    local r
    for r in "${arr_ref[@]}"; do
        [ -n "$r" ] || continue
        if [ -n "${seen[$r]:-}" ]; then
            continue
        fi
        seen[$r]=1
        out+=("$r")
    done
    arr_ref=("${out[@]}")
}

# Avalia critérios pós-coleta. Define STABILITY_VERDICT e STABILITY_VERDICT_CODE.
# Args: pulse_driver samples_warmup fail_reasons_name max_* spike_* arrays via globals set by caller.
stability_finalize_verdict() {
    local pulse_driver="$1"
    local samples="$2"
    local collection_errors="$3"
    local interrupted="$4"
    local -n reasons_ref="$5"

    STABILITY_VERDICT="PASS"
    STABILITY_VERDICT_CODE=$STABILITY_STATUS_PASS

    if [ "$interrupted" = 1 ]; then
        STABILITY_VERDICT="INTERRUPTED"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INTERRUPTED
        reasons_ref+=("execução interrompida (SIGINT/SIGTERM)")
        return 0
    fi

    local min_samples
    min_samples="$(stability_min_useful_samples "${STABILITY_RUN_DURATION_MIN}" "${STABILITY_RUN_INTERVAL_SEC}")"
    if [ "$samples" -lt "$min_samples" ]; then
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
        reasons_ref+=("amostras insuficientes: ${samples} (mínimo útil ${min_samples} para ${STABILITY_RUN_MODALITY}/${STABILITY_RUN_DURATION_MIN} min)")
    fi
    if [ "$collection_errors" -gt 0 ]; then
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
        reasons_ref+=("falhas de coleta: ${collection_errors}")
    fi

    if [ "${STABILITY_EVAL_MEM_SPIKE_SAMPLES:-0}" -gt "$STABILITY_SCHEDULER_MEM_SPIKE_MAX_SAMPLES" ]; then
        reasons_ref+=("picos memória scheduler > ${STABILITY_SCHEDULER_MEM_MIB_MAX} MiB em ${STABILITY_EVAL_MEM_SPIKE_SAMPLES} amostras (máx ${STABILITY_SCHEDULER_MEM_SPIKE_MAX_SAMPLES})")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_MEM_SUSTAINED_FAIL:-0}" -eq 1 ]; then
        reasons_ref+=("memória scheduler > ${STABILITY_SCHEDULER_MEM_MIB_MAX} MiB sustentada pós warm-up")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_PIDS_SPIKE_SAMPLES:-0}" -gt "$STABILITY_SCHEDULER_PIDS_SPIKE_MAX_SAMPLES" ]; then
        reasons_ref+=("picos PIDs scheduler > ${STABILITY_SCHEDULER_PIDS_MAX} em ${STABILITY_EVAL_PIDS_SPIKE_SAMPLES} amostras")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_PIDS_HARD_MAX:-0}" -gt "$STABILITY_SCHEDULER_PIDS_SPIKE" ]; then
        reasons_ref+=("PIDs scheduler máximo ${STABILITY_EVAL_PIDS_HARD_MAX} > ${STABILITY_SCHEDULER_PIDS_SPIKE}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_SCHEDULE_WORK_MIN:- -1}" -lt 0 ] || [ "${STABILITY_EVAL_SCHEDULE_WORK_MAX:- -1}" -lt 0 ]; then
        reasons_ref+=("schedule:work sem medições válidas")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    elif [ "${STABILITY_EVAL_SCHEDULE_WORK_MAX:-0}" -ne "$STABILITY_SCHEDULE_WORK_EXACT" ] || [ "${STABILITY_EVAL_SCHEDULE_WORK_MIN:-0}" -ne "$STABILITY_SCHEDULE_WORK_EXACT" ]; then
        reasons_ref+=("schedule:work deve ser ${STABILITY_SCHEDULE_WORK_EXACT} (min=${STABILITY_EVAL_SCHEDULE_WORK_MIN:-NA} max=${STABILITY_EVAL_SCHEDULE_WORK_MAX:-NA})")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_SCHEDULE_RUN_PEAK:-0}" -gt "$STABILITY_SCHEDULE_RUN_PEAK_MAX" ]; then
        reasons_ref+=("schedule:run pico ${STABILITY_EVAL_SCHEDULE_RUN_PEAK} > ${STABILITY_SCHEDULE_RUN_PEAK_MAX}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    elif [ "${STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES:-0}" -gt "$STABILITY_SCHEDULE_RUN_PEAK_MAX_SAMPLES" ]; then
        reasons_ref+=("schedule:run em ${STABILITY_SCHEDULE_RUN_PEAK_MAX} demasiadas vezes (${STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES} amostras)")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "$pulse_driver" = storage ] && [ "${STABILITY_EVAL_PULSE_WORK_MAX:-0}" -gt 0 ]; then
        reasons_ref+=("pulse:work detectado com ingest storage (máx ${STABILITY_EVAL_PULSE_WORK_MAX})")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_PULSE_CONTAINERS_MAX:-0}" -gt 0 ] && [ "$pulse_driver" = storage ]; then
        reasons_ref+=("containers pulse activos: ${STABILITY_EVAL_PULSE_CONTAINERS_MAX}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_OOM_DELTA:-0}" != NA ] && [ "${STABILITY_EVAL_OOM_DELTA:-0}" -gt 0 ]; then
        reasons_ref+=("novos eventos OOM no kernel durante o teste: +${STABILITY_EVAL_OOM_DELTA}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_OOM_DELTA:-NA}" = NA ]; then
        reasons_ref+=("OOM kernel indisponível (dmesg) — evidência incompleta")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES:-0}" -gt 0 ]; then
        reasons_ref+=("falhas de saúde persistentes: ${STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_UNEXPECTED_RESTARTS:-0}" -gt 0 ]; then
        reasons_ref+=("reinícios inesperados (incl. queue): ${STABILITY_EVAL_UNEXPECTED_RESTARTS}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_UNKNOWN_RESTARTS:-0}" -gt 0 ]; then
        reasons_ref+=("reinícios não classificados: ${STABILITY_EVAL_UNKNOWN_RESTARTS}")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_EVENT_COLLECTION_ERRORS:-0}" -gt 0 ]; then
        reasons_ref+=("erros na coleta de eventos Docker: ${STABILITY_EVAL_EVENT_COLLECTION_ERRORS}")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_EVIDENCE_COMPLETE:-1}" -eq 0 ]; then
        reasons_ref+=("evidência obrigatória incompleta (eventos/reinícios)")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_CONTAINER_REPLACEMENTS:-0}" -gt 0 ]; then
        reasons_ref+=("substituição inesperada de containers: ${STABILITY_EVAL_CONTAINER_REPLACEMENTS}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_SCHEDULER_UNHEALTHY:-0}" -gt 0 ]; then
        reasons_ref+=("scheduler unhealthy em ${STABILITY_EVAL_SCHEDULER_UNHEALTHY} amostras pós warm-up")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_LIMITS_OK:-1}" -eq 0 ]; then
        reasons_ref+=("limites HostConfig não validados no scheduler")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_NETWORK_OK:-1}" -eq 0 ]; then
        reasons_ref+=("isolamento rede backend comprometido")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi

    if [ "$STABILITY_VERDICT" = "PASS" ] && [ "${#reasons_ref[@]}" -gt 0 ]; then
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
}

# Funções puras para selftests (bash -c com arrays simulados)
stability_selftest_eval_mem() {
    local warmup="$STABILITY_WARMUP_SAMPLES"
    local spike_samples=0
    local sustained_fail=0
    local -a mib=("$@")
    local i v
    for i in "${!mib[@]}"; do
        [ "$i" -lt "$warmup" ] && continue
        v="${mib[$i]}"
        [ "$v" = NA ] && continue
        if [ "$v" -gt "$STABILITY_SCHEDULER_MEM_SPIKE_MIB" ]; then
            sustained_fail=1
        elif [ "$v" -gt "$STABILITY_SCHEDULER_MEM_MIB_MAX" ]; then
            spike_samples=$((spike_samples + 1))
        fi
    done
    STABILITY_EVAL_MEM_SPIKE_SAMPLES=$spike_samples
    STABILITY_EVAL_MEM_SUSTAINED_FAIL=$sustained_fail
}