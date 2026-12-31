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
STABILITY_HEARTBEAT_MAX_AGE_SEC="${STABILITY_HEARTBEAT_MAX_AGE_SEC:-120}"
STABILITY_QUEUE_RECOVERY_MAX_SEC="${STABILITY_QUEUE_RECOVERY_MAX_SEC:-120}"
STABILITY_NETWORK_NAME="${STABILITY_NETWORK_NAME:-nexshape-staging-1-net}"
STABILITY_REQUIRED_SERVICES=(web php queue scheduler reverb mysql redis)
STABILITY_PROCESS_COUNT_METHOD="proc_argv_exe_uid"
STABILITY_PROC_COUNT_USER="${STABILITY_PROC_COUNT_USER:-www-data}"
_STABILITY_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
declare -gA _STABILITY_CONTAINER_APP_UID=()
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

_stability_python() {
    if command -v python3 >/dev/null 2>&1 && python3 -c 'import json' >/dev/null 2>&1; then
        printf '%s' python3
        return 0
    fi
    if command -v python >/dev/null 2>&1 && python -c 'import json' >/dev/null 2>&1; then
        printf '%s' python
        return 0
    fi
    return 1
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
    if ! [[ "$baseline" =~ ^[0-9]+$ ]] || ! [[ "$now" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    if [ "$now" -lt "$baseline" ]; then
        # Buffer circular do kernel (dmesg) — não interpretar como ausência de OOM novos.
        echo "ROTATED"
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

# UID numérico do utilizador da app (www-data) dentro do container — cache por cid.
# STABILITY_PROC_COUNT_UID força UID fixo; STABILITY_PROC_COUNT_USER altera o login (default www-data).
stability_container_app_uid() {
    local cid="$1"
    local uid login
    if [ -z "$cid" ]; then
        echo "NA"
        return 0
    fi
    if [ -n "${_STABILITY_CONTAINER_APP_UID[$cid]:-}" ]; then
        printf '%s' "${_STABILITY_CONTAINER_APP_UID[$cid]}"
        return 0
    fi
    if [ -n "${STABILITY_PROC_COUNT_UID:-}" ] && [[ "$STABILITY_PROC_COUNT_UID" =~ ^[0-9]+$ ]]; then
        _STABILITY_CONTAINER_APP_UID[$cid]="$STABILITY_PROC_COUNT_UID"
        printf '%s' "$STABILITY_PROC_COUNT_UID"
        return 0
    fi
    login="${STABILITY_PROC_COUNT_USER:-www-data}"
    uid="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker exec "$cid" id -u "$login" 2>/dev/null | tr -d '[:space:]')"
    if [[ "$uid" =~ ^[0-9]+$ ]]; then
        _STABILITY_CONTAINER_APP_UID[$cid]="$uid"
        printf '%s' "$uid"
        return 0
    fi
    uid="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker exec "$cid" sh -c "getent passwd '${login}' 2>/dev/null | cut -d: -f3 | head -n1" 2>/dev/null \
        | tr -d '[:space:]')"
    if [[ "$uid" =~ ^[0-9]+$ ]]; then
        _STABILITY_CONTAINER_APP_UID[$cid]="$uid"
        printf '%s' "$uid"
        return 0
    fi
    echo "NA"
}

stability_count_artisan() {
    local cid="$1"
    local needle="$2"
    local n uid
    if [ ! -r "$STABILITY_COUNT_ARTISAN_SH" ]; then
        echo "NA"
        return 0
    fi
    uid="$(stability_container_app_uid "$cid")"
    if [ "$uid" = NA ] || ! [[ "$uid" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    local -a _stability_count_env=(-e "STABILITY_ARTISAN_NEEDLE=${needle}")
    if [ -n "${STABILITY_DOCKER_PROC_ROOT:-}" ]; then
        _stability_count_env+=(-e "STABILITY_PROC_ROOT=${STABILITY_DOCKER_PROC_ROOT}")
    fi
    # MSYS_NO_PATHCONV: Git Bash no Windows não reescreve -e STABILITY_PROC_ROOT=/tmp/...
    n="$(MSYS_NO_PATHCONV=1 stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker exec -i -u "$uid" "${_stability_count_env[@]}" "$cid" sh -s <"$STABILITY_COUNT_ARTISAN_SH" 2>/dev/null || echo "ERR")"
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

# Extrai -p/--project-name do array Compose (para diagnóstico e verificação de labels).
stability_compose_cmd_project_name() {
    local compose_array_name="$1"
    local -n _stability_project_arr="$compose_array_name"
    local i arg
    for i in "${!_stability_project_arr[@]}"; do
        arg="${_stability_project_arr[$i]}"
        case "$arg" in
            -p|--project-name)
                if [ $((i + 1)) -lt "${#_stability_project_arr[@]}" ]; then
                    printf '%s' "${_stability_project_arr[$((i + 1))]}"
                    return 0
                fi
                ;;
            -p=*|--project-name=*)
                printf '%s' "${arg#*=}"
                return 0
                ;;
        esac
    done
    printf ''
}

stability_container_compose_project_label() {
    local cid="$1"
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker inspect "$cid" \
        --format '{{index .Config.Labels "com.docker.compose.project"}}' 2>/dev/null || printf ''
}

# Lookup por labels (com.docker.compose.project/service) — não substitui guards de produção.
stability_docker_service_cid_by_labels() {
    local project="$1"
    local service="$2"
    local out line_count cid
    [ -z "$project" ] || [ -z "$service" ] && return 1
    out="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" docker ps -aq \
        --filter "label=com.docker.compose.project=${project}" \
        --filter "label=com.docker.compose.service=${service}" 2>/dev/null || true)"
    line_count="$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | wc -l | tr -d '[:space:]')"
    cid="$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | head -n1 | tr -d '[:space:]')"
    if [ "${line_count:-0}" -eq 0 ]; then
        printf 'absent\t'
        return 0
    fi
    if [ "${line_count:-0}" -gt 1 ]; then
        printf 'multiple\t%s' "$cid"
        return 0
    fi
    if ! [[ "$cid" =~ ^[a-fA-F0-9]{12,64}$ ]]; then
        printf 'invalid\t%s' "$cid"
        return 0
    fi
    printf 'ok\t%s' "$cid"
}

stability_normalize_health() {
    local raw="${1:-}"
    raw="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
    case "$raw" in
        healthy) printf 'healthy' ;;
        "") printf 'unknown' ;;
        no-healthcheck) printf 'no-healthcheck' ;;
        starting*) printf 'starting' ;;
        restarting*) printf 'restarting' ;;
        unhealthy*) printf 'unhealthy' ;;
        *exited*) printf 'exited' ;;
        *) printf 'unknown' ;;
    esac
}

