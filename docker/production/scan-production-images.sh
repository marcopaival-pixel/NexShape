#!/usr/bin/env bash
# Scan das quatro imagens NexShape (Syft SBOM + Grype + Trivy). VPS:
#   NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
#
# Relatórios (padrão): /root/nexshape-security/<tag>/
set -euo pipefail

TAG="${NEXSHAPE_IMAGE_TAG:-local}"
REPORT_ROOT="${NEXSHAPE_SCAN_REPORT_DIR:-/root/nexshape-security/${TAG}}"

PHP_IMAGE="${NEXSHAPE_PHP_IMAGE:-nexshape-production-php:${TAG}}"
WEB_IMAGE="${NEXSHAPE_WEB_IMAGE:-nexshape-production-web:${TAG}}"
MYSQL_IMAGE="${NEXSHAPE_MYSQL_IMAGE:-nexshape-production-mysql:${TAG}}"
REDIS_IMAGE="${NEXSHAPE_REDIS_IMAGE:-nexshape-production-redis:${TAG}}"

# Scanners homologados na VPS (2026-12-29). Sobrescreva via env se necessário.
SYFT_REF="${NEXSHAPE_SYFT_IMAGE:-anchore/syft@sha256:4cc92b64ca74ffca4c94d4c8fcc01f217731375300be14d0b6eeb2e82eaa110a}"
GRYPE_REF="${NEXSHAPE_GRYPE_IMAGE:-anchore/grype@sha256:621d56d1d68106b787022c81546f7e0a36202a25d1239f0c20195fab8c16f7ea}"
TRIVY_REF="${NEXSHAPE_TRIVY_IMAGE:-aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36}"

GRYPE_FAIL_ON="${NEXSHAPE_GRYPE_FAIL_ON:-high}"
TRIVY_SEVERITY="${NEXSHAPE_TRIVY_SEVERITY:-HIGH,CRITICAL}"
# Trivy policy reproval exit code (distinct from operational failures).
TRIVY_POLICY_EXIT_CODE="${NEXSHAPE_TRIVY_POLICY_EXIT_CODE:-10}"
# Trivy DB cache (host: TRIVY_CACHE_DIR; docker: bind-mount). Updated once per run unless skipped.
NEXSHAPE_TRIVY_SKIP_DB_UPDATE="${NEXSHAPE_TRIVY_SKIP_DB_UPDATE:-0}"
# auto | host | docker
SCANNER_BACKEND="${NEXSHAPE_SCANNER_BACKEND:-auto}"

declare -a IMAGES=(
    "$PHP_IMAGE"
    "$WEB_IMAGE"
    "$MYSQL_IMAGE"
    "$REDIS_IMAGE"
)

declare -A OP_FAIL=()
declare -A VULN_FAIL=()
declare -A IMAGE_IDS=()
declare -A IMAGE_DIGESTS=()
declare -A GRYPE_SEVERITY_COUNTS=()
declare -A TRIVY_SEVERITY_COUNTS=()

OPERATIONAL_EXIT=0
VULN_EXIT=0
OPERATIONAL_FAILURE_COUNT=0
VULN_POLICY_FAILURE_COUNT=0

log() { printf '%s\n' "$*"; }

record_operational_failure() {
    local img="${1:-}"
    OPERATIONAL_EXIT=1
    OPERATIONAL_FAILURE_COUNT=$((OPERATIONAL_FAILURE_COUNT + 1))
    if [ -n "$img" ]; then
        OP_FAIL["$img"]=1
    fi
}

record_vulnerability_policy_failure() {
    local key="$1"
    VULN_FAIL["$key"]=1
    VULN_EXIT=1
    VULN_POLICY_FAILURE_COUNT=$((VULN_POLICY_FAILURE_COUNT + 1))
}

trivy_cache_dir() {
    if [ -n "${NEXSHAPE_TRIVY_CACHE_DIR:-}" ]; then
        echo "$NEXSHAPE_TRIVY_CACHE_DIR"
    else
        echo "${REPORT_ROOT}/.trivy-cache"
    fi
}

