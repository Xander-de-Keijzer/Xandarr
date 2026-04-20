#!/bin/bash
# Configure Jellyfin — complete startup wizard and create admin user
# Runs only if the startup wizard has not been completed yet

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../_bootstrap.sh"

load_env || exit 1

readonly JF_URL="http://localhost:${JELLYFIN_PORT:-8096}"

log_info "Configuring Jellyfin..."

if ! wait_for_api "$JF_URL/System/Info/Public"; then
    log_error "Jellyfin is not responding"
    exit 1
fi

# Check if startup wizard is already completed
wizard_done=$(curl -s "$JF_URL/System/Info/Public" 2>/dev/null \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('StartupWizardCompleted', False))" 2>/dev/null)

if [[ "$wizard_done" == "True" ]]; then
    log_info "Jellyfin startup wizard already completed"
    SKIP_WIZARD=1
else
    SKIP_WIZARD=0
    log_info "Completing Jellyfin startup wizard..."
fi

if [[ "$SKIP_WIZARD" == "0" ]]; then

# Step 1: Set startup configuration
curl -s -X POST "$JF_URL/Startup/Configuration" \
    -H 'Content-Type: application/json' \
    -d '{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}' \
    > /dev/null 2>&1

# Step 2: Initialize user manager (GET creates the default user), then set credentials
curl -s "$JF_URL/Startup/User" > /dev/null 2>&1

curl -s -X POST "$JF_URL/Startup/User" \
    -H 'Content-Type: application/json' \
    -d '{"Name":"admin","Password":"admin"}' \
    > /dev/null 2>&1

# Step 3: Set remote access
curl -s -X POST "$JF_URL/Startup/RemoteAccess" \
    -H 'Content-Type: application/json' \
    -d '{"EnableRemoteAccess":true,"EnableAutomaticPortMapping":false}' \
    > /dev/null 2>&1

# Step 4: Complete wizard
curl -s -X POST "$JF_URL/Startup/Complete" > /dev/null 2>&1

# Verify
wizard_done=$(curl -s "$JF_URL/System/Info/Public" 2>/dev/null \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('StartupWizardCompleted', False))" 2>/dev/null)

    if [[ "$wizard_done" != "True" ]]; then
        log_warn "Jellyfin startup wizard may not have completed correctly"
        exit 1
    fi

    log_success "Jellyfin startup wizard completed (user: admin / pass: admin)"
fi  # end SKIP_WIZARD guard

# Step 5: Get admin access token for library setup
log_info "Setting up media libraries..."

auth_response=$(curl -s -X POST "$JF_URL/Users/AuthenticateByName" \
    -H 'Content-Type: application/json' \
    -H 'X-Emby-Authorization: MediaBrowser Client="Setup", Device="Script", DeviceId="setup", Version="1.0"' \
    -d '{"Username":"admin","Pw":"admin"}' 2>/dev/null)

JF_TOKEN=$(echo "$auth_response" | python3 -c "import sys,json; print(json.load(sys.stdin).get('AccessToken',''))" 2>/dev/null)

if [[ -z "$JF_TOKEN" ]]; then
    log_warn "Could not get Jellyfin token — skipping library setup"
    exit 0
fi

# Check existing libraries to avoid duplicates
existing_libs=$(curl -s "$JF_URL/Library/VirtualFolders" \
    -H "X-MediaBrowser-Token: $JF_TOKEN" 2>/dev/null)

add_library() {
    local name="$1"
    local type="$2"
    local path="$3"

    # Skip if library already exists
    if echo "$existing_libs" | python3 -c "
import sys, json
libs = json.load(sys.stdin)
print(any(l['Name'] == '$name' for l in libs))" 2>/dev/null | grep -q "True"; then
        log_info "Library '$name' already exists, skipping"
        return 0
    fi

    local response
    response=$(curl -s -w "\n%{http_code}" -X POST "$JF_URL/Library/VirtualFolders?name=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$name'))")&collectionType=$type&refreshLibrary=false" \
        -H "X-MediaBrowser-Token: $JF_TOKEN" \
        -H 'Content-Type: application/json' \
        -d "$(jq -n --arg p "$path" '{
            "LibraryOptions": {
                "EnableRealtimeMonitor": true,
                "EnablePhotos": false,
                "PathInfos": [{"Path": $p}]
            }
        }')" 2>/dev/null)

    local http_code
    http_code=$(echo "$response" | tail -1)

    if [[ "$http_code" == "204" || "$http_code" == "200" ]]; then
        log_success "Library added: $name ($path)"
    else
        log_warn "Could not add library '$name' (HTTP $http_code)"
    fi
}

# Core libraries
add_library "Movies" "movies" "/media/movies"
add_library "Shows" "tvshows" "/media/shows"

# Optional libraries based on enabled profiles
PROFILES="${COMPOSE_PROFILES:-}"
if echo "$PROFILES" | grep -q "lidarr"; then
    add_library "Music" "music" "/media/music"
