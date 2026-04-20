#!/bin/bash
# Verify an NZB Finder API key by calling the Newznab caps endpoint.

validate_nzbfinder() {
    local apikey=$1 response rc

    bar
    info "Testing NZB Finder API key..."

    response=$(curl -s --max-time 15 "https://nzbfinder.ws/api?apikey=${apikey}&t=caps" 2>/dev/null)
    rc=$?

    if [[ $rc -ne 0 || -z "$response" ]]; then
        error "Could not reach NZB Finder — check your internet connection and try again"
        return 1
    fi

    if echo "$response" | grep -q "<caps>"; then
        success "NZB Finder API key verified"
        return 0
    fi
    if echo "$response" | grep -qi "Incorrect user credentials\|Invalid API\|unauthorized"; then
        error "NZB Finder API key is invalid"
        return 1
    fi
    error "Unexpected response from NZB Finder — could not verify API key"
    return 1
}
