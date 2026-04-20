#!/bin/bash
# Full interactive setup: prompts for every setting, validates each
# credential inline, generates config files, boots the stack, and runs
# the per-service configure scripts.
set -e
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_bootstrap.sh"

if [ -f .env ]; then
    warn "Existing configuration found (.env)"
    choice=$(prompt "Overwrite and start fresh? (y/n)" "n")
    if [[ "$choice" != "y" && "$choice" != "Y" ]]; then
        info "Setup cancelled"
        echo -e "${S_BAR_END}"
        exit 0
    fi
fi

# Arch-specific image tag for readarr (develop is amd64-only).
arch=$(uname -m)
if [[ "$arch" == "arm64" || "$arch" == "aarch64" ]]; then
    READARR_TAG="0.4.19-nightly"
else
    READARR_TAG="develop"
fi

# ── 1. Basic config ─────────────────────────────────────────────────────────
header "Basic Configuration"

sys_tz="Europe/Amsterdam"
if [ -f /etc/timezone ]; then
    sys_tz=$(cat /etc/timezone)
elif [ -f /etc/localtime ]; then
    sys_tz=$(readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||' || echo "Europe/Amsterdam")
fi
TIMEZONE=$(prompt "Timezone" "$sys_tz")

bar
info "PUID/PGID control which user owns the files created by containers."
info "The defaults below match your current user — usually fine as-is."
PUID=$(prompt "PUID (user ID)" "$(id -u)")
PGID=$(prompt "PGID (group ID)" "$(id -g)")

bar
info "DNS servers are used by Prowlarr and FlareSolverr to resolve indexer"
info "domains. Cloudflare (1.1.1.1) and Google (8.8.8.8) are popular choices."
DNS1=$(prompt "Primary DNS" "1.1.1.1")
DNS2=$(prompt "Secondary DNS" "1.0.0.1")

# ── 2. Quality ──────────────────────────────────────────────────────────────
header "Media Quality Preference"
echo -e "${S_BAR}"
echo -e "${S_STEP}  ${BOLD}Maximum quality${NC}"
echo -e "${S_BAR}  ${DIM}1.${NC} SD     ${DIM}480p${NC}"
echo -e "${S_BAR}  ${DIM}2.${NC} HD     ${DIM}720p${NC}"
echo -e "${S_BAR}  ${DIM}3.${NC} FHD    ${DIM}1080p${NC}"
echo -e "${S_BAR}  ${DIM}4.${NC} QHD    ${DIM}1440p${NC}"
echo -e "${S_BAR}  ${DIM}5.${NC} UHD    ${DIM}2160p${NC}"
echo -e "${S_BAR}  ${DIM}6.${NC} Remux  ${DIM}disc quality${NC}"
quality_choice=$(prompt "Select" "5")
case "$quality_choice" in
    1) QUALITY_PRESET="SD";    MAX_RESOLUTION="480"  ;;
    2) QUALITY_PRESET="HD";    MAX_RESOLUTION="720"  ;;
    3) QUALITY_PRESET="FHD";   MAX_RESOLUTION="1080" ;;
    4) QUALITY_PRESET="QHD";   MAX_RESOLUTION="1440" ;;
    5) QUALITY_PRESET="UHD";   MAX_RESOLUTION="2160" ;;
    6) QUALITY_PRESET="Remux"; MAX_RESOLUTION="2160" ;;
    *) QUALITY_PRESET="UHD";   MAX_RESOLUTION="2160" ;;
esac
success "Quality preset: $QUALITY_PRESET ($MAX_RESOLUTION)"

# ── 3. Sources ──────────────────────────────────────────────────────────────
header "Sources"
info "Choose where Xandarr pulls media from."
echo -e "${S_BAR}"
echo -e "${S_STEP}  ${BOLD}Sources${NC}"
echo -e "${S_BAR}  ${DIM}1.${NC} Usenet primary, Debrid backup  ${DIM}(recommended — fast when cached, deep catalog)${NC}"
echo -e "${S_BAR}  ${DIM}2.${NC} Debrid primary, Usenet backup  ${DIM}(instant playback via rclone)${NC}"
echo -e "${S_BAR}  ${DIM}3.${NC} Usenet only                    ${DIM}(no debrid subscription)${NC}"
echo -e "${S_BAR}  ${DIM}4.${NC} Debrid only                    ${DIM}(no usenet subscription)${NC}"
sources_choice=$(prompt "Select" "1")
case "$sources_choice" in
    1) SOURCES="usenet,debrid"; USENET_ENABLED=1; DEBRID_ENABLED=1; PRIMARY_SOURCE="usenet" ;;
    2) SOURCES="debrid,usenet"; USENET_ENABLED=1; DEBRID_ENABLED=1; PRIMARY_SOURCE="debrid" ;;
    3) SOURCES="usenet";        USENET_ENABLED=1; DEBRID_ENABLED=0; PRIMARY_SOURCE="usenet" ;;
    4) SOURCES="debrid";        USENET_ENABLED=0; DEBRID_ENABLED=1; PRIMARY_SOURCE="debrid" ;;
    *) SOURCES="usenet,debrid"; USENET_ENABLED=1; DEBRID_ENABLED=1; PRIMARY_SOURCE="usenet" ;;
esac
success "Sources: $(echo "$SOURCES" | tr ',' '+' | sed 's/+/ + /g')${DIM} (primary: ${PRIMARY_SOURCE})${NC}"

# Helper: re-prompt until the selection contains at least one entry.
_require_at_least_one() {
    # $1 = label, then pass the multiselect args (title + items)
    local label="$1"; shift
    while :; do
        multiselect "$@"
        if [[ -n "$MULTISELECT_RESULT" ]]; then
            return 0
        fi
        warn "At least 1 ${label} must be selected."
    done
}

