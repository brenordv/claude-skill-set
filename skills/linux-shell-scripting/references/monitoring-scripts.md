# System Monitoring Scripts

## CPU Usage Monitor
```bash
#!/bin/bash
set -euo pipefail
threshold=90

# Monitor CPU usage and trigger alert if threshold exceeded.
# Usage is the non-idle share of CPU time between two /proc/stat samples one second apart.
read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
busy_1=$((user + nice + system + irq + softirq + steal))
total_1=$((busy_1 + idle + iowait))
sleep 1
read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
busy_2=$((user + nice + system + irq + softirq + steal))
total_2=$((busy_2 + idle + iowait))
cpu_usage=0
if [ "$total_2" -gt "$total_1" ]; then
    cpu_usage=$((100 * (busy_2 - busy_1) / (total_2 - total_1)))
fi

if [ "$cpu_usage" -gt "$threshold" ]; then
    echo "ALERT: High CPU usage detected: $cpu_usage%"
    # Add notification logic (email, slack, etc.)
fi
```

## Disk Space Monitor
```bash
#!/bin/bash
set -euo pipefail
threshold=90
partition="/dev/sda1"

# Monitor disk usage and trigger alert if threshold exceeded
disk_usage=$(df -h | grep "$partition" | awk '{print $5}' | cut -d% -f1)

if [ "$disk_usage" -gt "$threshold" ]; then
    echo "ALERT: High disk usage detected: $disk_usage%"
fi
```

## System Health Check
```bash
#!/bin/bash
set -euo pipefail
output_file="system_health_check.txt"

# Perform system health check and save results to a file
{
    echo "System Health Check - $(date)"
    echo "================================"
    echo ""
    echo "Uptime:"
    uptime
    echo ""
    echo "Load Average:"
    cat /proc/loadavg
    echo ""
    echo "Memory Usage:"
    free -h
    echo ""
    echo "Disk Usage:"
    df -h
    echo ""
    echo "Top Processes:"
    ps aux --sort=-%cpu | head -10 || [ "$?" -eq 141 ]
} > "$output_file"

echo "System health check saved to $output_file"
```
