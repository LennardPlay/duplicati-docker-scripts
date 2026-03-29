# Duplicati Docker Pre/Post Backup Scripts

These scripts are designed to be used with [Duplicati](https://www.duplicati.com/) when running inside a Docker environment. Their primary use case is to ensure data consistency during backups, especially when backing up active databases or applications that might write to disk while the backup is running.

## The Problem
When you backup a live database (e.g., PostgreSQL, MariaDB) or an actively used application container, the data might change *during* the backup process. This can lead to corrupted, inconsistent backups that cannot be reliably restored.

## The Solution
These scripts use Duplicati's `--run-script-before-required` and `--run-script-after` features to safely pause your environment before the backup starts and resume it once the backup finishes.

### Key Features:
* **Automated & Dynamic:** Queries the Docker socket (`/var/run/docker.sock`) to find all currently running containers.
* **Self-Exclusion:** The `pre-backup.sh` script dynamically identifies the Duplicati container it is running in (via `/etc/hostname`) and excludes it from being stopped.
* **Manual Exclusions:** You can easily define an array of specific container names (e.g., `/my-proxy`) that should *never* be stopped.
* **Parallel Execution:** Containers are stopped and started in parallel using Bash subshells, significantly speeding up the pre/post backup phases.
* **Smart Restarting:** The `post-backup.sh` script only restarts the specific containers that were successfully stopped by the pre-script, preventing it from starting containers that were intentionally offline beforehand.
* **Duplicati UI Logging:** Native integration with Duplicati's logging system. The scripts format their `stdout` with `LOG:INFO`, `LOG:WARN`, and `LOG:ERROR` prefixes so that script execution steps and potential errors show up directly in your Duplicati Web UI Job Reports. It also maintains a local debug log file.

## Requirements
* Duplicati running in a Docker container.
* The Docker socket (`/var/run/docker.sock`) must be mounted into the Duplicati container.
* `jq` and `curl` must be installed inside the Duplicati container (many standard images include these, but you may need to add them).

## Setup
1. Place both scripts in a directory accessible by your Duplicati container (e.g., `/config/scripts/`).
2. Make them executable: `chmod +x pre-backup.sh post-backup.sh`
3. In your Duplicati Backup configuration, go to **Advanced Options**.
4. Add `--run-script-before-required=/config/scripts/pre-backup.sh` (Using `-required` ensures the backup aborts if containers fail to stop).
5. Add `--run-script-after=/config/scripts/post-backup.sh`.

---

**⚠️ Disclaimer:** 
I am relatively new to bash scripting. **These scripts were written entirely with the help of AI.** While they work perfectly in my testing environment, and seem robust, I would highly appreciate feedback from experienced bash/Docker developers. If you see any potential pitfallsor improvements please let me know!
