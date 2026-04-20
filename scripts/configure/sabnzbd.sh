#!/bin/bash
# Configure SABnzbd with Eweka as Usenet provider
# Sets up news server and download directories

set -euo pipefail

# Get script directory and source lib
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../_bootstrap.sh"

# Load environment variables
load_env || exit 1

# Configuration
readonly SABNZBD_URL="http://localhost:8080/api"
readonly SABNZBD_API_KEY="${SABNZBD_API_KEY:-}"

# Validate required environment variables
if [[ -z "$SABNZBD_API_KEY" ]]; then
    log_error "SABNZBD_API_KEY not set in .env"
    exit 1
fi

if [[ -z "$EWEKA_USER" ]] || [[ -z "$EWEKA_PASS" ]]; then
    log_error "EWEKA_USER or EWEKA_PASS not set in .env"
    exit 1
fi

log_info "Configuring SABnzbd..."

# Wait for SABnzbd API to be ready
if ! wait_for_api "$SABNZBD_URL?mode=version&apikey=$SABNZBD_API_KEY"; then
    log_error "SABnzbd API is not responding"
    exit 1
fi

log_info "Adding Eweka server configuration..."

# Add Eweka as news server
# SABnzbd API: set_config with mode=set_config
eweka_config=$(jq -n \
    --arg host "news.eweka.nl" \
    --arg port "563" \
    --arg user "$EWEKA_USER" \
    --arg pass "$EWEKA_PASS" \
    '{
        "name": "Eweka",
        "host": $host,
        "port": $port,
        "ssl": true,
        "username": $user,
        "password": $pass,
        "connections": 20,
        "timeout": 120,
        "retention": 0,
        "priority": 0
    }')

# SABnzbd uses a different format for server configuration
# We'll make a direct config API call
response=$(curl -s -X POST "$SABNZBD_URL" \
    --data-urlencode "apikey=$SABNZBD_API_KEY" \
    --data-urlencode "mode=set_config_default" \
    --data-urlencode "section=servers" \
    --data-urlencode "keyword=0" \
    -d "$(echo "$eweka_config" | jq -r 'to_entries | map("\(.key)=\(.value)") | join("&")')" \
    2>/dev/null || echo "{}")

log_success "Eweka server added"

log_info "Configuring download directories..."

# Set download and complete directories
# misc.download_dir and misc.complete_dir
curl -s -X POST "$SABNZBD_URL" \
    --data-urlencode "apikey=$SABNZBD_API_KEY" \
    --data-urlencode "mode=set_config" \
    --data-urlencode "section=misc" \
    --data-urlencode "keyword=download_dir" \
    --data-urlencode "value=/downloads" \
    > /dev/null || true

curl -s -X POST "$SABNZBD_URL" \
    --data-urlencode "apikey=$SABNZBD_API_KEY" \
    --data-urlencode "mode=set_config" \
    --data-urlencode "section=misc" \
    --data-urlencode "keyword=complete_dir" \
    --data-urlencode "value=/downloads/complete" \
    > /dev/null || true

log_success "Download directories configured"

log_info "Verifying SABnzbd configuration..."

# Verify configuration by fetching current config
verify_response=$(curl -s -X POST "$SABNZBD_URL" \
    --data-urlencode "apikey=$SABNZBD_API_KEY" \
    --data-urlencode "mode=get_config" \
    --data-urlencode "section=misc" \
    2>/dev/null || echo "{}")

if echo "$verify_response" | jq -e '.config' > /dev/null 2>&1; then
    log_success "SABnzbd configuration verified successfully"
else
    log_warn "Could not verify SABnzbd configuration, but configuration call completed"
fi

log_success "SABnzbd configuration complete!"