ensure_trivy_vulnerability_db() {
    local cache
    cache="$(trivy_cache_dir)"
    mkdir -p "$cache"
    log "Trivy vulnerability DB cache: $cache"
    if [ "$NEXSHAPE_TRIVY_SKIP_DB_UPDATE" = "1" ]; then
        log "Skipping Trivy DB download (NEXSHAPE_TRIVY_SKIP_DB_UPDATE=1)"
        return 0
    fi
    log "Updating Trivy vulnerability DB (single download for this run)..."
    if [ "$BACKEND" = host ]; then
        TRIVY_CACHE_DIR="$cache" trivy image --download-db-only
    else
        docker run --rm \
            -v "$cache":/root/.cache/trivy \
            --entrypoint trivy \
            "$TRIVY_REF" \
            image --download-db-only
    fi
}
slugify() { echo "$1" | tr '/:@' '____'; }

host_has() { command -v "$1" >/dev/null 2>&1; }

resolve_backend() {
    case "$SCANNER_BACKEND" in
        host)
            host_has syft && host_has grype && host_has trivy || {
                echo "FATAL: NEXSHAPE_SCANNER_BACKEND=host but syft/grype/trivy not in PATH" >&2
                exit 1
            }
            echo host
            ;;
        docker) echo docker ;;
        auto)
            if host_has syft && host_has grype && host_has trivy; then
                echo host
            else
                echo docker
            fi
            ;;
        *)
            echo "FATAL: invalid NEXSHAPE_SCANNER_BACKEND=$SCANNER_BACKEND" >&2
            exit 1
            ;;
    esac
}

assert_all_images_present() {
    local missing=0
    for img in "${IMAGES[@]}"; do
        if ! docker image inspect "$img" >/dev/null 2>&1; then
            echo "FATAL: missing image $img (build/pull before scan)" >&2
            missing=1
        fi
    done
    if [ "$missing" -ne 0 ]; then
        exit 1
    fi
}

record_scanner_versions() {
    local ver_file="$REPORT_ROOT/scanner-versions.txt"
    {
        echo "generated_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "backend=$BACKEND"
        if [ "$BACKEND" = host ]; then
            echo "syft=$(syft version 2>&1 || true)"
            echo "grype=$(grype version 2>&1 || true)"
            echo "trivy=$(trivy version 2>&1 || true)"
        else
            docker run --rm "$SYFT_REF" version 2>&1 | sed 's/^/syft: /' || true
            docker run --rm "$GRYPE_REF" version 2>&1 | sed 's/^/grype: /' || true
            docker run --rm "$TRIVY_REF" version 2>&1 | sed 's/^/trivy: /' || true
        fi
    } >"$ver_file"
    log "Scanner versions: $ver_file"
}

run_syft_sbom() {
    local img="$1" out="$2"
    if [ "$BACKEND" = host ]; then
        syft "$img" -o cyclonedx-json >"$out"
    else
        docker run --rm \
            -v /var/run/docker.sock:/var/run/docker.sock \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            "$SYFT_REF" "$img" -o cyclonedx-json -q >"$out"
    fi
}

json_load_check() {
    local path="$1"
    if host_has python3; then
        python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$path" >/dev/null 2>&1
        return $?
    fi
    if host_has jq; then
        jq -e . "$path" >/dev/null 2>&1
        return $?
    fi
    return 0
}

validate_sbom_json() {
    local sbom="$1"
    if [ ! -s "$sbom" ]; then
        echo "empty SBOM file"
        return 1
    fi
    if ! grep -q '"bomFormat"' "$sbom"; then
        echo "missing CycloneDX bomFormat"
        return 1
    fi
    if ! json_load_check "$sbom"; then
        echo "invalid JSON"
        return 1
    fi
    return 0
}

validate_grype_json() {
    local json="$1"
    if [ ! -s "$json" ]; then
        echo "empty Grype JSON"
        return 1
    fi
    if ! json_load_check "$json"; then
        echo "invalid Grype JSON"
        return 1
    fi
    if host_has python3; then
        python3 - "$json" <<'PY' || return 1
import json, sys
path = sys.argv[1]
data = json.load(open(path))
if not isinstance(data, dict):
    raise SystemExit(1)
if "matches" not in data or not isinstance(data["matches"], list):
    raise SystemExit(1)
PY
    elif host_has jq; then
        jq -e 'type == "object" and (.matches | type == "array")' "$json" >/dev/null 2>&1 || return 1
    fi
    return 0
}

