#!/usr/bin/env bash

set -o errexit
set -o pipefail
set -o nounset

SCRIPT_NAME="$(basename "$0")"

ICLOUD_DEFAULT_ROOT="${HOME}/Library/Mobile Documents/com~apple~CloudDocs"
LOG_FILE_NAME="icloud_to_ssd_backup.log"

verbose_mode="false"

SELECT_SOURCE_FOLDER_RESULT=""
SELECT_DESTINATION_BASE_RESULT=""
RESOLVE_DESTINATION_PATH_RESULT=""

SPINNER_CHILD_PID=""
SPINNER_LABEL=""

clear_spinner_line() {
  printf '\r%*s\r' 100 '' >&2
}

spinner_interrupt_handler() {
  if [ -n "${SPINNER_CHILD_PID:-}" ] && kill -0 "$SPINNER_CHILD_PID" 2>/dev/null; then
    kill "$SPINNER_CHILD_PID" 2>/dev/null || true
    wait "$SPINNER_CHILD_PID" 2>/dev/null || true
  fi
  clear_spinner_line
  print_info "Cancelled during: ${SPINNER_LABEL:-operation} (Ctrl+C)"
  exit 130
}

run_with_spinner_capture() {
  local label="$1"
  shift
  local outfile
  outfile="$(mktemp -t icloud_backup_du.XXXXXX)" || {
    print_error "mktemp failed"
    return 1
  }
  local errfile
  errfile="$(mktemp -t icloud_backup_du_err.XXXXXX)" || {
    print_error "mktemp failed"
    rm -f "$outfile"
    return 1
  }
  SPINNER_LABEL="$label"
  (
    if [ "${verbose_mode:-false}" = "true" ]; then
      "$@" >"$outfile" 2>"$errfile"
    else
      "$@" >"$outfile" 2>/dev/null
    fi
  ) &
  SPINNER_CHILD_PID=$!
  trap 'spinner_interrupt_handler' INT TERM
  local spin_index=0
  local start_time
  start_time="$(date +%s)"
  while kill -0 "$SPINNER_CHILD_PID" 2>/dev/null; do
    local now elapsed spinner_char
    now="$(date +%s)"
    elapsed=$((now - start_time))
    case $spin_index in
      0) spinner_char='|' ;;
      1) spinner_char='/' ;;
      2) spinner_char='-' ;;
      *) spinner_char=$'\\' ;;
    esac
    printf '\r%s %s (%ss)... ' "$spinner_char" "$label" "$elapsed" >&2
    spin_index=$(((spin_index + 1) % 4))
    sleep 0.2
  done
  set +e
  wait "$SPINNER_CHILD_PID"
  local exit_code=$?
  set -e
  trap - INT TERM
  SPINNER_CHILD_PID=""
  clear_spinner_line
  if [ "$exit_code" -ne 0 ]; then
    if [ "${verbose_mode:-false}" = "true" ] && [ -s "$errfile" ]; then
      print_verbose "Command stderr: $(tr '\n' ' ' <"$errfile")"
    fi
    rm -f "$outfile" "$errfile"
    return "$exit_code"
  fi
  rm -f "$errfile"
  cat "$outfile"
  rm -f "$outfile"
  return 0
}

run_with_spinner_attach() {
  local label="$1"
  shift
  SPINNER_LABEL="$label"
  "$@" &
  SPINNER_CHILD_PID=$!
  trap 'spinner_interrupt_handler' INT TERM
  local spin_index=0
  local start_time
  start_time="$(date +%s)"
  while kill -0 "$SPINNER_CHILD_PID" 2>/dev/null; do
    local now elapsed spinner_char
    now="$(date +%s)"
    elapsed=$((now - start_time))
    case $spin_index in
      0) spinner_char='|' ;;
      1) spinner_char='/' ;;
      2) spinner_char='-' ;;
      *) spinner_char=$'\\' ;;
    esac
    printf '\r%s %s (%ss)... ' "$spinner_char" "$label" "$elapsed" >&2
    spin_index=$(((spin_index + 1) % 4))
    sleep 0.2
  done
  set +e
  wait "$SPINNER_CHILD_PID"
  local exit_code=$?
  set -e
  trap - INT TERM
  SPINNER_CHILD_PID=""
  clear_spinner_line
  return "$exit_code"
}

