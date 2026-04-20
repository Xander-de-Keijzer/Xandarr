#!/bin/bash
# Configure Lidarr with quality profiles, root folder, and download clients
# Sets up quality profile and adds Decypharr as download client

set -euo pipefail

# Get script directory and source lib
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../_bootstrap.sh"

# Load environment variables
load_env || exit 1

# Configuration
readonly LIDARR_URL="http://localhost:8686/api/v1"
readonly LIDARR_API_KEY="${LIDARR_API_KEY:-}"
readonly SABNZBD_KEY="${SABNZBD_API_KEY:-}"

# Container path for music (not the host MEDIA_PATH)
readonly ROOT_FOLDER_PATH="/media/music"

# Validate required environment variables
if [[ -z "$LIDARR_API_KEY" ]]; then
    log_error "LIDARR_API_KEY not set in .env"
    exit 1
fi

if [[ -z "$SABNZBD_KEY" ]]; then
    log_warn "SABNZBD_API_KEY not set in .env, download client may not authenticate"
fi

log_info "Configuring Lidarr..."

# Wait for Lidarr API to be ready
if ! wait_for_api "http://localhost:8686/ping"; then
    log_error "Lidarr API is not responding"
    exit 1
fi

# Step 1: Set root folder
log_info "Configuring root folder: $ROOT_FOLDER_PATH"

# Check if root folder already exists
existing_roots=$(api_get "$LIDARR_URL/rootfolder" "$LIDARR_API_KEY" || echo "[]")
existing_root_id=$(echo "$existing_roots" | jq -r ".[] | select(.path == \"$ROOT_FOLDER_PATH\") | .id" 2>/dev/null || echo "")

if [[ -n "$existing_root_id" ]]; then
    log_success "Root folder already exists (ID: $existing_root_id)"
else
    # Lidarr v1 root folders require name, defaultMetadataProfileId, defaultQualityProfileId
    default_quality=$(api_get "$LIDARR_URL/qualityprofile" "$LIDARR_API_KEY" | jq '.[0].id // 1' 2>/dev/null)
    default_metadata=$(api_get "$LIDARR_URL/metadataprofile" "$LIDARR_API_KEY" | jq '.[0].id // 1' 2>/dev/null)

    root_folder_payload=$(jq -n \
        --arg path "$ROOT_FOLDER_PATH" \
        --arg name "Music" \
        --argjson qid "${default_quality:-1}" \
        --argjson mid "${default_metadata:-1}" \
        '{path: $path, name: $name, defaultQualityProfileId: $qid, defaultMetadataProfileId: $mid}')

    root_response=$(api_post "$LIDARR_URL/rootfolder" "$LIDARR_API_KEY" "$root_folder_payload" || echo "{}")
    root_id=$(echo "$root_response" | jq -r '.id // empty' 2>/dev/null || echo "")

    if [[ -n "$root_id" ]]; then
        log_success "Root folder configured (ID: $root_id)"
    else
        error_msg=$(echo "$root_response" | jq -r '.[0].errorMessage // .message // empty' 2>/dev/null || echo "")
        if echo "$error_msg" | grep -qi "already.*configured\|already.*exists\|already.*added"; then
            log_success "Root folder already configured"
        else
            log_warn "Could not create root folder — response: $(echo "$root_response" | jq -c '.' 2>/dev/null || echo "$root_response")"
        fi
    fi
fi

# Step 2: Add Decypharr as download client
log_info "Adding Decypharr as download client..."

existing_clients=$(api_get "$LIDARR_URL/downloadclient" "$LIDARR_API_KEY" || echo "[]")
client_exists=$(echo "$existing_clients" | jq -r ".[] | select(.name == \"Decypharr\") | .id" 2>/dev/null || echo "")

# Decypharr masquerades as SABnzbd-compatible API
# username/password pass arr host+token for Decypharr callbacks (see docs.decypharr.com)
download_client_payload=$(jq -n \
    --arg api_key "$SABNZBD_KEY" \
    --arg arr_token "$LIDARR_API_KEY" \
    '{
        "enable": true,
        "protocol": "usenet",
        "implementation": "Sabnzbd",
        "configContract": "SabnzbdSettings",
        "name": "Decypharr",
        "fields": [
            {"name": "host", "value": "decypharr"},
            {"name": "port", "value": 8282},
            {"name": "useSsl", "value": false},
            {"name": "urlBase", "value": "/sabnzbd"},
            {"name": "apiKey", "value": $api_key},
            {"name": "username", "value": "http://lidarr:8686"},
            {"name": "password", "value": $arr_token},
            {"name": "musicCategory", "value": "lidarr"},
            {"name": "recentMusicPriority", "value": -100},
            {"name": "olderMusicPriority", "value": -100}
        ],
        "priority": 1
    }')

if [[ -z "$client_exists" ]]; then
    log_info "Creating Decypharr download client..."
    client_response=$(api_post "$LIDARR_URL/downloadclient" "$LIDARR_API_KEY" "$download_client_payload" || echo "{}")
    client_id=$(echo "$client_response" | jq -r '.id // empty' 2>/dev/null || echo "")
    if [[ -n "$client_id" ]]; then
        log_success "Decypharr download client added (ID: $client_id)"
    else
        log_warn "Could not add Decypharr download client — response: $(echo "$client_response" | jq -c '.' 2>/dev/null || echo "$client_response")"
    fi
else
    log_info "Decypharr download client already exists (ID: $client_exists), updating..."
    download_client_payload=$(echo "$download_client_payload" | jq --arg id "$client_exists" '{id: ($id | tonumber)} + .')
    update_response=$(api_put "$LIDARR_URL/downloadclient/$client_exists" "$LIDARR_API_KEY" "$download_client_payload")
    if echo "$update_response" | jq -e '.id' > /dev/null 2>&1; then
        log_success "Decypharr download client updated"
    else
        log_warn "Decypharr update may have failed — response: $(echo "$update_response" | jq -c '.' 2>/dev/null || echo "$update_response")"
    fi
fi

# Step 3: Enable authentication
log_info "Setting up authentication..."
enable_arr_auth "$LIDARR_URL" "$LIDARR_API_KEY" "admin" "admin" || true

# Step 4: Add media server notifications (library scan on import)
# Re-read only notification-related keys (full load_env would clash with readonly vars)
JELLYFIN_API_KEY=$(grep '^JELLYFIN_API_KEY=' "${REPO_DIR}/.env" 2>/dev/null | cut -d= -f2- || true)
PLEX_TOKEN=$(grep '^PLEX_TOKEN=' "${REPO_DIR}/.env" 2>/dev/null | cut -d= -f2- || true)
log_info "Adding media server notifications..."
add_media_server_notifications "$LIDARR_URL" "$LIDARR_API_KEY"

log_success "Lidarr configuration complete!"