# Imprime "status<TAB>cid" — status: ok|absent|compose_error|timeout|permission|invalid|multiple|wrong_project
stability_compose_service_lookup() {
    local compose_array_name="$1"
    local service="$2"
    local expected_project="${3:-}"
    local -n _stability_compose_arr="$compose_array_name"
    local stderr_file err_rc out line_count cid label_project fallback lookup_fb fb_status
    if [ -z "$expected_project" ]; then
        expected_project="$(stability_compose_cmd_project_name "$compose_array_name")"
    fi
    stderr_file="$(mktemp)"
    set +e
    out="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        "${_stability_compose_arr[@]}" ps -q "$service" 2>"$stderr_file")"
    err_rc=$?
    set -e
    if [ "$err_rc" -eq 124 ]; then
        rm -f "$stderr_file"
        printf 'timeout\t'
        return 0
    fi
    if [ "$err_rc" -ne 0 ]; then
        if grep -qiE 'permission denied|access denied|got permission denied' "$stderr_file" 2>/dev/null; then
            rm -f "$stderr_file"
            printf 'permission\t'
            return 0
        fi
        rm -f "$stderr_file"
        printf 'compose_error\t'
        return 0
    fi
    rm -f "$stderr_file"
    line_count="$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | wc -l | tr -d '[:space:]')"
    cid="$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | head -n1 | tr -d '[:space:]')"
    if [ "${line_count:-0}" -eq 0 ]; then
        if [ -n "$expected_project" ]; then
            lookup_fb="$(stability_docker_service_cid_by_labels "$expected_project" "$service")"
            fb_status="${lookup_fb%%$'\t'*}"
            cid="${lookup_fb#*$'\t'}"
            case "$fb_status" in
                ok)
                    printf 'ok\t%s' "$cid"
                    return 0
                    ;;
                multiple)
                    printf 'multiple\t%s' "$cid"
                    return 0
                    ;;
            esac
        fi
        printf 'absent\t'
        return 0
    fi
    if [ "${line_count:-0}" -gt 1 ]; then
        printf 'multiple\t%s' "$cid"
        return 0
    fi
    if ! [[ "$cid" =~ ^[a-fA-F0-9]{12,64}$ ]]; then
        printf 'invalid\t%s' "$cid"
        return 0
    fi
    if [ -n "$expected_project" ]; then
        label_project="$(stability_container_compose_project_label "$cid")"
        if [ -n "$label_project" ] && [ "$label_project" != "$expected_project" ]; then
            printf 'wrong_project\t%s' "$cid"
            return 0
        fi
    fi
    printf 'ok\t%s' "$cid"
}

