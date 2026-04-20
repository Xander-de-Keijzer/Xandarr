#!/bin/bash
# Configure Prowlarr with indexers and application sync
# Adds NZB Finder (Newznab) and Zilean indexers, syncs with Sonarr and Radarr

set -euo pipefail

# Get script directory and source lib
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../_bootstrap.sh"

# Load environment variables
load_env || exit 1

# Configuration
readonly PROWLARR_URL="http://localhost:9696/api/v1"
readonly PROWLARR_API_KEY="${PROWLARR_API_KEY:-}"
readonly SONARR_URL="http://sonarr:8989"
readonly RADARR_URL="http://radarr:7878"
readonly SONARR_API_KEY="${SONARR_API_KEY:-}"
readonly RADARR_API_KEY="${RADARR_API_KEY:-}"
readonly NZBFINDER_API_KEY="${NZBFINDER_API_KEY:-}"
readonly LIDARR_API_KEY="${LIDARR_API_KEY:-}"
readonly READARR_API_KEY="${READARR_API_KEY:-}"
readonly WHISPARR_API_KEY="${WHISPARR_API_KEY:-}"

# Validate required environment variables
if [[ -z "$PROWLARR_API_KEY" ]]; then
    log_error "PROWLARR_API_KEY not set in .env"
    exit 1
fi

if [[ -z "$NZBFINDER_API_KEY" ]]; then
    log_warn "NZBFINDER_API_KEY not set in .env - NZB Finder indexer will not be configured"
fi

log_info "Configuring Prowlarr..."

# Wait for Prowlarr API to be ready
if ! wait_for_api "http://localhost:9696/ping"; then
    log_error "Prowlarr API is not responding"
    exit 1
fi

# Helper: create or update a Prowlarr resource (indexer or application)
# Usage: upsert_resource <endpoint> <name> <payload> <api_key>
# Returns 0 on success, 1 on failure
upsert_resource() {
    local endpoint="$1"
    local name="$2"
    local payload="$3"
    local api_key="$4"

    existing=$(api_get "$endpoint" "$api_key" || echo "[]")
    existing_id=$(echo "$existing" | jq -r ".[] | select(.name == \"$name\") | .id" 2>/dev/null || echo "")

    if [[ -z "$existing_id" ]]; then
        log_info "Creating $name..."
        response=$(api_post "$endpoint" "$api_key" "$payload" || echo "{}")
        new_id=$(echo "$response" | jq -r '.id // empty' 2>/dev/null || echo "")
        if [[ -n "$new_id" ]]; then
            log_success "$name added (ID: $new_id)"
            return 0
        else
            error_msg=$(echo "$response" | jq -r '.[0].errorMessage // .message // empty' 2>/dev/null || echo "")
            if [[ -n "$error_msg" ]]; then
                log_warn "Could not add $name: $error_msg"
            else
                log_warn "Could not add $name"
                log_warn "Response: $response"
            fi
            return 1
        fi
    else
        log_info "$name already exists (ID: $existing_id), updating..."
        payload=$(echo "$payload" | jq --arg id "$existing_id" '. + {id: ($id | tonumber)}')
        api_put "$endpoint/$existing_id" "$api_key" "$payload" > /dev/null || true
        log_success "$name updated"
        return 0
    fi
}

# ============================================================================
# Step 1: Add NZB Finder indexer (Newznab / Usenet)
# ============================================================================
if [[ -n "$NZBFINDER_API_KEY" ]]; then
    log_info "Adding NZB Finder indexer..."

    nzbfinder_payload=$(jq -n \
        --arg apikey "$NZBFINDER_API_KEY" \
        '{
            "name": "NZB Finder",
            "enable": true,
            "redirect": true,
            "appProfileId": 1,
            "implementation": "Newznab",
            "implementationName": "Newznab",
            "protocol": "usenet",
            "priority": 1,
            "configContract": "NewznabSettings",
            "fields": [
                {"name": "baseUrl", "value": "https://nzbfinder.ws"},
                {"name": "apiPath", "value": "/api"},
                {"name": "apiKey", "value": $apikey},
                {"name": "categories", "value": [2000, 2010, 2020, 2030, 2040, 2045, 2050, 2060, 5000, 5010, 5020, 5030, 5040, 5045, 5050, 5060, 5070, 5080, 3000, 3010, 3020, 3030, 3040, 7000, 7010, 7020, 7030, 8000, 8010, 8020]},
                {"name": "vipExpiration", "value": ""},
                {"name": "baseSettings.limitsUnit", "value": 0}
            ],
            "tags": []
        }')

    upsert_resource "$PROWLARR_URL/indexer" "NZB Finder" "$nzbfinder_payload" "$PROWLARR_API_KEY"
