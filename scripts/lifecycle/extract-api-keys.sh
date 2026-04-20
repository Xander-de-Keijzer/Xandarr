#!/bin/bash
# Read the *arr and SABnzbd API keys out of the running containers' config
# files and patch them into the repo's .env so configure/*.sh can use them.

extract_api_keys() {
    header "Extracting API Keys from Services"

    _read_arr_key() {
        # Shared extractor for *arr apps using config.xml/<ApiKey>.
        docker compose exec -T "$1" cat /config/config.xml 2>/dev/null \
            | sed -n 's/.*<ApiKey>\([^<]*\)<.*/\1/p' || echo ""
    }

    _patch_env() {
        # $1=env key, $2=value; skip silently if value is empty so that
        # optional services (readarr/whisparr/etc. whose container may not
        # be up yet) don't abort the surrounding `set -e` script.
        if [ -n "$2" ]; then
            sedi "s/${1}=.*/${1}=${2}/" .env
            success "Extracted ${1%_API_KEY} API key"
        fi
        return 0
    }

    _patch_env SONARR_API_KEY   "$(_read_arr_key sonarr)"
    _patch_env RADARR_API_KEY   "$(_read_arr_key radarr)"
    _patch_env PROWLARR_API_KEY "$(_read_arr_key prowlarr)"
    _patch_env LIDARR_API_KEY   "$(_read_arr_key lidarr)"
    _patch_env READARR_API_KEY  "$(_read_arr_key readarr)"
    _patch_env WHISPARR_API_KEY "$(_read_arr_key whisparr)"

    local sab_key
    sab_key=$(docker compose exec -T sabnzbd grep "^api_key" /config/sabnzbd.ini 2>/dev/null \
        | cut -d'=' -f2 | tr -d ' ' || echo "")
    _patch_env SABNZBD_API_KEY  "$sab_key"
}