fi
if echo "$PROFILES" | grep -q "readarr"; then
    add_library "Books" "books" "/media/books"
fi

# Step 5b: Set English as the default audio + subtitle language on the admin
# user. Jellyfin stores this on the user's Configuration object and applies
# it to every playback session. ISO 639-2 3-letter codes.
log_info "Setting English as default audio/subtitle language..."

admin_id=$(curl -s "$JF_URL/Users" \
    -H "X-MediaBrowser-Token: $JF_TOKEN" 2>/dev/null \
    | python3 -c "
import sys, json
for u in json.load(sys.stdin):
    if u.get('Name') == 'admin':
        print(u['Id']); break
" 2>/dev/null)

if [[ -n "$admin_id" ]]; then
    current_cfg=$(curl -s "$JF_URL/Users/$admin_id" \
        -H "X-MediaBrowser-Token: $JF_TOKEN" 2>/dev/null \
        | python3 -c "import sys,json; d=json.load(sys.stdin); print(json.dumps(d.get('Configuration',{})))" 2>/dev/null)
    updated_cfg=$(echo "$current_cfg" | jq '. + {
        "AudioLanguagePreference": "eng",
        "SubtitleLanguagePreference": "eng",
        "PlayDefaultAudioTrack": true,
        "SubtitleMode": "Default",
        "RememberAudioSelections": false,
        "RememberSubtitleSelections": false
    }')
    http_code=$(curl -s -o /dev/null -w "%{http_code}" \
        -X POST "$JF_URL/Users/$admin_id/Configuration" \
        -H "X-MediaBrowser-Token: $JF_TOKEN" \
        -H "Content-Type: application/json" \
        -d "$updated_cfg" 2>/dev/null)
    if [[ "$http_code" == "204" || "$http_code" == "200" ]]; then
        log_success "Jellyfin admin user set to English audio + subtitle"
    else
        log_warn "Could not update Jellyfin user configuration (HTTP $http_code)"
    fi
else
    log_warn "Could not find Jellyfin admin user ID — skipping language prefs"
fi

# Step 5c: Retarget Jellyfin's "Scan Media Library" scheduled task to run
# every 15 min. Default is 12h, which is too slow for a streaming stack.
# The *arr services also fire on-import webhooks so this is a safety net
# for the case where a webhook drops.
log_info "Setting library scan task to every 15 min..."

scan_task_id=$(curl -s "$JF_URL/ScheduledTasks" \
    -H "X-MediaBrowser-Token: $JF_TOKEN" 2>/dev/null \
    | python3 -c "
import sys, json
for t in json.load(sys.stdin):
    if t.get('Key') in ('RefreshLibrary', 'ScanMediaLibrary') \
       or t.get('Name') == 'Scan Media Library':
        print(t['Id']); break
" 2>/dev/null)

if [[ -n "$scan_task_id" ]]; then
    # IntervalTicks uses 100-nanosecond units. 15 min = 9,000,000,000 ticks.
    http_code=$(curl -s -o /dev/null -w "%{http_code}" \
        -X POST "$JF_URL/ScheduledTasks/$scan_task_id/Triggers" \
        -H "X-MediaBrowser-Token: $JF_TOKEN" \
        -H "Content-Type: application/json" \
        -d '[{"Type":"IntervalTrigger","IntervalTicks":9000000000}]' 2>/dev/null)
    if [[ "$http_code" == "204" || "$http_code" == "200" ]]; then
        log_success "Jellyfin library scan task retargeted to 15-min interval"
    else
        log_warn "Could not set library scan task schedule (HTTP $http_code)"
    fi
else
    log_warn "Could not find 'Scan Media Library' task — skipping reschedule"
fi

# Step 6: Create a persistent API key for *arr service notifications
log_info "Creating API key for service integrations..."

curl -s -X POST "$JF_URL/Auth/Keys?app=Xandarr" \
    -H "X-MediaBrowser-Token: $JF_TOKEN" 2>/dev/null

jf_api_key=$(curl -s "$JF_URL/Auth/Keys" \
    -H "X-MediaBrowser-Token: $JF_TOKEN" 2>/dev/null \
    | python3 -c "
import sys, json
for k in json.load(sys.stdin).get('Items', []):
    if k.get('AppName') == 'Xandarr':
        print(k['AccessToken'])
        break
" 2>/dev/null)

if [[ -n "$jf_api_key" ]]; then
    ENV_FILE="${REPO_DIR}/.env"
    if grep -q "^JELLYFIN_API_KEY=" "$ENV_FILE" 2>/dev/null; then
        sed -i.bak "s/^JELLYFIN_API_KEY=.*/JELLYFIN_API_KEY=$jf_api_key/" "$ENV_FILE" && rm -f "${ENV_FILE}.bak"
    else
        echo "JELLYFIN_API_KEY=$jf_api_key" >> "$ENV_FILE"
    fi
    log_success "Jellyfin API key created and saved to .env"
else
    log_warn "Could not create Jellyfin API key"
fi