else
    log_warn "Skipping NZB Finder configuration (API key not set)"
fi

# Zilean uses its own API (not Torznab) and requires native Prowlarr support.
# Decypharr handles the Zilean/debrid integration directly, so we skip adding
# Zilean as a Prowlarr indexer.

# ============================================================================
# Helper: add an *arr application to Prowlarr
# Usage: add_arr_app <name> <implementation> <configContract> <baseUrl> <apiKey> <syncCategories>
# ============================================================================
add_arr_app() {
    local name="$1"
    local implementation="$2"
    local config_contract="$3"
    local base_url="$4"
    local api_key="$5"
    local sync_categories="$6"

    log_info "Syncing Prowlarr with $name..."

    local payload
    payload=$(jq -n \
        --arg name "$name" \
        --arg impl "$implementation" \
        --arg contract "$config_contract" \
        --arg baseUrl "$base_url" \
        --arg apiKey "$api_key" \
        --argjson syncCats "$sync_categories" \
        '{
            "name": $name,
            "enable": true,
            "syncLevel": "fullSync",
            "implementation": $impl,
            "implementationName": $impl,
            "configContract": $contract,
            "fields": [
                {"name": "prowlarrUrl", "value": "http://prowlarr:9696"},
                {"name": "baseUrl", "value": $baseUrl},
                {"name": "apiKey", "value": $apiKey},
                {"name": "syncCategories", "value": $syncCats}
            ],
            "tags": []
        }')

    upsert_resource "$PROWLARR_URL/applications" "$name" "$payload" "$PROWLARR_API_KEY"
}

# ============================================================================
# Step 3: Sync with Sonarr
# ============================================================================
if [[ -n "$SONARR_API_KEY" ]]; then
    # Sonarr categories: TV (5000-5080)
    add_arr_app "Sonarr" "Sonarr" "SonarrSettings" \
        "http://sonarr:8989" "$SONARR_API_KEY" \
        '[5000, 5010, 5020, 5030, 5040, 5045, 5050, 5060, 5070, 5080]'
else
    log_warn "SONARR_API_KEY not set - Sonarr sync will not be configured"
fi

# ============================================================================
# Step 4: Sync with Radarr
# ============================================================================
if [[ -n "$RADARR_API_KEY" ]]; then
    # Radarr categories: Movies (2000-2060)
    add_arr_app "Radarr" "Radarr" "RadarrSettings" \
        "http://radarr:7878" "$RADARR_API_KEY" \
        '[2000, 2010, 2020, 2030, 2040, 2045, 2050, 2060]'
else
    log_warn "RADARR_API_KEY not set - Radarr sync will not be configured"
fi

# ============================================================================
# Step 5: Sync with Lidarr (if enabled)
# ============================================================================
if [[ -n "$LIDARR_API_KEY" ]]; then
    # Lidarr categories: Audio (3000-3040)
    add_arr_app "Lidarr" "Lidarr" "LidarrSettings" \
        "http://lidarr:8686" "$LIDARR_API_KEY" \
        '[3000, 3010, 3020, 3030, 3040]'
fi

# ============================================================================
# Step 6: Sync with Readarr (if enabled)
# ============================================================================
if [[ -n "$READARR_API_KEY" ]]; then
    # Readarr categories: Books (7000-7030, 8000-8020)
    add_arr_app "Readarr" "Readarr" "ReadarrSettings" \
        "http://readarr:8787" "$READARR_API_KEY" \
        '[7000, 7010, 7020, 7030, 8000, 8010, 8020]'
fi

# ============================================================================
# Step 7: Sync with Whisparr (if enabled)
# ============================================================================
if [[ -n "$WHISPARR_API_KEY" ]]; then
    # Whisparr categories: XXX (6000-6090)
    add_arr_app "Whisparr" "Whisparr" "WhisparrSettings" \
        "http://whisparr:6969" "$WHISPARR_API_KEY" \
        '[6000, 6010, 6020, 6030, 6040, 6050, 6060, 6070, 6080, 6090]'
fi

# Enable authentication
log_info "Setting up authentication..."
enable_arr_auth "$PROWLARR_URL" "$PROWLARR_API_KEY" "admin" "admin" || true

log_success "Prowlarr configuration complete!"
