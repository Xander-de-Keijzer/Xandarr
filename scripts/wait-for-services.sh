#!/bin/bash
# Wait for all Xandarr services to be ready
# Polls health check endpoints and displays progress

set -euo pipefail

# Get script directory and source lib
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib.sh"

# Service health check definitions
# Format: service_name|port|health_endpoint
declare -a SERVICES=(
    "Sonarr|8989|/ping"
    "Radarr|7878|/ping"
    "Prowlarr|9696|/ping"
    "SABnzbd|8080|/api?mode=version"
    "Zilean|8181|/healthchecks/ping"
)

# Configuration
readonly TIMEOUT_SECONDS=120
readonly CHECK_INTERVAL=2
declare -A service_ready

# Initialize service ready status
for service_def in "${SERVICES[@]}"; do
    service_name="${service_def%%|*}"
    service_ready[$service_name]=0
done

# Function to check a single service
check_service() {
    local service_name="$1"
    local port="$2"
    local endpoint="$3"
    local url="http://localhost:${port}${endpoint}"

    if curl -sf "$url" > /dev/null 2>&1; then
        return 0
    fi
    return 1
}

# Function to display status bar
display_status() {
    local ready_count=0
    local total_count=${#SERVICES[@]}

    for service_def in "${SERVICES[@]}"; do
        service_name="${service_def%%|*}"
        if [[ ${service_ready[$service_name]} -eq 1 ]]; then
            ready_count=$((ready_count + 1))
        fi
    done

    local progress=$((ready_count * 100 / total_count))
    printf "\r${BLUE}[Status]${NC} Services ready: %d/%d (%d%%) " "$ready_count" "$total_count" "$progress"
}

# Function to display detailed service status
display_services() {
    echo ""
    echo -e "${BLUE}Service Status:${NC}"
    for service_def in "${SERVICES[@]}"; do
        service_name="${service_def%%|*}"
        if [[ ${service_ready[$service_name]} -eq 1 ]]; then
            echo -e "  ${GREEN}✓${NC} $service_name"
        else
            echo -e "  ${RED}✗${NC} $service_name"
        fi
    done
}

# Main wait loop
log_info "Starting service health checks (timeout: ${TIMEOUT_SECONDS}s)..."
echo ""

start_time=$(date +%s)
all_ready=0

while true; do
    current_time=$(date +%s)
    elapsed=$((current_time - start_time))

    # Check each service
    for service_def in "${SERVICES[@]}"; do
        service_name="${service_def%%|*}"
        port="${service_def#*|}"
        port="${port%%|*}"
        endpoint="${service_def##*|}"

        if [[ ${service_ready[$service_name]} -eq 0 ]]; then
            if check_service "$service_name" "$port" "$endpoint"; then
                service_ready[$service_name]=1
                log_success "$service_name is ready"
            fi
        fi
    done

    # Check if all services are ready
    all_ready=1
    for service_def in "${SERVICES[@]}"; do
        service_name="${service_def%%|*}"
        if [[ ${service_ready[$service_name]} -eq 0 ]]; then
            all_ready=0
            break
        fi
    done

    if [[ $all_ready -eq 1 ]]; then
        display_status
        echo ""
        echo -e "${GREEN}✓ All services are ready!${NC}"
        display_services
        exit 0
    fi

    # Check timeout
    if [[ $elapsed -ge $TIMEOUT_SECONDS ]]; then
        echo ""
        log_error "Timeout waiting for services after ${TIMEOUT_SECONDS}s"
        display_services
        exit 1
    fi

    # Display progress
    display_status

    sleep $CHECK_INTERVAL
done
