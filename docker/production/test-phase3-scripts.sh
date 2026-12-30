#!/usr/bin/env bash
# Testes locais dos scripts Fase 3 (sintaxe + mocks operacionais do scan). Uso:
#   bash docker/production/test-phase3-scripts.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

SCRIPTS=(
    docker/production/install-php-extensions.sh
    docker/production/validate-build-arch.sh
    docker/production/validate-entrypoint-permissions.sh
    docker/production/validate-php-fpm-runtime.sh
    docker/production/nexshape-validate-test-app-key.sh
    docker/production/nexshape-fcgi-ping.sh
    docker/production/nexshape-rotate-php-fpm-logs.sh
    docker/production/test-php-fpm-log-rotation.sh
    docker/production/validate-production-php-image.sh
    docker/production/scan-production-images.sh
    docker/production/docker-entrypoint.sh
)

echo "==> bash -n (syntax)"
for s in "${SCRIPTS[@]}"; do
    bash -n "$s"
    echo "OK $s"
done

if command -v shellcheck >/dev/null 2>&1; then
    echo "==> shellcheck (errors only; SC2016/SC2086 em sh/php -r são esperados)"
    shellcheck -x -e SC2016,SC2086,SC2015,SC2317,SC2154,SC2155,SC2004 \
        docker/production/install-php-extensions.sh \
        docker/production/validate-build-arch.sh \
        docker/production/validate-production-php-image.sh \
        docker/production/scan-production-images.sh \
        docker/production/test-phase3-scripts.sh || {
        echo "shellcheck reported blocking issues (review above)" >&2
        exit 1
    }
    echo "OK shellcheck"
else
    echo "SKIP shellcheck (not installed)"
fi

echo "==> scan script: missing images must fail fast"
TMPDIR_SCAN="$(mktemp -d)"
export NEXSHAPE_SCAN_REPORT_DIR="$TMPDIR_SCAN/fake-reports"
export NEXSHAPE_IMAGE_TAG=nonexistent-tag-phase3-test
export NEXSHAPE_PHP_IMAGE="nexshape-production-php:${NEXSHAPE_IMAGE_TAG}"
export NEXSHAPE_WEB_IMAGE="nexshape-production-web:${NEXSHAPE_IMAGE_TAG}"
export NEXSHAPE_MYSQL_IMAGE="nexshape-production-mysql:${NEXSHAPE_IMAGE_TAG}"
export NEXSHAPE_REDIS_IMAGE="nexshape-production-redis:${NEXSHAPE_IMAGE_TAG}"
set +e
bash docker/production/scan-production-images.sh >/dev/null 2>&1
rc_missing=$?
set -e
if [ "$rc_missing" -eq 0 ]; then
    echo "FATAL: expected non-zero when images missing" >&2
    exit 1
fi
echo "OK missing-image exit=$rc_missing"

echo "==> scan helpers: SBOM validation (inline)"
GOOD_SBOM="$TMPDIR_SCAN/good.json"
printf '%s\n' '{"bomFormat":"CycloneDX","specVersion":"1.5","components":[]}' >"$GOOD_SBOM"
BAD_SBOM="$TMPDIR_SCAN/bad.json"
printf '%s\n' 'not-json' >"$BAD_SBOM"

# shellcheck source=docker/production/scan-production-images.sh
source docker/production/scan-production-images.sh

validate_sbom_json "$GOOD_SBOM"
if validate_sbom_json "$BAD_SBOM" 2>/dev/null; then
    echo "FATAL: bad SBOM should not validate" >&2
    exit 1
fi
echo "OK SBOM validation"

MOCK_ROOT="$TMPDIR_SCAN/mock-bin"
mkdir -p "$MOCK_ROOT"
MOCK_STATE="$TMPDIR_SCAN/mock-state"
mkdir -p "$MOCK_STATE"

write_mock_state() {
    # shellcheck disable=SC2170
    : >"$MOCK_STATE/env"
    while [ "$#" -gt 0 ]; do
        printf '%s\n' "$1" >>"$MOCK_STATE/env"
        shift
    done
}

