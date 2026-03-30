#!/bin/bash
# Post-Backup Script for Duplicati
# Starts all previously stopped containers in parallel.

# --- Configuration ---
FOLDER="/config/scripts"
FILE="$FOLDER/running_containers.txt"
LOG="$FOLDER/debug_post.log"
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

# Function for error messages (We do NOT abort completely here, 
# because we want to try starting as many containers as possible)
log_error() {
    echo "LOG:ERROR $1"
    echo "$(date '+%Y-%m-%d %H:%M:%S') - ERROR: $1" >> "$LOG"
}

log "--- Start Post-Script ---"

if [ -s "$FILE" ]; then # -s checks if file exists AND is not empty
    # Count the number of containers
    COUNT=$(wc -w < "$FILE")
    log "Found containers to start in $FILE: $COUNT"
    
    log "Starting parallel starting of containers..."
    
    # Store PIDs of subshells in this array
    PIDS=()
    
    # Read IDs directly into a loop
    for ID in $(cat "$FILE"); do
        # Subshell for parallel execution
        (
            log "Sending start signal to $ID..."
            RESPONSE=$(curl -s -w "\n%{http_code}" -X POST --unix-socket /var/run/docker.sock "http://localhost/containers/$ID/start")
            HTTP_CODE=$(echo "$RESPONSE" | tail -n1)
            BODY=$(echo "$RESPONSE" | sed '$d')
            
            # 204 (No Content) is Docker API standard for Start Success
            # 304 (Not Modified) is already started
            if [ "$HTTP_CODE" -eq 204 ] || [ "$HTTP_CODE" -eq 304 ]; then
                log "Container $ID started successfully."
                exit 0
            else
                log_error "ERROR starting $ID. HTTP-Code: $HTTP_CODE. Response: $BODY"
                exit 1
            fi
        ) &
        PIDS+=($!)
    done
    
    log "Waiting for all start commands to complete..."
    
    # Collect exit status of subshells
    HAS_ERROR=0
    for PID in "${PIDS[@]}"; do
        wait $PID || HAS_ERROR=1
    done
    
    if [ $HAS_ERROR -ne 0 ]; then
        log_error "Warning: At least one container could not be started. Please check!"
    else
        log "All selected containers were successfully started."
    fi
    
    # Archive the file
    ARCHIVE_FILE="$FILE.old"
    mv "$FILE" "$ARCHIVE_FILE"
    if [ $? -eq 0 ]; then
        log "File successfully archived to $ARCHIVE_FILE."
    else
        log_error "Could not archive $FILE."
    fi
else
    log "No IDs to start found or file empty."
fi

log "--- End Post-Script ---"
exit 0