parse_cli_flags() {
  dry_run_mode="false"
  skip_du_mode="false"
  dry_run_from_cli="false"
  verbose_mode="false"
  local cli_arg
  for cli_arg in "$@"; do
    case "$cli_arg" in
      --dry-run | -n)
        dry_run_mode="true"
        dry_run_from_cli="true"
        ;;
      --skip-du)
        skip_du_mode="true"
        ;;
      --verbose | -v)
        verbose_mode="true"
        ;;
    esac
  done
}

print_header() {
  echo "========================================"
  echo " iCloud to SSD Backup"
  echo " Script: ${SCRIPT_NAME}"
  echo "========================================"
}

print_error() {
  local message="$1"
  printf 'ERROR: %s\n' "$message" >&2
}

print_info() {
  local message="$1"
  printf 'INFO: %s\n' "$message" >&2
}

print_verbose() {
  if [ "${verbose_mode:-false}" != "true" ]; then
    return 0
  fi
  local message="$1"
  printf 'INFO (verbose): %s\n' "$message" >&2
}

is_quit_input() {
  local raw="$1"
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"
  local lowered
  lowered="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
  case "$lowered" in
    q | quit | exit)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

quit_user_request() {
  print_info "Exiting at user request (type q or quit at prompts)."
  exit 0
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    print_error "Required command not found: ${command_name}"
    exit 1
  fi
}

detect_icloud_root() {
  local candidate="${ICLOUD_DEFAULT_ROOT}"
  if [ -d "$candidate" ]; then
    echo "$candidate"
    return 0
  fi
  print_error "Unable to locate iCloud Drive root at ${candidate}. Please edit ICLOUD_DEFAULT_ROOT in the script."
  exit 1
}

format_kb_to_gb() {
  local kb_value="$1"
  if ! [[ "$kb_value" =~ ^[0-9]+$ ]]; then
    echo "?"
    return 0
  fi
  awk -v kb="$kb_value" 'BEGIN { printf "%.1f", kb/1024/1024 }'
}

get_df_fields() {
  local path="$1"
  df -k "$path" 2>/dev/null | awk 'NR==2 {mount=""; for (field_index=9; field_index<=NF; field_index++) { mount = mount $field_index (field_index<NF ? " " : "") } print $1 "|" $4 "|" mount}'
}

is_excluded_volume_name() {
  local volume_name="$1"
  case "$volume_name" in
    "Macintosh HD" | "Macintosh HD - Data" | "Macintosh HD - Daten")
      return 0
      ;;
    "com.apple.TimeMachine.localsnapshots")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

