# 🔁 Auto Backup Daemon

A production‑ready, systemd‑managed backup daemon written in pure Bash.  
It reads a simple config file, backs up specified directories on a schedule, rotates old backups (per source), and logs to both `journald` and a dedicated log file.

[![Bash](https://img.shields.io/badge/Bash-4.4+-green.svg)](https://www.gnu.org/software/bash/)
[![systemd](https://img.shields.io/badge/systemd-247+-blue.svg)](https://systemd.io/)

## ✨ Features

- **Config‑driven** – one file controls everything (dest, interval, retention, sources)
- **Per‑source backup folders** – each source gets its own subdirectory
- **Intelligent rotation** – keeps only the most recent N backups per source
- **Graceful shutdown** – catches SIGTERM/SIGINT, finishes current backup then exits
- **Double logging** – writes to `/var/log/auto-backup.log` AND systemd journal
- **Error resilient** – skips missing sources, continues with others
- **Systemd integration** – start/stop/enable/disable like any service
- **Secure installer** – checks root, creates directories, copies files, sets up unit

## 📦 Installation

```bash
git clone https://github.com/yourusername/auto-backup.git
cd auto-backup
sudo ./install-backup-service.sh
⚙️ Configuration
Edit /etc/auto-backups/backup.conf:

ini
BACKUP_DEST_DIR="/backups/file-backups"
BACKUP_INTERVAL_SECONDS=3600     # hourly
RETENTION_COUNT=5                 # keep 5 backups per source

# === DIRS ===
/home/youruser/Documents
/etc/nginx
/var/www/html
🚀 Usage (systemd)
bash
sudo systemctl enable --now auto-backup.service
sudo systemctl status auto-backup.service
sudo systemctl stop auto-backup.service
sudo systemctl restart auto-backup.service
View logs
bash
sudo journalctl -u auto-backup.service -f
sudo tail -f /var/log/auto-backup.log
📁 Project structure
text
auto-backup/
├── install-backup-service.sh
├── backup-daemon.sh
├── config/
│   └── backup.conf.example
└── README.md
🛠️ Requirements
Linux with systemd (Ubuntu 16.04+, Debian 8+, CentOS 7+)

Bash 4.4+, tar, gzip, root access

📄 License
MIT
