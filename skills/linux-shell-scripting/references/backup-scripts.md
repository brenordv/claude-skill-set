# Backup Scripts

## Basic Directory Backup
```bash
#!/bin/bash
set -euo pipefail
backup_dir="/path/to/backup"
source_dir="/path/to/source"
backup_file="backup_$(date +%Y%m%d_%H%M%S).tar.gz"

# GNU tar reads an archive name with a colon before its first slash as host:file.
case "$backup_dir" in
    /*) ;;
    *) echo "[ERROR] backup_dir must be an absolute path: '$backup_dir'" >&2; exit 1 ;;
esac

# Create a timestamped backup of the source directory
tar -czf "$backup_dir/$backup_file" -- "$source_dir"
echo "Backup completed: $backup_file"
```

## Remote Server Backup
```bash
#!/bin/bash
set -euo pipefail
source_dir="/path/to/source"
remote_server="user@remoteserver:/path/to/backup"

# Backup files/directories to a remote server using rsync
rsync -avz --progress -- "$source_dir" "$remote_server"
echo "Files backed up to remote server."
```

## Backup Rotation Script
```bash
#!/bin/bash
set -euo pipefail
backup_dir="/path/to/backups"
max_backups=5

# Rotate backups by deleting the oldest if more than max_backups
while [ $(ls -1 "$backup_dir" | wc -l) -gt "$max_backups" ]; do
    oldest_backup=$(ls -1t "$backup_dir" | tail -n 1)
    rm -r "$backup_dir/$oldest_backup"
    echo "Removed old backup: $oldest_backup"
done
echo "Backup rotation completed."
```

## Database Backup Script
```bash
#!/bin/bash
set -euo pipefail
database_name="your_database"
db_user="username"
output_file="database_backup_$(date +%Y%m%d).sql"

# Perform database backup using mysqldump.
# mysqldump reads the password from the [client] or [mysqldump] group of ~/.my.cnf (chmod 600).
mysqldump -u "$db_user" "$database_name" > "$output_file"
gzip "$output_file"
echo "Database backup created: $output_file.gz"
```
