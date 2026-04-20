#!/bin/bash
# Non-interactive-ish setup: user pastes a block of KEY=VALUE credentials
# (EWEKA + NZB Finder + Real-Debrid + Cloudflare Tunnel), script applies
# sensible defaults for everything else, prompts ONLY for Plex claim token,
# then boots + configures.
set -e
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_bootstrap.sh"

if [ -f .env ]; then
    warn "Existing configuration found (.env)"
    choice=$(prompt "Overwrite and start fresh? (y/n)" "n")
    if [[ "$choice" != "y" && "$choice" != "Y" ]]; then
        info "Quick setup cancelled"
        echo -e "${S_BAR_END}"
        exit 0
    fi
fi

arch=$(uname -m)
if [[ "$arch" == "arm64" || "$arch" == "aarch64" ]]; then
    READARR_TAG="0.4.19-nightly"
else
    READARR_TAG="develop"
fi

header "Quick Setup"
info "Paste credentials in KEY=VALUE format, one per line."
info "Required: RD_API_TOKEN, CLOUDFLARE_TUNNEL_TOKEN, BASE_DOMAIN,"
info "          EWEKA_USER, EWEKA_PASS, NZBFINDER_API_KEY"
info "Finish with an empty line."
echo -e "${S_BAR}"

RD_API_TOKEN=""
TUNNEL_TOKEN_IN=""
BASE_DOMAIN_IN=""
EWEKA_USERNAME=""
EWEKA_PASSWORD=""
NZBFINDER_API_KEY=""

while IFS= read -r line; do
    [[ -z "$line" ]] && break
    line="${line#export }"
    line="${line## }"; line="${line%% }"
    [[ "$line" != *=* ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    [[ "$value" == \"*\" ]] && value="${value#\"}" && value="${value%\"}"
    [[ "$value" == \'*\' ]] && value="${value#\'}" && value="${value%\'}"
    case "$key" in
        RD_API_TOKEN) RD_API_TOKEN="$value" ;;
        CLOUDFLARE_TUNNEL_TOKEN) TUNNEL_TOKEN_IN="$value" ;;
        BASE_DOMAIN) BASE_DOMAIN_IN="$value" ;;
        EWEKA_USER|EWEKA_USERNAME) EWEKA_USERNAME="$value" ;;
        EWEKA_PASS|EWEKA_PASSWORD) EWEKA_PASSWORD="$value" ;;
        NZBFINDER_API_KEY) NZBFINDER_API_KEY="$value" ;;
    esac
done

missing=()
[[ -z "$RD_API_TOKEN"       ]] && missing+=("RD_API_TOKEN")
[[ -z "$TUNNEL_TOKEN_IN"    ]] && missing+=("CLOUDFLARE_TUNNEL_TOKEN")
[[ -z "$BASE_DOMAIN_IN"     ]] && missing+=("BASE_DOMAIN")
[[ -z "$EWEKA_USERNAME"     ]] && missing+=("EWEKA_USER")
[[ -z "$EWEKA_PASSWORD"     ]] && missing+=("EWEKA_PASS")
[[ -z "$NZBFINDER_API_KEY"  ]] && missing+=("NZBFINDER_API_KEY")
if [ ${#missing[@]} -gt 0 ]; then
    error "Missing credentials: ${missing[*]}"
    echo -e "${S_BAR_END}"
    exit 1
fi
success "Captured all 6 credentials"

# Defaults
sys_tz="Europe/Amsterdam"
if [ -f /etc/timezone ]; then
    sys_tz=$(cat /etc/timezone)
elif [ -L /etc/localtime ]; then
    sys_tz=$(readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||' || echo "Europe/Amsterdam")
fi

TIMEZONE="$sys_tz"
PUID=$(id -u); PGID=$(id -g)
DNS1="1.1.1.1"; DNS2="1.0.0.1"
QUALITY_PRESET="Remux"; MAX_RESOLUTION="2160"
COMPOSE_PROFILES="jellyfin,plex,lidarr,readarr,whisparr,cloudflared"
EXTRA_ARR_PROFILES=""
# Quick Setup = all backends enabled, Usenet primary.
SOURCES="usenet,debrid"
PRIMARY_SOURCE="usenet"
USENET_PROVIDERS="eweka"
USENET_INDEXERS="nzbfinder"
DEBRID_PROVIDERS="realdebrid"
PLEX_CLAIM=""
TUNNEL_TOKEN="$TUNNEL_TOKEN_IN"
BASE_DOMAIN="$BASE_DOMAIN_IN"
LIBRARY_PATH="./data/library"
ZILEAN_DB_PASS=$(generate_random 24)

info "Timezone:   ${TIMEZONE}"
info "PUID/PGID:  ${PUID}/${PGID}"
info "DNS:        ${DNS1}, ${DNS2}"
info "Quality:    ${QUALITY_PRESET} (${MAX_RESOLUTION})"
info "Profiles:   $(echo "$COMPOSE_PROFILES" | tr ',' ', ')"
info "Library:    ${LIBRARY_PATH}"

# Plex claim token is prompted AFTER boot_services (see claim_plex_if_needed),
# so the 4-minute token window doesn't race the initial image build.
PLEX_CLAIM=""

mkdir -p "$LIBRARY_PATH"/{movies,shows,music,books,adult} ./config ./data/zurg

header "Generating Configuration Files"
generate_env_file       && success "Generated .env file"
generate_zurg_config    && success "Generated zurg config"
generate_rclone_config  && success "Generated rclone config"
generate_decypharr_config && success "Generated decypharr config"
generate_dockerfiles    && success "Generated Dockerfiles (plex, jellyfin, arr)"

migrate_zilean_db
boot_services
claim_plex_if_needed
extract_api_keys
run_configure_scripts
print_summary