fix_docker_mock() {
    cat >"$MOCK_ROOT/docker" <<'MOCKDOCKER'
#!/usr/bin/env bash
set -euo pipefail
STATE="${NEXSHAPE_MOCK_STATE:?}"
cmd="${1:-}"
shift || true
case "$cmd" in
    image)
        sub="${1:-}"
        shift || true
        if [ "$sub" = inspect ]; then
            fmt=""
            img=""
            while [ "$#" -gt 0 ]; do
                case "$1" in
                    --format)
                        shift
                        fmt="${1:-}"
                        shift
                        ;;
                    *)
                        img="$1"
                        shift
                        ;;
                esac
            done
            if ! grep -qF "present=$img" "$STATE/env" 2>/dev/null; then
                echo "Error: No such image" >&2
                exit 1
            fi
            if echo "$img" | grep -q 'wrong-platform'; then
                if echo "$fmt" | grep -q 'Architecture'; then
                    echo "linux/arm64"
                else
                    echo "sha256:wrongplat"
                fi
                exit 0
            fi
            case "$fmt" in
                *Architecture*|*Os*)
                    echo "linux/amd64"
                    ;;
                *RepoDigests*)
                    echo "repo@sha256:mockdigest"
                    ;;
                *Id*)
                    echo "sha256:mockimageid"
                    ;;
                *)
                    echo "sha256:mockimageid"
                    ;;
            esac
            exit 0
        fi
        ;;
esac
echo "mock docker: unhandled $cmd $*" >&2
exit 1
MOCKDOCKER
    chmod +x "$MOCK_ROOT/docker"
}

fix_syft_mock() {
    cat >"$MOCK_ROOT/syft" <<'MOCKSYFT'
#!/usr/bin/env bash
set -euo pipefail
STATE="${NEXSHAPE_MOCK_STATE:?}"
img=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) shift; shift ;;
        cyclonedx-json) shift ;;
        *) img="$1"; shift ;;
    esac
done
mode=good
if echo "$img" | grep -q 'production-php'; then
    mode=$(grep -E '^syft_php=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo good)
elif echo "$img" | grep -q 'production-web'; then
    mode=$(grep -E '^syft_web=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo good)
elif echo "$img" | grep -q 'production-mysql'; then
    mode=$(grep -E '^syft_mysql=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo good)
elif echo "$img" | grep -q 'production-redis'; then
    mode=$(grep -E '^syft_redis=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo good)
fi
case "$mode" in
    good)
        printf '%s\n' '{"bomFormat":"CycloneDX","specVersion":"1.5","components":[{"name":"pkg"}]}'
        exit 0
        ;;
    invalid)
        printf '%s\n' 'not-json'
        exit 0
        ;;
    op_fail)
        exit 1
        ;;
    *)
        exit 1
        ;;
esac
MOCKSYFT
    chmod +x "$MOCK_ROOT/syft"
}

fix_grype_mock() {
    cat >"$MOCK_ROOT/grype" <<'MOCKGRYPE'
#!/usr/bin/env bash
set -euo pipefail
STATE="${NEXSHAPE_MOCK_STATE:?}"
target=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        sbom:*) target="${1#sbom:}"; shift ;;
        *) shift ;;
    esac
done
mode=clean
if echo "$target" | grep -q 'production-php'; then
    mode=$(grep -E '^grype_php=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
elif echo "$target" | grep -q 'production-web'; then
    mode=$(grep -E '^grype_web=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
elif echo "$target" | grep -q 'production-mysql'; then
    mode=$(grep -E '^grype_mysql=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
elif echo "$target" | grep -q 'production-redis'; then
    mode=$(grep -E '^grype_redis=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
fi
case "$mode" in
    clean)
        cat <<'JSON'
{"matches":[],"source":{"type":"sbom"}}
JSON
        exit 0
        ;;
    high)
        cat <<'JSON'
{"matches":[{"vulnerability":{"id":"CVE-MOCK-HIGH","severity":"High"},"artifact":{"name":"libc","version":"1"}}],"source":{"type":"sbom"}}
JSON
        exit 0
        ;;
    op_fail) exit 1 ;;
    empty_json) : ;;
    bad_json) printf '%s\n' '{not-valid' ;;
    *) exit 1 ;;
