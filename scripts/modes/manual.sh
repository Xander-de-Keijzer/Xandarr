#!/bin/bash
# Run a single per-service configure script, showing its live output.
set -e
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_bootstrap.sh"

if [ ! -f .env ]; then
    error "No existing configuration found — run Setup first"
    echo -e "${S_BAR_END}"
    exit 1
fi
# shellcheck disable=SC1091
source .env

header "Run Configuration Script"
info "Select a script to run. Services must already be running."

script_keys=(   jellyfin  plex      sabnzbd   decypharr sonarr    radarr    prowlarr  lidarr    readarr   whisparr  jellyseerr neutarr)
script_labels=( Jellyfin  Plex      SABnzbd   Decypharr Sonarr    Radarr    Prowlarr  Lidarr    Readarr   Whisparr  Jellyseerr NeutArr)
script_descs=(
    "media player setup"
    "media player setup"
    "download client config"
    "streaming bridge config"
    "TV show management"
    "movie management"
    "indexer management"
    "music management"
    "book management"
    "adult content management"
    "request interface"
    "missing media hunter"
)

echo -e "${S_BAR}"
for i in "${!script_keys[@]}"; do
    num=$((i + 1)); pad=""
    [[ $num -lt 10 ]] && pad=" "
    echo -e "${S_BAR}  ${DIM}${pad}${num}.${NC} ${script_labels[$i]}$(printf '%*s' $((14 - ${#script_labels[$i]})) '')${DIM}${script_descs[$i]}${NC}"
done

choice=$(prompt "Select" "")
if [[ -z "$choice" ]]; then
    info "No selection made"
    echo -e "${S_BAR_END}"
    exit 0
fi

idx=$((choice - 1))
if [[ $idx -lt 0 || $idx -ge ${#script_keys[@]} ]]; then
    error "Invalid selection"
    echo -e "${S_BAR_END}"
    exit 1
fi

script_file="scripts/configure/${script_keys[$idx]}.sh"
name="${script_labels[$idx]}"
if [ ! -f "$script_file" ]; then
    error "Script not found: $script_file"
    echo -e "${S_BAR_END}"
    exit 1
fi

bar
info "Running $name configuration..."
bar
rc=0
bash "$script_file" || rc=$?
bar
if [[ $rc -eq 0 ]]; then
    success "$name configured successfully"
else
    error "$name configuration failed (exit code $rc)"
fi
echo -e "${S_BAR_END}"
exit $rc
