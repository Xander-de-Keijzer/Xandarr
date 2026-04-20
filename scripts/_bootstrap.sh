#!/bin/bash
# Single entry-point sourced by start.sh and every mode handler. Pulls in
# the whole helper toolkit (lib/*, validate/*, generate/*, lifecycle/*),
# chdir's to the repo root, and exports SCRIPT_DIR pointing there so code
# that reads SCRIPT_DIR/../.env (configure scripts etc.) keeps working.
#
# Usage from a script that lives under scripts/modes/:
#
#     source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_bootstrap.sh"
#
# The bootstrap sources files in a safe order so later modules can assume
# earlier primitives (ui colors, log_*, api_*, env helpers) are present.

_BOOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${_BOOT_DIR}/.." && pwd)"
export REPO_DIR
# NOTE: we intentionally don't touch SCRIPT_DIR — each caller sets it to
# its own directory. All shared helpers (migrate_zilean_db, generators,
# configure scripts) should use REPO_DIR for repo-relative paths.
cd "$REPO_DIR"

# shellcheck disable=SC1091
source "${_BOOT_DIR}/lib/all.sh"

# Each subdir contains single-purpose .sh files that define one function.
# Source them all so callers can use the names directly.
for _f in "${_BOOT_DIR}"/validate/*.sh \
          "${_BOOT_DIR}"/generate/*.sh \
          "${_BOOT_DIR}"/lifecycle/*.sh; do
    # shellcheck disable=SC1090
    [ -f "$_f" ] && source "$_f"
done

unset _BOOT_DIR _f
