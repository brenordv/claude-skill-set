# Automation Scripts

## Automated Package Installation
```bash
#!/bin/bash
set -euo pipefail
packages=("vim" "htop" "curl" "wget" "git")

# apt-get reads "name-" as a request to remove name, and an entry that starts with "/", "./", or
# "../" as a file to install.
for package in "${packages[@]}"; do
    case "$package" in
        /* | ./* | ../* | *-) echo "[ERROR] Not a plain package name: '$package'" >&2; exit 1 ;;
    esac
done

echo "Installing packages..."

for package in "${packages[@]}"; do
    if dpkg-query -W -f='${db:Status-Abbrev}' -- "$package" 2>/dev/null | grep -q '^ii'; then
        echo "[SKIP] $package is already installed"
    else
        sudo apt-get install -y -- "$package"
        echo "[INSTALLED] $package"
    fi
done

echo "Package installation completed."
```

## Task Scheduler (Cron Setup)
```bash
#!/bin/bash
set -euo pipefail
scheduled_task="/path/to/your_script.sh"
schedule_time="0 2 * * *"  # Run at 2 AM daily

# Add task to crontab
(crontab -l 2>/dev/null || true; echo "$schedule_time $scheduled_task") | crontab -
echo "Task scheduled: $schedule_time $scheduled_task"
```

## Service Restart Script
```bash
#!/bin/bash
set -euo pipefail
service_name="${1:-apache2}"

# Restart a specified service
if systemctl is-active --quiet "$service_name"; then
    echo "Restarting $service_name..."
    sudo systemctl restart "$service_name"
    echo "Service $service_name restarted."
else
    echo "Service $service_name is not running. Starting..."
    sudo systemctl start "$service_name"
    echo "Service $service_name started."
fi
```
