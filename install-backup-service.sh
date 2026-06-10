#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------
# Configuration variables (hardcoded for install script)
# ------------------------------------------------------------
SCRIPT_NAME="auto-backup"
INSTALL_DIR="/usr/local/bin"
DAEMON_SCRIPT="backup-daemon.sh"
DAEMON_TARGET="/usr/local/bin/backup-daemon"
CONFIG_DIR="/etc/auto-backups"
CONFIG_FILE="${CONFIG_DIR}/backup.conf"
CONFIG_EXAMPLE="${CONFIG_DIR}/backup.conf.example"
SERVICE_FILE="/etc/systemd/system/${SCRIPT_NAME}.service"
LOG_FILE="/var/log/auto-backup.log"
BACKUP_BASE_DIR="/backups/file-backups"

# ------------------------------------------------------------
# Helper: print colored messages (for interactive install)
# ------------------------------------------------------------
print_ok() { echo -e "\033[32m[OK]\033[0m $1"; }
print_error() { echo -e "\033[31m[ERROR]\033[0m $1" >&2; }
print_info() { echo -e "\033[34m[INFO]\033[0m $1"; }


# ------------------------------------------------------------
# 1. Check root privileges
# ------------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
	print_error "this script must be run as root"
	exit 1
fi


# ------------------------------------------------------------
# 2. Create necessary directories
# ------------------------------------------------------------
print_info "creating directories..."
mkdir -p "$CONFIG_DIR"
mkdir -p "$BACKUP_BASE_DIR"
mkdir -p "$(dirname "$LOG_FILE")"


# ------------------------------------------------------------
# 3. Copy the daemon script to /usr/local/bin
# ------------------------------------------------------------
if [[ ! -f "$DAEMON_SCRIPT" ]]; then
	print_error "Cannot find $DAEMON_SCRIPT in current directory"
	exit 1
fi

cp  "$DAEMON_SCRIPT" "$DAEMON_TARGET"
chmod +x "$DAEMON_TARGET"
print_ok "daemon script installed successfully into $DAEMON_TARGET"


# ------------------------------------------------------------
# 4. Install configuration files (if not already present)
# ------------------------------------------------------------
if [[ ! -f "$CONFIG_FILE" ]]; then
	if [[ -f "config/backup.conf.example" ]]; then
		cp "config/backup.conf.example" "$CONFIG_EXAMPLE"
		cp "config/backup.conf.example" "$CONFIG_FILE"
		print_ok "config files created at $CONFIG_DIR"
	else
		 cat > "$CONFIG_EXAMPLE" << 'EOF'
# Backup configuration example
# Copy this to backup.conf and edit

BACKUP_DEST_DIR="/backups/file-backups"
BACKUP_INTERVAL_SECONDS=3600
RETENTION_COUNT=5

# === DIRS ===
/home/username/Documents
/etc/nginx
EOF
        cp "$CONFIG_EXAMPLE" "$CONFIG_FILE"
        print_ok "Config files created at $CONFIG_DIR"
	fi
else
	print_info "config file already exists , skipping creation"
fi

# ------------------------------------------------------------
# 5. Create systemd service file
# ------------------------------------------------------------
print_info "creating systemd service..."
cat > "$SERVICE_FILE" << EOF
[Unit]
Description=Auto Backup Daemon
After=network.target

[Service]
Type=simple
ExecStart=$DAEMON_TARGET
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal
User=root
Environment="LOG_FILE=$LOG_FILE"

[Install]
WantedBy=multi-user.target
EOF


# ------------------------------------------------------------
# 6. Reload systemd and enable service
# ------------------------------------------------------------
print_info "reloading systemd..."
systemctl daemon-reload
print_ok "installation complete!"
print_info "NEXT STEPS:"
echo "  1. Edit config file: nano $CONFIG_FILE"
echo "  2. Start and enable service: systemctl enable --now ${SCRIPT_NAME}.service"
echo "  3. Check status: systemctl status ${SCRIPT_NAME}.service"
echo "  4. View logs: journalctl -u ${SCRIPT_NAME}.service -f"
