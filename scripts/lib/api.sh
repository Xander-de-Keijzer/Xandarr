#!/bin/bash
# REST helpers for *arr and media-server APIs.

api_get() {
    local url="$1" api_key="$2"
    curl -s -X GET "$url" \
        -H "X-Api-Key: $api_key" \
        -H "Content-Type: application/json" || true
}

api_post() {
    local url="$1" api_key="$2" data="$3"
    curl -s -X POST "$url" \
        -H "X-Api-Key: $api_key" \
        -H "Content-Type: application/json" \
        -d "$data" || true
}

api_put() {
    local url="$1" api_key="$2" data="$3"
    curl -s -X PUT "$url" \
        -H "X-Api-Key: $api_key" \
        -H "Content-Type: application/json" \
        -d "$data" || true
}

# Block until URL returns 2xx (via curl -f), or give up after N*2 seconds.
wait_for_api() {
    local url="$1" max_retries="${2:-30}" retry=0
    log_info "Waiting for $url to be ready..."
    while (( retry < max_retries )); do
        if curl -sf "$url" > /dev/null 2>&1; then
            log_success "$url is ready"
            return 0
        fi
        retry=$((retry + 1))
        echo -ne "\r  Attempt $retry/$max_retries..."
        sleep 2
    done
    echo ""
    log_error "Timeout waiting for $url after $((max_retries * 2)) seconds"
    return 1
}
