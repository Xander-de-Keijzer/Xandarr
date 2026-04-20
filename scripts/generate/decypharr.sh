#!/bin/bash
# Minimal bootstrap config so Decypharr can start before configure-decypharr.sh
# rewrites it with the full debrid/usenet/arr setup. Schema matches
# https://github.com/sirrobot01/decypharr internal/config (symlink mode).

generate_decypharr_config() {
    mkdir -p config/decypharr
    cat > config/decypharr/config.json << 'EOF'
{
  "bind_address": "0.0.0.0",
  "port": "8282",
  "url_base": "/",
  "log_level": "info",
  "use_auth": false,
  "debrids": [],
  "usenet": {},
  "arrs": [],
  "categories": ["sonarr", "radarr"],
  "app_url": "http://decypharr:8282",
  "download_folder": "/downloads",
  "default_download_action": "symlink",
  "folder_naming": "original_no_ext",
  "mount": {
    "type": "none",
    "mount_path": "/mnt/zurg"
  },
  "refresh_interval": "30s",
  "max_downloads": 5,
  "retries": 3
}
EOF
}
