#!/bin/sh
# Mount zurg via rclone FUSE at /mnt/zurg, then hand off to linuxserver /init.
# Runs as root before linuxserver drops to PUID/PGID. Uses POSIX sh so the
# same script works on both Debian-based (plex/jellyfin) and Alpine-based
# (sonarr/radarr/lidarr/readarr/whisparr) linuxserver images.
set -e

mkdir -p /mnt/zurg

echo "[rclone-entry] mounting zurg: → /mnt/zurg ..."
rclone mount zurg: /mnt/zurg \
  --config=/etc/rclone.conf \
  --allow-other \
  --allow-non-empty \
  --uid=0 --gid=0 --umask=000 \
  --async-read=true \
  --dir-cache-time=10s \
  --vfs-cache-mode=off \
  --buffer-size=64M \
  --daemon \
  --log-level=INFO

# Give FUSE a moment to stabilize
for i in 1 2 3 4 5 6 7 8 9 10; do
  if mountpoint -q /mnt/zurg 2>/dev/null; then
    echo "[rclone-entry] mount ready after ${i}s"
    break
  fi
  sleep 1
done

ls /mnt/zurg >/dev/null 2>&1 && echo "[rclone-entry] /mnt/zurg populated: $(ls /mnt/zurg | tr '\n' ' ')" \
  || echo "[rclone-entry] WARN: /mnt/zurg empty or not mounted"

exec "$@"
