#!/bin/bash
# Aggregator — sources every helper in this directory in dependency order.
# Any script (setup mode, configure script, lifecycle step) can just:
#
#     LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"
#     source "$LIB_DIR/all.sh"
#
# or equivalent — and get the whole toolkit.

_XANDARR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Order matters: env + log provide primitives the others use.
source "$_XANDARR_LIB_DIR/ui.sh"       # colors, S_BAR, header/success/info/warn/spinner
source "$_XANDARR_LIB_DIR/log.sh"      # log_info/success/error/warn (tag-style)
source "$_XANDARR_LIB_DIR/prompt.sh"   # prompt, prompt_password, multiselect
source "$_XANDARR_LIB_DIR/env.sh"      # load_env, sedi, generate_random
source "$_XANDARR_LIB_DIR/api.sh"      # api_get/post/put, wait_for_api
source "$_XANDARR_LIB_DIR/quality.sh"  # quality_to_resolution
source "$_XANDARR_LIB_DIR/arr.sh"      # enable_arr_auth, apply_english_language_filter, add_media_server_notifications

unset _XANDARR_LIB_DIR