esac
MOCKGRYPE
    chmod +x "$MOCK_ROOT/grype"
}

fix_trivy_mock() {
    cat >"$MOCK_ROOT/trivy" <<'MOCKTRIVY'
#!/usr/bin/env bash
set -euo pipefail
STATE="${NEXSHAPE_MOCK_STATE:?}"
img=""
format=""
output=""
exit_code=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        image) shift ;;
        --format) shift; format="${1:-}"; shift ;;
        --output) shift; output="${1:-}"; shift ;;
        --severity) shift; shift ;;
        --exit-code) shift; exit_code="${1:-}"; shift ;;
        --download-db-only|--skip-db-update) shift ;;
        -*) shift ;;
        *) img="$1"; shift ;;
    esac
done
mode=clean
if echo "$img" | grep -q 'production-php'; then
    mode=$(grep -E '^trivy_php=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
elif echo "$img" | grep -q 'production-web'; then
    mode=$(grep -E '^trivy_web=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
elif echo "$img" | grep -q 'production-mysql'; then
    mode=$(grep -E '^trivy_mysql=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
elif echo "$img" | grep -q 'production-redis'; then
    mode=$(grep -E '^trivy_redis=' "$STATE/env" 2>/dev/null | tail -1 | cut -d= -f2- || echo clean)
fi
if [ -n "$exit_code" ]; then
    case "$mode" in
        clean|low_only) exit 0 ;;
        high|critical) exit "$exit_code" ;;
        op_fail) exit 3 ;;
        *) exit 0 ;;
    esac
fi
body='{"Results":[]}'
case "$mode" in
    clean) body='{"Results":[]}' ;;
    low_only) body='{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-LOW","Severity":"LOW"}]}]}' ;;
    high) body='{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-HIGH","Severity":"HIGH"}]}]}' ;;
    critical) body='{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-CRIT","Severity":"CRITICAL"}]}]}' ;;
    op_fail) exit 1 ;;
    bad_json) body='{broken' ;;
    empty_json) body='' ;;
esac
if [ "$format" = table ]; then
    [ -n "$output" ] && printf 'TABLE\n' >"$output" || printf 'TABLE\n'
    exit 0
fi
if [ -n "$output" ]; then
  printf '%s\n' "$body" >"$output"
else
  printf '%s\n' "$body"
fi
exit 0
MOCKTRIVY
    chmod +x "$MOCK_ROOT/trivy"
}

fix_docker_mock
fix_syft_mock
fix_grype_mock
fix_trivy_mock

