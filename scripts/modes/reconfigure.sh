#!/bin/bash
# Add or remove optional services (plex/jellyfin/lidarr/readarr/whisparr/
# cloudflared) from an existing install. Multi-select prompt seeded with
# the currently-enabled profiles, patches .env, then re-boots + re-configures.
set -e
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_bootstrap.sh"

if [ ! -f .env ]; then
    error "No existing configuration found — run Setup first"
    echo -e "${S_BAR_END}"
    exit 1
fi
# shellcheck disable=SC1091
source .env

header "Reconfigure Optional Services"
info "Current profiles: ${CYAN}$(echo "${COMPOSE_PROFILES:-}" | tr ',' ', ')${NC}"

# Seed multiselect with 1/0 for each profile based on current state.
jf=0; px=0; li=0; re=0; wh=0; cf=0
echo "${COMPOSE_PROFILES:-}" | grep -q "jellyfin"    && jf=1
echo "${COMPOSE_PROFILES:-}" | grep -q "plex"        && px=1
echo "${COMPOSE_PROFILES:-}" | grep -q "lidarr"      && li=1
echo "${COMPOSE_PROFILES:-}" | grep -q "readarr"     && re=1
echo "${COMPOSE_PROFILES:-}" | grep -q "whisparr"    && wh=1
echo "${COMPOSE_PROFILES:-}" | grep -q "cloudflared" && cf=1

old_profiles="${COMPOSE_PROFILES:-}"

multiselect "Enable services" \
    "jellyfin:Jellyfin:free, open-source media player:$jf" \
    "plex:Plex:proprietary, needs claim token:$px" \
    "lidarr:Lidarr:music management:$li" \
    "readarr:Readarr:books & audiobooks:$re" \
    "whisparr:Whisparr:adult content:$wh" \
    "cloudflared:Cloudflared:remote access via Cloudflare Tunnel:$cf"
COMPOSE_PROFILES="$MULTISELECT_RESULT"

if ! echo "$COMPOSE_PROFILES" | grep -qE '(jellyfin|plex)'; then
    warn "No media player selected — enabling Jellyfin as default"
    [[ -z "$COMPOSE_PROFILES" ]] && COMPOSE_PROFILES="jellyfin" \
        || COMPOSE_PROFILES="jellyfin,${COMPOSE_PROFILES}"
fi
success "Enabled: $(echo "$COMPOSE_PROFILES" | tr ',' ', ')"

# New profiles need first-boot config.
if echo "$COMPOSE_PROFILES" | grep -q "plex" && ! echo "$old_profiles" | grep -q "plex"; then
    bar
    info "Plex requires a claim token for first-time setup. It expires in 4 minutes."
    info "Get yours at: ${CYAN}https://plex.tv/claim${NC}"
    plex_claim=$(prompt "Plex claim token")
    sedi "s|^PLEX_CLAIM=.*|PLEX_CLAIM=$plex_claim|" .env
fi
if echo "$COMPOSE_PROFILES" | grep -q "cloudflared" && ! echo "$old_profiles" | grep -q "cloudflared"; then
    bar
    info "Cloudflare Tunnel requires a tunnel token and base domain."
    tunnel_token=$(prompt "Tunnel token")
    base_domain=$(prompt "Base domain" "example.com")
    sedi "s|^CLOUDFLARE_TUNNEL_TOKEN=.*|CLOUDFLARE_TUNNEL_TOKEN=$tunnel_token|" .env
    sedi "s|^BASE_DOMAIN=.*|BASE_DOMAIN=$base_domain|" .env
fi

sedi "s/^COMPOSE_PROFILES=.*/COMPOSE_PROFILES=$COMPOSE_PROFILES/" .env
success "Updated .env"

boot_services
extract_api_keys
run_configure_scripts
print_summary
