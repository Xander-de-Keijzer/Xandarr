#!/bin/bash
# Write the repo-root .env from the variables set during a setup mode.
# All referenced shell vars (TIMEZONE, PUID, PGID, EWEKA_USERNAME, ...) must
# be exported or set by the caller before invoking.

generate_env_file() {
    cat > .env << EOF
# Xandarr Configuration
# Generated on: $(date)

# System
TZ=$TIMEZONE
PUID=$PUID
PGID=$PGID
DNS_PRIMARY=$DNS1
DNS_SECONDARY=$DNS2

# Quality
QUALITY_PRESET=$QUALITY_PRESET
MAX_RESOLUTION=$MAX_RESOLUTION

# Compose Profiles (jellyfin, plex, lidarr, readarr, whisparr, cloudflared)
COMPOSE_PROFILES=${COMPOSE_PROFILES}${EXTRA_ARR_PROFILES}

# Sources — which backends Xandarr grabs from, and in which order
SOURCES=${SOURCES:-usenet,debrid}
PRIMARY_SOURCE=${PRIMARY_SOURCE:-usenet}
USENET_PROVIDERS=${USENET_PROVIDERS:-eweka}
USENET_INDEXERS=${USENET_INDEXERS:-nzbfinder}
DEBRID_PROVIDERS=${DEBRID_PROVIDERS:-realdebrid}

# Usenet (Eweka + NZB Finder)
EWEKA_USER=$EWEKA_USERNAME
EWEKA_PASS=$EWEKA_PASSWORD
NZBFINDER_API_KEY=$NZBFINDER_API_KEY

# Real-Debrid
RD_API_TOKEN=$RD_API_TOKEN

# Plex (if enabled)
PLEX_CLAIM=${PLEX_CLAIM:-}

# Cloudflare Tunnel (if enabled)
CLOUDFLARE_TUNNEL_TOKEN=${TUNNEL_TOKEN:-}
BASE_DOMAIN=${BASE_DOMAIN:-}

# Database
ZILEAN_DB_PASS=$ZILEAN_DB_PASS

# Image Tags (arm64 compatibility)
READARR_TAG=$READARR_TAG

# Paths
MEDIA_PATH=$LIBRARY_PATH

# Port Mappings
JELLYFIN_PORT=8096
PLEX_PORT=32400
JELLYSEERR_PORT=5055
SABNZBD_PORT=8080
RADARR_PORT=7878
SONARR_PORT=8989
PROWLARR_PORT=9696
DECYPHARR_PORT=8282
NEUTARR_PORT=9705
LIDARR_PORT=8686
READARR_PORT=8787
WHISPARR_PORT=6969

# API Keys (extracted after boot)
SONARR_API_KEY=
RADARR_API_KEY=
PROWLARR_API_KEY=
SABNZBD_API_KEY=
LIDARR_API_KEY=
READARR_API_KEY=
WHISPARR_API_KEY=
EOF
}
