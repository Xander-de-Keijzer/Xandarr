#!/bin/bash
#
# Xandarr — interactive launcher. Everything real lives under scripts/;
# this file only shows the menu and dispatches to the selected mode.
#
#     bash start.sh                 → menu
#     bash start.sh setup           → skip menu, run Setup directly
#     bash start.sh quick-setup     → Quick Setup (paste credentials)
#     bash start.sh reconfigure     → add/remove optional services
#     bash start.sh recovery        → detect + fix issues
#     bash start.sh manual          → run a single configure script

set -e

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_DIR"

# shellcheck disable=SC1091
source "${REPO_DIR}/scripts/lib/all.sh"
# shellcheck disable=SC1091
source "${REPO_DIR}/scripts/validate/prereqs.sh"

run_mode() {
    local mode_file="${REPO_DIR}/scripts/modes/${1}.sh"
    if [ ! -f "$mode_file" ]; then
        error "Unknown mode: $1"
        exit 1
    fi
    exec bash "$mode_file"
}

show_menu() {
    clear
    echo ""
    echo -e "  ${CYAN}${BOLD}Xandarr${NC}"
    echo -e "  ${DIM}streaming media server${NC}"
    echo ""
    echo -e "${DIM}┌${NC}"

    check_prerequisites

    header "What would you like to do?"
    echo -e "${S_BAR}"
    echo -e "${S_BAR}  ${DIM}1.${NC} Setup         ${DIM}fresh installation${NC}"
    echo -e "${S_BAR}  ${DIM}2.${NC} Quick Setup   ${DIM}paste credentials, use sensible defaults${NC}"
    echo -e "${S_BAR}  ${DIM}3.${NC} Reconfigure   ${DIM}add or remove optional services${NC}"
    echo -e "${S_BAR}  ${DIM}4.${NC} Recovery      ${DIM}detect and fix issues${NC}"
    echo -e "${S_BAR}  ${DIM}5.${NC} Manual        ${DIM}run a configuration script${NC}"

    local choice
    choice=$(prompt "Select" "1")
    case "$choice" in
        1) run_mode setup        ;;
        2) run_mode quick-setup  ;;
        3) run_mode reconfigure  ;;
        4) run_mode recovery     ;;
        5) run_mode manual       ;;
        *) run_mode setup        ;;
    esac
}

# Allow `bash start.sh <mode>` to skip the menu (useful for scripting).
if [ -n "${1:-}" ]; then
    run_mode "$1"
else
    show_menu
fi
