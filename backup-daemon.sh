#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------
# Global variables (will be overridden by config file)
# ------------------------------------------------------------
BACKUP_DEST_DIR=""
BACKUP_INTERVAL_SECONDS=""
RETENTION_COUNT=""
SOURCE_DIRS=()
LOG_FILE="${LOG_FILE:-/var/log/auto-backup.log}"  # from systemd Environment

# ------------------------------------------------------------
# Signal handling for graceful shutdown
# ------------------------------------------------------------
SHUTDOWN_REQUESTED=0
trap 'SHUTDOWN_REQUESTED=1' SIGTERM SIGINT

# ------------------------------------------------------------
# Logging function (writes to both stdout and log file)
# ------------------------------------------------------------
log() {
    local level="$1"
    local message="$2"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $message" | tee -a "$LOG_FILE"
}

# ------------------------------------------------------------
# Load configuration from /etc/auto-backups/backup.conf
# ------------------------------------------------------------
load_config() {
    local config_file="/etc/auto-backups/backup.conf"
    
    if [[ ! -f "$config_file" ]]; then
        log "ERROR" "Config file not found: $config_file"
        exit 1
    fi
    
    SOURCE_DIRS=()
    local in_dirs_section=0
    
    while IFS= read -r line || [[ -n "$line" ]]; do
        # FIRST: Check for DIRS section marker (even though it starts with #)
        if [[ "$line" =~ ^#[[:space:]]*===[[:space:]]*DIRS[[:space:]]*=== ]]; then
            in_dirs_section=1
            continue
        fi
        
        # THEN: Skip other empty lines and comments
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        
        # If we are in DIRS section, treat line as a directory path
        if [[ $in_dirs_section -eq 1 ]]; then
            dir_path=$(echo "$line" | xargs)
            if [[ -n "$dir_path" ]]; then
                SOURCE_DIRS+=("$dir_path")
            fi
            continue
        fi
        
        # Otherwise parse KEY=VALUE pairs (only before DIRS section)
        if [[ "$line" =~ ^[[:space:]]*([A-Z_]+)[[:space:]]*=[[:space:]]*(.+)[[:space:]]*$ ]]; then
            key="${BASH_REMATCH[1]}"
            value="${BASH_REMATCH[2]}"
            case "$key" in
                  BACKUP_DEST_DIR) BACKUP_DEST_DIR="${value//\"/}" ;;
		  BACKUP_INTERVAL_SECONDS) BACKUP_INTERVAL_SECONDS="${value//\"/}" ;;
		  RETENTION_COUNT) RETENTION_COUNT="${value//\"/}" ;;
		  *) log "WARNING" "Unknown config key: $key" ;;
            esac
	    log "INFO" "BACKUP_DEST_DIR raw: '$BACKUP_DEST_DIR'"
        fi
    done < "$config_file"
    
    # Validation remains the same...
    if [[ -z "$BACKUP_DEST_DIR" ]]; then
        log "ERROR" "BACKUP_DEST_DIR not set in config"
        exit 1
    fi
    
    if [[ -z "$BACKUP_INTERVAL_SECONDS" || ! "$BACKUP_INTERVAL_SECONDS" =~ ^[0-9]+$ ]]; then
        log "ERROR" "BACKUP_INTERVAL_SECONDS must be a positive number"
        exit 1
    fi
    
    if [[ -z "$RETENTION_COUNT" || ! "$RETENTION_COUNT" =~ ^[0-9]+$ ]]; then
        log "ERROR" "RETENTION_COUNT must be a positive number"
        exit 1
    fi
    
    if [[ ${#SOURCE_DIRS[@]} -eq 0 ]]; then
        log "ERROR" "No directories specified in DIRS section"
        exit 1
    fi
    
    log "INFO" "Configuration loaded successfully"
    log "INFO" "Backup destination: $BACKUP_DEST_DIR"
    log "INFO" "Interval: $BACKUP_INTERVAL_SECONDS seconds"
    log "INFO" "Retention: keep last $RETENTION_COUNT backups per source"
    log "INFO" "Sources: ${SOURCE_DIRS[*]}"
}

# ------------------------------------------------------------
# Backup a single source (file or directory)
# ------------------------------------------------------------
backup_source() {
    local source_path="$1"
    local source_name=$(basename "$source_path")
    local source_backup_dir="${BACKUP_DEST_DIR}/${source_name}"
    local timestamp=$(date '+%Y-%m-%d_%H-%M-%S')
    local backup_file="${source_backup_dir}/backup_${timestamp}.tar.gz"
    
    # Check if source exists
    if [[ ! -e "$source_path" ]]; then
        log "WARNING" "Source does not exist, skipping: $source_path"
        return 1
    fi
    
    # Create source-specific backup directory
    mkdir -p "$source_backup_dir"
    
    # Create compressed archive
    log "INFO" "Backing up: $source_path -> $backup_file"
    if tar -czf "$backup_file" -C "$(dirname "$source_path")" "$(basename "$source_path")" 2>/dev/null; then
        log "INFO" "Backup successful: $backup_file"
    else
        log "ERROR" "Backup failed for: $source_path"
        return 1
    fi
    
    # Rotate old backups (keep only last $RETENTION_COUNT)
    rotate_backups "$source_backup_dir" || true
}

# ------------------------------------------------------------
# Rotate backups: keep only the most recent N files
# ------------------------------------------------------------
rotate_backups() {
    local backup_dir="$1"
    
    # List backup files sorted by modification time (newest first)
    # Pattern: backup_*.tar.gz
    local backups=($(ls -t "${backup_dir}"/backup_*.tar.gz 2>/dev/null || true))
    log "INFO" "Rotation check in $backup_dir: found ${#backups[@]} backups"   
    local total=${#backups[@]}
    if [[ $total -gt $RETENTION_COUNT ]]; then
        local to_delete=$((total - RETENTION_COUNT))
        log "INFO" "Rotating $to_delete old backup(s) from $backup_dir"
        for ((i=RETENTION_COUNT; i<total; i++)); do
            log "INFO" "Deleting old backup: ${backups[$i]}"
            rm -f "${backups[$i]}"
        done
    fi
}

# ------------------------------------------------------------
# Run one complete backup cycle (all sources)
# ------------------------------------------------------------
run_backup_cycle() {
    log "INFO" "========== Starting backup cycle =========="
    local success_count=0
    local fail_count=0
    
    set +e   # Temporarily disable exit on error
    for source in "${SOURCE_DIRS[@]}"; do
        if backup_source "$source"; then
            ((success_count++))
        else
            ((fail_count++))
        fi
        log "INFO" "Finished processing: $source"
    done
    set -e   # Re-enable
    
    log "INFO" "Backup cycle finished: $success_count succeeded, $fail_count failed"
    log "INFO" "==========================================="
}
# ------------------------------------------------------------
# Main daemon loop
# ------------------------------------------------------------
main() {
    log "INFO" "Auto Backup Daemon starting..."
    load_config
    
    # Run once immediately at startup
    run_backup_cycle
    
    # Main loop
    while [[ $SHUTDOWN_REQUESTED -eq 0 ]]; do
        log "INFO" "Sleeping for $BACKUP_INTERVAL_SECONDS seconds..."
        
        # Sleep in small increments to respond quickly to shutdown signal
        local slept=0
        while [[ $slept -lt $BACKUP_INTERVAL_SECONDS && $SHUTDOWN_REQUESTED -eq 0 ]]; do
            sleep 1
            ((slept++))
        done
        
        if [[ $SHUTDOWN_REQUESTED -eq 0 ]]; then
            run_backup_cycle
        fi
    done
    
    log "INFO" "Shutdown signal received, exiting gracefully."
    exit 0
}

# ------------------------------------------------------------
# Entry point
# ------------------------------------------------------------
main
