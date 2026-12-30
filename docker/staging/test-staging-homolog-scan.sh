#!/usr/bin/env bash
# Regressão: scan-staging-homolog-images.sh — sem FastCGI isolado sem FPM; mock docker audita entrypoints.
#   bash docker/staging/test-staging-homolog-scan.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCAN="${ROOT}/docker/staging/scan-staging-homolog-images.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> bash -n"
bash -n "$SCAN"
echo OK syntax

echo "==> regressão: não invocar nexshape-fcgi-ping.sh como entrypoint isolado"
if grep -E 'docker run.*nexshape-fcgi-ping\.sh' "$SCAN" >/dev/null 2>&1; then
    echo "FATAL: scan-staging-homolog-images.sh ainda executa FastCGI ping sem PHP-FPM" >&2
    grep -n 'nexshape-fcgi-ping' "$SCAN" >&2 || true
    exit 1
fi
if ! grep -q 'nexshape-validate-php-fpm-runtime.sh' "$SCAN"; then
    echo "FATAL: validador integrado php-fpm-runtime ausente no scan homolog" >&2
    exit 1
fi
echo OK sem fcgi-ping entrypoint isolado

install_mock_docker() {
    local audit_file="$1"
    local runtime_rc="${2:-0}"
    cat >"$TMP/docker" <<MOCK
#!/usr/bin/env bash
set -eu
AUDIT="${audit_file}"
RUNTIME_RC=${runtime_rc}

log_audit() {
    printf '%s\n' "\$*" >>"\$AUDIT"
}

cmd="\${1:-}"
shift || true
case "\$cmd" in
    image)
        sub="\${1:-}"
        shift || true
        if [ "\$sub" = inspect ]; then
            fmt=""
            img=""
            while [ \$# -gt 0 ]; do
                case "\$1" in
                    --format)
                        shift
                        fmt="\${1:-}"
                        shift
                        ;;
                    *)
                        img="\$1"
                        shift
                        ;;
                esac
            done
            case "\$fmt" in
                *Architecture*) echo linux/amd64 ;;
                *Os*) echo linux ;;
                *RepoDigests*) echo "repo@sha256:mockdigest" ;;
                *Id*) echo "sha256:mockimageid" ;;
                *) echo "sha256:mockimageid" ;;
            esac
            exit 0
        fi
        ;;
    inspect)
        target="\${1:-}"
        fmt=""
        shift || true
        while [ \$# -gt 0 ]; do
            case "\$1" in
                --format)
                    shift
                    fmt="\${1:-}"
                    shift
                    ;;
                *) shift ;;
            esac
        done
        case "\$fmt" in
            *ExitCode*) echo 0 ;;
            *Status*) echo running ;;
            *) echo 0 ;;
        esac
        exit 0
        ;;
    logs)
        exit 0
        ;;
    exec)
        cid="\$1"
        shift
        log_audit "docker exec \$cid \$*"
        exit 0
        ;;
    rm)
        exit 0
        ;;
    run)
        detach=0
        entry=""
        image=""
        network_none=0
        argv=()
        while [ \$# -gt 0 ]; do
            case "\$1" in
                --rm) shift ;;
                -d|--detach) detach=1; shift ;;
                --platform|--init|--memory|--cpus|--pids-limit)
                    shift 2
                    ;;
                --network)
                    if [ "\$2" = none ]; then network_none=1; fi
                    shift 2
                    ;;
                --entrypoint)
                    entry="\$2"
                    shift 2
                    ;;
                -e|-e*)
                    shift
                    if [ "\$1" != "-e" ] && [ "\${1#*=}" = "\$1" ]; then shift; fi
                    ;;
                *)
                    if [ -z "\$image" ] && [ "\$1" != php-fpm ]; then
                        image="\$1"
                    else
                        argv+=("\$1")
                    fi
                    shift
                    ;;
            esac
        done
        log_audit "docker run entrypoint=\${entry:-<default>} image=\$image detach=\$detach network_none=\$network_none"
        if [ "\$entry" = /usr/local/bin/nexshape-fcgi-ping.sh ]; then
            echo "FATAL mock: FastCGI ping não deve ser entrypoint sem FPM" >&2
            exit 1
        fi
        if [ "\$entry" = /usr/local/bin/nexshape-validate-php-fpm-runtime.sh ]; then
            if [ "\$network_none" -ne 1 ]; then
                echo "FATAL mock: runtime validate exige --network none" >&2
                exit 96
            fi
            exit "\$RUNTIME_RC"
        fi
        if [ "\$detach" -eq 1 ]; then
            echo mock-cid-1
            exit 0
        fi
        exit 0
        ;;
esac
echo "mock docker: comando não suportado: \$cmd \$*" >&2
exit 99
MOCK
    chmod +x "$TMP/docker"
}

echo "==> mock docker: wrapper atinge scan sem fcgi-ping isolado"
AUDIT="$TMP/audit.log"
: >"$AUDIT"

# Reutiliza mocks de scanner da fase 3 (somente host backend).
MOCK_SCAN="$TMP/mock-scan-bin"
mkdir -p "$MOCK_SCAN"