stability_compose_service_id() {
    local lookup
    lookup="$(stability_compose_service_lookup "${1:?compose_array}" "${2:?service}")"
    local status="${lookup%%$'\t'*}"
    local cid="${lookup#*$'\t'}"
    case "$status" in
        ok|multiple) printf '%s' "$cid" ;;
        *) printf '' ;;
    esac
}

stability_compose_lookup_status_label() {
    case "${1:-}" in
        ok) printf 'ok' ;;
        absent) printf 'ausente' ;;
        compose_error) printf 'erro compose' ;;
        timeout) printf 'timeout' ;;
        permission) printf 'permissão negada' ;;
        invalid) printf 'resposta inválida' ;;
        multiple) printf 'múltiplos containers' ;;
        wrong_project) printf 'projeto Compose incorreto (label)' ;;
        *) printf 'desconhecido' ;;
    esac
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
    local compose_array_name="$1"
    local -n _stability_compose_arr="$compose_array_name"
    local stderr_file err_rc rows
    stderr_file="$(mktemp)"
    set +e
    rows="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        "${_stability_compose_arr[@]}" ps --format '{{.Service}}\t{{.Health}}\t{{.Status}}' 2>"$stderr_file")"
    err_rc=$?
    set -e
    if [ "$err_rc" -eq 124 ]; then
        rm -f "$stderr_file"
        echo "ERRO: compose ps timeout (${STABILITY_DOCKER_TIMEOUT_SEC}s)" >&2
        return 1
    fi
    if [ "$err_rc" -ne 0 ]; then
        if [ -s "$stderr_file" ]; then
            echo "ERRO: compose ps: $(head -n1 "$stderr_file")" >&2
        else
            echo "ERRO: compose ps falhou (rc=${err_rc})" >&2
        fi
        rm -f "$stderr_file"
        return 1
    fi
    rm -f "$stderr_file"
    if [ -z "$rows" ]; then
        echo "ERRO: compose ps sem linhas de serviço" >&2
        return 1
    fi
    printf '%s\n' "$rows" | grep -v '^SERVICE'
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
    local py
    py="$(_stability_python)" || return 1
    stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
        docker inspect "$cid" 2>/dev/null | "$py" -c 'import json,sys
raw=json.load(sys.stdin)
d=raw[0] if raw else {}
state=d.get("State") or {}
host=d.get("HostConfig") or {}
cfg=d.get("Config") or {}
safe={
    "Id": d.get("Id"),
    "Created": d.get("Created"),
    "Name": d.get("Name"),
    "RestartCount": d.get("RestartCount"),
    "State": {
        k: state.get(k)
        for k in ("Status","Running","Paused","Restarting","StartedAt","FinishedAt","ExitCode","Health")
    },
    "HostConfig": {
        k: host.get(k)
        for k in ("RestartPolicy","Memory","NanoCpus","CpuShares","PidsLimit")
    },
    "Config": {"Image": cfg.get("Image"), "Labels": cfg.get("Labels")},
}
print(json.dumps(safe))' 2>/dev/null
}

