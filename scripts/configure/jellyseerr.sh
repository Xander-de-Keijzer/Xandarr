#!/bin/bash
# Configure Jellyseerr — initialize with Jellyfin, add Sonarr/Radarr
# Runs only if Jellyseerr has not been initialized yet

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../_bootstrap.sh"

load_env || exit 1

readonly SEERR_URL="http://localhost:${JELLYSEERR_PORT:-5055}"
readonly SONARR_API_KEY="${SONARR_API_KEY:-}"
readonly RADARR_API_KEY="${RADARR_API_KEY:-}"

log_info "Configuring Jellyseerr..."

if ! wait_for_api "$SEERR_URL/api/v1/status"; then
    log_error "Jellyseerr is not responding"
    exit 1
fi

# Check if already initialized
initialized=$(curl -s "$SEERR_URL/api/v1/settings/public" 2>/dev/null \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('initialized', False))" 2>/dev/null)

if [[ "$initialized" == "True" ]]; then
    log_info "Jellyseerr already initialized, skipping"
    exit 0
fi

# Determine server type from COMPOSE_PROFILES
PROFILES="${COMPOSE_PROFILES:-}"
if echo "$PROFILES" | grep -q "jellyfin"; then
    SERVER_TYPE=2  # JELLYFIN
    JF_HOST="jellyfin"
    JF_PORT="${JELLYFIN_PORT:-8096}"
    JF_USER="admin"
    JF_PASS="admin"
else
    log_warn "Jellyseerr auto-setup only supports Jellyfin — configure Plex manually"
    exit 0
fi

log_info "Authenticating with Jellyfin via Jellyseerr..."

# Step 1: Auth via Jellyfin (creates Jellyseerr admin + session cookie)
# Retry a few times — Jellyfin may need a moment after wizard completion
auth_payload=$(jq -n \
    --arg user "$JF_USER" \
    --arg pass "$JF_PASS" \
    --arg host "$JF_HOST" \
    --argjson port "$JF_PORT" \
    --argjson serverType "$SERVER_TYPE" \
    '{username:$user, password:$pass, hostname:$host, port:$port, urlBase:"", serverType:$serverType}')

auth_ok=false
for attempt in 1 2 3 4 5; do
    auth_response=$(curl -s -c /tmp/seerr_cookies \
        -X POST "$SEERR_URL/api/v1/auth/jellyfin" \
        -H 'Content-Type: application/json' \
        -d "$auth_payload" 2>/dev/null)

    if echo "$auth_response" | python3 -c "import sys,json; d=json.load(sys.stdin); assert d.get('id')" 2>/dev/null; then
        auth_ok=true
        break
    fi
    sleep 2
done

if $auth_ok; then
    log_success "Jellyseerr admin created via Jellyfin"
else
    error_msg=$(echo "$auth_response" | python3 -c "import sys,json; print(json.load(sys.stdin).get('message','unknown error'))" 2>/dev/null)
    log_error "Jellyseerr auth failed: $error_msg"
    exit 1
fi

SEERR_COOKIE=$(grep connect.sid /tmp/seerr_cookies 2>/dev/null | awk '{print $NF}')

if [[ -z "$SEERR_COOKIE" ]]; then
    log_error "Failed to get Jellyseerr session cookie"
    exit 1
fi

# Look up the Xandarr quality profile IDs from each *arr service
QUALITY_PRESET="${QUALITY_PRESET:-FHD}"
STREAMING_PROFILE="Xandarr - $QUALITY_PRESET"

