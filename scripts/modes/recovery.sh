#!/bin/bash
# Detect + fix common issues: missing config files, missing directories,
# stopped or unhealthy containers, missing API keys in .env. Re-runs
# configure scripts if anything was fixed.
set -e
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_bootstrap.sh"

header "Recovery"
fixes=0

# 1. .env
if [ ! -f .env ]; then
    error "No .env file found — run Setup first to create the initial configuration"
    echo -e "${S_BAR_END}"
    exit 1
fi
# shellcheck disable=SC1091
source .env
success ".env loaded"

# 2. Config files
missing_configs=()
[ ! -f config/zurg/config.yml ]         && missing_configs+=("zurg")
[ ! -f config/rclone/rclone.conf ]      && missing_configs+=("rclone")
[ ! -f config/decypharr/config.json ]   && missing_configs+=("decypharr")
[ ! -f dockerfiles/plex.Dockerfile ]    && missing_configs+=("dockerfiles")
[ ! -f dockerfiles/jellyfin.Dockerfile ] && missing_configs+=("dockerfiles")
[ ! -f dockerfiles/arr.Dockerfile ]     && missing_configs+=("dockerfiles")
if [ ${#missing_configs[@]} -gt 0 ]; then
    # Dedupe if multiple dockerfile probes fired.
    missing_configs=($(printf '%s\n' "${missing_configs[@]}" | sort -u))
    warn "Missing config files: ${missing_configs[*]}"
    info "Regenerating..."
    for cfg in "${missing_configs[@]}"; do
        case "$cfg" in
            zurg)        generate_zurg_config        && success "Regenerated zurg config" ;;
            rclone)      generate_rclone_config      && success "Regenerated rclone config" ;;
            decypharr)   generate_decypharr_config   && success "Regenerated decypharr config" ;;
            dockerfiles) generate_dockerfiles        && success "Regenerated Dockerfiles" ;;
        esac
        fixes=$((fixes + 1))
    done
else
    success "All config files present"
fi

# 3. Directories
lib="${MEDIA_PATH:-./data/library}"
missing_dirs=false
for d in "$lib" data/downloads data/zurg config; do
    [ ! -d "$d" ] && { missing_dirs=true; break; }
done
if $missing_dirs; then
    warn "Missing directories detected"
    mkdir -p "$lib"/{movies,shows,music,books,adult} config data/downloads data/zurg
    success "Recreated directories"
    fixes=$((fixes + 1))
else
    success "All directories present"
fi

# 4. Containers
running=$(docker compose ps 2>/dev/null | grep -c "running" || echo "0")
if [[ "$running" -lt 1 ]]; then
    warn "No containers running — starting services"
    boot_services
    fixes=$((fixes + 1))
else
    stopped=$(docker compose ps 2>/dev/null | grep -c "exited" || echo "0")
    if [[ "$stopped" -gt 0 ]]; then
        warn "$stopped container(s) stopped — restarting"
        docker compose up -d --build > /dev/null 2>&1 || true
        fixes=$((fixes + 1))
    fi
    success "$running container(s) running"
fi

# 5. Health
bar
info "Checking service health..."
unhealthy=()
for svc in sonarr radarr prowlarr sabnzbd zurg; do
    docker compose ps 2>/dev/null | grep -q "$svc.*unhealthy" && unhealthy+=("$svc")
done
if [ ${#unhealthy[@]} -gt 0 ]; then
    warn "Unhealthy services: ${unhealthy[*]}"
    info "Restarting unhealthy services..."
    for svc in "${unhealthy[@]}"; do
        docker compose restart "$svc" > /dev/null 2>&1 || true
    done
    (
        wait_count=0
        while [[ $wait_count -lt 30 ]]; do
            all_ok=true
            for svc in "${unhealthy[@]}"; do
                docker compose ps 2>/dev/null | grep -q "$svc.*unhealthy" && { all_ok=false; break; }
            done
            $all_ok && break
            sleep 2
            wait_count=$((wait_count + 1))
        done
    ) &
    spinner $! "Waiting for services to recover"
    fixes=$((fixes + 1))
else
    success "All core services healthy"
fi

# 6. API keys
missing_keys=()
[ -z "${SONARR_API_KEY:-}"   ] && missing_keys+=("Sonarr")
[ -z "${RADARR_API_KEY:-}"   ] && missing_keys+=("Radarr")
[ -z "${PROWLARR_API_KEY:-}" ] && missing_keys+=("Prowlarr")
[ -z "${SABNZBD_API_KEY:-}"  ] && missing_keys+=("SABnzbd")
if [ ${#missing_keys[@]} -gt 0 ]; then
    warn "Missing API keys: ${missing_keys[*]}"
    extract_api_keys
    fixes=$((fixes + 1))
else
    success "All API keys present"
fi

# Offer to (re-)claim Plex if it's enabled but unclaimed.
claim_plex_if_needed

if [[ $fixes -gt 0 ]]; then
    bar
    info "Re-running configuration scripts..."
    run_configure_scripts
fi

bar
if [[ $fixes -gt 0 ]]; then
    echo -e "${GREEN}◆${NC}  ${BOLD}${GREEN}Recovery complete — fixed $fixes issue(s)${NC}"
else
    echo -e "${GREEN}◆${NC}  ${BOLD}${GREEN}Everything looks good — no issues found${NC}"
fi
print_summary