stability_laravel_redis_prefix() {
    local env_file="${1:-}"
    python3 "${_STABILITY_LIB_DIR}/stability_redis_prefix.py" "$env_file" 2>/dev/null || echo ""
}

stability_laravel_redis_db() {
    local env_file="${1:-}"
    local line db=0
    if [ -n "$env_file" ] && [ -f "$env_file" ]; then
        line="$(grep -E '^REDIS_DB=' "$env_file" | tail -1 | cut -d= -f2- | tr -d '\"' | tr -d '[:space:]' || true)"
        if [[ "$line" =~ ^[0-9]+$ ]]; then
            db="$line"
        fi
    fi
    printf '%s' "$db"
}

stability_queue_heartbeat_ts() {
    local redis_cid="$1"
    local password="${2:-}"
    local env_file="${3:-}"
    local logical_key="nexshape:worker:heartbeat:queue"
    local prefix redis_db full_key raw scan_key
    local -a matched_keys=()
    local now age rc
    if [ -z "$redis_cid" ]; then
        echo "NA"
        return 0
    fi
    prefix="$(stability_laravel_redis_prefix "$env_file")"
    redis_db="$(stability_laravel_redis_db "$env_file")"
    if [ -n "$prefix" ]; then
        full_key="${prefix}${logical_key}"
    else
        full_key="$logical_key"
    fi
    _redis_cli() {
        local -a cmd=(docker exec)
        if [ -n "$password" ]; then
            cmd+=(-e "REDISCLI_AUTH=${password}")
        fi
        cmd+=("$redis_cid" redis-cli --no-auth-warning -n "$redis_db")
        stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" "${cmd[@]}" "$@" 2>/dev/null
    }
    set +e
    raw="$(_redis_cli GET "$full_key")"
    rc=$?
    set -e
    if [ "$rc" -ne 0 ]; then
        echo "NA"
        return 0
    fi
    raw="$(printf '%s' "$raw" | tr -d '[:space:]')"
    if [ -z "$raw" ] || ! [[ "$raw" =~ ^[0-9]+$ ]]; then
        mapfile -t matched_keys < <(_redis_cli --scan --pattern "*${logical_key}" | sed '/^[[:space:]]*$/d')
        if [ "${#matched_keys[@]}" -gt 1 ]; then
            echo "AMBIG"
            return 0
        fi
        if [ "${#matched_keys[@]}" -eq 1 ]; then
            scan_key="${matched_keys[0]}"
            raw="$(_redis_cli GET "$scan_key")"
            raw="$(printf '%s' "$raw" | tr -d '[:space:]')"
        fi
    fi
    if [ -z "$raw" ] || ! [[ "$raw" =~ ^[0-9]+$ ]]; then
        echo "NA"
        return 0
    fi
    now="$(date +%s)"
    age=$((now - raw))
    if [ "$age" -gt "$STABILITY_HEARTBEAT_MAX_AGE_SEC" ] || [ "$age" -lt 0 ]; then
        echo "STALE"
        return 0
    fi
    echo "$raw"
}

# Campos obrigatórios do contrato de amostra (ordem canónica).
STABILITY_SAMPLE_FIELD_ORDER=(
    mem cpu pids threads schedule_work schedule_run pulse_work
    pulse_containers queue_heartbeat_ts host_mem
)

# Uma amostra de coleta (pré-voo / diagnóstico). Um registo field=value por linha (primeiro '=' separa chave).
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

    printf 'mem=%s\ncpu=%s\npids=%s\nthreads=%s\nschedule_work=%s\nschedule_run=%s\npulse_work=%s\npulse_containers=%s\nqueue_heartbeat_ts=%s\nhost_mem=%s\n' \
        "$mem" "$cpu" "$pids" "$threads" "$sw" "$sr" "$pw" "$pulse_n" "$q_hb" "$host_mem"
}

# Linha única legível (evidências / logs); não usar para parsing.
stability_sample_fields_display_line() {
    local records="$1"
    local key val
    local -a parts=()
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%%[$'\r']*}"
        [ -z "$line" ] && continue
        key="${line%%=*}"
        val="${line#*=}"
        parts+=("${key}=${val}")
    done <<<"$records"
    local IFS=' '
    printf '%s' "${parts[*]}"
}

