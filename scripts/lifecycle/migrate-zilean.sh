#!/bin/bash
# Optional Zilean DB migration. Scans every docker volume on the host for
# zilean-looking names (any project prefix), lets the user pick one, and
# copies the data into the volumes this project will use. Skips silently
# if nothing is found.

migrate_zilean_db() {
    header "Zilean Database Migration"

    # Docker Compose v2 project name = directory basename, lowercased,
    # with non-[a-z0-9_-] stripped.
    local project_name
    project_name=$(basename "$REPO_DIR" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]//g')
    local new_db_vol="${project_name}_zilean_db"
    local new_data_vol="${project_name}_zilean_data"

    # Group volumes by prefix. Matches both `{project}_zilean_db` and
    # bare `zilean_db` / `zilean-db` volume names.
    local -a prefix_list=() db_list=() data_list=()
    local vol prefix kind idx i

    while IFS= read -r vol; do
        [[ -z "$vol" ]] && continue
        prefix=""
        kind=""
        if [[ "$vol" =~ ^(.+)_zilean_(db|data)$ ]]; then
            prefix="${BASH_REMATCH[1]}"; kind="${BASH_REMATCH[2]}"
        elif [[ "$vol" =~ ^(.+)-zilean-(db|data)$ ]]; then
            prefix="${BASH_REMATCH[1]}"; kind="${BASH_REMATCH[2]}"
        elif [[ "$vol" =~ ^zilean[-_](db|data)$ ]]; then
            prefix="(standalone)"; kind="${BASH_REMATCH[1]}"
        else
            continue
        fi

        # Skip our own target volumes so self-migration can't happen.
        [[ "$vol" == "$new_db_vol" || "$vol" == "$new_data_vol" ]] && continue

        idx=-1
        for i in "${!prefix_list[@]}"; do
            [[ "${prefix_list[$i]}" == "$prefix" ]] && idx=$i && break
        done
        if [[ $idx -lt 0 ]]; then
            prefix_list+=("$prefix"); db_list+=(""); data_list+=("")
            idx=$((${#prefix_list[@]} - 1))
        fi

        if [[ "$kind" == "db" ]]; then
            db_list[$idx]="$vol"
        else
            data_list[$idx]="$vol"
        fi
    done < <(docker volume ls --format '{{.Name}}' 2>/dev/null)

    local count=${#prefix_list[@]}
    if [[ $count -eq 0 ]]; then
        info "No existing Zilean database volumes found on this system"
        info "A fresh Zilean database will be created (initial indexing may take a while)"
        return 0
    fi

    local chosen_idx=-1

    if [[ $count -eq 1 ]]; then
        info "Found one existing Zilean database:"
        info "  Project: ${prefix_list[0]}"
        [[ -n "${db_list[0]}"   ]] && info "    db   volume: ${db_list[0]}"
        [[ -n "${data_list[0]}" ]] && info "    data volume: ${data_list[0]}"
        bar
        local yn
        yn=$(prompt "Migrate this database to the new stack? (y/n)" "y")
        if [[ "$yn" == "y" || "$yn" == "Y" ]]; then
            chosen_idx=0
        else
            info "Skipping migration — a fresh database will be created"
            return 0
        fi
    else
        info "Found $count existing Zilean database candidates on this system:"
        echo -e "${S_BAR}"
        for i in "${!prefix_list[@]}"; do
            local num=$((i + 1)) pad="" parts=""
            [[ $num -lt 10 ]] && pad=" "
            [[ -n "${db_list[$i]}" ]]   && parts="db"
            [[ -n "${data_list[$i]}" ]] && parts="${parts:+$parts + }data"
            echo -e "${S_BAR}  ${DIM}${pad}${num}.${NC} ${BOLD}${prefix_list[$i]}${NC} ${DIM}(${parts})${NC}"
        done
        local skip_num=$((count + 1))
        echo -e "${S_BAR}  ${DIM} ${skip_num}.${NC} ${DIM}Skip — create fresh database${NC}"

        local choice
        choice=$(prompt "Select which database to migrate" "1")

        if [[ "$choice" == "$skip_num" ]]; then
            info "Skipping migration — a fresh database will be created"
            return 0
        fi
        if ! [[ "$choice" =~ ^[0-9]+$ ]] || [[ $choice -lt 1 || $choice -gt $count ]]; then
            warn "Invalid selection — skipping migration"
            return 0
        fi
        chosen_idx=$((choice - 1))
    fi

    local src_prefix="${prefix_list[$chosen_idx]}"
    local src_db="${db_list[$chosen_idx]}"
    local src_data="${data_list[$chosen_idx]}"

    info "Migrating ${src_prefix} → ${project_name}"

    _copy_volume() {
        local src="$1" dest="$2" label="$3"
        if [[ -z "$src" ]]; then
            info "Source has no ${label} volume — ${label} will initialise fresh"
            return 0
        fi

        # Refuse to copy a volume that's currently attached to a running
        # container: copying a hot Postgres volume corrupts its WAL, which
        # causes "could not locate a valid checkpoint record" on startup.
        local users
        users=$(docker ps --format '{{.Names}}' --filter "volume=$src" 2>/dev/null)
        if [[ -n "$users" ]]; then
            warn "Volume $src is in use by: $users"
            warn "Skipping ${label} migration to avoid corrupting the source."
            info "Stop those containers and re-run Recovery mode if you want to migrate."
            return 0
        fi

        docker volume create "$dest" > /dev/null 2>&1 || true
        info "Copying ${label} ($src → $dest)..."
        if docker run --rm \
            -v "$src":/source:ro -v "$dest":/dest \
            alpine sh -c "cp -a /source/. /dest/" > /dev/null 2>&1; then
            success "${label} migrated"
        else
            warn "Could not migrate ${label} — will use a fresh one"
        fi
    }

    _copy_volume "$src_db"   "$new_db_vol"   "PostgreSQL data"
    _copy_volume "$src_data" "$new_data_vol" "Zilean app data"

    success "Zilean database migration complete"
}
