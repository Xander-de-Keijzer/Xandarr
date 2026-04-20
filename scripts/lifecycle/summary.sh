#!/bin/bash
# Pretty-print the "you're done" card with service URLs and next steps.
# If cloudflared is enabled AND BASE_DOMAIN is set, a second column shows
# the public Cloudflare Tunnel endpoints (subdomains under BASE_DOMAIN).

# Canonical subdomain for each service. Keys match the identifier used on
# the left-hand column (lowercase service name).
_cf_sub() {
    case "$1" in
        jellyseerr) echo "requests" ;;
        jellyfin)   echo "jellyfin" ;;
        plex)       echo "plex" ;;
        radarr)     echo "radarr" ;;
        sonarr)     echo "sonarr" ;;
        lidarr)     echo "lidarr" ;;
        readarr)    echo "readarr" ;;
        whisparr)   echo "whisparr" ;;
        prowlarr)   echo "prowlarr" ;;
        neutarr)    echo "neutarr" ;;
        sabnzbd)    echo "sabnzbd" ;;
        *)          echo "$1" ;;
    esac
}

# Print one service row. Pads the LAN URL so the Cloudflare column lines up
# even when service labels differ in length.
_row() {
    local label="$1" local_url="$2" svc_key="$3"
    if $CF_ENABLED; then
        local sub
        sub=$(_cf_sub "$svc_key")
        printf "${S_BAR}  ${DIM}%-12s${NC} %-34s  ${DIM}https://%s.%s${NC}\n" \
            "$label" "$local_url" "$sub" "$BASE_DOMAIN"
    else
        printf "${S_BAR}  ${DIM}%-12s${NC} %s\n" "$label" "$local_url"
    fi
}

print_summary() {
    # shellcheck disable=SC1091
    source .env
    local profiles="${COMPOSE_PROFILES:-}"
    CF_ENABLED=false
    if echo "$profiles" | grep -q "cloudflared" && [[ -n "${BASE_DOMAIN:-}" ]]; then
        CF_ENABLED=true
    fi

    echo -e "${S_BAR}"
    echo -e "${GREEN}◆${NC}  ${BOLD}${GREEN}Setup complete${NC}"
    echo -e "${S_BAR}"
    echo -e "${S_BAR}  ${BOLD}Services${NC}"
    if $CF_ENABLED; then
        printf "${S_BAR}  ${DIM}%-12s${NC} ${DIM}%-34s${NC}  ${DIM}%s${NC}\n" \
            "" "LAN" "Cloudflare Tunnel (*.${BASE_DOMAIN})"
    fi

    _row Jellyseerr "http://localhost:${JELLYSEERR_PORT:-5055}" jellyseerr
    echo "$profiles" | grep -q "jellyfin" && \
        _row Jellyfin "http://localhost:${JELLYFIN_PORT:-8096}" jellyfin
    echo "$profiles" | grep -q "plex" && \
        _row Plex "http://localhost:${PLEX_PORT:-32400}" plex
    _row Radarr "http://localhost:${RADARR_PORT:-7878}" radarr
    _row Sonarr "http://localhost:${SONARR_PORT:-8989}" sonarr
    echo "$profiles" | grep -q "lidarr" && \
        _row Lidarr "http://localhost:${LIDARR_PORT:-8686}" lidarr
    echo "$profiles" | grep -q "readarr" && \
        _row Readarr "http://localhost:${READARR_PORT:-8787}" readarr
    echo "$profiles" | grep -q "whisparr" && \
        _row Whisparr "http://localhost:${WHISPARR_PORT:-6969}" whisparr
    _row NeutArr  "http://localhost:${NEUTARR_PORT:-9705}"  neutarr
    _row Prowlarr "http://localhost:${PROWLARR_PORT:-9696}" prowlarr
    _row SABnzbd  "http://localhost:${SABNZBD_PORT:-8080}"  sabnzbd

    echo -e "${S_BAR}"
    echo -e "${S_BAR}  ${BOLD}Config${NC}"
    echo -e "${S_BAR}  Sources     ${CYAN}$(echo "${SOURCES:-unknown}" | tr ',' '+' | sed 's/+/ + /g')${NC} ${DIM}(primary: ${PRIMARY_SOURCE:-unknown})${NC}"
    echo -e "${S_BAR}  Quality     ${CYAN}${QUALITY_PRESET:-unknown}${NC}"
    echo -e "${S_BAR}  Library     ${CYAN}${MEDIA_PATH:-./data/library}${NC}"
    echo -e "${S_BAR}  Timezone    ${CYAN}${TZ:-unknown}${NC}"
    if $CF_ENABLED; then
        echo -e "${S_BAR}  Tunnel      ${CYAN}*.${BASE_DOMAIN}${NC}"
    fi
    echo -e "${S_BAR}"
    echo -e "${S_BAR}  ${BOLD}Default Credentials${NC}"
    echo -e "${S_BAR}  ${DIM}Jellyfin${NC}      admin / admin"
    echo -e "${S_BAR}  ${DIM}Jellyseerr${NC}    ${DIM}(uses Jellyfin login)${NC}"
    echo -e "${S_BAR}  ${DIM}NeutArr${NC}       admin / Admin123!"
    echo -e "${S_BAR}"
    echo -e "${S_BAR}  ${BOLD}Next steps${NC}"
    echo -e "${S_BAR}  ${DIM}1.${NC} Open Jellyseerr and start requesting content!"
    echo -e "${S_BAR}  ${DIM}2.${NC} Change default passwords"
    if $CF_ENABLED; then
        echo -e "${S_BAR}  ${DIM}3.${NC} In Cloudflare Zero Trust, add tunnel routes for the subdomains above"
    fi
    echo -e "${S_BAR}"
    echo -e "${S_BAR}  ${DIM}Config saved to${NC} .env"
    echo -e "${S_BAR}  ${DIM}View logs with${NC}  docker compose logs"
    echo -e "${S_BAR}"
    echo -e "${S_BAR_END}  ${DIM}Happy streaming.${NC}"
    echo ""
}