# Preenche map nome→valor a partir de registos por linha. Exit 1 se formato inválido.
stability_sample_parse_records() {
    local records="$1"
    local map_name="$2"
    local -n _sample_map="$map_name"
    local line key val
    _sample_map=()
    if [ -z "$records" ]; then
        return 1
    fi
    # Here-string acrescenta '\n' final — detectar legado pela presença de espaço antes de outro campo.
    if [[ "$records" != *$'\n'* ]]; then
        if [[ "$records" =~ (^|[[:space:]])[a-z_]+= ]]; then
            local legacy_extra=0
            local _tok
            for _tok in $records; do
                case "$_tok" in
                    *=*) legacy_extra=$((legacy_extra + 1)) ;;
                esac
            done
            if [ "$legacy_extra" -gt 1 ]; then
                return 2
            fi
        fi
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%%[$'\r']*}"
        [ -z "$line" ] && continue
        case "$line" in
            *=*) ;;
            *)
                return 1
                ;;
        esac
        key="${line%%=*}"
        val="${line#*=}"
        [ -z "$key" ] && return 1
        if [ -n "${_sample_map[$key]+x}" ]; then
            _sample_map["__duplicate__${key}"]="$val"
        fi
        _sample_map[$key]="$val"
    done <<<"$records"
    return 0
}

stability_validate_host_mem_value() {
    local raw="$1"
    local avail swap
    if [ "$raw" = NA ] || [ "$raw" = ERR ]; then
        printf 'host_mem=%s (indisponível)\n' "$raw"
        return 1
    fi
    if [[ "$raw" =~ ^avail_kib=([0-9]+)[[:space:]]+swap_free_kib=([0-9]+)$ ]]; then
        avail="${BASH_REMATCH[1]}"
        swap="${BASH_REMATCH[2]}"
        [ "$avail" -ge 0 ] && [ "$swap" -ge 0 ] && return 0
    fi
    printf 'host_mem=%s (formato inválido; esperado avail_kib=<int> swap_free_kib=<int>)\n' "$raw"
    return 1
}