validate_trivy_json() {
    local json="$1"
    if [ ! -s "$json" ]; then
        echo "empty Trivy JSON"
        return 1
    fi
    if ! json_load_check "$json"; then
        echo "invalid Trivy JSON"
        return 1
    fi
    if host_has python3; then
        python3 - "$json" <<'PY' || return 1
import json, sys
path = sys.argv[1]
data = json.load(open(path))
if not isinstance(data, dict):
    raise SystemExit(1)
if "Results" not in data:
    raise SystemExit(1)
if data["Results"] is not None and not isinstance(data["Results"], list):
    raise SystemExit(1)
PY
    elif host_has jq; then
        jq -e 'type == "object" and (.Results | type == "array")' "$json" >/dev/null 2>&1 || return 1
    fi
    return 0
}

grype_json_to_table() {
    local json="$1" table_out="$2"
    if ! host_has python3; then
        echo "(python3 not available — see grype.json)" >"$table_out"
        return 0
    fi
    python3 - "$json" >"$table_out" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
print("NAME", "INSTALLED", "FIXED-IN", "TYPE", "VULNERABILITY", "SEVERITY")
for m in data.get("matches", []):
    v = m.get("vulnerability", {})
    art = m.get("artifact", {})
    name = art.get("name") or art.get("id") or "n/a"
    ver = art.get("version") or "n/a"
    fix_obj = v.get("fix")
    if isinstance(fix_obj, dict):
        versions = fix_obj.get("versions") or []
        fix = versions[0] if versions else "n/a"
    else:
        fix = "n/a"
    typ = art.get("type") or "n/a"
    vid = v.get("id") or v.get("cve") or "n/a"
    sev = v.get("severity") or "n/a"
    print(name, ver, fix, typ, vid, sev)
PY
}

grype_policy_violated() {
    local json="$1"
    if ! host_has python3; then
        echo "python3 required for Grype policy evaluation" >&2
        return 1
    fi
    python3 - "$json" "$GRYPE_FAIL_ON" <<'PY'
import json, sys
path, fail_on = sys.argv[1], sys.argv[2].lower()
rank = {"unknown": -1, "negligible": 0, "low": 1, "medium": 2, "high": 3, "critical": 4}
threshold = rank.get(fail_on, 3)
data = json.load(open(path))
for m in data.get("matches", []):
    sev = (m.get("vulnerability", {}).get("severity") or "unknown").lower()
    if rank.get(sev, -1) >= threshold:
        raise SystemExit(0)
raise SystemExit(1)
PY
}

run_grype_sbom() {
    local sbom="$1" json_out="$2" table_out="$3"
    local rc=0
    if [ "$BACKEND" = host ]; then
        grype "sbom:$sbom" -o json >"$json_out" || rc=$?
    else
        docker run --rm \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            "$GRYPE_REF" "sbom:$sbom" -o json >"$json_out" || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        return 1
    fi
    if ! validate_grype_json "$json_out"; then
        return 1
    fi
    if ! grype_json_to_table "$json_out" "$table_out"; then
        echo "grype table conversion failed for $json_out" >&2
        return 1
    fi
    if grype_policy_violated "$json_out"; then
        return 2
    fi
    return 0
}

