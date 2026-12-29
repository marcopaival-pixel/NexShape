#!/usr/bin/env bash
# Scan das quatro imagens NexShape (Syft SBOM + Grype + Trivy). VPS:
#   NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
#
# Relatórios (padrão): /root/nexshape-security/<tag>/
set -euo pipefail

TAG="${NEXSHAPE_IMAGE_TAG:-local}"
REPORT_ROOT="${NEXSHAPE_SCAN_REPORT_DIR:-/root/nexshape-security/${TAG}}"
mkdir -p "$REPORT_ROOT"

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

log() { printf '%s\n' "$*"; }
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

BACKEND="$(resolve_backend)"
log "Scanner backend: $BACKEND"
log "Report directory: $REPORT_ROOT"
log "Syft: $SYFT_REF"
log "Grype: $GRYPE_REF"
log "Trivy: $TRIVY_REF"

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

run_grype_sbom() {
    local sbom="$1" json_out="$2" table_out="$3"
    local rc_json=0 rc_policy=0
    if [ "$BACKEND" = host ]; then
        grype "sbom:$sbom" -o json >"$json_out" || rc_json=$?
        grype "sbom:$sbom" -o table >"$table_out" || true
    else
        docker run --rm \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            "$GRYPE_REF" "sbom:$sbom" -o json >"$json_out" || rc_json=$?
        docker run --rm \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            "$GRYPE_REF" "sbom:$sbom" -o table >"$table_out" || true
    fi
    if [ "$rc_json" -ne 0 ] || [ ! -s "$json_out" ]; then
        return 1
    fi
    if [ "$BACKEND" = host ]; then
        grype "sbom:$sbom" --fail-on "$GRYPE_FAIL_ON" -o table >/dev/null || rc_policy=$?
    else
        docker run --rm \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            "$GRYPE_REF" "sbom:$sbom" --fail-on "$GRYPE_FAIL_ON" -o table >/dev/null || rc_policy=$?
    fi
    if [ "$rc_policy" -ne 0 ]; then
        return 2
    fi
    return 0
}

run_trivy_image() {
    local img="$1" json_out="$2" table_out="$3"
    local rc=0
    if [ "$BACKEND" = host ]; then
        trivy image --severity "$TRIVY_SEVERITY" --format json --output "$json_out" "$img" || rc=$?
        trivy image --severity "$TRIVY_SEVERITY" --format table --output "$table_out" "$img" || true
    else
        docker run --rm \
            -v /var/run/docker.sock:/var/run/docker.sock \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            --entrypoint trivy \
            "$TRIVY_REF" \
            image --severity "$TRIVY_SEVERITY" --format json --output "$json_out" "$img" || rc=$?
        docker run --rm \
            -v /var/run/docker.sock:/var/run/docker.sock \
            -v "$REPORT_ROOT":"$REPORT_ROOT" \
            --entrypoint trivy \
            "$TRIVY_REF" \
            image --severity "$TRIVY_SEVERITY" --format table --output "$table_out" "$img" || true
    fi
    # Trivy exits non-zero when vulnerabilities match --severity filter.
    if [ "$rc" -ne 0 ] && [ -s "$json_out" ]; then
        return 2
    fi
    return "$rc"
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
    if host_has python3; then
        python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$sbom" >/dev/null 2>&1 || {
            echo "invalid JSON"
            return 1
        }
    elif host_has jq; then
        jq -e . "$sbom" >/dev/null 2>&1 || {
            echo "invalid JSON"
            return 1
        }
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

    log "==> $img (id=${IMAGE_IDS[$img]})"

    if ! verify_image_exists_amd64 "$img"; then
        OP_FAIL["$img"]=1
        OPERATIONAL_EXIT=1
        return 0
    fi

    {
        echo "image=$img"
        echo "id=${IMAGE_IDS[$img]}"
        echo "repo_digest=${IMAGE_DIGESTS[$img]}"
        echo "platform=linux/amd64"
    } >"$dir/image-metadata.txt"

    log "    Syft SBOM -> $sbom"
    if ! run_syft_sbom "$img" "$sbom"; then
        OP_FAIL["$img"]=1
        OPERATIONAL_EXIT=1
        return 0
    fi
    if ! validate_sbom_json "$sbom"; then
        OP_FAIL["$img"]=1
        OPERATIONAL_EXIT=1
        return 0
    fi

    log "    Grype (SBOM) -> $grype_json"
  set +e
    grype_rc=0
    run_grype_sbom "$sbom" "$grype_json" "$grype_txt" || grype_rc=$?
    set -e
    if [ "$grype_rc" -eq 1 ]; then
        OP_FAIL["$img"]=1
        OPERATIONAL_EXIT=1
        return 0
    fi
    if [ "$grype_rc" -eq 2 ]; then
        VULN_FAIL["${img}::grype"]=1
        VULN_EXIT=1
    fi
    GRYPE_SEVERITY_COUNTS["$img"]="$(count_grype_severities "$grype_json" | tr '\n' ' ')"

    log "    Trivy (image) -> $trivy_json"
    set +e
    trivy_rc=0
    run_trivy_image "$img" "$trivy_json" "$trivy_txt" || trivy_rc=$?
    set -e
    if [ "$trivy_rc" -eq 1 ]; then
        OP_FAIL["$img"]=1
        OPERATIONAL_EXIT=1
        return 0
    fi
    if [ "$trivy_rc" -eq 2 ]; then
        VULN_FAIL["${img}::trivy"]=1
        VULN_EXIT=1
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
        echo "operational_failures=$OPERATIONAL_EXIT vulnerability_failures=$VULN_EXIT"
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

assert_all_images_present
record_scanner_versions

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
log "OK: four images scanned; no operational failures; policy thresholds met"
exit 0