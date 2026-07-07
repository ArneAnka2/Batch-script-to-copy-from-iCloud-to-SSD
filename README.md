## iCloud to SSD Backup Script

This project provides a macOS shell script to safely copy files from iCloud Drive to a local SSD, into date-coded folders, with a dry-run mode and logging.

### Features

- Interactive selection of iCloud source folder (top-level folders under iCloud Drive only; use custom path for subfolders).
- Interactive selection of destination base folder on an SSD.
- Date-coded destination subfolder (for example `YYYY-MM-DD_HHMMSS`), with collision handling.
- Safety-first: copy-only, never deletes or modifies existing files.
- Optional dry-run mode that shows what would happen without copying.
- Progress feedback: a terminal spinner runs while `du` estimates source size and during `rsync --dry-run`; press **Ctrl+C** to cancel cleanly (exit code 130).
- Optional **`--skip-du`** skips the size scan when folders are huge (free-space comparison is skipped when source size is unknown).
- At any **prompt**, type **`q`**, **`quit`**, or **`exit`** (case-insensitive) to stop and exit cleanly (exit code 0). During long **`du`** or **`rsync`** work, use **Ctrl+C** instead (exit 130); **`q`** only applies while the script is waiting for input.
- **`--verbose`** or **`-v`** prints extra step details (resolved paths, `df`/`du` context, rsync summary) to the terminal; combine with other flags, e.g. `./icloud_to_ssd_backup.sh --dry-run -v --skip-du`.
- Uses `rsync` to preserve metadata and show progress.
- Logs each run (mode, source, destination, command, status) to a log file on the SSD.

### Requirements

- macOS (tested on recent versions such as Sonoma or later).
- `bash` or `zsh` to run the script.
- The following commands available in `PATH`:
  - `df`
  - `ls`
  - `date`
  - `rsync`

By default, the script expects iCloud Drive to be located at:

- `~/Library/Mobile Documents/com~apple~CloudDocs`

If your iCloud Drive root differs, edit `ICLOUD_DEFAULT_ROOT` near the top of `icloud_to_ssd_backup.sh`.

### Usage

1. Open a terminal and change into the project directory.

   ```bash
   cd "/Users/home/Library/Mobile Documents/com~apple~CloudDocs/Documents/Documents-home/Projects/Cursor AI/Batch script to copy from iCloud to SSD"
   chmod +x icloud_to_ssd_backup.sh
   ```

2. Run a dry-run (no files will be copied):

   ```bash
   ./icloud_to_ssd_backup.sh --dry-run
   ```

   After you pick source and destination, the script may pause while it runs **`du`** on the source (large iCloud trees can take minutes). A **spinner** on the same terminal line shows that work is in progress. To skip that step:

   ```bash
   ./icloud_to_ssd_backup.sh --dry-run --skip-du
   ```

   Flags can be combined in any order (`--skip-du --dry-run` is equivalent).

   Verbose output:

   ```bash
   ./icloud_to_ssd_backup.sh --dry-run --verbose
   ```

   or simply:

   ```bash
   ./icloud_to_ssd_backup.sh
   ```

   and answer the dry-run prompt accordingly.

3. Follow the prompts:

   - When selecting the iCloud source folder you can:
     - Choose a number from the **top-level** folders only (immediate children of iCloud Drive, e.g. Documents, Photos, Downloads),
     - Enter `0` to provide a custom path, or
     - Paste a full folder path directly (for example a subfolder under `…/com~apple~CloudDocs/…`).
   - When selecting the destination base folder (SSD) you can:
     - Choose a number from the discovered volumes under `/Volumes`,
     - Enter `0` to provide a custom path, or
     - Paste a full folder path directly (for example `/Volumes/MySSD/Backups`).
   - Type **`q`** (or **`quit`**) at a prompt to exit without copying.
   - Review the proposed `rsync` command.
   - Confirm whether to proceed (`q` also exits here).

4. To perform a real copy, either omit `--dry-run` and answer `n` to the dry-run prompt, or run:

   ```bash
   ./icloud_to_ssd_backup.sh
   ```

   and choose not to use dry-run when asked.

### Logging

- Each run appends a line to `icloud_to_ssd_backup.log` located in the destination base folder on the SSD.
- Log entries include:
  - Timestamp
  - Mode (`true` for dry-run, `false` for real copy)
  - Source path
  - Destination path
  - Result (`success` or `failure:<code>`)
  - The exact command that was executed

### Long-running steps

- **`du`**: Estimates total source size; this is often the long pause right after the destination volume line.
- **`rsync --dry-run`**: Can take a long time on large trees; a spinner runs while it works. A real copy shows `rsync` progress output instead of that spinner.

### Quit vs cancel

- **`q` / `quit` / `exit`** at a prompt: clean exit (code 0).
- **Ctrl+C** while `du` or `rsync` is running: cancels that step via the script’s handler (code 130). The script is not reading prompts during those steps, so **`q`** does not apply there.

### Safety Notes

- The script never deletes or modifies files in iCloud Drive or on the SSD; it only performs copy operations via `rsync`.
- If the intended date-coded destination folder already exists, the script offers to reuse it or automatically chooses a unique alternative with a numeric suffix.
- The script performs a basic free space check using `df -k` and warns if the estimated source size exceeds reported free space, but cannot guarantee that a copy will succeed (other processes may be using disk space).

