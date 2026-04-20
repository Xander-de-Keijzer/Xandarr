#!/bin/sh
# Self-mount pattern: start Decypharr in the background so its WebDAV comes
# up on :8282, then rclone-mount that same WebDAV at /mnt/zurg. The WebDAV
# presents a unified `/__all__/` view of Zurg's debrid content + Decypharr's
# NNTP-streamed NZBs, so the symlink worker (which polls
# $mount_path/__all__/{release}) resolves both debrid and usenet grabs.
set -e

mkdir -p /mnt/zurg

echo "[rclone-entry] starting decypharr in background ..."
/entrypoint.sh "$@" &
DECYPHARR_PID=$!

echo "[rclone-entry] waiting for decypharr on :8282 ..."
ready=0
for i in $(seq 1 120); do
    # Decypharr's root serves an HTML UI; that returning 200 means the
    # HTTP server (and thus /webdav/) is up.
    if wget -q -O /dev/null http://localhost:8282/ 2>/dev/null; then
        echo "[rclone-entry] decypharr ready after ${i}s"
        ready=1
        break
    fi
    # Bail early if decypharr died
    if ! kill -0 "$DECYPHARR_PID" 2>/dev/null; then
        echo "[rclone-entry] ERROR: decypharr exited before webdav came up"
        wait "$DECYPHARR_PID"
        exit 1
    fi
    sleep 1
done

if [ "$ready" != "1" ]; then
    echo "[rclone-entry] ERROR: decypharr webdav did not come up within 120s"
    kill "$DECYPHARR_PID" 2>/dev/null || true
    exit 1
fi

echo "[rclone-entry] mounting zurg: (decypharr webdav) → /mnt/zurg ..."
rclone mount zurg: /mnt/zurg \
  --config=/etc/rclone.conf \
  --allow-other \
  --allow-non-empty \
  --uid=1000 --gid=1000 --umask=002 \
  --async-read=true \
  --dir-cache-time=10s \
  --vfs-cache-mode=off \
  --buffer-size=64M \
  --daemon \
  --log-level=INFO

for i in 1 2 3 4 5 6 7 8 9 10; do
    if mountpoint -q /mnt/zurg 2>/dev/null; then
        echo "[rclone-entry] mount ready after ${i}s"
        break
    fi
    sleep 1
done

ls /mnt/zurg >/dev/null 2>&1 \
  && echo "[rclone-entry] /mnt/zurg populated: $(ls /mnt/zurg | tr '\n' ' ')" \
  || echo "[rclone-entry] WARN: /mnt/zurg empty or not mounted"

# Hand control to the decypharr process; container lifecycle == decypharr lifecycle
wait "$DECYPHARR_PID"
