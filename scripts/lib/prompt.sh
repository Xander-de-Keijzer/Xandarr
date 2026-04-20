#!/bin/bash
# Interactive prompts (text, password, multi-select) used by setup modes.
# Requires ui.sh to be sourced first (uses S_BAR, S_STEP, BOLD, DIM, CYAN).

# Text input. prints to stdout, prompt on stderr. Returns default on empty.
# Usage: result=$(prompt "Timezone" "Europe/Amsterdam")
prompt() {
    local question=$1 default=$2 response
    echo -e "${S_BAR}" >&2
    if [ -z "$default" ]; then
        read -p "$(echo -e "${S_STEP}  ${BOLD}${question}${NC}${DIM} › ${NC}")" response
    else
        read -p "$(echo -e "${S_STEP}  ${BOLD}${question}${NC} ${DIM}(${default})${NC}${DIM} › ${NC}")" response
        response="${response:-$default}"
    fi
    echo "$response"
}

# Password input (hidden). Same return contract as prompt.
prompt_password() {
    local question=$1 response
    echo -e "${S_BAR}" >&2
    read -sp "$(echo -e "${S_STEP}  ${BOLD}${question}${NC}${DIM} › ${NC}")" response
    echo "" >&2
    echo "$response"
}

# Whether a command exists on PATH.
command_exists() { command -v "$1" >/dev/null 2>&1; }

# Interactive multi-select (arrow keys + space). Writes comma-separated
# selected keys into the global MULTISELECT_RESULT.
# Usage: multiselect "Title" "key:Label:Description:default" ...
multiselect() {
    local title=$1; shift
    local items=("$@") count=${#items[@]} cursor=0 redraw=0
    local -a sel_state keys labels descs
    local _key _label _desc _default _input i

    for i in "${!items[@]}"; do
        IFS=':' read -r _key _label _desc _default <<< "${items[$i]}"
        keys[$i]="$_key"
        labels[$i]="$_label"
        descs[$i]="$_desc"
        sel_state[$i]="${_default:-0}"
    done

    echo -e "${S_BAR}" >&2
    echo -e "${S_STEP}  ${BOLD}${title}${NC}" >&2
    echo -e "${S_BAR}  ${DIM}↑/↓ navigate · space toggle · enter confirm${NC}" >&2

    _draw_multiselect() {
        [[ $redraw -eq 1 ]] && echo -ne "\033[${count}A" >&2
        local i check lbl pad
        for i in "${!keys[@]}"; do
            if [[ ${sel_state[$i]} -eq 1 ]]; then
                check="${CYAN}■${NC}"
            else
                check="${DIM}□${NC}"
            fi
            lbl="${labels[$i]}"
            pad=$((14 - ${#lbl}))
            [[ $pad -gt 0 ]] && lbl="${lbl}$(printf '%*s' "$pad" '')"
            if [[ $i -eq $cursor ]]; then
                echo -e "\033[2K${S_BAR}  ${check} ${BOLD}${lbl}${NC}${DIM}${descs[$i]}${NC}" >&2
            else
                echo -e "\033[2K${S_BAR}  ${check} ${DIM}${lbl}${descs[$i]}${NC}" >&2
            fi
        done
        redraw=1
    }

    tput civis 2>/dev/null >&2
    _draw_multiselect

    while true; do
        IFS= read -rsn1 _input
        case "$_input" in
            $'\x1b')
                read -rsn2 _input
                case "$_input" in
                    '[A') [[ $cursor -gt 0 ]] && cursor=$((cursor - 1)) ;;
                    '[B') [[ $cursor -lt $((count - 1)) ]] && cursor=$((cursor + 1)) ;;
                esac ;;
            ' ')
                if [[ ${sel_state[$cursor]} -eq 1 ]]; then
                    sel_state[$cursor]=0
                else
                    sel_state[$cursor]=1
                fi ;;
            '')
                break ;;
        esac
        _draw_multiselect
    done

    tput cnorm 2>/dev/null >&2

    MULTISELECT_RESULT=""
    for i in "${!keys[@]}"; do
        if [[ ${sel_state[$i]} -eq 1 ]]; then
            [[ -n "$MULTISELECT_RESULT" ]] && MULTISELECT_RESULT+=","
            MULTISELECT_RESULT+="${keys[$i]}"
        fi
    done
}