# Valida amostra parseada. Mensagens em stderr; exit 0 se OK.
stability_validate_collected_sample() {
    local pulse_driver="${1:-storage}"
    local records="$2"
    local -A fields=()
    local key val fail=0
    local -a required=(mem cpu pids threads schedule_work schedule_run pulse_work
        pulse_containers queue_heartbeat_ts host_mem)

    local parse_rc=0
    stability_sample_parse_records "$records" fields || parse_rc=$?
    case "$parse_rc" in
        0) ;;
        2)
            echo "  coleta obrigatória FALHA: formato legado (linha única); use registos um campo por linha" >&2
            return 1
            ;;
        *)
            echo "  coleta obrigatória FALHA: registos de amostra inválidos ou vazios" >&2
            return 1
            ;;
    esac

    for key in "${!fields[@]}"; do
        case "$key" in
            __duplicate__*)
                echo "  coleta obrigatória FALHA: campo duplicado ${key#__duplicate__}" >&2
                fail=1
                ;;
        esac
    done

    for key in "${required[@]}"; do
        val="${fields[$key]:-}"
        if [ -z "$val" ]; then
            echo "  coleta obrigatória FALHA: campo ausente ${key}" >&2
            fail=1
            continue
        fi
        case "$key" in
            mem|pids|threads|schedule_run|pulse_work|pulse_containers)
                if [ "$val" = NA ] || [ "$val" = ERR ] || [ "$val" = AMBIG ] || [ "$val" = STALE ]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val}" >&2
                    fail=1
                elif ! [[ "$val" =~ ^[0-9]+$ ]]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val} (não inteiro)" >&2
                    fail=1
                fi
                ;;
            schedule_work)
                if [ "$val" = NA ] || [ "$val" = ERR ] || [ "$val" = AMBIG ] || [ "$val" = STALE ]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val}" >&2
                    fail=1
                elif ! [[ "$val" =~ ^[0-9]+$ ]]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val} (não inteiro)" >&2
                    fail=1
                elif [ "$val" -ne "$STABILITY_SCHEDULE_WORK_EXACT" ]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val} (esperado ${STABILITY_SCHEDULE_WORK_EXACT})" >&2
                    fail=1
                fi
                ;;
            cpu)
                if [ "$val" = NA ] || [ "$val" = ERR ]; then
                    echo "  coleta obrigatória FALHA: cpu=${val}" >&2
                    fail=1
                elif ! [[ "$val" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
                    echo "  coleta obrigatória FALHA: cpu=${val} (não numérico)" >&2
                    fail=1
                fi
                ;;
            queue_heartbeat_ts)
                if [ "$val" = NA ] || [ "$val" = ERR ] || [ "$val" = AMBIG ] || [ "$val" = STALE ]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val}" >&2
                    fail=1
                elif ! [[ "$val" =~ ^[0-9]+$ ]]; then
                    echo "  coleta obrigatória FALHA: ${key}=${val} (timestamp inválido)" >&2
                    fail=1
                fi
                ;;
            host_mem)
                if ! stability_validate_host_mem_value "$val" >&2; then
                    fail=1
                fi
                ;;
        esac
    done

    if [ "$pulse_driver" = storage ]; then
        val="${fields[pulse_work]:-}"
        if [[ "$val" =~ ^[0-9]+$ ]] && [ "$val" -gt 0 ]; then
            echo "  coleta obrigatória FALHA: pulse_work=${val} com PULSE_INGEST_DRIVER=storage" >&2
            fail=1
        fi
        val="${fields[pulse_containers]:-}"
        if [[ "$val" =~ ^[0-9]+$ ]] && [ "$val" -gt 0 ]; then
            echo "  coleta obrigatória FALHA: pulse_containers=${val} com PULSE_INGEST_DRIVER=storage" >&2
            fail=1
        fi
    fi

    return "$fail"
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
    local compose_array_name="$1"
    local project="$2"
    local env_file="$3"
    local redis_password="$4"
    local pulse_driver="$5"
    local sched_cid redis_cid queue_cid
    local lookup lookup_status
    local sw sr pw preflight_fail=0
    local oom_base events_tmp ev_pid ev_lines
    local -a required_services=("${STABILITY_REQUIRED_SERVICES[@]}")

    echo "=== Pré-voo coleta (scheduler stability) ==="
    echo "compose_cli_project=$(stability_compose_cmd_project_name "$compose_array_name")"
    echo "preflight_project_scope=${project}"

    echo "containers (${#required_services[@]} serviços):"
    for svc in "${required_services[@]}"; do
        lookup="$(stability_compose_service_lookup "$compose_array_name" "$svc" "$project")"
        lookup_status="${lookup%%$'\t'*}"
        cid="${lookup#*$'\t'}"
        case "$lookup_status" in
            ok)
                short="${cid:0:12}"
                health="$(stability_docker_timeout "$STABILITY_DOCKER_TIMEOUT_SEC" \
                    docker inspect "$cid" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' 2>/dev/null || echo COLLECT_ERR)"
                if [ "$health" = COLLECT_ERR ]; then
                    echo "  ${svc}: FALHA — inspect health (id=${short})"
                    preflight_fail=1
                    continue
                fi
                echo "  ${svc}: id=${short} health=${health}"
                ;;
            absent)
                echo "  ${svc}: FALHA — container ausente"
                preflight_fail=1
                ;;
            multiple)
                echo "  ${svc}: FALHA — múltiplos containers (primeiro id=${cid:0:12})"
                preflight_fail=1
                ;;
            *)
                echo "  ${svc}: FALHA — $(stability_compose_lookup_status_label "$lookup_status")"
                preflight_fail=1
                ;;
        esac
    done

    sched_cid="$(stability_compose_service_id "$compose_array_name" scheduler)"
    redis_cid="$(stability_compose_service_id "$compose_array_name" redis)"
    queue_cid="$(stability_compose_service_id "$compose_array_name" queue)"

    if [ -z "$sched_cid" ]; then
        echo "scheduler: FALHA — container ausente"
        return 1
    fi

    app_uid="$(stability_container_app_uid "$sched_cid")"
    echo "proc_count_uid=${app_uid} proc_count_user=${STABILITY_PROC_COUNT_USER}"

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
    echo "amostra coleta: $(stability_sample_fields_display_line "$sample_out")"
    if ! stability_validate_collected_sample "$pulse_driver" "$sample_out" >&2; then
        preflight_fail=1
    fi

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
    local reasons_array_name="$1"
    local -n _stability_reasons_arr="$reasons_array_name"
    local -A seen=()
    local -a out=()
    local r
    for r in "${_stability_reasons_arr[@]}"; do
        [ -n "$r" ] || continue
        if [ -n "${seen[$r]:-}" ]; then
            continue
        fi
        seen[$r]=1
        out+=("$r")
    done
    _stability_reasons_arr=("${out[@]}")
}