# Copiar helpers mínimos syft/grype/trivy do test-phase3 (inline reduzido)
cat >"$MOCK_SCAN/syft" <<'MOCKSYFT'
#!/usr/bin/env bash
printf '%s\n' '{"bomFormat":"CycloneDX","specVersion":"1.5","components":[{"name":"pkg"}]}'
MOCKSYFT
cat >"$MOCK_SCAN/grype" <<'MOCKGRYPE'
#!/usr/bin/env bash
cat <<'JSON'
{"matches":[],"source":{"type":"sbom"}}
JSON
MOCKGRYPE
trivy_mock_body='{"Results":[]}'

write_trivy_mock() {
    local mode="$1"
    cat >"$MOCK_SCAN/trivy" <<MOCKTRIVY
#!/usr/bin/env bash
set -euo pipefail
MODE="${mode}"
body='${trivy_mock_body}'
img=""
format=""
output=""
exit_code=""
while [ "\$#" -gt 0 ]; do
    case "\$1" in
        image) shift ;;
        --format) shift; format="\${1:-}"; shift ;;
        --output) shift; output="\${1:-}"; shift ;;
        --severity) shift; shift ;;
        --exit-code) shift; exit_code="\${1:-}"; shift ;;
        --download-db-only|--skip-db-update) shift ;;
        -*) shift ;;
        *) img="\$1"; shift ;;
    esac
done
if [ "\$MODE" = high ]; then
    body='{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-H","Severity":"HIGH"}]}]}'
fi
if [ -n "\$exit_code" ]; then
    case "\$MODE" in
        high|critical) exit "\$exit_code" ;;
        op_fail) exit 3 ;;
        *) exit 0 ;;
    esac
fi
if [ "\$MODE" = op_fail ]; then
    exit 1
fi
if [ "\$format" = table ]; then
    [ -n "\$output" ] && printf 'TABLE\n' >"\$output" || printf 'TABLE\n'
    exit 0
fi
if [ -n "\$output" ]; then
    printf '%s\n' "\$body" >"\$output"
else
    printf '%s\n' "\$body"
fi
exit 0
MOCKTRIVY
    chmod +x "$MOCK_SCAN/trivy"
}

write_trivy_mock clean


LAST_WRAPPER_OUT=""

run_wrapper_expect() {
    local expect_rc="$1"
    local grype_mode="${2:-clean}"
    local trivy_mode="${3:-clean}"
    local report="$TMP/reports-$(date +%s%N)"

    export PATH="$TMP:$MOCK_SCAN:$PATH"
    export NEXSHAPE_STAGING_EVIDENCE="$report"
    export NEXSHAPE_TRIVY_SKIP_DB_UPDATE=1
    export NEXSHAPE_SCANNER_BACKEND=host

    if [ "$grype_mode" = high ]; then
        cat >"$MOCK_SCAN/grype" <<'MOCKGRYPEH'
#!/usr/bin/env bash
cat <<'JSON'
{"matches":[{"vulnerability":{"id":"CVE-MOCK-HIGH","severity":"High"},"artifact":{"name":"libc","version":"1"}}],"source":{"type":"sbom"}}
JSON
MOCKGRYPEH
        chmod +x "$MOCK_SCAN/grype"
    elif [ "$grype_mode" = op_fail ]; then
        cat >"$MOCK_SCAN/grype" <<'MOCKGRYPEF'
#!/usr/bin/env bash
exit 1
MOCKGRYPEF
        chmod +x "$MOCK_SCAN/grype"
    fi

    write_trivy_mock "$trivy_mode"
    chmod a+x "$MOCK_SCAN"/* 2>/dev/null || true

    set +e
    LAST_WRAPPER_OUT="$(bash "$SCAN" nexshape-production-php:alpine-mock nexshape-production-web:mock 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -ne "$expect_rc" ]; then
        echo "FATAL: esperava exit=$expect_rc obtido=$rc (grype=$grype_mode trivy=$trivy_mode)" >&2
        printf '%s\n' "$LAST_WRAPPER_OUT" >&2
        exit 1
    fi
    echo "OK wrapper exit=$rc (grype=$grype_mode trivy=$trivy_mode)"
}

install_mock_docker "$AUDIT" 0
run_wrapper_expect 0 clean clean
if ! grep -q 'nexshape-validate-php-fpm-runtime.sh' "$AUDIT"; then
    echo "FATAL: mock não registrou validador php-fpm-runtime" >&2
    cat "$AUDIT" >&2
    exit 1
fi
if grep -q 'docker run entrypoint=/usr/local/bin/nexshape-fcgi-ping.sh' "$AUDIT"; then
    echo "FATAL: mock registrou fcgi-ping como entrypoint isolado (sem FPM)" >&2
    cat "$AUDIT" >&2
    exit 1
fi
if ! printf '%s\n' "$LAST_WRAPPER_OUT" | grep -q '\[INÍCIO\] Grype/Trivy/SBOM'; then
    echo "FATAL: log de início do scan ausente" >&2
    exit 1
fi
echo OK runtime mock → etapa scan

run_wrapper_expect 2 high clean
run_wrapper_expect 1 clean op_fail

echo "OK: test-staging-homolog-scan"