run_trivy_image() {
    local img="$1" json_out="$2" table_out="$3"
    local rc_json=0 rc_policy=0
    local cache
    cache="$(trivy_cache_dir)"
    mkdir -p "$cache"
    if [ "$BACKEND" = host ]; then
        TRIVY_CACHE_DIR="$cache" trivy image --skip-db-update --format json --output "$json_out" "$img" || rc_json=$?
        TRIVY_CACHE_DIR="$cache" trivy image --skip-db-update --format table --output "$table_out" "$img" || true
        TRIVY_CACHE_DIR="$cache" trivy image --skip-db-update --severity "$TRIVY_SEVERITY" --exit-code "$TRIVY_POLICY_EXIT_CODE" "$img" >/dev/null 2>&1 || rc_policy=$?
    else
        docker run --rm \
            -v /var/run/docker.sock:/var/run/docker.sock \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            -v "$cache":/root/.cache/trivy \
            --entrypoint trivy \
            "$TRIVY_REF" \
            image --skip-db-update --format json --output "$json_out" "$img" || rc_json=$?
        docker run --rm \
            -v /var/run/docker.sock:/var/run/docker.sock \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            -v "$cache":/root/.cache/trivy \
            --entrypoint trivy \
            "$TRIVY_REF" \
            image --skip-db-update --format table --output "$table_out" "$img" || true
        docker run --rm \
            -v /var/run/docker.sock:/var/run/docker.sock \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            -v "$cache":/root/.cache/trivy \
            --entrypoint trivy \
            "$TRIVY_REF" \
            image --skip-db-update --severity "$TRIVY_SEVERITY" --exit-code "$TRIVY_POLICY_EXIT_CODE" "$img" >/dev/null 2>&1 || rc_policy=$?
    fi
    if [ "$rc_json" -ne 0 ]; then
        return 1
    fi
    if ! validate_trivy_json "$json_out"; then
        return 1
    fi
    if [ "$rc_policy" -eq "$TRIVY_POLICY_EXIT_CODE" ]; then
        return 2
    fi
    if [ "$rc_policy" -ne 0 ]; then
        return 1
    fi
    return 0
}

count_grype_severities() {
    local json="$1"
    if ! host_has python3; then
        echo "n/a"
        return 0
    fi
    python3 - "$json" <<'PY'
import json, sys
from collections import Counter
path = sys.argv[1]
try:
    data = json.load(open(path))
except Exception:
    print("unreadable")
    raise SystemExit(0)
c = Counter()
for m in data.get("matches", []):
    v = m.get("vulnerability", {})
    sev = (v.get("severity") or "unknown").lower()
    c[sev] += 1
for k in sorted(c):
    print(f"{k}={c[k]}")
PY
}

count_trivy_severities() {
    local json="$1"
    if ! host_has python3; then
        echo "n/a"
        return 0
    fi
    python3 - "$json" <<'PY'
import json, sys
from collections import Counter
path = sys.argv[1]
try:
    data = json.load(open(path))
except Exception:
    print("unreadable")
    raise SystemExit(0)
c = Counter()
for r in data.get("Results", []) or []:
    for v in r.get("Vulnerabilities") or []:
        sev = (v.get("Severity") or "unknown").upper()
        c[sev] += 1
for k in sorted(c):
    print(f"{k}={c[k]}")
PY
}

compare_grype_trivy() {
    local slug="$1" grype_json="$2" trivy_json="$3" out="$4"
    if ! host_has python3; then
        echo "python3 required for scanner comparison — skipped" >"$out"
        return 0
    fi
    python3 - "$grype_json" "$trivy_json" "$out" <<'PY'
import json, sys
from pathlib import Path

grype_p, trivy_p, out_p = map(Path, sys.argv[1:])

def grype_ids(path):
    try:
        data = json.loads(path.read_text())
    except Exception as e:
        return None, str(e)
    ids = set()
    for m in data.get("matches", []):
        v = m.get("vulnerability", {})
        for key in ("id", "cve"):
            if v.get(key):
                ids.add(v[key])
    return ids, None

def trivy_ids(path):
    try:
        data = json.loads(path.read_text())
    except Exception as e:
        return None, str(e)
    ids = set()
    for r in data.get("Results", []) or []:
        for v in r.get("Vulnerabilities") or []:
            if v.get("VulnerabilityID"):
                ids.add(v["VulnerabilityID"])
    return ids, None

g_ids, g_err = grype_ids(grype_p)
t_ids, t_err = trivy_ids(trivy_p)
lines = []
if g_err:
    lines.append(f"grype_parse_error: {g_err}")
if t_err:
    lines.append(f"trivy_parse_error: {t_err}")
if g_ids is not None and t_ids is not None:
    only_g = sorted(g_ids - t_ids)
    only_t = sorted(t_ids - g_ids)
    both = sorted(g_ids & t_ids)
    lines.append(f"grype_unique_ids={len(g_ids)} trivy_unique_ids={len(t_ids)} intersection={len(both)}")
    lines.append("only_in_grype (not absence in Trivy — verify vendor advisories before dismissing):")
    for cid in only_g[:200]:
        lines.append(f"  {cid}")
    if len(only_g) > 200:
        lines.append(f"  ... +{len(only_g)-200} more")
    lines.append("only_in_trivy:")
    for cid in only_t[:200]:
        lines.append(f"  {cid}")
    if len(only_t) > 200:
        lines.append(f"  ... +{len(only_t)-200} more")
out_p.write_text("\n".join(lines) + "\n")
PY
}

