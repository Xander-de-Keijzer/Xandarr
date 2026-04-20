#!/bin/bash
# Write config/zurg/config.yml (zurg-testing). Needs RD_API_TOKEN set.

generate_zurg_config() {
    mkdir -p config/zurg
    cat > config/zurg/config.yml << EOF
# Zurg configuration version
zurg: v1
token: $RD_API_TOKEN

host: "[::]"
port: 9999

concurrent_workers: 20
check_for_changes_every_secs: 15
enable_repair: true
auto_delete_rar_torrents: false

on_library_update: |
  for arg in "\$@"
  do
      echo "detected update on: \$arg"
  done

directories:
  shows:
    group: media
    group_order: 20
    filters:
      - has_episodes: true

  movies:
    group: media
    group_order: 30
    only_show_the_biggest_file: true
    filters:
      - regex: /.*/
EOF
}