discover_destination_candidates() {
  local -a candidates=()

  if [ ! -d "/Volumes" ]; then
    echo ""
    return 0
  fi

  local volume_path
  for volume_path in /Volumes/*; do
    if [ ! -d "$volume_path" ]; then
      continue
    fi

    local volume_name
    volume_name="$(basename "$volume_path")"
    if is_excluded_volume_name "$volume_name"; then
      continue
    fi

    candidates+=("$volume_path")
  done

  local IFS=$'\n'
  echo "${candidates[*]-}"
}

select_source_folder() {
  local icloud_root="$1"
  print_info "Discovering folders under iCloud root: ${icloud_root}"

  local -a folders=()
  while IFS= read -r -d '' directory; do
    folders+=("$directory")
  done < <(find "$icloud_root" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null || true)

  if [ "${#folders[@]}" -gt 1 ]; then
    local -a sorted_folders=()
    local sorted_line
    while IFS= read -r sorted_line; do
      [ -n "$sorted_line" ] && sorted_folders+=("$sorted_line")
    done < <(printf '%s\n' "${folders[@]}" | LC_ALL=C sort)
    folders=("${sorted_folders[@]}")
  fi

  if [ "${#folders[@]}" -eq 0 ]; then
    print_error "No subfolders found under ${icloud_root}."
    read -r -p "Enter iCloud source folder path manually (q to quit): " manual_source
    if is_quit_input "$manual_source"; then
      quit_user_request
    fi
    SELECT_SOURCE_FOLDER_RESULT="$manual_source"
    return 0
  fi

  >&2 echo "Select iCloud source folder."
  >&2 echo "Showing top-level iCloud Drive folders only (e.g. Documents, Photos); use 0 or paste a path for a subfolder."
  >&2 echo "You can enter a number, 0 for custom path, paste a path, or q to quit."
  local index=1
  local folder
  for folder in "${folders[@]}"; do
    >&2 printf '  [%d] %s\n' "$index" "$folder"
    index=$((index + 1))
  done
  >&2 echo "  [0] Enter a custom path"

  while true; do
    read -r -p "Enter selection (q to quit): " selection
    if is_quit_input "$selection"; then
      quit_user_request
    fi
    if [[ "$selection" =~ ^[0-9]+$ ]]; then
      if [ "$selection" -eq 0 ]; then
        read -r -p "Enter full path (q to quit): " custom_path
        if is_quit_input "$custom_path"; then
          quit_user_request
        fi
        SELECT_SOURCE_FOLDER_RESULT="$custom_path"
        return 0
      fi
      if [ "$selection" -ge 1 ] && [ "$selection" -le "${#folders[@]}" ]; then
        SELECT_SOURCE_FOLDER_RESULT="${folders[$((selection - 1))]}"
        return 0
      fi
    else
      if [ -n "$selection" ] && [ -d "$selection" ]; then
        SELECT_SOURCE_FOLDER_RESULT="$selection"
        return 0
      fi
      print_error "Entered path is not a valid directory: ${selection}"
    fi
    >&2 echo "Invalid selection. Please try again."
  done
}

select_destination_folder() {
  print_info "Discovering destination volumes under /Volumes"

  local candidates_text
  candidates_text="$(discover_destination_candidates)"

  local -a candidates=()
  if [ -n "$candidates_text" ]; then
    local IFS=$'\n'
    read -r -d '' -a candidates < <(printf '%s\0' "$candidates_text")
  fi

  if [ "${#candidates[@]}" -eq 0 ]; then
    print_error "No destination volumes discovered under /Volumes."
    read -r -p "Enter base destination folder on SSD (e.g., /Volumes/YourSSD/Backups) (q to quit): " destination_base
    if is_quit_input "$destination_base"; then
      quit_user_request
    fi
    SELECT_DESTINATION_BASE_RESULT="$destination_base"
    return 0
  fi

  >&2 echo "Select destination base folder (SSD)."
  >&2 echo "You can enter a number, 0 for custom path, paste a path, or q to quit."

  local index=1
  local candidate
  for candidate in "${candidates[@]}"; do
    local df_fields
    df_fields="$(get_df_fields "$candidate")"
    local df_filesystem df_free_kb df_mountpoint
    df_filesystem="$(printf '%s' "$df_fields" | awk -F'|' '{print $1}')"
    df_free_kb="$(printf '%s' "$df_fields" | awk -F'|' '{print $2}')"
    df_mountpoint="$(printf '%s' "$df_fields" | awk -F'|' '{print $3}')"
    local free_gb
    free_gb="$(format_kb_to_gb "$df_free_kb")"

    >&2 printf '  [%d] %s (free: %s GB, fs: %s, mount: %s)\n' "$index" "$candidate" "$free_gb" "${df_filesystem:-?}" "${df_mountpoint:-?}"
    index=$((index + 1))
  done
  >&2 echo "  [0] Enter a custom path"

  while true; do
    read -r -p "Enter selection (q to quit): " selection
    if is_quit_input "$selection"; then
      quit_user_request
    fi
    if [[ "$selection" =~ ^[0-9]+$ ]]; then
      if [ "$selection" -eq 0 ]; then
        read -r -p "Enter full path (q to quit): " custom_path
        if is_quit_input "$custom_path"; then
          quit_user_request
        fi
        SELECT_DESTINATION_BASE_RESULT="$custom_path"
        return 0
      fi
      if [ "$selection" -ge 1 ] && [ "$selection" -le "${#candidates[@]}" ]; then
        SELECT_DESTINATION_BASE_RESULT="${candidates[$((selection - 1))]}"
        return 0
      fi
    else
      if [ -n "$selection" ] && [ -d "$selection" ]; then
        SELECT_DESTINATION_BASE_RESULT="$selection"
        return 0
      fi
      print_error "Entered path is not a valid directory: ${selection}"
    fi
    >&2 echo "Invalid selection. Please try again."
  done
}

generate_date_folder_name() {
  date "+%Y-%m-%d_%H%M%S"
}

resolve_destination_path() {
  local destination_base="$1"
  local date_folder_name="$2"

  local destination_path="${destination_base%/}/${date_folder_name}"
  print_verbose "Destination candidate path: ${destination_path}"

  if [ -d "$destination_path" ]; then
    print_info "Destination folder already exists: ${destination_path}"
    read -r -p "Reuse existing folder? [y/N/q quit]: " reuse_answer
    if is_quit_input "$reuse_answer"; then
      quit_user_request
    fi
    reuse_answer="${reuse_answer:-N}"
    if [[ "$reuse_answer" =~ ^[Yy]$ ]]; then
      RESOLVE_DESTINATION_PATH_RESULT="$destination_path"
      return 0
    fi

    local suffix=1
    local alternative_path
    while true; do
      alternative_path="${destination_path}_$suffix"
      if [ ! -d "$alternative_path" ]; then
        print_info "Using alternative destination folder: ${alternative_path}"
        RESOLVE_DESTINATION_PATH_RESULT="$alternative_path"
        return 0
      fi
      suffix=$((suffix + 1))
    done
  fi

  RESOLVE_DESTINATION_PATH_RESULT="$destination_path"
}

check_free_space_kb() {
  local path="$1"
  df -k "$path" 2>/dev/null | awk 'NR==2 {print $4}'
}

confirm_proceed() {
  read -r -p "Proceed with this operation? [y/N/q quit]: " answer
  if is_quit_input "$answer"; then
    quit_user_request
  fi
  answer="${answer:-N}"
  if [[ ! "$answer" =~ ^[Yy]$ ]]; then
    print_info "User cancelled."
    exit 0
  fi
}

log_operation() {
  local log_file="$1"
  local mode="$2"
  local source="$3"
  local destination="$4"
  local command_text="$5"
  local result_status="$6"

  local timestamp
  timestamp="$(date "+%Y-%m-%dT%H:%M:%S%z")"

  {
    printf '%s | mode=%s | source=%s | destination=%s | status=%s\n' "$timestamp" "$mode" "$source" "$destination" "$result_status"
    printf '  command: %s\n' "$command_text"
  } >> "$log_file"
}

main() {
  print_header

  require_command "df"
  require_command "ls"
  require_command "date"
  require_command "rsync"

  parse_cli_flags "$@"

  if [ "${dry_run_from_cli:-false}" != "true" ]; then
    read -r -p "Run in dry-run mode (no files copied)? [Y/n/q quit]: " dry_answer
    if is_quit_input "$dry_answer"; then
      quit_user_request
    fi
    dry_answer="${dry_answer:-Y}"
    if [[ "$dry_answer" =~ ^[Yy]$ ]]; then
      dry_run_mode="true"
    else
      dry_run_mode="false"
    fi
  fi

  local icloud_root
  icloud_root="$(detect_icloud_root)"
  print_info "Using iCloud root: ${icloud_root}"
  print_verbose "Resolved iCloud root: ${icloud_root}"

  select_source_folder "$icloud_root"
  local source_folder
  source_folder="$SELECT_SOURCE_FOLDER_RESULT"

  if [ ! -d "$source_folder" ]; then
    print_error "Source folder does not exist or is not a directory: ${source_folder}"
    exit 1
  fi
  print_verbose "Source folder: ${source_folder}"

  select_destination_folder
  local destination_base
  destination_base="$SELECT_DESTINATION_BASE_RESULT"

  if [ ! -d "$destination_base" ]; then
    print_error "Destination base folder does not exist or is not a directory: ${destination_base}"
    exit 1
  fi
  print_verbose "Destination base: ${destination_base}"

  local destination_df_fields
  destination_df_fields="$(get_df_fields "$destination_base")"
  if [ -n "$destination_df_fields" ]; then
    local destination_fs destination_free_kb destination_mount
    destination_fs="$(printf '%s' "$destination_df_fields" | awk -F'|' '{print $1}')"
    destination_free_kb="$(printf '%s' "$destination_df_fields" | awk -F'|' '{print $2}')"
    destination_mount="$(printf '%s' "$destination_df_fields" | awk -F'|' '{print $3}')"
    local destination_free_gb
    destination_free_gb="$(format_kb_to_gb "$destination_free_kb")"
    print_info "Destination filesystem: fs=${destination_fs:-?}, mount=${destination_mount:-?}, free=${destination_free_gb} GB"
    if [ "${verbose_mode:-false}" = "true" ]; then
      print_verbose "df -k (destination): $(df -k "$destination_base" 2>/dev/null | awk 'NR<=2')"
    fi
  fi

  local date_folder_name
  date_folder_name="$(generate_date_folder_name)"
  print_verbose "Date-coded folder name: ${date_folder_name}"
  resolve_destination_path "$destination_base" "$date_folder_name"
  local destination_folder
  destination_folder="$RESOLVE_DESTINATION_PATH_RESULT"
  print_verbose "Final destination folder: ${destination_folder}"

  local source_size_kb
  if [ "${skip_du_mode:-false}" = "true" ]; then
    print_info "Skipping size estimate (--skip-du); free-space warning is skipped when source size is unknown."
    source_size_kb=0
  else
    if ! command -v du >/dev/null 2>&1; then
      print_error "du not found; cannot estimate source size."
      source_size_kb=0
    else
      print_info "Estimating source size (du). Large iCloud folders can take several minutes; use --skip-du to skip."
      print_verbose "Running: du -sk on ${source_folder}"
      local du_line
      du_line=""
      du_line="$(run_with_spinner_capture "Estimating source size" du -sk "$source_folder")" || du_line=""
      if [ -n "$du_line" ]; then
        print_verbose "du line: ${du_line}"
      fi
      source_size_kb="$(printf '%s' "$du_line" | awk '{print $1}')"
      if ! [[ "${source_size_kb:-}" =~ ^[0-9]+$ ]]; then
        print_error "Could not parse source size from du output; treating as unknown."
        source_size_kb=0
      fi
    fi
  fi

  local free_space_kb
  free_space_kb="$(check_free_space_kb "$destination_base")"

  print_info "Estimated source size: ${source_size_kb} KB"
  print_info "Free space on destination filesystem: ${free_space_kb} KB"

  if [ "$source_size_kb" -gt 0 ] && [ "$free_space_kb" -gt 0 ] && [ "$source_size_kb" -gt "$free_space_kb" ]; then
    print_error "Estimated source size exceeds available free space. Copy may fail."
  fi

  local rsync_command=("rsync" "-avh" "--progress")
  if [ "$dry_run_mode" = "true" ]; then
    rsync_command+=("--dry-run")
  fi
  rsync_command+=("$source_folder"/ "$destination_folder"/)

  local command_text
  command_text="$(printf '%q ' "${rsync_command[@]}")"

  echo
  echo "Proposed command:"
  echo "  $command_text"
  echo

  print_verbose "dry_run_mode=${dry_run_mode} skip_du_mode=${skip_du_mode:-false}"
  print_verbose "rsync will run: ${command_text}"

  confirm_proceed

  local ssd_root
  ssd_root="$(cd "$destination_base" && pwd)"
  local log_file="${ssd_root}/${LOG_FILE_NAME}"

  if [ "$dry_run_mode" = "false" ]; then
    mkdir -p "$destination_folder"
  fi

  local rsync_exit=0
  set +e
  if [ "$dry_run_mode" = "true" ]; then
    print_info "Running in dry-run mode. No files will be copied."
    print_info "Running rsync dry-run; scanning the tree may take a long time..."
    print_verbose "rsync dry-run output may list many files below."
    run_with_spinner_attach "rsync dry-run" "${rsync_command[@]}"
    rsync_exit=$?
  else
    print_info "Starting rsync copy to destination..."
    "${rsync_command[@]}"
    rsync_exit=$?
  fi
  set -e

  if [ "$rsync_exit" -eq 0 ]; then
    print_info "Copy operation completed successfully."
    log_operation "$log_file" "$dry_run_mode" "$source_folder" "$destination_folder" "$command_text" "success"
  else
    print_error "Copy operation failed with exit status ${rsync_exit}."
    log_operation "$log_file" "$dry_run_mode" "$source_folder" "$destination_folder" "$command_text" "failure:${rsync_exit}"
    exit "$rsync_exit"
  fi
}

main "$@"

