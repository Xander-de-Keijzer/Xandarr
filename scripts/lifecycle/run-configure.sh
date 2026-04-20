#!/bin/bash
# Orchestrate the per-service configure scripts (scripts/configure/*.sh).
# Media players run FIRST so their API tokens are set before *arrs try to
# wire up library-scan notifications.

run_configure_scripts() {
    header "Configuring Services"

    # shellcheck disable=SC1091
    source .env

    local log_dir="/tmp/xandarr-setup"
    mkdir -p "$log_dir"

    # Core scripts always run (order matters: sabnzbd before decypharr before *arrs).
    local scripts=(
        "sabnzbd.sh:SABnzbd"
        "decypharr.sh:Decypharr"
        "sonarr.sh:Sonarr"
        "radarr.sh:Radarr"
        "prowlarr.sh:Prowlarr"
    )

    # Players first (prepends) so the *arrs can reference their tokens.
    if echo "$COMPOSE_PROFILES" | grep -q "jellyfin"; then
        scripts=("jellyfin.sh:Jellyfin" "${scripts[@]}")
    fi
    if echo "$COMPOSE_PROFILES" | grep -q "plex"; then
        scripts=("plex.sh:Plex" "${scripts[@]}")
    fi

    # Optional *arrs (appended — they don't feed anything else).
    echo "$COMPOSE_PROFILES" | grep -q "lidarr"   && scripts+=("lidarr.sh:Lidarr")
    echo "$COMPOSE_PROFILES" | grep -q "readarr"  && scripts+=("readarr.sh:Readarr")
    echo "$COMPOSE_PROFILES" | grep -q "whisparr" && scripts+=("whisparr.sh:Whisparr")

    # Jellyseerr + NeutArr last — depend on *arr configs being in place.
    scripts+=("jellyseerr.sh:Jellyseerr" "neutarr.sh:NeutArr")

    local had_warnings=false entry script name log_file pid rc
    for entry in "${scripts[@]}"; do
        script="${entry%%:*}"
        name="${entry##*:}"
        log_file="$log_dir/$script.log"
        [ ! -f "scripts/configure/$script" ] && continue

        bash "scripts/configure/$script" > "$log_file" 2>&1 &
        pid=$!
        spinner "$pid" "Configuring $name"
        rc=0
        wait "$pid" || rc=$?

        # Decypharr must be restarted after its config is written so the
        # *arrs can add it as a download client.
        if [[ "$script" == "decypharr.sh" && $rc -eq 0 ]]; then
            docker compose restart decypharr > /dev/null 2>&1 || true
            (
                while [ "$(docker inspect --format='{{.State.Health.Status}}' xandarr-decypharr 2>/dev/null)" != "healthy" ]; do
                    sleep 2
                done
            ) &
            spinner $! "Waiting for Decypharr to be healthy"
        fi

        if [ $rc -eq 0 ]; then
            if grep -q "\[WARN\]" "$log_file" 2>/dev/null; then
                warn "$name configured with warnings"
                had_warnings=true
            else
                success "$name configured"
            fi
        else
            error "$name configuration failed"
            had_warnings=true
        fi
    done

    $had_warnings && { bar; info "Logs: $log_dir/"; }
    success "All services configured"
}
