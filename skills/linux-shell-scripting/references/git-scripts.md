# Git and development scripts

## Git repository updater
```bash
#!/bin/bash
set -euo pipefail
git_repos=("/path/to/repo1" "/path/to/repo2")

for repo in "${git_repos[@]}"; do
    if [ -d "$repo/.git" ]; then
        echo "Updating repository: $repo"
        cd "$repo"
        git fetch --all
        git pull origin "$(git branch --show-current)"
        echo "Updated: $repo"
    else
        echo "Not a git repository: $repo"
    fi
done

echo "All repositories updated."
```

## Remote script execution
```bash
#!/bin/bash
set -euo pipefail
remote_server="${1:-user@remote-server}"
local_script="${2:-/path/to/local/script.sh}"

# Run a local script on a remote server via SSH
ssh -- "$remote_server" "bash -s" < "$local_script"
echo "Remote script executed on $remote_server"
```