verify_image_exists_amd64() {
    local img="$1"
    if ! docker image inspect "$img" >/dev/null 2>&1; then
        echo "missing image"
        return 1
    fi
    local platform
    platform="$(docker image inspect "$img" --format '{{.Os}}/{{.Architecture}}')"
    if [ "$platform" != "linux/amd64" ]; then
        echo "wrong platform: $platform"
        return 1
    fi
    IMAGE_IDS["$img"]="$(docker image inspect "$img" --format '{{.Id}}')"
    IMAGE_DIGESTS["$img"]="$(docker image inspect "$img" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo local)"
    return 0
}

scan_one_image() {
    local img="$1"
    local slug dir sbom grype_json grype_txt trivy_json trivy_txt cmp_out
    slug="$(slugify "$img")"
    dir="$REPORT_ROOT/$slug"
    mkdir -p "$dir"
    sbom="$dir/sbom.cyclonedx.json"
    grype_json="$dir/grype.json"
    grype_txt="$dir/grype.txt"
    trivy_json="$dir/trivy.json"
    trivy_txt="$dir/trivy.txt"
    cmp_out="$dir/scanner-diff.txt"

    log "==> $img"

    if ! verify_image_exists_amd64 "$img"; then
        record_operational_failure "$img"
        return 0
    fi

    log "    (id=${IMAGE_IDS[$img]})"

    {
        echo "image=$img"
        echo "id=${IMAGE_IDS[$img]}"
        echo "repo_digest=${IMAGE_DIGESTS[$img]}"
        echo "platform=linux/amd64"
    } >"$dir/image-metadata.txt"

    log "    Syft SBOM -> $sbom"
    if ! run_syft_sbom "$img" "$sbom"; then
        record_operational_failure "$img"
        return 0
    fi
    if ! validate_sbom_json "$sbom"; then
        record_operational_failure "$img"
        return 0
    fi

    log "    Grype (SBOM) -> $grype_json"
    set +e
    grype_rc=0
    run_grype_sbom "$sbom" "$grype_json" "$grype_txt" || grype_rc=$?
    set -e
    if [ "$grype_rc" -eq 1 ]; then
        record_operational_failure "$img"
        return 0
    fi
    if [ "$grype_rc" -eq 2 ]; then
        record_vulnerability_policy_failure "${img}::grype"
    fi
    GRYPE_SEVERITY_COUNTS["$img"]="$(count_grype_severities "$grype_json" | tr '\n' ' ')"

    log "    Trivy (image) -> $trivy_json"
    set +e
    trivy_rc=0
    run_trivy_image "$img" "$trivy_json" "$trivy_txt" || trivy_rc=$?
    set -e
    if [ "$trivy_rc" -eq 1 ]; then
        record_operational_failure "$img"
        return 0
    fi
    if [ "$trivy_rc" -eq 2 ]; then
        record_vulnerability_policy_failure "${img}::trivy"
    fi
    TRIVY_SEVERITY_COUNTS["$img"]="$(count_trivy_severities "$trivy_json" | tr '\n' ' ')"

    compare_grype_trivy "$slug" "$grype_json" "$trivy_json" "$cmp_out"
    log "    Scanner diff -> $cmp_out"
}