run_mock_scan() {
    local expect_rc="$1"
    shift
    write_mock_state "$@"
    export NEXSHAPE_MOCK_STATE="$MOCK_STATE"
    export PATH="$MOCK_ROOT:$PATH"
    export NEXSHAPE_SCANNER_BACKEND=host
    local report_dir="$TMPDIR_SCAN/reports-$(date +%s%N)"
    export NEXSHAPE_SCAN_REPORT_DIR="$report_dir"
    export NEXSHAPE_IMAGE_TAG=mock-tag
    PHP_IMAGE="nexshape-production-php:${NEXSHAPE_IMAGE_TAG}"
    WEB_IMAGE="nexshape-production-web:${NEXSHAPE_IMAGE_TAG}"
    MYSQL_IMAGE="nexshape-production-mysql:${NEXSHAPE_IMAGE_TAG}"
    REDIS_IMAGE="nexshape-production-redis:${NEXSHAPE_IMAGE_TAG}"
    export NEXSHAPE_PHP_IMAGE="$PHP_IMAGE"
    export NEXSHAPE_WEB_IMAGE="$WEB_IMAGE"
    export NEXSHAPE_MYSQL_IMAGE="$MYSQL_IMAGE"
    export NEXSHAPE_REDIS_IMAGE="$REDIS_IMAGE"
    IMAGES=("$PHP_IMAGE" "$WEB_IMAGE" "$MYSQL_IMAGE" "$REDIS_IMAGE")

    # shellcheck disable=SC2034
    OP_FAIL=()
    # shellcheck disable=SC2034
    VULN_FAIL=()
    # shellcheck disable=SC2034
    IMAGE_IDS=()
    # shellcheck disable=SC2034
    IMAGE_DIGESTS=()
    # shellcheck disable=SC2034
    GRYPE_SEVERITY_COUNTS=()
    # shellcheck disable=SC2034
    TRIVY_SEVERITY_COUNTS=()
    OPERATIONAL_EXIT=0
    VULN_EXIT=0
    OPERATIONAL_FAILURE_COUNT=0
    VULN_POLICY_FAILURE_COUNT=0
    export NEXSHAPE_TRIVY_SKIP_DB_UPDATE=1

    set +e
    local scan_log
    scan_log="$(mktemp)"
    ( scan_main ) >"$scan_log" 2>&1
    local rc=$?
    set -e
    if [ "$rc" -ne "$expect_rc" ]; then
        echo "FATAL: expected exit $expect_rc got $rc (case: $*)" >&2
        sed -n '1,40p' "$scan_log" >&2
        rm -f "$scan_log"
        exit 1
    fi
    rm -f "$scan_log"
    echo "OK mock scan exit=$rc ($*)"
    LAST_REPORT_DIR="$report_dir"
}

IMG_PHP="nexshape-production-php:mock-tag"
IMG_WEB="nexshape-production-web:mock-tag"
IMG_MYSQL="nexshape-production-mysql:mock-tag"
IMG_REDIS="nexshape-production-redis:mock-tag"

echo "==> scan scenarios (mocked docker + scanners)"

base_present=(
    "present=$IMG_PHP" "present=$IMG_WEB" "present=$IMG_MYSQL" "present=$IMG_REDIS"
    "syft_php=good" "syft_web=good" "syft_mysql=good" "syft_redis=good"
    "grype_php=clean" "grype_web=clean" "grype_mysql=clean" "grype_redis=clean"
    "trivy_php=clean" "trivy_web=clean" "trivy_mysql=clean" "trivy_redis=clean"
)

mock_case() {
    local -n _dst=$1
    local key="$2"
    local val="$3"
    local i
    _dst=("${base_present[@]}")
    for i in "${!_dst[@]}"; do
        if [ "${_dst[i]}" = "$key" ]; then
            _dst[i]="$val"
            return 0
        fi
    done
    _dst+=("$val")
}

run_mock_scan 0 "${base_present[@]}"

mock_case php_grype_high_case grype_php=clean grype_php=high
# PHP reproved (grype high) but other images still scanned
run_mock_scan 2 "${php_grype_high_case[@]}"
if ! grep -q 'nexshape-production-web' "$LAST_REPORT_DIR/summary.txt" 2>/dev/null; then
    echo "FATAL: expected web image in summary when PHP reproved" >&2
    exit 1
fi
echo "OK PHP reproved; summary includes other images"

mock_case trivy_high_case trivy_php=clean trivy_php=high
run_mock_scan 2 "${trivy_high_case[@]}"

mock_case trivy_crit_case trivy_php=clean trivy_php=critical
run_mock_scan 2 "${trivy_crit_case[@]}"

mock_case grype_op_case grype_php=clean grype_php=op_fail
run_mock_scan 1 "${grype_op_case[@]}"

mock_case trivy_op_case trivy_php=clean trivy_php=op_fail
run_mock_scan 1 "${trivy_op_case[@]}"

mock_case sbom_inv_case syft_php=good syft_php=invalid
run_mock_scan 1 "${sbom_inv_case[@]}"

mock_case grype_bad_case grype_php=clean grype_php=bad_json
run_mock_scan 1 "${grype_bad_case[@]}"

mock_case trivy_bad_case trivy_php=clean trivy_php=bad_json
run_mock_scan 1 "${trivy_bad_case[@]}"

mock_case grype_empty_case grype_php=clean grype_php=empty_json
run_mock_scan 1 "${grype_empty_case[@]}"

