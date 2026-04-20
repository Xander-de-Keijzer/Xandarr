#!/bin/bash
# Verify a Real-Debrid API token by calling /user.

validate_realdebrid() {
    local token=$1 body http_code rc rd_user

    bar
    info "Testing Real-Debrid API token..."

    body=$(curl -s -w "\n%{http_code}" --max-time 15 \
        -H "Authorization: Bearer ${token}" \
        "https://api.real-debrid.com/rest/1.0/user" 2>/dev/null)
    rc=$?
    http_code=$(echo "$body" | tail -1)

    if [[ $rc -ne 0 || -z "$http_code" || "$http_code" == "000" ]]; then
        error "Could not reach Real-Debrid — check your internet connection and try again"
        return 1
    fi

    case "$http_code" in
        200)
            rd_user=$(echo "$body" | head -n -1 | jq -r '.username // empty' 2>/dev/null)
            [[ -n "$rd_user" ]] \
                && success "Real-Debrid verified — logged in as ${BOLD}${rd_user}${NC}" \
                || success "Real-Debrid API token verified"
            return 0 ;;
        401|403) error "Real-Debrid API token is invalid or expired"; return 1 ;;
        *)       error "Unexpected response from Real-Debrid (HTTP $http_code)"; return 1 ;;
    esac
}
