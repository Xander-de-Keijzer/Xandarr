#!/bin/bash
# .env loading + utility helpers used across scripts.

# Load KEY=VALUE pairs from the repo's .env into the current shell.
# Must be sourced from a script that has SCRIPT_DIR set OR lives in scripts/.
load_env() {
    local script_dir env_file
    script_dir="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)}"
    env_file="${script_dir}/../.env"
    # Search up to two levels up so scripts in scripts/{configure,modes,...}
    # still find the root .env.
    [[ ! -f "$env_file" ]] && env_file="${script_dir}/../../.env"

    if [[ ! -f "$env_file" ]]; then
        log_error ".env not found (looked in $script_dir/../.env and ../../.env)"
        return 1
    fi

    # shellcheck disable=SC1090
    source "$env_file"
    log_info "Environment variables loaded from $env_file"
}

# Portable in-place sed: macOS BSD requires -i '', GNU requires -i.
sedi() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        sed -i '' "$@"
    else
        sed -i "$@"
    fi
}

# Generate a random N-character alnum string for secrets/passwords.
generate_random() {
    local length=$1
    openssl rand -base64 "$length" | tr -d '=+/' | cut -c1-"$length"
}
