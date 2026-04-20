#!/bin/bash
# Configure Sonarr with quality profiles, root folder, and download clients
# Sets up quality profile based on QUALITY_PRESET and adds Decypharr as download client

set -euo pipefail

# Get script directory and source lib
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../_bootstrap.sh"

# Load environment variables
load_env || exit 1

# Configuration
readonly SONARR_URL="http://localhost:8989/api/v3"
readonly SONARR_API_KEY="${SONARR_API_KEY:-}"
readonly QUALITY_PRESET="${QUALITY_PRESET:-FHD}"
readonly SABNZBD_KEY="${SABNZBD_API_KEY:-}"

# Container path for shows (not the host MEDIA_PATH)
readonly ROOT_FOLDER_PATH="/media/shows"

# Validate required environment variables
if [[ -z "$SONARR_API_KEY" ]]; then
    log_error "SONARR_API_KEY not set in .env"
    exit 1
fi

if [[ -z "$SABNZBD_KEY" ]]; then
    log_warn "SABNZBD_API_KEY not set in .env, download client may not authenticate"
fi

log_info "Configuring Sonarr..."

# Wait for Sonarr API to be ready
if ! wait_for_api "http://localhost:8989/ping"; then
    log_error "Sonarr API is not responding"
    exit 1
fi

# Validate and resolve quality preset
QUALITY_RES=$(quality_to_resolution "$QUALITY_PRESET")
if [[ -z "$QUALITY_RES" ]]; then
    log_error "Invalid QUALITY_PRESET: $QUALITY_PRESET. Valid options: SD HD FHD QHD UHD Remux"
    exit 1
fi
readonly QUALITY_RES
log_info "Using quality preset: $QUALITY_PRESET (${QUALITY_RES}p)"

# Step 1: Create/update quality profile by cloning the default "Any" profile
# and adjusting allowed qualities based on the resolution preset.
# Sonarr profiles use grouped items — we must preserve this structure.
log_info "Configuring quality profile..."

existing_profiles=$(api_get "$SONARR_URL/qualityprofile" "$SONARR_API_KEY" || echo "[]")
profile_name="Xandarr - $QUALITY_PRESET"
profile_id=$(echo "$existing_profiles" | jq -r ".[] | select(.name == \"$profile_name\") | .id" 2>/dev/null || echo "")

if [[ -n "$profile_id" ]]; then
    log_success "Quality profile already exists (ID: $profile_id)"