# Step 2: Add Sonarr
if [[ -n "$SONARR_API_KEY" ]]; then
    log_info "Adding Sonarr to Jellyseerr..."
    sonarr_profile_id=$(curl -s "http://localhost:8989/api/v3/qualityprofile" \
        -H "X-Api-Key: $SONARR_API_KEY" 2>/dev/null \
        | jq -r --arg name "$STREAMING_PROFILE" '.[] | select(.name == $name) | .id // empty' 2>/dev/null)
    sonarr_profile_id="${sonarr_profile_id:-1}"
    sonarr_profile_name=$(curl -s "http://localhost:8989/api/v3/qualityprofile" \
        -H "X-Api-Key: $SONARR_API_KEY" 2>/dev/null \
        | jq -r --arg id "$sonarr_profile_id" '.[] | select(.id == ($id | tonumber)) | .name // "Any"' 2>/dev/null)

    curl -s -b "connect.sid=$SEERR_COOKIE" \
        -X POST "$SEERR_URL/api/v1/settings/sonarr" \
        -H 'Content-Type: application/json' \
        -d "$(jq -n \
            --arg apiKey "$SONARR_API_KEY" \
            --argjson profileId "$sonarr_profile_id" \
            --arg profileName "$sonarr_profile_name" \
            '{
                name: "Sonarr",
                hostname: "sonarr",
                port: 8989,
                apiKey: $apiKey,
                useSsl: false,
                baseUrl: "",
                activeProfileId: $profileId,
                activeProfileName: $profileName,
                activeDirectory: "/media/shows",
                activeLanguageProfileId: 1,
                is4k: false,
                enableSeasonFolders: true,
                isDefault: true
            }'
        )" > /dev/null 2>&1 && log_success "Sonarr added (profile: $sonarr_profile_name)" || log_warn "Could not add Sonarr"
fi

# Step 3: Add Radarr
if [[ -n "$RADARR_API_KEY" ]]; then
    log_info "Adding Radarr to Jellyseerr..."
    radarr_profile_id=$(curl -s "http://localhost:7878/api/v3/qualityprofile" \
        -H "X-Api-Key: $RADARR_API_KEY" 2>/dev/null \
        | jq -r --arg name "$STREAMING_PROFILE" '.[] | select(.name == $name) | .id // empty' 2>/dev/null)
    radarr_profile_id="${radarr_profile_id:-1}"
    radarr_profile_name=$(curl -s "http://localhost:7878/api/v3/qualityprofile" \
        -H "X-Api-Key: $RADARR_API_KEY" 2>/dev/null \
        | jq -r --arg id "$radarr_profile_id" '.[] | select(.id == ($id | tonumber)) | .name // "Any"' 2>/dev/null)

    curl -s -b "connect.sid=$SEERR_COOKIE" \
        -X POST "$SEERR_URL/api/v1/settings/radarr" \
        -H 'Content-Type: application/json' \
        -d "$(jq -n \
            --arg apiKey "$RADARR_API_KEY" \
            --argjson profileId "$radarr_profile_id" \
            --arg profileName "$radarr_profile_name" \
            '{
                name: "Radarr",
                hostname: "radarr",
                port: 7878,
                apiKey: $apiKey,
                useSsl: false,
                baseUrl: "",
                activeProfileId: $profileId,
                activeProfileName: $profileName,
                activeDirectory: "/media/movies",
                is4k: false,
                minimumAvailability: "released",
                isDefault: true
            }'
        )" > /dev/null 2>&1 && log_success "Radarr added (profile: $radarr_profile_name)" || log_warn "Could not add Radarr"
fi

# Step 4: Initialize
log_info "Finalizing Jellyseerr initialization..."
curl -s -b "connect.sid=$SEERR_COOKIE" \
    -X POST "$SEERR_URL/api/v1/settings/initialize" \
    -H 'Content-Type: application/json' -d '{}' > /dev/null 2>&1

# Verify
initialized=$(curl -s "$SEERR_URL/api/v1/settings/public" 2>/dev/null \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('initialized', False))" 2>/dev/null)

if [[ "$initialized" == "True" ]]; then
    log_success "Jellyseerr initialization complete"
else
    log_warn "Jellyseerr may not have initialized correctly"
fi

rm -f /tmp/seerr_cookies
