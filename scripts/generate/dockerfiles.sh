#!/bin/bash
# Emit the three Dockerfiles that docker-compose.yml builds on top of:
#   - plex.Dockerfile     — linuxserver/plex + fuse3 + rclone (Debian)
#   - jellyfin.Dockerfile — linuxserver/jellyfin + fuse3 + rclone (Debian)
#   - arr.Dockerfile      — ARG BASE_IMAGE + fuse3 + rclone (Alpine; one
#                           file serves sonarr/radarr/lidarr/readarr/whisparr)
# Media players + *arrs all need an in-container rclone mount so symlinks
# written by Decypharr into /media/ resolve into a real file view of
# Decypharr's WebDAV (zurg + usenet merged).

generate_dockerfiles() {
    mkdir -p dockerfiles

    cat > dockerfiles/plex.Dockerfile << 'EOF'
FROM linuxserver/plex:latest
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends fuse3 rclone ca-certificates \
 && rm -rf /var/lib/apt/lists/*
EOF

    cat > dockerfiles/jellyfin.Dockerfile << 'EOF'
FROM linuxserver/jellyfin:latest
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends fuse3 rclone ca-certificates \
 && rm -rf /var/lib/apt/lists/*
EOF

    cat > dockerfiles/arr.Dockerfile << 'EOF'
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
RUN apk add --no-cache rclone fuse3
EOF
}