write_summary() {
    local summary="$REPORT_ROOT/summary.txt"
    {
        echo "NexShape production image scan summary"
        echo "tag=$TAG backend=$BACKEND"
        echo "operational_scan_failed=$([ "$OPERATIONAL_EXIT" -ne 0 ] && echo yes || echo no)"
        echo "operational_failure_events=$OPERATIONAL_FAILURE_COUNT"
        echo "vulnerability_policy_failed=$([ "$VULN_EXIT" -ne 0 ] && echo yes || echo no)"
        echo "vulnerability_policy_failures=$VULN_POLICY_FAILURE_COUNT"
        echo "trivy_cache_dir=$(trivy_cache_dir)"
        echo ""
        for img in "${IMAGES[@]}"; do
            echo "[$img]"
            echo "  id=${IMAGE_IDS[$img]:-n/a}"
            echo "  digest=${IMAGE_DIGESTS[$img]:-n/a}"
            echo "  operational_fail=$([ -n "${OP_FAIL[$img]:-}" ] && echo yes || echo no)"
            echo "  grype_severity ${GRYPE_SEVERITY_COUNTS[$img]:-n/a}"
            echo "  trivy_severity ${TRIVY_SEVERITY_COUNTS[$img]:-n/a}"
            echo "  grype_vuln_fail=$([ -n "${VULN_FAIL[${img}::grype]:-}" ] && echo yes || echo no)"
            echo "  trivy_vuln_fail=$([ -n "${VULN_FAIL[${img}::trivy]:-}" ] && echo yes || echo no)"
        done
    } >"$summary"
    log "Summary: $summary"
}

scan_main() {
    TAG="${NEXSHAPE_IMAGE_TAG:-local}"
    REPORT_ROOT="${NEXSHAPE_SCAN_REPORT_DIR:-/root/nexshape-security/${TAG}}"
    PHP_IMAGE="${NEXSHAPE_PHP_IMAGE:-nexshape-production-php:${TAG}}"
    WEB_IMAGE="${NEXSHAPE_WEB_IMAGE:-nexshape-production-web:${TAG}}"
    MYSQL_IMAGE="${NEXSHAPE_MYSQL_IMAGE:-nexshape-production-mysql:${TAG}}"
    REDIS_IMAGE="${NEXSHAPE_REDIS_IMAGE:-nexshape-production-redis:${TAG}}"
    if [ -n "${NEXSHAPE_SCAN_IMAGES:-}" ]; then
        IFS=',' read -r -a IMAGES <<< "$NEXSHAPE_SCAN_IMAGES"
    else
        IMAGES=("$PHP_IMAGE" "$WEB_IMAGE" "$MYSQL_IMAGE" "$REDIS_IMAGE")
    fi

    mkdir -p "$REPORT_ROOT"
    OP_FAIL=()
    VULN_FAIL=()
    IMAGE_IDS=()
    IMAGE_DIGESTS=()
    GRYPE_SEVERITY_COUNTS=()
    TRIVY_SEVERITY_COUNTS=()
    OPERATIONAL_EXIT=0
    VULN_EXIT=0
    OPERATIONAL_FAILURE_COUNT=0
    VULN_POLICY_FAILURE_COUNT=0

    BACKEND="$(resolve_backend)"
    log "Scanner backend: $BACKEND"
    log "Report directory: $REPORT_ROOT"
    log "Syft: $SYFT_REF"
    log "Grype: $GRYPE_REF"
    log "Trivy: $TRIVY_REF"

    assert_all_images_present
    record_scanner_versions
    if ! ensure_trivy_vulnerability_db; then
        log "FATAL: Trivy vulnerability DB download failed"
        exit 1
    fi

    for img in "${IMAGES[@]}"; do
        scan_one_image "$img"
    done

    write_summary

    if [ "$OPERATIONAL_EXIT" -ne 0 ]; then
        log "FAILED: operational scanner error on one or more images (see $REPORT_ROOT)"
        exit 1
    fi
    if [ "$VULN_EXIT" -ne 0 ]; then
        log "FAILED: policy reproval (Grype --fail-on $GRYPE_FAIL_ON and/or Trivy $TRIVY_SEVERITY)"
        exit 2
    fi
    log "OK: ${#IMAGES[@]} image(s) scanned; no operational failures; policy thresholds met"
    exit 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    scan_main "$@"
fi