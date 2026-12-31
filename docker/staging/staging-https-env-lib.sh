#!/usr/bin/env bash
# Validação partilhada de .env para homolog HTTPS (sourced por guards e ingress).

validate_staging_https_env_file() {
    if [ "${NEXSHAPE_STAGING_INGRESS:-}" != "1" ]; then
        return 0
    fi
    local script_dir py
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "FATAL: python3 necessário para validação HTTPS do .env" >&2
        return 1
    fi
    py="${script_dir}/validate-staging-https-env.py"
    [ -f "$py" ] || { echo "FATAL: ausente $py" >&2; return 1; }
    python3 "$py" "$ENV_FILE"
}