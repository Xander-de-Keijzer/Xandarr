#!/bin/bash
# Cold-start the stack: wipe stale containers, build + pull images, wait
# until the core services report healthy, then patch SABnzbd's host
# whitelist so configure scripts can talk to it from the host.

boot_services() {
    header "Starting Services"

    info "Cleaning up conflicting containers (if any)..."
    docker compose down --remove-orphans > /dev/null 2>&1 || true
    for ctr in $(docker ps -a --format '{{.Names}}' 2>/dev/null | grep -E '^(xandarr-|xm-)' || true); do
        docker rm -f "$ctr" > /dev/null 2>&1 || true
    done

    mkdir -p data/downloads data/library

    info "Building custom images (plex + jellyfin with rclone), pulling others..."
    docker compose up -d --build > /tmp/docker_compose.log 2>&1 &
    local docker_pid=$!
    spinner "$docker_pid" "Building + pulling images and starting containers"
    local compose_rc=0
    wait "$docker_pid" || compose_rc=$?

    if [ $compose_rc -ne 0 ]; then
        bar
        error "Docker Compose failed (exit code $compose_rc)"
        info "Last lines from log:"
        tail -5 /tmp/docker_compose.log | while IFS= read -r line; do info "$line"; done
        exit 1
    fi
    success "Containers started"

    header "Waiting for Services to be Healthy"
    info "Waiting for all services to initialize (this may take 2-3 minutes)..."

    local max_attempts=180 attempt=0 healthy
    local spin=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )
    while [ $attempt -lt $max_attempts ]; do
        healthy=0
        docker compose ps | grep -q "sabnzbd.*healthy" && healthy=$((healthy + 1))
        docker compose ps | grep -q "radarr.*healthy"  && healthy=$((healthy + 1))
        docker compose ps | grep -q "sonarr.*healthy"  && healthy=$((healthy + 1))
        printf "\r${S_BAR}  ${CYAN}${spin[$((attempt % 10))]}${NC} Health check: $healthy/5 services healthy"
        [ $healthy -ge 3 ] && { printf "\r\033[2K"; break; }
        sleep 2
        attempt=$((attempt + 1))
    done
    success "Services are ready"

    # SABnzbd rejects API requests from unknown hosts. When our configure
    # scripts run on the host and hit the published port, SABnzbd sees the
    # Docker gateway IP and 401s. Whitelist localhost/sabnzbd to fix that.
    if docker compose exec -T sabnzbd test -f /config/sabnzbd.ini 2>/dev/null; then
        docker compose exec -T sabnzbd sed -i \
            's/^host_whitelist =.*/host_whitelist = localhost, sabnzbd,/' \
            /config/sabnzbd.ini 2>/dev/null
        docker compose exec -T sabnzbd sed -i \
            's/^inet_exposure =.*/inet_exposure = 4/' \
            /config/sabnzbd.ini 2>/dev/null
        docker compose restart sabnzbd > /dev/null 2>&1 &
        info "Configured SABnzbd API access"
    fi
}
