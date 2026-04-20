#!/bin/bash
# Configure NeutArr — create admin user and link *arr services

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../_bootstrap.sh"

load_env || exit 1

readonly NA_URL="http://localhost:${NEUTARR_PORT:-9705}"
readonly PROFILES="${COMPOSE_PROFILES:-}"

log_info "Configuring NeutArr..."

if ! wait_for_api "$NA_URL/api/health"; then
    log_error "NeutArr is not responding"
    exit 1
fi

# Check if setup is needed
setup_required=$(curl -s "$NA_URL/api/auth/status" 2>/dev/null \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('setup_required', False))" 2>/dev/null)

if [[ "$setup_required" != "True" ]]; then
    log_info "NeutArr already set up, skipping"
    exit 0
fi

# Step 1: Create admin user
log_info "Creating NeutArr admin user..."
setup_response=$(curl -s -X POST "$NA_URL/api/auth/setup" \
    -H 'Content-Type: application/json' \
    -d '{"username":"admin","password":"Admin123!","confirm_password":"Admin123!"}' 2>/dev/null)

NA_TOKEN=$(echo "$setup_response" | python3 -c "import sys,json; print(json.load(sys.stdin).get('access_token',''))" 2>/dev/null)

if [[ -z "$NA_TOKEN" ]]; then
    log_error "Failed to create NeutArr admin user"
    exit 1
fi

log_success "NeutArr admin created (user: admin / pass: Admin123!)"

AUTH_HEADER="Authorization: Bearer $NA_TOKEN"

# Helper to add an *arr service
add_arr_service() {
    local name=$1
    local url=$2
    local api_key=$3

    if [[ -z "$api_key" ]]; then
        log_warn "No API key for $name, skipping"
        return
    fi

    local name_lower
    name_lower=$(echo "$name" | tr '[:upper:]' '[:lower:]')

    log_info "Linking $name..."
    curl -s -X POST -H "$AUTH_HEADER" \
        -H 'Content-Type: application/json' \
        "$NA_URL/api/settings/$name_lower" \
        -d "$(jq -n \
            --arg name "$name" \
            --arg url "$url" \
            --arg key "$api_key" \
            '{
                instances: [{name:$name, api_url:$url, api_key:$key, enabled:true}],
                hunt_missing_items: 1,
                hunt_upgrade_items: 0,
                monitored_only: true,
                sleep_duration: 900,
                hourly_cap: 20
            }'
        )" > /dev/null 2>&1 && log_success "$name linked" || log_warn "Could not link $name"
}

# Step 2: Link core services
add_arr_service "Sonarr" "http://sonarr:8989" "${SONARR_API_KEY:-}"
add_arr_service "Radarr" "http://radarr:7878" "${RADARR_API_KEY:-}"

# Step 3: Link optional services based on profiles
echo "$PROFILES" | grep -q "lidarr" && \
    add_arr_service "Lidarr" "http://lidarr:8686" "${LIDARR_API_KEY:-}"
echo "$PROFILES" | grep -q "readarr" && \
    add_arr_service "Readarr" "http://readarr:8787" "${READARR_API_KEY:-}"
echo "$PROFILES" | grep -q "whisparr" && \
    add_arr_service "Whisparr" "http://whisparr:6969" "${WHISPARR_API_KEY:-}"

log_success "NeutArr configuration complete"
