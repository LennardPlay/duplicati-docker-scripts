#!/bin/bash
# Pre-Backup Script for Duplicati
# Stops all running containers (except itself and configured exclusions) in parallel.

# --- Configuration ---
FOLDER="/config/scripts"
FILE="$FOLDER/running_containers.txt"
LOG="$FOLDER/debug_pre.log"

# List of container names (as they are called in Docker, including the leading slash),
# that should NOT be stopped.
EXCLUDE_CONTAINERS=("/duplicati")
# ---------------------

# Ensure directory exists
mkdir -p "$FOLDER"

# Function for dual logging: Prints text to stdout (for Duplicati UI) 
# and to the log file. Duplicati parses LOG:INFO, LOG:WARN, LOG:ERROR
log() {
    # Output for Duplicati UI
    echo "LOG:INFO $1"
    # Output for local log file
    echo "$(date '+%Y-%m-%d %H:%M:%S') - INFO: $1" >> "$LOG"
}

log_warn() {
    echo "LOG:WARN $1"
    echo "$(date '+%Y-%m-%d %H:%M:%S') - WARN: $1" >> "$LOG"
}

# Function for error messages and abort
log_error_and_exit() {
    echo "LOG:ERROR $1"
    echo "$(date '+%Y-%m-%d %H:%M:%S') - ERROR: $1" >> "$LOG"
    exit 1
}

log "--- Start Pre-Script ---"

# Determine own container ID
MY_ID=$(cat /etc/hostname | cut -c 1-12)
if [ -z "$MY_ID" ]; then
    log_error_and_exit "Could not determine own container ID from /etc/hostname."
fi
log "Own container ID: $MY_ID"

# Convert bash array to JSON array for jq
EXCLUDE_JSON=$(printf '%s\n' "${EXCLUDE_CONTAINERS[@]}" | jq -R . | jq -s .)

# Query running containers
log "Querying running containers..."
DOCKER_RESPONSE=$(curl -s --unix-socket /var/run/docker.sock http://localhost/containers/json?filters=%7B%22status%22%3A%5B%22running%22%5D%7D)

if [ -z "$DOCKER_RESPONSE" ]; then
    log_error_and_exit "No response from Docker daemon. Is Docker running and socket mounted?"
fi

# Filter IDs using jq
# 1. Ignore own container by ID (startswith)
# 2. Ignore containers whose names are in the EXCLUDE_JSON array
RUNNING=$(echo "$DOCKER_RESPONSE" | jq -r --arg self_id "$MY_ID" --argjson excludes "$EXCLUDE_JSON" '
    .[] | 
    select(.Id | startswith($self_id) | not) | 
    select(any(.Names[]; . as $name | $excludes | index($name)) | not) | 
    .Id')

if [ $? -ne 0 ]; then
    log_error_and_exit "Error parsing Docker response with jq."
fi

if [ -z "$RUNNING" ]; then
    log "No containers to stop found (all relevant ones are already stopped or excluded)."
    > "$FILE"
else
    # Count the number of containers (number of words/IDs in $RUNNING)
    COUNT=$(echo "$RUNNING" | wc -w)
    log "Found containers to stop ($COUNT containers):"
    
    # Write to file (no stdout here, so Duplicati doesn't get confused)
    echo "$RUNNING" >> "$LOG"
    
    # Write to running containers file AND flush buffer
    echo "$RUNNING" > "$FILE"
    sync 
    
    log "Starting parallel stopping of containers..."
    
    # Store PIDs of subshells in this array
    PIDS=()
    
    for ID in $RUNNING; do
        # Subshell for parallel execution
        (
            log "Sending stop signal to $ID..."
            RESPONSE=$(curl -s -w "\n%{http_code}" -X POST --unix-socket /var/run/docker.sock "http://localhost/containers/$ID/stop")
            HTTP_CODE=$(echo "$RESPONSE" | tail -n1)
            BODY=$(echo "$RESPONSE" | sed '$d')
            
            # 204 (No Content) is Docker API standard for Stop Success
            # 304 (Not Modified) is already stopped
            if [ "$HTTP_CODE" -eq 204 ] || [ "$HTTP_CODE" -eq 304 ]; then
                log "Container $ID stopped successfully."
                exit 0
            else
                log_warn "ERROR stopping $ID. HTTP-Code: $HTTP_CODE. Response: $BODY"
                exit 1
            fi
        ) &
        PIDS+=($!)
    done
    
    log "Waiting for all stop commands to complete..."
    
    # Collect exit status of subshells
    HAS_ERROR=0
    for PID in "${PIDS[@]}"; do
        wait $PID || HAS_ERROR=1
    done
    
    if [ $HAS_ERROR -ne 0 ]; then
        log_error_and_exit "At least one container could not be stopped. Aborting Pre-Backup."
    fi
    
    log "All selected containers were successfully stopped."
fi

log "--- End Pre-Script ---"
exit 0