mock_case dual_policy_case grype_php=clean grype_php=high
dual_policy_case[10]="grype_mysql=high"
run_mock_scan 2 "${dual_policy_case[@]}"
if ! grep -q 'vulnerability_policy_failures=2' "$LAST_REPORT_DIR/summary.txt" 2>/dev/null; then
    echo "FATAL: expected vulnerability_policy_failures=2 when PHP+MySQL grype reproved" >&2
    grep vulnerability "$LAST_REPORT_DIR/summary.txt" >&2 || true
    exit 1
fi
echo "OK vulnerability_policy_failures counts scanner reprovals"

GRYPE_EMPTY_FIX="$TMPDIR_SCAN/grype-empty-fix.json"
printf '%s\n' '{"matches":[{"vulnerability":{"id":"CVE-TEST","severity":"Low","fix":{"versions":[]}},"artifact":{"name":"pkg","version":"1"}}]}' >"$GRYPE_EMPTY_FIX"
GRYPE_TABLE="$TMPDIR_SCAN/grype-table.txt"
if ! grype_json_to_table "$GRYPE_EMPTY_FIX" "$GRYPE_TABLE"; then
    echo "FATAL: grype_json_to_table failed on empty fix.versions" >&2
    exit 1
fi
if ! grep -q 'n/a' "$GRYPE_TABLE"; then
    echo "FATAL: expected n/a fixed-in for empty versions list" >&2
    exit 1
fi
echo "OK grype_json_to_table (empty fix.versions, Redis-class reports)"

echo "==> uninitialized IMAGE_IDS (set -u safe log)"
export NEXSHAPE_MOCK_STATE="$MOCK_STATE"
write_mock_state "present=$IMG_PHP" "syft_php=good" "grype_php=clean" "trivy_php=clean"
export PATH="$MOCK_ROOT:$PATH"
export NEXSHAPE_SCANNER_BACKEND=host
export NEXSHAPE_SCAN_REPORT_DIR="$TMPDIR_SCAN/uninit-test"
export NEXSHAPE_IMAGE_TAG=uninit
export NEXSHAPE_PHP_IMAGE="nexshape-production-php:uninit-missing"
mkdir -p "$NEXSHAPE_SCAN_REPORT_DIR"
OP_FAIL=()
VULN_FAIL=()
IMAGE_IDS=()
IMAGE_DIGESTS=()
GRYPE_SEVERITY_COUNTS=()
TRIVY_SEVERITY_COUNTS=()
OPERATIONAL_EXIT=0
VULN_EXIT=0
IMAGES=("nexshape-production-php:uninit-missing")
set +e
out_uninit="$(scan_one_image "nexshape-production-php:uninit-missing" 2>&1)"
rc_uninit=$?
set -e
if [ "$rc_uninit" -ne 0 ]; then
    echo "FATAL: scan_one_image should not abort on missing image (got rc=$rc_uninit)" >&2
    exit 1
fi
if echo "$out_uninit" | grep -q 'unbound variable'; then
    echo "FATAL: unbound variable in scan_one_image log path" >&2
    exit 1
fi
if echo "$out_uninit" | grep -q 'id='; then
    echo "FATAL: should not log image id before verify" >&2
    exit 1
fi
echo "OK uninitialized IMAGE_IDS (no set -u failure; id logged only after verify)"

echo "==> grype policy rc simulation (helpers)"
simulate_grype_policy() {
    local json_ok="$1"
    local policy_fail="$2"
    [ "$json_ok" -eq 1 ] || return 1
    [ "$policy_fail" -eq 1 ] && return 2
    return 0
}
set +e
simulate_grype_policy 1 0; rc=$?
set -e
[ "$rc" -eq 0 ] || exit 1
set +e
simulate_grype_policy 1 1; rc=$?
set -e
[ "$rc" -eq 2 ] || exit 1
set +e
simulate_grype_policy 0 0; rc=$?
set -e
[ "$rc" -eq 1 ] || exit 1
echo "OK grype rc model (1=operational, 2=policy)"

