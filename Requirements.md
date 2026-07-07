Project name: Batch script to copy iCloud files to local SSD
Requirements:
1. Implement a macOS shell script (zsh or bash) to copy files from iCloud Drive to a local SSD.
2. The script must copy files from a chosen iCloud Drive source folder to a chosen folder on the local SSD, writing into a date-coded subfolder (for example: `YYYY-MM-DD_HHMM`).
3. The script must handle any file size and any number of files, failing gracefully with clear error messages if the OS limits are reached.
4. The script must be interactive and prompt the user to select which iCloud source folder to copy from (either via typed path or a numbered list of discovered folders).
5. The script must be interactive and prompt the user to select which destination folder on the local SSD to copy to (either via typed path or a numbered list of discovered folders).
6. The script must inspect the filesystem (for example using `df -k`, `ls`, or similar commands) and propose the necessary copy command(s) before execution, showing the full command to the user for confirmation.
7. The script must support a “test/dry-run mode” where no files are actually copied, but the script prints the commands that would be executed and validates basic conditions (paths exist, sufficient free space, etc.).
8. The script must never delete or modify any files in iCloud or on the SSD; it must perform copies only. Any cleanup actions (if ever needed) must be manual and outside the script’s scope.
9. The script should log operations (source path, destination path, number of files, total bytes, timestamps, and whether it was a dry run) to a log file on the SSD.
10. The script should detect and warn if the destination folder already exists, and either:
    - create a new uniquely named date-coded subfolder, or
    - ask the user whether to reuse/append to the existing folder.
11. Performance: “For up to X files / Y GB, the script should complete without timing out or excessive overhead.”
12. Portability: “Script must work on recent macOS versions (e.g., Sonoma+) without additional packages.”
13. Safety: “Use rsync (or similar) with flags that preserve metadata and avoid partial file corruption on failure.”
14. Only include top level paths in the iCloud directory selection, such as Documents, Photos, Downloads. 
