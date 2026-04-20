#!/bin/bash
# Prompt for a Plex claim token AFTER boot_services — by that point the
# plex container is already running (unclaimed) and the token (valid for
# only 4 min) is redeemed within seconds instead of racing against the
# image build.
#
# Flow:
#   1. Skip entirely if plex isn't in COMPOSE_PROFILES.
#   2. Skip silently if Plex is already claimed (Preferences.xml has a
#      PlexOnlineToken) — useful for re-runs.
#   3. Prompt for `claim-...` token, patch PLEX_CLAIM in .env.
#   4. `docker compose up -d --force-recreate plex` so the container picks
#      up the new env var and exchanges the token on first boot.
#   5. Poll /identity until claimed="1" (or timeout).

claim_plex_if_needed() {
    # shellcheck disable=SC1091
    source .env

    if ! echo "${COMPOSE_PROFILES:-}" | grep -q "plex"; then
        return 0
    fi

    # If the container has already claimed on a previous run, don't re-prompt.
    if docker exec xandarr-plex grep -q 'PlexOnlineToken="[^"]' \
        "/config/Library/Application Support/Plex Media Server/Preferences.xml" 2>/dev/null; then
        info "Plex is already claimed — skipping token prompt"
        return 0
    fi

    header "Claim Plex"
    info "Plex is up but unclaimed. Grab a fresh claim token NOW at:"
    info "${CYAN}https://plex.tv/claim${NC} (valid for 4 minutes)"
    local token
    token=$(prompt "Plex claim token (leave blank to skip)" "")

    if [[ -z "$token" ]]; then
        warn "No claim token provided — Plex will stay unclaimed"
        info "You can claim later via: Recovery mode, or re-run setup."
        return 0
    fi

    sedi "s|^PLEX_CLAIM=.*|PLEX_CLAIM=${token}|" .env
    success "PLEX_CLAIM saved to .env"

    info "Recreating plex container to redeem the token..."
    docker compose --profile plex up -d --force-recreate --no-deps plex > /dev/null 2>&1 &
    spinner $! "Recreating plex"
    wait

    # Poll /identity until claimed=1 or 60s
    local i
    for i in $(seq 1 30); do
        if curl -s "http://localhost:${PLEX_PORT:-32400}/identity" 2>/dev/null \
            | grep -q 'claimed="1"'; then
            success "Plex claimed successfully"
            return 0
        fi
        sleep 2
    done
    warn "Plex did not report claimed=1 within 60s — check its logs"
    return 1
}
