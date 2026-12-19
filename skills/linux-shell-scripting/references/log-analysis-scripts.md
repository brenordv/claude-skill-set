# Log analysis scripts

## Error log extractor
```bash
#!/bin/bash
set -euo pipefail
logfile="${1:-/var/log/syslog}"
output_file="error_log_$(date +%Y%m%d).txt"

# Extract lines that contain "error", "fail", or "critical" in any letter case
grep -i "error\|fail\|critical" "$logfile" > "$output_file" || [ "$?" -eq 1 ]
echo "Error log created: $output_file"
echo "Total errors found: $(wc -l < "$output_file")"
```

## Web server log analyzer
```bash
#!/bin/bash
set -euo pipefail
log_file="${1:-/var/log/apache2/access.log}"

echo "Web Server Log Analysis"
echo "========================"
echo ""
echo "Top 10 IP Addresses:"
awk '{print $1}' "$log_file" | sort | uniq -c | sort -rn | head -10 || [ "$?" -eq 141 ]
echo ""
echo "Top 10 Requested URLs:"
awk '{print $7}' "$log_file" | sort | uniq -c | sort -rn | head -10 || [ "$?" -eq 141 ]
echo ""
echo "HTTP Status Code Distribution:"
awk '{print $9}' "$log_file" | sort | uniq -c | sort -rn
```