else
    # Clone first available profile and modify allowed flags based on max resolution
    base_profile=$(echo "$existing_profiles" | jq '.[0]')
    profile_payload=$(echo "$base_profile" | jq --argjson max_res "$QUALITY_RES" --arg name "$profile_name" '
        def is_disk: .quality.name // "" | test("BR-DISK|Raw-HD|DVD-R"; "i");
        def set_allowed:
            if .quality then
                .allowed = (.quality.id != 0 and .quality.resolution > 0 and .quality.resolution <= $max_res and (is_disk | not))
            else . end
            | if .items and (.items | length) > 0 then
                .items = [.items[] | set_allowed]
                | .allowed = ([.items[].allowed] | any)
              else . end;
        del(.id) | .name = $name | .upgradeAllowed = true |
        .items = [.items[] | set_allowed]
    ')

    log_info "Creating new quality profile: $profile_name"
    profile_response=$(api_post "$SONARR_URL/qualityprofile" "$SONARR_API_KEY" "$profile_payload" || echo "{}")
    profile_id=$(echo "$profile_response" | jq -r '.id // empty' 2>/dev/null || echo "")
    if [[ -n "$profile_id" ]]; then
        log_success "Quality profile created (ID: $profile_id)"
    else
        log_warn "Could not create quality profile"
    fi
fi

# Step 1b: Apply English language + reject multi-language custom format
if [[ -n "$profile_id" ]]; then
    apply_english_language_filter "$SONARR_URL" "$SONARR_API_KEY" "$profile_id" || \
        log_warn "English language filter could not be applied"
fi

# Step 2: Set root folder
log_info "Configuring root folder: $ROOT_FOLDER_PATH"

# Check if root folder already exists
existing_roots=$(api_get "$SONARR_URL/rootfolder" "$SONARR_API_KEY" || echo "[]")
existing_root_id=$(echo "$existing_roots" | jq -r ".[] | select(.path == \"$ROOT_FOLDER_PATH\") | .id" 2>/dev/null || echo "")

if [[ -n "$existing_root_id" ]]; then
    log_success "Root folder already exists (ID: $existing_root_id)"
else
    root_folder_payload=$(jq -n \
        --arg path "$ROOT_FOLDER_PATH" \
        '{"path": $path}')

    root_response=$(api_post "$SONARR_URL/rootfolder" "$SONARR_API_KEY" "$root_folder_payload" || echo "{}")
    root_id=$(echo "$root_response" | jq -r '.id // empty' 2>/dev/null || echo "")

    if [[ -n "$root_id" ]]; then
        log_success "Root folder configured (ID: $root_id)"
    else
        # Check if the error indicates it already exists
        error_msg=$(echo "$root_response" | jq -r '.[0].errorMessage // .message // empty' 2>/dev/null || echo "")
        if echo "$error_msg" | grep -qi "already.*configured\|already.*exists\|already.*added"; then
            log_success "Root folder already configured"
        else
            log_warn "Could not create root folder — response: $(echo "$root_response" | jq -c '.' 2>/dev/null || echo "$root_response")"
        fi
    fi
fi

# Step 3: Add Decypharr as download client
log_info "Adding Decypharr as download client..."

# Check existing download clients
existing_clients=$(api_get "$SONARR_URL/downloadclient" "$SONARR_API_KEY" || echo "[]")

client_exists=$(echo "$existing_clients" | jq -r ".[] | select(.name == \"Decypharr\") | .id" 2>/dev/null || echo "")

# Decypharr masquerades as SABnzbd-compatible API
# username/password pass arr host+token for Decypharr callbacks (see docs.decypharr.com)
download_client_payload=$(jq -n \
    --arg api_key "$SABNZBD_KEY" \
    --arg arr_token "$SONARR_API_KEY" \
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
            {"name": "username", "value": "http://sonarr:8989"},
            {"name": "password", "value": $arr_token},
            {"name": "tvCategory", "value": "sonarr"},
            {"name": "recentTvPriority", "value": -100},
            {"name": "olderTvPriority", "value": -100}
        ],
        "priority": 1
    }')

if [[ -z "$client_exists" ]]; then
    log_info "Creating Decypharr download client..."
    client_response=$(api_post "$SONARR_URL/downloadclient" "$SONARR_API_KEY" "$download_client_payload" || echo "{}")
    client_id=$(echo "$client_response" | jq -r '.id // empty' 2>/dev/null || echo "")
    if [[ -n "$client_id" ]]; then
        log_success "Decypharr download client added (ID: $client_id)"
    else
        log_warn "Could not add Decypharr download client — response: $(echo "$client_response" | jq -c '.' 2>/dev/null || echo "$client_response")"
    fi
else
    log_info "Decypharr download client already exists (ID: $client_exists), updating..."
    download_client_payload=$(echo "$download_client_payload" | jq --arg id "$client_exists" '{id: ($id | tonumber)} + .')
    update_response=$(api_put "$SONARR_URL/downloadclient/$client_exists" "$SONARR_API_KEY" "$download_client_payload")
    if echo "$update_response" | jq -e '.id' > /dev/null 2>&1; then
        log_success "Decypharr download client updated"
    else
        log_warn "Decypharr update may have failed — response: $(echo "$update_response" | jq -c '.' 2>/dev/null || echo "$update_response")"
    fi
fi

# Step 4: Enable authentication
log_info "Setting up authentication..."
enable_arr_auth "$SONARR_URL" "$SONARR_API_KEY" "admin" "admin" || true

# Step 5: Add media server notifications (library scan on import)
# Re-read only notification-related keys (full load_env would clash with readonly vars)
JELLYFIN_API_KEY=$(grep '^JELLYFIN_API_KEY=' "${REPO_DIR}/.env" 2>/dev/null | cut -d= -f2- || true)
PLEX_TOKEN=$(grep '^PLEX_TOKEN=' "${REPO_DIR}/.env" 2>/dev/null | cut -d= -f2- || true)
log_info "Adding media server notifications..."
add_media_server_notifications "$SONARR_URL" "$SONARR_API_KEY"

log_success "Sonarr configuration complete!"
