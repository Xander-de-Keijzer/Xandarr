#!/bin/bash
# Write config/rclone/rclone.conf. The "zurg" remote actually points at
# Decypharr's WebDAV — Decypharr aggregates Zurg's debrid content AND its
# own NNTP-streamed NZBs into a single /__all__/ view. Decypharr's symlink
# action polls that view to resolve both debrid and usenet grabs. The same
# remote is mounted by Decypharr (self-mount), Plex, Jellyfin and the *arrs.

generate_rclone_config() {
    mkdir -p config/rclone
    cat > config/rclone/rclone.conf << 'EOF'
[zurg]
type = webdav
url = http://decypharr:8282/webdav/
vendor = other
EOF
}
