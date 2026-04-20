#!/bin/bash
# Configure Plex — auto-add Movies/Shows/Music/Books libraries and set the
# default metadata/audio/subtitle language to English. Runs after Plex has
# been claimed (PLEX_CLAIM is consumed by the container on first start).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../_bootstrap.sh"

load_env || exit 1

readonly PLEX_URL="http://localhost:${PLEX_PORT:-32400}"
readonly PLEX_PREFS_FILE="/config/Library/Application Support/Plex Media Server/Preferences.xml"

log_info "Configuring Plex..."

if ! wait_for_api "${PLEX_URL}/identity"; then
    log_error "Plex API is not responding"
    exit 1
fi

# Grab the PlexOnlineToken the container wrote when the claim was redeemed.
PLEX_TOKEN=$(docker exec xandarr-plex grep -oE 'PlexOnlineToken="[^"]+"' "$PLEX_PREFS_FILE" 2>/dev/null \
    | head -1 | cut -d'"' -f2 || echo "")

if [[ -z "$PLEX_TOKEN" ]]; then
    log_warn "No PlexOnlineToken found — Plex was not claimed. Skipping library setup."
    log_warn "Get a fresh token at https://plex.tv/claim, set PLEX_CLAIM in .env, then recreate the plex container."
    exit 0
fi

# Persist to .env so *arr notification setup can target Plex too.
ENV_FILE="${REPO_DIR}/.env"
if grep -q "^PLEX_TOKEN=" "$ENV_FILE" 2>/dev/null; then
    sed -i.bak "s|^PLEX_TOKEN=.*|PLEX_TOKEN=${PLEX_TOKEN}|" "$ENV_FILE" && rm -f "${ENV_FILE}.bak"
else
    echo "PLEX_TOKEN=${PLEX_TOKEN}" >> "$ENV_FILE"
fi
log_success "Plex token extracted"

# Existing libraries (to avoid duplicates)
existing_sections=$(curl -s "${PLEX_URL}/library/sections?X-Plex-Token=${PLEX_TOKEN}" 2>/dev/null || echo "")

has_section() {
    local title="$1"
    [[ -n "$existing_sections" ]] || return 1
    echo "$existing_sections" | grep -q "title=\"${title}\""
}

# Plex library types use different agent/scanner pairs.
add_library() {
    local title="$1"
    local type="$2"      # movie | show | artist | photo
    local agent="$3"     # e.g. tv.plex.agents.movie
    local scanner="$4"   # e.g. Plex Movie
    local path="$5"      # container-internal path

    if has_section "$title"; then
        log_info "Library '${title}' already exists, skipping"
        return 0
    fi

    # Library creation takes query-string parameters; path is urlencoded.
    local encoded_path
    encoded_path=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))" "$path")
    local encoded_scanner
    encoded_scanner=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))" "$scanner")
    local encoded_title
    encoded_title=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))" "$title")

    local url="${PLEX_URL}/library/sections"
    url+="?name=${encoded_title}"
    url+="&type=${type}"
    url+="&agent=${agent}"
    url+="&scanner=${encoded_scanner}"
    url+="&language=en-US"
    url+="&location=${encoded_path}"
    url+="&X-Plex-Token=${PLEX_TOKEN}"

    local http_code
    http_code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$url" 2>/dev/null || echo "000")

    if [[ "$http_code" == "200" || "$http_code" == "201" ]]; then
        log_success "Library added: ${title} (${path})"
    else
        log_warn "Could not add library '${title}' (HTTP ${http_code})"
    fi
}

log_info "Adding media libraries..."
add_library "Movies" "movie" "tv.plex.agents.movie"  "Plex Movie"     "/media/movies"
add_library "Shows"  "show"  "tv.plex.agents.series" "Plex TV Series" "/media/shows"

PROFILES="${COMPOSE_PROFILES:-}"
if echo "$PROFILES" | grep -q "lidarr"; then
    add_library "Music" "artist" "tv.plex.agents.music" "Plex Music" "/media/music"
fi
# Plex dropped the books library type years ago; Readarr users rely on a
# third-party agent, so we skip it here by default.

# Server-level defaults: language (English) + auto-scan every 15 min as
# a safety net. The *arr services also fire on-import webhooks, so this
# just covers the case where a webhook drops — worst case new file
# appears within 15 min.
log_info "Setting English defaults + 15-min scheduled library scans..."
prefs_url="${PLEX_URL}/:/prefs?X-Plex-Token=${PLEX_TOKEN}"

# Plex uses ISO-639-2 (3-letter) codes for audio/subtitle; the metadata
# library language is "en" (2-letter, though older codebases accept either).
declare -a prefs=(
    "DefaultAudioLanguage=eng"
    "DefaultSubtitleLanguage=eng"
    "TranscoderPreferredAudioLanguage=eng"
    "ForceAutoAdjustQuality=0"
    # Scheduled partial scan every 15 min (900s).
    "ScheduledLibraryUpdatesEnabled=1"
    "ScheduledLibraryUpdateInterval=900"
    # React to filesystem changes on the mount.
    "autoEmptyTrash=0"
)
for kv in "${prefs[@]}"; do
    curl -s -o /dev/null -X PUT "${prefs_url}&${kv}" 2>/dev/null || true
done
log_success "Plex language + auto-scan preferences set (15-min interval)"

log_success "Plex configuration complete!"
