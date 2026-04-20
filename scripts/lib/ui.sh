#!/bin/bash
# Clack-style interactive UI for start.sh and mode handlers.
# (Tag-style log_info/log_success live in log.sh; these two coexist.)

# ─── Colors & tokens ─────────────────────────────────────────────────────────
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly MAGENTA='\033[0;35m'
readonly CYAN='\033[0;36m'
readonly DIM='\033[2m'
readonly BOLD='\033[1m'
readonly NC='\033[0m'

readonly S_BAR="${DIM}│${NC}"
readonly S_BAR_END="${DIM}└${NC}"
readonly S_STEP="${CYAN}◆${NC}"
readonly S_STEP_DONE="${DIM}◇${NC}"
readonly S_INFO="${DIM}●${NC}"
readonly S_RADIO_ON="${CYAN}●${NC}"
readonly S_RADIO_OFF="${DIM}○${NC}"

header()  { echo -e "${S_BAR}"; echo -e "${S_STEP}  ${BOLD}$1${NC}"; }
success() { echo -e "${S_BAR}  ${GREEN}✓${NC} $1"; }
error()   { echo -e "${S_BAR}  ${RED}✗${NC} $1"; }
info()    { echo -e "${S_BAR}  ${DIM}$1${NC}"; }
warn()    { echo -e "${S_BAR}  ${YELLOW}!${NC} $1"; }
bar()     { echo -e "${S_BAR}"; }

# Inline spinner that tracks a background PID and wipes itself on exit.
spinner() {
    local pid=$1 task=$2 i=0
    local spin=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )
    while kill -0 "$pid" 2>/dev/null; do
        printf "\r${S_BAR}  ${CYAN}${spin[$((i % 10))]}${NC} $task"
        i=$((i + 1))
        sleep 0.1
    done
    printf "\r\033[2K"
}
