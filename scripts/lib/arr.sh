#!/bin/bash
# *arr-specific helpers: auth, language filter, media-server notifications.

# Enable Forms auth on a Radarr/Sonarr/Lidarr/etc. instance.
# Usage: enable_arr_auth <base_url> <api_key> <username> <password>
enable_arr_auth() {
    local base_url="$1" api_key="$2" username="$3" password="$4"

    local host_config
    host_config=$(api_get "$base_url/config/host" "$api_key")
    if [[ -z "$host_config" ]] || ! echo "$host_config" | jq -e '.id' > /dev/null 2>&1; then
        log_warn "Could not read host config for auth setup"
        return 1
    fi

    local updated
    updated=$(echo "$host_config" | jq \
        --arg u "$username" --arg p "$password" \
        '.authenticationMethod = "forms"
         | .authenticationRequired = "enabled"
         | .username = $u | .password = $p | .passwordConfirmation = $p')

    local config_id
    config_id=$(echo "$host_config" | jq -r '.id')
    local resp
    resp=$(api_put "$base_url/config/host/$config_id" "$api_key" "$updated")

    if echo "$resp" | jq -e '.id' > /dev/null 2>&1; then
        log_success "Authentication enabled (user: $username)"
        return 0
    fi
    log_warn "Could not enable authentication"
    return 1
}

# Wire up Jellyfin + Plex "library scan on import" notifications.
# Reads JELLYFIN_API_KEY / PLEX_TOKEN from environment.
# Usage: add_media_server_notifications <base_url> <api_key>
add_media_server_notifications() {
    local base_url="$1" api_key="$2"
    local existing
    existing=$(api_get "$base_url/notification" "$api_key")

    # ---- Jellyfin (MediaBrowser) ------------------------------------------
    local jf_key="${JELLYFIN_API_KEY:-}"
    if [[ -n "$jf_key" ]]; then
        if echo "$existing" | jq -e '.[] | select(.implementation == "MediaBrowser")' > /dev/null 2>&1; then
            log_info "Jellyfin notification already configured"
        else
            local schemas
            schemas=$(api_get "$base_url/notification/schema" "$api_key")
            if ! echo "$schemas" | jq -e '.[] | select(.implementation == "MediaBrowser")' > /dev/null 2>&1; then
                log_info "Jellyfin notification not supported by this service, skipping"
            else
                local payload resp
                payload=$(jq -n --arg key "$jf_key" '{
                    "name": "Jellyfin",
                    "implementation": "MediaBrowser",
                    "configContract": "MediaBrowserSettings",
                    "fields": [
                        {"name": "host", "value": "jellyfin"},
                        {"name": "port", "value": 8096},
                        {"name": "useSsl", "value": false},
                        {"name": "apiKey", "value": $key},
                        {"name": "notify", "value": false},
                        {"name": "updateLibrary", "value": true}
                    ],
                    "onGrab": false, "onDownload": true, "onUpgrade": true,
                    "onRename": true, "onHealthIssue": false
                }')
                resp=$(api_post "$base_url/notification" "$api_key" "$payload")
                echo "$resp" | jq -e '.id' > /dev/null 2>&1 \
                    && log_success "Jellyfin library scan notification added" \
                    || log_warn "Could not add Jellyfin notification"
            fi
        fi
    fi

    # ---- Plex (PlexServer) ------------------------------------------------
    local plex_token="${PLEX_TOKEN:-}"
    if [[ -n "$plex_token" ]]; then
        if echo "$existing" | jq -e '.[] | select(.implementation == "PlexServer")' > /dev/null 2>&1; then
            log_info "Plex notification already configured"
        else
            local payload resp
            payload=$(jq -n --arg token "$plex_token" '{
                "name": "Plex",
                "implementation": "PlexServer",
                "configContract": "PlexServerSettings",
                "fields": [
                    {"name": "host", "value": "plex"},
                    {"name": "port", "value": 32400},
                    {"name": "authToken", "value": $token},
                    {"name": "updateLibrary", "value": true},
                    {"name": "useSsl", "value": false}
                ],
                "onGrab": false, "onDownload": true, "onUpgrade": true,
                "onRename": true, "onHealthIssue": false
            }')
            resp=$(api_post "$base_url/notification" "$api_key" "$payload")
            echo "$resp" | jq -e '.id' > /dev/null 2>&1 \
                && log_success "Plex library scan notification added" \
                || log_warn "Could not add Plex notification"
        fi
    fi
}

# Patch a *arr quality profile so only English-tagged releases are grabbed
# and any release name containing MULTi/DUAL/DUBBED/Ita.Eng style tags is
# rejected via a custom format scored at -10000.
# Usage: apply_english_language_filter <arr_url> <api_key> <profile_id>
apply_english_language_filter() {
    local arr_url="$1" api_key="$2" profile_id="$3"
    local cf_name="Reject Multi-Language"
    local cf_regex='\b(MULTi|MULTI|DUAL|DUBBED|iTA-ENG|ITA\.ENG|ENG\.ITA|Ita\.Eng|Eng\.Ita|Fra\.Eng|Eng\.Fra|Esp\.Eng|Eng\.Esp|MULTi-[A-Za-z]+)\b'

    log_info "Installing English language filter on profile $profile_id..."

    # Create/update the custom format.
    local existing_cf cf_id cf_payload resp
    existing_cf=$(api_get "$arr_url/customformat" "$api_key" || echo "[]")
    cf_id=$(echo "$existing_cf" | jq -r --arg n "$cf_name" '.[] | select(.name == $n) | .id // empty')

    cf_payload=$(jq -n --arg name "$cf_name" --arg regex "$cf_regex" '{
        "name": $name,
        "includeCustomFormatWhenRenaming": false,
        "specifications": [{
            "name": "Multi-language tag regex",
            "implementation": "ReleaseTitleSpecification",
            "negate": false, "required": true,
            "fields": [{"name": "value", "value": $regex}]
        }]
    }')

    if [[ -z "$cf_id" ]]; then
        resp=$(api_post "$arr_url/customformat" "$api_key" "$cf_payload" || echo "{}")
        cf_id=$(echo "$resp" | jq -r '.id // empty')
        if [[ -z "$cf_id" ]]; then
            log_warn "Could not create custom format — response: $(echo "$resp" | jq -c '.')"
            return 1
        fi
        log_success "Created custom format '$cf_name' (id $cf_id)"
    else
        cf_payload=$(echo "$cf_payload" | jq --arg id "$cf_id" '{id: ($id | tonumber)} + .')
        api_put "$arr_url/customformat/$cf_id" "$api_key" "$cf_payload" > /dev/null
        log_info "Updated existing custom format '$cf_name' (id $cf_id)"
    fi

    # Patch the profile.
    local profile patched
    profile=$(api_get "$arr_url/qualityprofile/$profile_id" "$api_key" || echo "{}")
    if [[ -z "$profile" || "$profile" == "{}" ]]; then
        log_warn "Could not fetch profile $profile_id"
        return 1
    fi

    patched=$(echo "$profile" | jq --argjson cf_id "$cf_id" --arg cf_name "$cf_name" '
        .language = {"id": 1, "name": "English"}
        | .minFormatScore = -9999
        | .formatItems = (
            (if .formatItems then
                [.formatItems[] | if .format == $cf_id then (.score = -10000) else . end]
             else [] end)
            | if any(.format == $cf_id) then .
              else . + [{"format": $cf_id, "name": $cf_name, "score": -10000}]
              end
        )
    ')

    resp=$(api_put "$arr_url/qualityprofile/$profile_id" "$api_key" "$patched" || echo "{}")
    if echo "$resp" | jq -e '.id' > /dev/null 2>&1; then
        log_success "Profile language set to English + multi-language releases rejected"
        return 0
    fi
    log_warn "Could not update profile — response: $(echo "$resp" | jq -c '.')"
    return 1
}
