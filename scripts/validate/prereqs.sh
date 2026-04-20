#!/bin/bash
# Require docker, docker compose v2, curl, jq on PATH.
# Runs interactively; exits 1 if anything is missing.

check_prerequisites() {
    header "Checking prerequisites"
    local missing=0

    command_exists docker && success "Docker"      || { error "Docker not found"; missing=1; }
    docker compose version >/dev/null 2>&1 \
        && success "Docker Compose v2" || { error "Docker Compose v2 not found"; missing=1; }
    command_exists curl && success "curl"          || { error "curl not found"; missing=1; }
    command_exists jq   && success "jq"            || { error "jq not found"; missing=1; }
    command_exists openssl && success "openssl"    || warn "openssl not found — credential tests will be skipped"

    if [ $missing -eq 1 ]; then
        echo -e "${S_BAR}"
        error "Missing prerequisites. Install the tools above and try again."
        echo -e "${S_BAR_END}"
        exit 1
    fi
}
