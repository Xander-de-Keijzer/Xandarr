#!/bin/bash
# Configure Decypharr — generate config.json with debrid providers,
# usenet providers, arr instances, and categories
# Docs: https://docs.decypharr.com

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../_bootstrap.sh"

load_env || exit 1

readonly CONFIG_DIR="${REPO_DIR}/config/decypharr"
readonly CONFIG_FILE="${CONFIG_DIR}/config.json"

# Required
readonly RD_TOKEN="${RD_API_TOKEN:-}"

# Usenet (optional)
readonly EWEKA_USER_VAL="${EWEKA_USER:-}"
readonly EWEKA_PASS_VAL="${EWEKA_PASS:-}"

# Arr API keys
readonly SONARR_KEY="${SONARR_API_KEY:-}"
readonly RADARR_KEY="${RADARR_API_KEY:-}"
readonly LIDARR_KEY="${LIDARR_API_KEY:-}"
readonly READARR_KEY="${READARR_API_KEY:-}"
readonly WHISPARR_KEY="${WHISPARR_API_KEY:-}"

log_info "Configuring Decypharr..."

mkdir -p "$CONFIG_DIR"

# Build debrid providers array
debrids="[]"
if [[ -n "$RD_TOKEN" ]]; then
    debrids=$(jq -n --arg key "$RD_TOKEN" '[{
        "provider": "realdebrid",
        "name": "realdebrid",
        "api_key": $key,
        "download_uncached": false,
        "rate_limit": "250/minute",
        "workers": 50
    }]')
    log_info "Real-Debrid provider configured"
else
    log_warn "RD_API_TOKEN not set — no debrid provider configured"
fi

# Build usenet section
usenet="{}"
if [[ -n "$EWEKA_USER_VAL" && -n "$EWEKA_PASS_VAL" ]]; then
    usenet=$(jq -n \
        --arg user "$EWEKA_USER_VAL" \
        --arg pass "$EWEKA_PASS_VAL" \
        '{
            "providers": [{
                "host": "news.eweka.nl",
                "port": 563,
                "username": $user,
                "password": $pass,
                "ssl": true,
                "max_connections": 15,
                "priority": 1
            }],
            "max_connections": 15,
            "read_ahead": "16MB",
            "processing_timeout": "10m",
            "availability_sample_percent": 10,
            "max_concurrent_nzb": 2,
            "disk_buffer_path": "/app/usenet/streams"
        }')
    log_info "Usenet provider (Eweka) configured"
else
    log_warn "EWEKA_USER/EWEKA_PASS not set — usenet not configured"
fi

# Build arr instances array
arrs="[]"
categories='["sonarr","radarr"]'

if [[ -n "$SONARR_KEY" ]]; then
    arrs=$(echo "$arrs" | jq --arg token "$SONARR_KEY" \
        '. + [{"name":"Sonarr","host":"http://sonarr:8989","token":$token,"cleanup":true}]')
fi
if [[ -n "$RADARR_KEY" ]]; then
    arrs=$(echo "$arrs" | jq --arg token "$RADARR_KEY" \
        '. + [{"name":"Radarr","host":"http://radarr:7878","token":$token,"cleanup":true}]')
fi
if [[ -n "$LIDARR_KEY" ]]; then
    arrs=$(echo "$arrs" | jq --arg token "$LIDARR_KEY" \
        '. + [{"name":"Lidarr","host":"http://lidarr:8686","token":$token,"cleanup":true}]')
    categories=$(echo "$categories" | jq '. + ["lidarr"]')
fi
if [[ -n "$READARR_KEY" ]]; then
    arrs=$(echo "$arrs" | jq --arg token "$READARR_KEY" \
        '. + [{"name":"Readarr","host":"http://readarr:8787","token":$token,"cleanup":true}]')
    categories=$(echo "$categories" | jq '. + ["readarr"]')
fi
if [[ -n "$WHISPARR_KEY" ]]; then
    arrs=$(echo "$arrs" | jq --arg token "$WHISPARR_KEY" \
        '. + [{"name":"Whisparr","host":"http://whisparr:6969","token":$token,"cleanup":true}]')
    categories=$(echo "$categories" | jq '. + ["whisparr"]')
fi

# Build full config
config=$(jq -n \
    --argjson debrids "$debrids" \
    --argjson usenet "$usenet" \
    --argjson arrs "$arrs" \
    --argjson categories "$categories" \
    '{
        "bind_address": "0.0.0.0",
        "port": "8282",
        "url_base": "/",
        "log_level": "info",
        "use_auth": false,
        "debrids": $debrids,
        "usenet": $usenet,
        "arrs": $arrs,
        "categories": $categories,
        "app_url": "http://decypharr:8282",
        "download_folder": "/downloads",
        "default_download_action": "symlink",
        "folder_naming": "original_no_ext",
        "mount": {
            "type": "none",
            "mount_path": "/mnt/zurg"
        },
        "refresh_interval": "30s",
        "max_downloads": 5,
        "retries": 3
    }')

if echo "$config" | jq '.' > "$CONFIG_FILE"; then
    log_success "Decypharr configuration written to $CONFIG_FILE"
else
    log_error "Failed to write Decypharr configuration"
    exit 1
fi

arr_count=$(echo "$arrs" | jq 'length')
cat_count=$(echo "$categories" | jq 'length')
log_info "Configured $arr_count arr instance(s), $cat_count categorie(s)"