# Avalia critérios pós-coleta. Define STABILITY_VERDICT e STABILITY_VERDICT_CODE.
# Args: pulse_driver samples_warmup fail_reasons_name max_* spike_* arrays via globals set by caller.
stability_finalize_verdict() {
    local pulse_driver="$1"
    local samples="$2"
    local collection_errors="$3"
    local interrupted="$4"
    local reasons_array_name="$5"
    local -n _stability_fail_reasons="$reasons_array_name"

    STABILITY_VERDICT="PASS"
    STABILITY_VERDICT_CODE=$STABILITY_STATUS_PASS

    if [ "$interrupted" = 1 ]; then
        STABILITY_VERDICT="INTERRUPTED"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INTERRUPTED
        _stability_fail_reasons+=("execução interrompida (SIGINT/SIGTERM)")
        return 0
    fi

    local min_samples
    min_samples="$(stability_min_useful_samples "${STABILITY_RUN_DURATION_MIN}" "${STABILITY_RUN_INTERVAL_SEC}")"
    if [ "$samples" -lt "$min_samples" ]; then
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
        _stability_fail_reasons+=("amostras insuficientes: ${samples} (mínimo útil ${min_samples} para ${STABILITY_RUN_MODALITY}/${STABILITY_RUN_DURATION_MIN} min)")
    fi
    if [ "$collection_errors" -gt 0 ]; then
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
        _stability_fail_reasons+=("falhas de coleta: ${collection_errors}")
    fi

    if [ "${STABILITY_EVAL_MEM_SPIKE_SAMPLES:-0}" -gt "$STABILITY_SCHEDULER_MEM_SPIKE_MAX_SAMPLES" ]; then
        _stability_fail_reasons+=("picos memória scheduler > ${STABILITY_SCHEDULER_MEM_MIB_MAX} MiB em ${STABILITY_EVAL_MEM_SPIKE_SAMPLES} amostras (máx ${STABILITY_SCHEDULER_MEM_SPIKE_MAX_SAMPLES})")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_MEM_SUSTAINED_FAIL:-0}" -eq 1 ]; then
        _stability_fail_reasons+=("memória scheduler > ${STABILITY_SCHEDULER_MEM_MIB_MAX} MiB sustentada pós warm-up")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_PIDS_SPIKE_SAMPLES:-0}" -gt "$STABILITY_SCHEDULER_PIDS_SPIKE_MAX_SAMPLES" ]; then
        _stability_fail_reasons+=("picos PIDs scheduler > ${STABILITY_SCHEDULER_PIDS_MAX} em ${STABILITY_EVAL_PIDS_SPIKE_SAMPLES} amostras")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_PIDS_HARD_MAX:-0}" -gt "$STABILITY_SCHEDULER_PIDS_SPIKE" ]; then
        _stability_fail_reasons+=("PIDs scheduler máximo ${STABILITY_EVAL_PIDS_HARD_MAX} > ${STABILITY_SCHEDULER_PIDS_SPIKE}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_SCHEDULE_WORK_MIN:- -1}" -lt 0 ] || [ "${STABILITY_EVAL_SCHEDULE_WORK_MAX:- -1}" -lt 0 ]; then
        _stability_fail_reasons+=("schedule:work sem medições válidas")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    elif [ "${STABILITY_EVAL_SCHEDULE_WORK_MAX:-0}" -ne "$STABILITY_SCHEDULE_WORK_EXACT" ] || [ "${STABILITY_EVAL_SCHEDULE_WORK_MIN:-0}" -ne "$STABILITY_SCHEDULE_WORK_EXACT" ]; then
        _stability_fail_reasons+=("schedule:work deve ser ${STABILITY_SCHEDULE_WORK_EXACT} (min=${STABILITY_EVAL_SCHEDULE_WORK_MIN:-NA} max=${STABILITY_EVAL_SCHEDULE_WORK_MAX:-NA})")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_SCHEDULE_RUN_PEAK:-0}" -gt "$STABILITY_SCHEDULE_RUN_PEAK_MAX" ]; then
        _stability_fail_reasons+=("schedule:run pico ${STABILITY_EVAL_SCHEDULE_RUN_PEAK} > ${STABILITY_SCHEDULE_RUN_PEAK_MAX}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    elif [ "${STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES:-0}" -gt "$STABILITY_SCHEDULE_RUN_PEAK_MAX_SAMPLES" ]; then
        _stability_fail_reasons+=("schedule:run em ${STABILITY_SCHEDULE_RUN_PEAK_MAX} demasiadas vezes (${STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES} amostras)")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "$pulse_driver" = storage ] && [ "${STABILITY_EVAL_PULSE_WORK_MAX:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("pulse:work detectado com ingest storage (máx ${STABILITY_EVAL_PULSE_WORK_MAX})")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_PULSE_CONTAINERS_MAX:-0}" -gt 0 ] && [ "$pulse_driver" = storage ]; then
        _stability_fail_reasons+=("containers pulse activos: ${STABILITY_EVAL_PULSE_CONTAINERS_MAX}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [[ "${STABILITY_EVAL_OOM_DELTA:-0}" =~ ^[0-9]+$ ]] && [ "${STABILITY_EVAL_OOM_DELTA:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("novos eventos OOM no kernel durante o teste: +${STABILITY_EVAL_OOM_DELTA}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_OOM_DELTA:-NA}" = NA ] || [ "${STABILITY_EVAL_OOM_DELTA:-NA}" = ROTATED ]; then
        if [ "${STABILITY_EVAL_OOM_DELTA:-NA}" = ROTATED ]; then
            _stability_fail_reasons+=("contagem OOM kernel diminuiu (buffer dmesg rodado) — não usar delta negativo como prova")
        else
            _stability_fail_reasons+=("OOM kernel indisponível (dmesg) — evidência incompleta")
        fi
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("falhas de saúde persistentes: ${STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_UNEXPECTED_RESTARTS:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("reinícios inesperados (incl. queue): ${STABILITY_EVAL_UNEXPECTED_RESTARTS}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_UNKNOWN_RESTARTS:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("reinícios não classificados: ${STABILITY_EVAL_UNKNOWN_RESTARTS}")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_EVENT_COLLECTION_ERRORS:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("erros na coleta de eventos Docker: ${STABILITY_EVAL_EVENT_COLLECTION_ERRORS}")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_EVIDENCE_COMPLETE:-1}" -eq 0 ]; then
        _stability_fail_reasons+=("evidência obrigatória incompleta (eventos/reinícios)")
        STABILITY_VERDICT="INCONCLUSIVE"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_INCONCLUSIVE
    fi
    if [ "${STABILITY_EVAL_CONTAINER_REPLACEMENTS:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("substituição inesperada de containers: ${STABILITY_EVAL_CONTAINER_REPLACEMENTS}")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_SCHEDULER_UNHEALTHY:-0}" -gt 0 ]; then
        _stability_fail_reasons+=("scheduler unhealthy em ${STABILITY_EVAL_SCHEDULER_UNHEALTHY} amostras pós warm-up")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_LIMITS_OK:-1}" -eq 0 ]; then
        _stability_fail_reasons+=("limites HostConfig não validados no scheduler")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi
    if [ "${STABILITY_EVAL_NETWORK_OK:-1}" -eq 0 ]; then
        _stability_fail_reasons+=("isolamento rede backend comprometido")
        STABILITY_VERDICT="FAIL"
        STABILITY_VERDICT_CODE=$STABILITY_STATUS_FAIL
    fi

    if [ "$STABILITY_VERDICT" = "PASS" ] && [ "${#_stability_fail_reasons[@]}" -gt 0 ]; then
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