USENET_PROVIDERS=""
USENET_INDEXERS=""
DEBRID_PROVIDERS=""

if [[ "$USENET_ENABLED" == "1" ]]; then
    header "Usenet Provider"
    info "Pick one or more NNTP providers. Credentials are prompted only"
    info "for the providers you select."
    _require_at_least_one "usenet provider" "Usenet Provider" \
        "eweka:Eweka:news.eweka.nl (NL, 4000+ day retention):1"
    USENET_PROVIDERS="$MULTISELECT_RESULT"
    success "Usenet providers: $(echo "$USENET_PROVIDERS" | tr ',' ', ')"

    header "Usenet Indexer"
    info "Pick one or more Newznab indexers for Prowlarr to search."
    _require_at_least_one "usenet indexer" "Usenet Indexer" \
        "nzbfinder:NZB Finder:nzbfinder.ws (general-purpose):1"
    USENET_INDEXERS="$MULTISELECT_RESULT"
    success "Usenet indexers: $(echo "$USENET_INDEXERS" | tr ',' ', ')"
fi

if [[ "$DEBRID_ENABLED" == "1" ]]; then
    header "Debrid Provider"
    info "Pick one or more debrid services (instant cached playback)."
    _require_at_least_one "debrid provider" "Debrid Provider" \
        "realdebrid:Real-Debrid:real-debrid.com (largest cache):1"
    DEBRID_PROVIDERS="$MULTISELECT_RESULT"
    success "Debrid providers: $(echo "$DEBRID_PROVIDERS" | tr ',' ', ')"
fi

# ── 4. Credentials (only for the providers selected above) ──────────────────
EWEKA_USERNAME=""; EWEKA_PASSWORD=""
NZBFINDER_API_KEY=""
RD_API_TOKEN=""

if echo "$USENET_PROVIDERS" | grep -q "eweka"; then
    header "Eweka Credentials"
    info "Sign up at ${CYAN}https://eweka.nl${NC}"
    while true; do
        EWEKA_USERNAME=$(prompt "Eweka username")
        EWEKA_PASSWORD=$(prompt_password "Eweka password")
        validate_eweka "$EWEKA_USERNAME" "$EWEKA_PASSWORD" && break
        warn "Connection required — please re-enter your credentials."
    done
fi

if echo "$USENET_INDEXERS" | grep -q "nzbfinder"; then
    header "NZB Finder API Key"
    info "Get it at: ${CYAN}https://www.nzbfinder.ws/settings${NC}"
    while true; do
        NZBFINDER_API_KEY=$(prompt "NZB Finder API key")
        validate_nzbfinder "$NZBFINDER_API_KEY" && break
        warn "Valid API key required — please re-enter."
    done
fi

if echo "$DEBRID_PROVIDERS" | grep -q "realdebrid"; then
    header "Real-Debrid API Token"
    info "Get it at: ${CYAN}https://real-debrid.com/apitoken${NC}"
    while true; do
        RD_API_TOKEN=$(prompt "Real-Debrid API token")
        validate_realdebrid "$RD_API_TOKEN" && break
        warn "Valid API token required — please re-enter."
    done
fi

# ── 5. Optional services ────────────────────────────────────────────────────
header "Optional Services"
info "Sonarr (TV) and Radarr (movies) are always included."
info "Select additional services to enable below."
multiselect "Enable services" \
    "jellyfin:Jellyfin:free, open-source media player:1" \
    "plex:Plex:proprietary, needs claim token:0" \
    "lidarr:Lidarr:music management:0" \
    "readarr:Readarr:books & audiobooks:0" \
    "whisparr:Whisparr:adult content:0" \
    "cloudflared:Cloudflared:remote access via Cloudflare Tunnel:0"
COMPOSE_PROFILES="$MULTISELECT_RESULT"

if ! echo "$COMPOSE_PROFILES" | grep -qE '(jellyfin|plex)'; then
    warn "No media player selected — enabling Jellyfin as default"
    [[ -z "$COMPOSE_PROFILES" ]] && COMPOSE_PROFILES="jellyfin" \
        || COMPOSE_PROFILES="jellyfin,${COMPOSE_PROFILES}"
fi
success "Enabled: $(echo "$COMPOSE_PROFILES" | tr ',' ', ')"
EXTRA_ARR_PROFILES=""

# Plex claim token is handled AFTER boot_services (see claim_plex_if_needed)
# so the 4-minute token window doesn't race the docker image build.
PLEX_CLAIM=""

if echo "$COMPOSE_PROFILES" | grep -q "cloudflared"; then
    bar
    info "Cloudflare Tunnel requires a tunnel token and base domain."
    TUNNEL_TOKEN=$(prompt "Tunnel token")
    BASE_DOMAIN=$(prompt "Base domain" "example.com")
else
    TUNNEL_TOKEN=""; BASE_DOMAIN=""
fi

# ── 6. Library path ─────────────────────────────────────────────────────────
header "Media Library"
info "Where should media files be organized? This is the folder Sonarr/Radarr"
info "will use to sort shows, movies, music, and books into sub-folders."
LIBRARY_PATH=$(prompt "Library path" "./data/library")

mkdir -p "$LIBRARY_PATH"/{movies,shows,music,books,adult} ./config ./data/zurg
success "Created library directories"

# ── 7. Generate configs + boot + configure ─────────────────────────────────
header "Generating Configuration Files"
ZILEAN_DB_PASS=$(generate_random 24)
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