GOOD_GRYPE="$TMPDIR_SCAN/grype-good.json"
printf '%s\n' '{"matches":[{"vulnerability":{"severity":"Low","id":"CVE-1"}}]}' >"$GOOD_GRYPE"
BAD_GRYPE="$TMPDIR_SCAN/grype-bad.json"
printf '%s\n' '{nope' >"$BAD_GRYPE"
GOOD_TRIVY="$TMPDIR_SCAN/trivy-good.json"
printf '%s\n' '{"Results":[]}' >"$GOOD_TRIVY"
BAD_TRIVY="$TMPDIR_SCAN/trivy-bad.json"
printf '%s\n' '[]' >"$BAD_TRIVY"

validate_grype_json "$GOOD_GRYPE"
if validate_grype_json "$BAD_GRYPE" 2>/dev/null; then
    echo "FATAL: invalid grype json accepted" >&2
    exit 1
fi
validate_trivy_json "$GOOD_TRIVY"
if validate_trivy_json "$BAD_TRIVY" 2>/dev/null; then
    echo "FATAL: invalid trivy json accepted" >&2
    exit 1
fi
echo "OK JSON validators (grype/trivy)"

echo "==> compare-php-extensions.sh (mock docker php -m)"
COMPARE_MOCK="$TMPDIR_SCAN/compare-mock-bin"
mkdir -p "$COMPARE_MOCK"
cat >"$COMPARE_MOCK/docker" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [ "${1:-}" = "run" ]; then
    img=""
    for a in "$@"; do
        case "$a" in
            nexshape-php:*) img="$a" ;;
        esac
    done
    BASE_MODS='bcmath
curl
dom
exif
fileinfo
gd
intl
mbstring
mysqlnd
openssl
pcntl
PDO
pdo_mysql
redis
SimpleXML
sodium
xml
xmlreader
xmlwriter
zip'
    case "$img" in
        *debian-both-missing*)
            printf '%s\n' "$BASE_MODS"
            printf '%s\n' 'Zend OPcache'
            ;;
        *alpine-opcache*|*debian-ok*)
            printf '%s\n' "$BASE_MODS"
            printf '%s\n' 'pdo_sqlite'
            printf '%s\n' 'Zend OPcache'
            ;;
        *) echo "unknown mock image: $img" >&2; exit 1 ;;
    esac
    exit 0
fi
echo "mock docker: unsupported argv: $*" >&2
exit 1
MOCK
chmod +x "$COMPARE_MOCK/docker"
export PATH="$COMPARE_MOCK:$PATH"

set +e
out_both="$(bash docker/production/compare-php-extensions.sh "nexshape-php:debian-both-missing" "nexshape-php:debian-both-missing" 2>&1)"
rc_both=$?
set -e
if [ "$rc_both" -eq 0 ]; then
    echo "FATAL: compare-php-extensions must fail when both images lack pdo_sqlite" >&2
    exit 1
fi
if ! printf '%s\n' "$out_both" | grep -q 'ausente em Debian e Alpine'; then
    echo "FATAL: expected both-missing message for pdo_sqlite" >&2
    printf '%s\n' "$out_both" >&2
    exit 1
fi
echo "OK compare-php-extensions rejects absent canonical on both images"

set +e
out_ok="$(bash docker/production/compare-php-extensions.sh "nexshape-php:debian-ok" "nexshape-php:alpine-opcache" 2>&1)"
rc_ok=$?
set -e
if [ "$rc_ok" -ne 0 ]; then
    echo "FATAL: compare-php-extensions should pass when Zend OPcache normalizes to opcache" >&2
    printf '%s\n' "$out_ok" >&2
    exit 1
fi
if ! printf '%s\n' "$out_ok" | grep -q '\[OK\].*opcache'; then
    echo "FATAL: expected [OK] opcache after Zend OPcache normalization" >&2
    printf '%s\n' "$out_ok" >&2
    exit 1
fi
echo "OK compare-php-extensions Zend OPcache -> opcache"

echo ""
echo "All phase3 script tests passed"
rm -rf "$TMPDIR_SCAN"