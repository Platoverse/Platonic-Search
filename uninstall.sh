#!/usr/bin/env bash
# One-command uninstaller for Platonic Search on macOS and Linux.
# Removes the Platonic CLI (`platonic`) binary, the Platonic Search Zotero
# plugin, and Platonic Search local data (databases, downloaded models, and OS
# keychain entry) while leaving your Zotero library untouched. Pass --keep-data
# to preserve Platonic Search local data, or --cli-only to remove only `platonic`.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.sh | bash
#   bash uninstall.sh [--cli-only | --plugin-only] [--keep-data] [--all-profiles]
#                     [--profile <name-or-dir>] [--bin-dir <dir>] [--dry-run]
set -euo pipefail

PROG="plato-uninstall"
DEFAULT_ADDON_ID="plato@platoverse.github.io"
ADDON_ID="${PLATO_ADDON_ID:-$DEFAULT_ADDON_ID}"

CLI_ONLY=0
PLUGIN_ONLY=0
KEEP_DATA=0
ALL_PROFILES=0
PROFILE_ARG=""
BIN_DIR="${HOME:-}/.local/bin"
DRY_RUN=0
RESOLVED_PROFILE_DIR=""
RESOLVED_PROFILE_DIRS_LIST=""
DATA_SKIPPED_RUNNING=0
DATA_SKIPPED_MULTI_PROFILE=0
DATA_SKIPPED_MULTI_PROFILE_REASON=""
KEYRING_REMOVAL_SKIPPED=0
KEYRING_REMOVED_COUNT=0
KEYRING_KEPT_COUNT=0

say() {
  printf '%s: %s\n' "$PROG" "$*"
}

warn() {
  printf '%s: WARNING: %s\n' "$PROG" "$*" >&2
}

die() {
  printf '%s: ERROR: %s\n' "$PROG" "$*" >&2
  exit 1
}

usage_error() {
  printf '%s: ERROR: %s\n' "$PROG" "$*" >&2
  printf 'Run with --help for usage.\n' >&2
  exit 2
}

print_usage() {
  cat <<'EOF'
Uninstall Platonic Search (the Platonic CLI `platonic`, the Platonic Search Zotero plugin,
and Platonic Search local data). Your Zotero library is never modified.

Usage:
  uninstall.sh [OPTIONS]

Options:
  --cli-only           Remove only the Platonic CLI (`platonic`) binary (keeps plugin and local data)
  --plugin-only        Remove the Platonic Search Zotero plugin (.xpi) and local data (keeps CLI)
  --keep-data          Preserve Platonic Search local data (plato.db, feeds_index.db, feeds_decisions.db, models, encryption key)
  --all-profiles       Remove the plugin and Platonic Search local data across all Zotero profiles
  --profile <name>     Target Zotero profile name or directory path
  --bin-dir <dir>      Directory containing the `platonic` binary (default: ~/.local/bin)
  --dry-run            Show planned removals without deleting any files
  -h, --help           Show this help message and exit
EOF
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --cli-only)
        CLI_ONLY=1
        shift
        ;;
      --plugin-only)
        PLUGIN_ONLY=1
        shift
        ;;
      --keep-data)
        KEEP_DATA=1
        shift
        ;;
      --all-profiles)
        ALL_PROFILES=1
        shift
        ;;
      --profile)
        [ "$#" -ge 2 ] || usage_error "--profile requires a value"
        PROFILE_ARG="$2"
        shift 2
        ;;
      --profile=*)
        PROFILE_ARG="${1#--profile=}"
        [ -n "$PROFILE_ARG" ] || usage_error "--profile requires a non-empty value"
        shift
        ;;
      --bin-dir)
        [ "$#" -ge 2 ] || usage_error "--bin-dir requires a value"
        BIN_DIR="$2"
        shift 2
        ;;
      --bin-dir=*)
        BIN_DIR="${1#--bin-dir=}"
        [ -n "$BIN_DIR" ] || usage_error "--bin-dir requires a non-empty value"
        shift
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h|--help)
        print_usage
        exit 0
        ;;
      *)
        usage_error "unknown option: $1"
        ;;
    esac
  done

  if [ "$CLI_ONLY" -eq 1 ] && [ "$PLUGIN_ONLY" -eq 1 ]; then
    usage_error "--cli-only and --plugin-only cannot be used together"
  fi
  if [ "$ALL_PROFILES" -eq 1 ] && [ -n "$PROFILE_ARG" ]; then
    usage_error "--all-profiles and --profile cannot be used together"
  fi
  if [ "$ALL_PROFILES" -eq 1 ] && [ "$CLI_ONLY" -eq 1 ]; then
    usage_error "--all-profiles and --cli-only cannot be used together"
  fi
}

find_zotero_base_dir() {
  if [ -n "${PLATO_ZOTERO_PROFILES_DIR:-}" ]; then
    printf '%s\n' "$PLATO_ZOTERO_PROFILES_DIR"
    return 0
  fi

  local os_name="${PLATO_INSTALL_OS:-$(uname -s)}"
  case "$os_name" in
    Darwin)
      printf '%s\n' "${HOME}/Library/Application Support/Zotero"
      ;;
    Linux)
      if [ -f "${HOME}/.zotero/zotero/profiles.ini" ]; then
        printf '%s\n' "${HOME}/.zotero/zotero"
      elif [ -f "${HOME}/.var/app/org.zotero.Zotero/.zotero/zotero/profiles.ini" ]; then
        printf '%s\n' "${HOME}/.var/app/org.zotero.Zotero/.zotero/zotero"
      else
        printf '%s\n' "${HOME}/.zotero/zotero"
      fi
      ;;
    *)
      return 1
      ;;
  esac
}

resolve_zotero_profile_optional() {
  local requested="$1"

  if [ -n "$requested" ] && [ -d "$requested" ]; then
    (cd -- "$requested" && pwd)
    return 0
  fi

  local base_dir=""
  base_dir=$(find_zotero_base_dir) || return 1
  local ini_path="${base_dir}/profiles.ini"
  [ -f "$ini_path" ] || return 1

  local candidates=""
  candidates=$(awk -v base="$base_dir" -v want="$requested" '
    function trim(s) {
      sub(/^[[:space:]]+/, "", s)
      sub(/[[:space:]]+$/, "", s)
      return s
    }
    function resolve_path(p, is_rel) {
      if (is_rel == "0" || substr(p, 1, 1) == "/") return p
      return base "/" p
    }
    function base_name(p,    n, parts) {
      n = split(p, parts, "/")
      return parts[n]
    }
    BEGIN {
      sec = ""
      pcount = 0
      icount = 0
    }
    {
      sub(/\r$/, "")
      line = trim($0)
      if (line == "" || substr(line, 1, 1) == "#" || substr(line, 1, 1) == ";") next
      if (substr(line, 1, 1) == "[" && substr(line, length(line), 1) == "]") {
        sec = substr(line, 2, length(line) - 2)
        if (sec ~ /^Profile/) {
          pcount++
          p_rel[pcount] = "1"
          p_def[pcount] = "0"
          p_name[pcount] = ""
          p_path[pcount] = ""
        } else if (sec ~ /^Install/) {
          icount++
          i_def[icount] = ""
        }
        next
      }
      eq = index(line, "=")
      if (eq == 0) next
      k = trim(substr(line, 1, eq - 1))
      v = trim(substr(line, eq + 1))
      if (sec ~ /^Profile/ && pcount > 0) {
        if (k == "Name") p_name[pcount] = v
        else if (k == "Path") p_path[pcount] = v
        else if (k == "IsRelative") p_rel[pcount] = v
        else if (k == "Default") p_def[pcount] = v
      } else if (sec ~ /^Install/ && icount > 0) {
        if (k == "Default") i_def[icount] = v
      }
    }
    END {
      if (want != "") {
        for (i = 1; i <= pcount; i++) {
          if (p_path[i] == "") continue
          if (p_name[i] == want || p_path[i] == want || base_name(p_path[i]) == want) {
            print resolve_path(p_path[i], p_rel[i])
          }
        }
        for (i = 1; i <= pcount; i++) {
          if (p_path[i] == "") continue
          if (tolower(p_name[i]) == tolower(want)) {
            print resolve_path(p_path[i], p_rel[i])
          }
        }
        exit 0
      }

      for (j = 1; j <= icount; j++) {
        if (i_def[j] == "") continue
        matched = 0
        for (i = 1; i <= pcount; i++) {
          if (p_path[i] == i_def[j]) {
            print resolve_path(p_path[i], p_rel[i])
            matched = 1
          }
        }
        if (!matched) {
          print resolve_path(i_def[j], "1")
        }
      }
      for (i = 1; i <= pcount; i++) {
        if (p_path[i] != "" && p_def[i] == "1") {
          print resolve_path(p_path[i], p_rel[i])
        }
      }
      for (i = 1; i <= pcount; i++) {
        if (p_path[i] != "") {
          print resolve_path(p_path[i], p_rel[i])
        }
      }
    }
  ' "$ini_path")

  local cand=""
  while IFS= read -r cand; do
    [ -n "$cand" ] || continue
    if [ -d "$cand" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done <<< "$candidates"

  return 1
}

is_unix_lock_symlink_held() {
  local lock_link="$1"
  [ -L "$lock_link" ] || return 1
  local target=""
  target=$(readlink "$lock_link" 2>/dev/null || true)
  case "$target" in
    *:+*)
      local pid="${target##*:+}"
      local pid_re='^[1-9][0-9]*$'
      [[ "$pid" =~ $pid_re ]] || return 1
      local kill_err=""
      if kill_err=$(kill -0 "$pid" 2>&1); then
        return 0
      fi
      case "$kill_err" in
        *"Operation not permitted"*|*"not permitted"*)
          return 0
          ;;
      esac
      ;;
  esac
  return 1
}

is_unix_file_lock_held() {
  local lock_path="$1"
  [ -f "$lock_path" ] && [ ! -L "$lock_path" ] || return 1

  if command -v python3 >/dev/null 2>&1; then
    python3 - "$lock_path" <<'PY'
import errno, fcntl, os, sys
path = sys.argv[1]
flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
try:
    fd = os.open(path, flags)
except OSError:
    sys.exit(1)
try:
    would_block = {errno.EACCES, errno.EAGAIN, getattr(errno, "EWOULDBLOCK", errno.EAGAIN)}
    for probe in (fcntl.lockf, fcntl.flock):
        try:
            probe(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except OSError as exc:
            if exc.errno in would_block:
                sys.exit(0)
        else:
            try:
                probe(fd, fcntl.LOCK_UN)
            except OSError:
                pass
    sys.exit(1)
finally:
    os.close(fd)
PY
    return $?
  fi

  if command -v lsof >/dev/null 2>&1; then
    local pids=""
    pids=$(lsof -t -- "$lock_path" 2>/dev/null || true)
    [ -n "$pids" ] && return 0
    return 1
  fi

  if command -v fuser >/dev/null 2>&1; then
    fuser "$lock_path" >/dev/null 2>&1 && return 0
    return 1
  fi

  if command -v flock >/dev/null 2>&1; then
    if ! flock -n -s "$lock_path" true 2>/dev/null; then
      return 0
    fi
    return 1
  fi

  return 1
}

is_zotero_running() {
  local profile_dir="${1:-}"

  if [ -n "$profile_dir" ]; then
    if is_unix_lock_symlink_held "${profile_dir}/lock" \
      || is_unix_file_lock_held "${profile_dir}/.parentlock" \
      || is_unix_file_lock_held "${profile_dir}/parent.lock"; then
      return 0
    fi
  fi

  if [ "${PLATO_SKIP_PROCESS_CHECK:-0}" = "1" ]; then
    return 1
  fi

  if command -v pgrep >/dev/null 2>&1; then
    if pgrep -x zotero >/dev/null 2>&1 || pgrep -x zotero-bin >/dev/null 2>&1; then
      return 0
    fi
  fi

  return 1
}

remove_offline_user_js_policy() {
  local profile_dir="${1:-}"
  [ -n "$profile_dir" ] || return 0
  local user_js="${profile_dir}/user.js"

  if [ ! -e "$user_js" ] && [ ! -L "$user_js" ]; then
    return 0
  fi
  if [ -L "$user_js" ]; then
    warn "refusing to modify symlink at ${user_js}"
    return 0
  fi
  if [ ! -f "$user_js" ]; then
    warn "refusing to modify non-regular file at ${user_js}"
    return 0
  fi
  if [ ! -r "$user_js" ]; then
    warn "skipping unreadable ${user_js}; remove any Platonic Search offline policy manually if present"
    return 0
  fi

  local comment_line='// Platonic Search offline install: block outbound model downloads.'
  local scan=""
  if ! scan=$(PLATO_USERJS_CMT="$comment_line" awk '
    function trim(s) {
      sub(/^[[:space:]]+/, "", s)
      sub(/[[:space:]]+$/, "", s)
      return s
    }
    BEGIN {
      cmt = ENVIRON["PLATO_USERJS_CMT"]
      removed = 0
      nonempty = 0
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (trim(line) == cmt || line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*["\047]extensions\.plato\.egress\.encoderFetch["\047][[:space:]]*,[[:space:]]*["\047]denied["\047][[:space:]]*\)[[:space:]]*;[[:space:]]*$/) {
        removed++
        next
      }
      if (trim(line) != "") {
        nonempty++
      }
    }
    END {
      if (removed == 0) print "unchanged"
      else if (nonempty == 0) print "remove_file"
      else print "rewrite"
    }
  ' "$user_js" 2>/dev/null); then
    warn "skipping unreadable ${user_js}; remove any Platonic Search offline policy manually if present"
    return 0
  fi

  if [ "$scan" = "unchanged" ]; then
    return 0
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    if [ "$scan" = "remove_file" ]; then
      say "dry run: would remove ${user_js} (empty after removing Platonic Search offline policy)"
    else
      say "dry run: would remove Platonic Search offline egress policy from ${user_js}"
    fi
    return 0
  fi

  if [ "$scan" = "remove_file" ]; then
    rm -f -- "$user_js"
    say "removed ${user_js} (empty after removing Platonic Search offline policy)"
    return 0
  fi

  local use_crlf=0
  local cr_count=""
  cr_count=$(LC_ALL=C tr -cd '\r' < "$user_js" | wc -c | awk '{ print $1 }')
  if [ "${cr_count:-0}" -gt 0 ]; then
    use_crlf=1
  fi

  local stage_path=""
  stage_path=$(mktemp "${profile_dir}/.user.js.tmp.XXXXXX") \
    || die "failed to create staging file in ${profile_dir}"
  if ! PLATO_USERJS_CMT="$comment_line" PLATO_USERJS_CRLF="$use_crlf" awk '
    function trim(s) {
      sub(/^[[:space:]]+/, "", s)
      sub(/[[:space:]]+$/, "", s)
      return s
    }
    BEGIN {
      cmt = ENVIRON["PLATO_USERJS_CMT"]
      eol = (ENVIRON["PLATO_USERJS_CRLF"] == "1") ? "\r" : ""
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (trim(line) == cmt || line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*["\047]extensions\.plato\.egress\.encoderFetch["\047][[:space:]]*,[[:space:]]*["\047]denied["\047][[:space:]]*\)[[:space:]]*;[[:space:]]*$/) {
        next
      }
      printf "%s%s\n", line, eol
    }
  ' "$user_js" > "$stage_path"; then
    rm -f -- "$stage_path"
    die "failed to update ${user_js}"
  fi
  chmod 0644 "$stage_path"
  if ! mv -f -- "$stage_path" "$user_js"; then
    rm -f -- "$stage_path"
    die "failed to finalize ${user_js}"
  fi
  say "removed Platonic Search offline egress policy from ${user_js}"
}

is_valid_profile_hash() {
  local h="$1"
  local re='^[0-9a-f]{16}$'
  [[ "$h" =~ $re ]]
}

find_plato_config_root() {
  if [ -n "${PLATO_CONFIG_ROOT:-}" ]; then
    printf '%s\n' "$PLATO_CONFIG_ROOT"
    return 0
  fi
  if [ -n "${PLATO_PROFILE_ROOT:-}" ]; then
    printf '%s\n' "$PLATO_PROFILE_ROOT"
    return 0
  fi

  local os_name="${PLATO_INSTALL_OS:-$(uname -s)}"
  case "$os_name" in
    Darwin)
      [ -n "${HOME:-}" ] || return 1
      printf '%s\n' "${HOME}/Library/Application Support/Plato"
      ;;
    Linux)
      if [ -n "${XDG_CONFIG_HOME:-}" ]; then
        printf '%s\n' "${XDG_CONFIG_HOME}/plato"
      elif [ -n "${HOME:-}" ]; then
        printf '%s\n' "${HOME}/.config/plato"
      else
        return 1
      fi
      ;;
    *)
      return 1
      ;;
  esac
}

parse_zotero_data_dir_from_prefs() {
  local profile_dir="$1"
  local prefs="${profile_dir}/prefs.js"
  [ -f "$prefs" ] && [ ! -L "$prefs" ] || return 1

  awk '
    function unescape_js(s,    out, i, n, ch, nxt) {
      out = ""
      n = length(s)
      for (i = 1; i <= n; i++) {
        ch = substr(s, i, 1)
        if (ch == "\\" && i < n) {
          nxt = substr(s, i + 1, 1)
          if (nxt == "\\" || nxt == "\"" || nxt == "/") {
            out = out nxt
            i++
            continue
          }
        }
        out = out ch
      }
      return out
    }
    BEGIN {
      use_custom = ""
      data_dir = ""
    }
    {
      sub(/\r$/, "")
      line = $0
      if (line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*"extensions\.zotero\.useDataDir"[[:space:]]*,[[:space:]]*(true|false)[[:space:]]*\)[[:space:]]*;/) {
        if (line ~ /,[[:space:]]*true[[:space:]]*\)/) use_custom = "true"
        else use_custom = "false"
      }
      if (line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*"extensions\.zotero\.dataDir"[[:space:]]*,[[:space:]]*".*"[[:space:]]*\)[[:space:]]*;[[:space:]]*$/) {
        s = line
        sub(/^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*"extensions\.zotero\.dataDir"[[:space:]]*,[[:space:]]*"/, "", s)
        sub(/"[[:space:]]*\)[[:space:]]*;[[:space:]]*$/, "", s)
        data_dir = unescape_js(s)
      }
    }
    END {
      if (use_custom == "true" && data_dir != "") {
        print data_dir
      }
    }
  ' "$prefs"
}

find_zotero_data_dir() {
  local profile_dir="${1:-}"
  if [ -n "${PLATO_ZOTERO_DATA_DIR:-}" ]; then
    printf '%s\n' "$PLATO_ZOTERO_DATA_DIR"
    return 0
  fi
  if [ -n "${PLATO_DATA_DIR:-}" ]; then
    printf '%s\n' "$PLATO_DATA_DIR"
    return 0
  fi
  if [ -n "$profile_dir" ]; then
    local from_prefs=""
    from_prefs=$(parse_zotero_data_dir_from_prefs "$profile_dir" || true)
    if [ -n "$from_prefs" ]; then
      printf '%s\n' "$from_prefs"
      return 0
    fi
  fi
  if [ -n "${HOME:-}" ]; then
    printf '%s\n' "${HOME}/Zotero"
    return 0
  fi
  return 1
}

has_plato_build_facts_marker() {
  local target="$1"
  [ -f "$target" ] || return 1
  LC_ALL=C grep -F -a -q 'PLATO-BUILD-FACTS/1' "$target" 2>/dev/null
}

is_plato_owned_bin() {
  local target="$1"
  if [ -L "$target" ]; then
    local link_target=""
    link_target=$(readlink "$target" 2>/dev/null || true)
    case "$link_target" in
      *Platonic-Search*|*plato@*|*platonic-cli-*|*plato-cli-*|*rust-sidecar*|*/plato.app/*|*/plato/sidecar-payload/*|*/assets/sidecar/*/platonic)
        return 0
        ;;
    esac
    if [ ! -e "$target" ]; then
      return 1
    fi
  fi
  has_plato_build_facts_marker "$target"
}

plato_supports_subcommand() {
  local plato_bin="$1"
  local group="$2"
  local verb="$3"
  [ -f "$plato_bin" ] && [ -x "$plato_bin" ] || return 1
  has_plato_build_facts_marker "$plato_bin" || return 1
  (
    unset PLATO_OUTPUT
    "$plato_bin" "$group" "$verb" --help >/dev/null 2>&1
  )
}

find_plato_prune_bin() {
  local zotero_data_dir="${1:-}"
  local bin_cand="${BIN_DIR}/platonic"
  if plato_supports_subcommand "$bin_cand" profiles prune; then
    printf '%s\n' "$bin_cand"
    return 0
  fi

  local path_cand=""
  path_cand=$(command -v 'platonic' 2>/dev/null || true)
  if [ -n "$path_cand" ] && [ "$path_cand" != "$bin_cand" ]; then
    if plato_supports_subcommand "$path_cand" profiles prune; then
      printf '%s\n' "$path_cand"
      return 0
    fi
  fi

  if [ -n "$zotero_data_dir" ] && [ "$zotero_data_dir" != "/" ]; then
    local plato_dir="${zotero_data_dir}/plato"
    local payload_root="${plato_dir}/sidecar-payload"
    if [ ! -L "$plato_dir" ] && [ -d "$plato_dir" ] && [ ! -L "$payload_root" ] && [ -d "$payload_root" ]; then
      local direct="${payload_root}/platonic"
      if [ ! -L "$direct" ] && plato_supports_subcommand "$direct" profiles prune; then
        printf '%s\n' "$direct"
        return 0
      fi

      local sub=""
      for sub in "$payload_root"/*; do
        [ -d "$sub" ] && [ ! -L "$sub" ] || continue
        local nested="${sub}/platonic"
        if [ ! -L "$nested" ] && plato_supports_subcommand "$nested" profiles prune; then
          printf '%s\n' "$nested"
          return 0
        fi
        local sidecar_root="${sub}/assets/sidecar"
        if [ ! -L "${sub}/assets" ] && [ -d "${sub}/assets" ] && [ ! -L "$sidecar_root" ] && [ -d "$sidecar_root" ]; then
          local triple_dir=""
          for triple_dir in "$sidecar_root"/*; do
            [ -d "$triple_dir" ] && [ ! -L "$triple_dir" ] || continue
            local payload_bin="${triple_dir}/platonic"
            if [ ! -L "$payload_bin" ] && plato_supports_subcommand "$payload_bin" profiles prune; then
              printf '%s\n' "$payload_bin"
              return 0
            fi
          done
        fi
      done

      local direct_sidecar="${payload_root}/assets/sidecar"
      if [ ! -L "${payload_root}/assets" ] && [ -d "${payload_root}/assets" ] && [ ! -L "$direct_sidecar" ] && [ -d "$direct_sidecar" ]; then
        local direct_triple=""
        for direct_triple in "$direct_sidecar"/*; do
          [ -d "$direct_triple" ] && [ ! -L "$direct_triple" ] || continue
          local direct_bin="${direct_triple}/platonic"
          if [ ! -L "$direct_bin" ] && plato_supports_subcommand "$direct_bin" profiles prune; then
            printf '%s\n' "$direct_bin"
            return 0
          fi
        done
      fi
    fi
  fi

  return 1
}

list_all_zotero_profiles() {
  local base_dir=""
  base_dir=$(find_zotero_base_dir) || return 1
  local ini_path="${base_dir}/profiles.ini"
  [ -f "$ini_path" ] || return 1

  local raw_candidates=""
  raw_candidates=$(awk -v base="$base_dir" '
    function trim(s) {
      sub(/^[[:space:]]+/, "", s)
      sub(/[[:space:]]+$/, "", s)
      return s
    }
    function resolve_path(p, is_rel) {
      if (is_rel == "0" || substr(p, 1, 1) == "/") return p
      return base "/" p
    }
    BEGIN {
      sec = ""
      pcount = 0
      icount = 0
    }
    {
      sub(/\r$/, "")
      line = trim($0)
      if (line == "" || substr(line, 1, 1) == "#" || substr(line, 1, 1) == ";") next
      if (substr(line, 1, 1) == "[" && substr(line, length(line), 1) == "]") {
        sec = substr(line, 2, length(line) - 2)
        if (sec ~ /^Profile/) {
          pcount++
          p_rel[pcount] = "1"
          p_path[pcount] = ""
        } else if (sec ~ /^Install/) {
          icount++
          i_def[icount] = ""
        }
        next
      }
      eq = index(line, "=")
      if (eq == 0) next
      k = trim(substr(line, 1, eq - 1))
      v = trim(substr(line, eq + 1))
      if (sec ~ /^Profile/ && pcount > 0) {
        if (k == "Path") p_path[pcount] = v
        else if (k == "IsRelative") p_rel[pcount] = v
      } else if (sec ~ /^Install/ && icount > 0) {
        if (k == "Default") i_def[icount] = v
      }
    }
    END {
      for (i = 1; i <= pcount; i++) {
        if (p_path[i] != "") {
          print resolve_path(p_path[i], p_rel[i])
        }
      }
      for (j = 1; j <= icount; j++) {
        if (i_def[j] != "") {
          print resolve_path(i_def[j], "1")
        }
      }
    }
  ' "$ini_path")

  local seen_list=""
  local cand=""
  while IFS= read -r cand; do
    [ -n "$cand" ] && [ -d "$cand" ] || continue
    local resolved_cand=""
    resolved_cand=$(cd -- "$cand" && pwd) || continue
    case "
${seen_list}
" in
      *"
${resolved_cand}
"*) continue ;;
    esac
    if [ -z "$seen_list" ]; then
      seen_list="$resolved_cand"
    else
      seen_list="${seen_list}
${resolved_cand}"
    fi
    printf '%s\n' "$resolved_cand"
  done <<< "$raw_candidates"
}

count_profiles_ini_entries() {
  local base_dir=""
  base_dir=$(find_zotero_base_dir) || { printf '0\n'; return 0; }
  local ini_path="${base_dir}/profiles.ini"
  if [ ! -f "$ini_path" ]; then
    printf '0\n'
    return 0
  fi

  local raw_candidates=""
  raw_candidates=$(awk -v base="$base_dir" '
    function trim(s) {
      sub(/^[[:space:]]+/, "", s)
      sub(/[[:space:]]+$/, "", s)
      return s
    }
    function resolve_path(p, is_rel) {
      if (is_rel == "0" || substr(p, 1, 1) == "/") return p
      return base "/" p
    }
    BEGIN {
      sec = ""
      pcount = 0
      icount = 0
    }
    {
      sub(/\r$/, "")
      line = trim($0)
      if (line == "" || substr(line, 1, 1) == "#" || substr(line, 1, 1) == ";") next
      if (substr(line, 1, 1) == "[" && substr(line, length(line), 1) == "]") {
        sec = substr(line, 2, length(line) - 2)
        if (sec ~ /^Profile/) {
          pcount++
          p_rel[pcount] = "1"
          p_path[pcount] = ""
        } else if (sec ~ /^Install/) {
          icount++
          i_def[icount] = ""
        }
        next
      }
      eq = index(line, "=")
      if (eq == 0) next
      k = trim(substr(line, 1, eq - 1))
      v = trim(substr(line, eq + 1))
      if (sec ~ /^Profile/ && pcount > 0) {
        if (k == "Path") p_path[pcount] = v
        else if (k == "IsRelative") p_rel[pcount] = v
      } else if (sec ~ /^Install/ && icount > 0) {
        if (k == "Default") i_def[icount] = v
      }
    }
    END {
      for (i = 1; i <= pcount; i++) {
        if (p_path[i] != "") {
          print resolve_path(p_path[i], p_rel[i])
        }
      }
      for (j = 1; j <= icount; j++) {
        if (i_def[j] != "") {
          print resolve_path(i_def[j], "1")
        }
      }
    }
  ' "$ini_path")

  local seen_list=""
  local count=0
  local cand=""
  while IFS= read -r cand; do
    [ -n "$cand" ] || continue
    while [ "${cand%/}" != "$cand" ] && [ "$cand" != "/" ]; do
      cand="${cand%/}"
    done
    local norm_cand="$cand"
    if [ -d "$cand" ]; then
      norm_cand=$(cd -- "$cand" && pwd) || norm_cand="$cand"
    fi
    case "
${seen_list}
" in
      *"
${norm_cand}
"*) continue ;;
    esac
    if [ -z "$seen_list" ]; then
      seen_list="$norm_cand"
    else
      seen_list="${seen_list}
${norm_cand}"
    fi
    count=$((count + 1))
  done <<< "$raw_candidates"
  printf '%s\n' "$count"
}

profile_has_addon_installed() {
  local pdir="$1"
  [ -n "$pdir" ] && [ -d "$pdir" ] || return 1
  local ext_dir="${pdir}/extensions"
  [ -d "$ext_dir" ] && [ ! -L "$ext_dir" ] || return 1
  if [ -e "${ext_dir}/${ADDON_ID}.xpi" ] || [ -L "${ext_dir}/${ADDON_ID}.xpi" ] \
    || [ -d "${ext_dir}/${ADDON_ID}" ] || [ -L "${ext_dir}/${ADDON_ID}" ]; then
    return 0
  fi
  return 1
}

any_other_profile_has_addon() {
  local all_dirs=""
  all_dirs=$(list_all_zotero_profiles || true)
  [ -n "$all_dirs" ] || return 1
  local target_canon=""
  if [ -n "$RESOLVED_PROFILE_DIR" ]; then
    if [ -d "$RESOLVED_PROFILE_DIR" ]; then
      target_canon=$(cd -- "$RESOLVED_PROFILE_DIR" && pwd) || target_canon="$RESOLVED_PROFILE_DIR"
    else
      target_canon="$RESOLVED_PROFILE_DIR"
    fi
  fi
  local pdir=""
  while IFS= read -r pdir; do
    [ -n "$pdir" ] || continue
    if [ -n "$target_canon" ] && [ "$pdir" = "$target_canon" ]; then
      continue
    fi
    if profile_has_addon_installed "$pdir"; then
      return 0
    fi
  done <<< "$all_dirs"
  return 1
}

uninstall_plugin_from_single_profile() {
  local profile_dir="$1"
  local explicit_profile_arg="$2"
  local plato_bin="${BIN_DIR}/platonic"

  local id_re='^[A-Za-z0-9._@-]+$'
  if [[ ! "$ADDON_ID" =~ $id_re ]] || [ "$ADDON_ID" = "." ] || [ "$ADDON_ID" = ".." ]; then
    die "unsafe add-on id: '${ADDON_ID}'"
  fi

  local ext_dir="${profile_dir}/extensions"
  if [ -L "$ext_dir" ]; then
    warn "refusing to modify symlinked extensions directory at ${ext_dir}"
    return 0
  fi

  local xpi_target="${ext_dir}/${ADDON_ID}.xpi"
  local dir_target="${ext_dir}/${ADDON_ID}"

  if [ "$DRY_RUN" -eq 1 ]; then
    if [ -e "$xpi_target" ] || [ -L "$xpi_target" ]; then
      say "dry run: would remove ${xpi_target}"
    elif [ -d "$dir_target" ]; then
      say "dry run: would remove ${dir_target}"
    else
      say "dry run: Platonic Search plugin is not installed in ${profile_dir}/extensions"
    fi
    return 0
  fi

  if plato_supports_subcommand "$plato_bin" plugin uninstall; then
    local -a cmd=("$plato_bin" plugin uninstall)
    if [ -n "$explicit_profile_arg" ]; then
      cmd+=(--profile "$explicit_profile_arg")
    fi
    if "${cmd[@]+"${cmd[@]}"}"; then
      say "removed Platonic Search plugin via 'platonic plugin uninstall'"
      if is_zotero_running "$profile_dir"; then
        warn "Zotero appears to be running. Please restart Zotero to finish unloading Platonic Search."
      fi
      return 0
    fi
  fi

  local removed=0
  if [ -e "$xpi_target" ] || [ -L "$xpi_target" ]; then
    rm -f -- "$xpi_target"
    say "removed ${xpi_target}"
    removed=1
  fi
  if [ -d "$dir_target" ] && [ ! -L "$dir_target" ]; then
    rm -rf -- "$dir_target"
    say "removed ${dir_target}"
    removed=1
  fi

  if [ "$removed" -eq 1 ]; then
    if is_zotero_running "$profile_dir"; then
      warn "Zotero appears to be running. Please restart Zotero to finish unloading Platonic Search."
    elif [ -f "${profile_dir}/addonStartup.json.lz4" ] && [ ! -L "${profile_dir}/addonStartup.json.lz4" ]; then
      rm -f -- "${profile_dir}/addonStartup.json.lz4"
      say "cleared Zotero's extension startup cache so it updates on next launch"
    fi
  else
    say "Platonic Search plugin is not installed in ${profile_dir}/extensions"
  fi
}

uninstall_zotero_plugin() {
  if [ "$ALL_PROFILES" -eq 1 ]; then
    local all_dirs=""
    all_dirs=$(list_all_zotero_profiles || true)
    RESOLVED_PROFILE_DIRS_LIST="$all_dirs"
    if [ -z "$all_dirs" ]; then
      say "no Zotero profile found; skipping plugin removal"
      return 0
    fi
    local pdir=""
    while IFS= read -r pdir; do
      [ -n "$pdir" ] || continue
      if [ -z "$RESOLVED_PROFILE_DIR" ]; then
        RESOLVED_PROFILE_DIR="$pdir"
      fi
      uninstall_plugin_from_single_profile "$pdir" "$pdir"
    done <<< "$all_dirs"
    return 0
  fi

  local profile_dir=""
  profile_dir=$(resolve_zotero_profile_optional "$PROFILE_ARG" || true)
  RESOLVED_PROFILE_DIR="$profile_dir"
  RESOLVED_PROFILE_DIRS_LIST="$profile_dir"

  if [ -z "$profile_dir" ]; then
    if [ -n "$PROFILE_ARG" ]; then
      die "Zotero profile '${PROFILE_ARG}' not found"
    fi
    say "no Zotero profile found; skipping plugin removal"
    return 0
  fi

  uninstall_plugin_from_single_profile "$profile_dir" "$PROFILE_ARG"
}

uninstall_cli_binary() {
  local plato_bin="${BIN_DIR}/platonic"

  if [ -e "$plato_bin" ] || [ -L "$plato_bin" ]; then
    if ! is_plato_owned_bin "$plato_bin"; then
      die "refusing to remove non-Plato file at ${plato_bin} (pass --plugin-only or remove it manually)"
    fi
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    if [ -e "$plato_bin" ] || [ -L "$plato_bin" ]; then
      say "dry run: would remove ${plato_bin}"
    else
      say "dry run: Platonic CLI not found at ${plato_bin}"
    fi
    return 0
  fi

  if [ -x "$plato_bin" ] && plato_supports_subcommand "$plato_bin" self uninstall-path; then
    if "$plato_bin" self uninstall-path --bin-dir "$BIN_DIR" >/dev/null 2>&1; then
      say "cleaned user PATH via 'platonic self uninstall-path'"
    fi
  fi

  if [ -e "$plato_bin" ] || [ -L "$plato_bin" ]; then
    rm -f -- "$plato_bin"
    say "removed ${plato_bin}"
  else
    say "Platonic CLI not found at ${plato_bin}"
  fi
}

remove_plato_data_subdir() {
  local zotero_data_dir="$1"
  if [ -z "$zotero_data_dir" ] || [ "$zotero_data_dir" = "/" ]; then
    return 0
  fi
  while [ "${zotero_data_dir%/}" != "$zotero_data_dir" ] && [ "$zotero_data_dir" != "/" ]; do
    zotero_data_dir="${zotero_data_dir%/}"
  done
  [ -n "$zotero_data_dir" ] && [ "$zotero_data_dir" != "/" ] || return 0
  local plato_data_dir="${zotero_data_dir}/plato"
  if [ "${plato_data_dir##*/}" = "plato" ]; then
    if [ -L "$plato_data_dir" ]; then
      warn "refusing to remove symlink at ${plato_data_dir}"
    elif [ -d "$plato_data_dir" ]; then
      if [ "$DRY_RUN" -eq 1 ]; then
        say "dry run: would remove ${plato_data_dir} (downloaded models and sidecar payload)"
      else
        rm -rf -- "$plato_data_dir"
        say "removed ${plato_data_dir} (downloaded models and sidecar payload)"
      fi
    fi
  fi
}

any_target_zotero_running() {
  if [ -n "$RESOLVED_PROFILE_DIRS_LIST" ]; then
    local pdir=""
    while IFS= read -r pdir; do
      [ -n "$pdir" ] || continue
      if is_zotero_running "$pdir"; then
        return 0
      fi
    done <<< "$RESOLVED_PROFILE_DIRS_LIST"
    return 1
  fi
  is_zotero_running "$RESOLVED_PROFILE_DIR"
}

uninstall_local_data() {
  if [ "$DRY_RUN" -eq 0 ] && any_target_zotero_running; then
    DATA_SKIPPED_RUNNING=1
    warn "Zotero appears to be running; skipping removal of Platonic Search local data (plato.db, feeds_index.db, feeds_decisions.db, downloaded models, and encryption key). Close Zotero and re-run this uninstaller to clear remaining local data."
    return 0
  fi

  local zotero_data_dir=""
  zotero_data_dir=$(find_zotero_data_dir "$RESOLVED_PROFILE_DIR" || true)
  if [ -n "$zotero_data_dir" ]; then
    while [ "${zotero_data_dir%/}" != "$zotero_data_dir" ] && [ "$zotero_data_dir" != "/" ]; do
      zotero_data_dir="${zotero_data_dir%/}"
    done
  fi

  local prune_bin=""
  if [ "$DRY_RUN" -eq 0 ]; then
    prune_bin=$(find_plato_prune_bin "$zotero_data_dir" || true)
  fi

  local config_root=""
  config_root=$(find_plato_config_root || true)
  local hash_dir_count=0
  if [ -n "$config_root" ] && [ "$config_root" != "/" ] && [ ! -L "$config_root" ] && [ -d "$config_root" ]; then
    local scan_entry=""
    for scan_entry in "$config_root"/*; do
      [ -d "$scan_entry" ] && [ ! -L "$scan_entry" ] || continue
      if is_valid_profile_hash "${scan_entry##*/}"; then
        hash_dir_count=$((hash_dir_count + 1))
      fi
    done
  fi

  if [ "$ALL_PROFILES" -eq 0 ]; then
    local ini_profile_count=0
    ini_profile_count=$(count_profiles_ini_entries || true)
    if [ "$hash_dir_count" -gt 1 ]; then
      DATA_SKIPPED_MULTI_PROFILE=1
      DATA_SKIPPED_MULTI_PROFILE_REASON="hash_dirs"
      warn "found ${hash_dir_count} Platonic Search profile directories under ${config_root}; skipping cross-profile database and keychain removal (plato.db, feeds_index.db, feeds_decisions.db, grants.db, audit.jsonl, and OS keys) so other Zotero profiles stay intact. Pass --all-profiles to remove all profiles, run 'platonic profiles prune --profile <hash> --yes', or uninstall inside Zotero (Tools > Plugins) to clear a single profile."
      return 0
    elif [ "${ini_profile_count:-0}" -gt 1 ]; then
      DATA_SKIPPED_MULTI_PROFILE=1
      DATA_SKIPPED_MULTI_PROFILE_REASON="profiles_ini"
      warn "Zotero profiles.ini lists ${ini_profile_count} profiles; skipping Platonic Search local data and OS keyring removal (plato.db, feeds_index.db, feeds_decisions.db, grants.db, audit.jsonl, downloaded models, and OS keys) so other Zotero profiles stay intact. Pass --all-profiles to remove the plugin and local data across all profiles, run 'platonic profiles prune --profile <hash> --yes', or uninstall inside Zotero (Tools > Plugins) to clear a single profile."
      return 0
    elif any_other_profile_has_addon; then
      DATA_SKIPPED_MULTI_PROFILE=1
      DATA_SKIPPED_MULTI_PROFILE_REASON="other_addon"
      warn "another Zotero profile still has Platonic Search installed; skipping Platonic Search local data and OS keyring removal (plato.db, feeds_index.db, feeds_decisions.db, grants.db, audit.jsonl, downloaded models, and OS keys) so that profile stays intact. Pass --all-profiles to remove the plugin and local data across all profiles, run 'platonic profiles prune --profile <hash> --yes', or uninstall inside Zotero (Tools > Plugins) to clear a single profile."
      return 0
    fi
  fi

  if [ -n "$config_root" ] && [ "$config_root" != "/" ]; then
    if [ -L "$config_root" ]; then
      warn "refusing to scan symlink at ${config_root}"
    elif [ -d "$config_root" ]; then
      local os_name="${PLATO_INSTALL_OS:-$(uname -s)}"
      local entry=""
      for entry in "$config_root"/*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        local name="${entry##*/}"
        if ! is_valid_profile_hash "$name"; then
          continue
        fi
        if [ -L "$entry" ] || [ ! -d "$entry" ]; then
          warn "refusing to remove non-directory or symlink at ${entry}"
          continue
        fi
        if [ "$DRY_RUN" -eq 1 ]; then
          say "dry run: would prune Platonic Search profile ${name} (${entry}) and its OS keychain entry"
          continue
        fi
        if [ -n "$prune_bin" ]; then
          local prune_out=""
          local prune_rc=0
          if prune_out=$(
            unset PLATO_OUTPUT
            PLATO_PROFILE_ROOT="$config_root" "$prune_bin" profiles prune --profile "$name" --yes 2>&1
          ); then
            case "$prune_out" in
              *"credential store cleanup failed"*|*"encryption key cleanup failed"*)
                KEYRING_REMOVAL_SKIPPED=1
                if [ "$os_name" = "Darwin" ]; then
                  warn "removed profile files for ${name}, but 'platonic profiles prune' could not clear its macOS Keychain entry. Open Keychain Access, search for 'plato-db-install-secret/${name}' (service 'Plato'), and delete it if present."
                else
                  warn "removed profile files for ${name}, but 'platonic profiles prune' could not clear its OS keyring entry. Remove any 'plato-db-install-secret/${name}' entry (service 'Plato') in your desktop keyring manager or with 'secret-tool clear service Plato username plato-db-install-secret/${name}'."
                fi
                ;;
              *"removed encryption key"*)
                KEYRING_REMOVED_COUNT=$((KEYRING_REMOVED_COUNT + 1))
                say "pruned Platonic Search profile ${name} and removed encryption key via 'platonic profiles prune'"
                ;;
              *"encryption key kept"*)
                KEYRING_KEPT_COUNT=$((KEYRING_KEPT_COUNT + 1))
                say "pruned Platonic Search profile ${name} via 'platonic profiles prune' (encryption key kept)"
                ;;
              *"no encryption key present"*)
                say "pruned Platonic Search profile ${name} via 'platonic profiles prune' (no encryption key was present)"
                ;;
              *)
                KEYRING_REMOVAL_SKIPPED=1
                if [ "$os_name" = "Darwin" ]; then
                  warn "pruned profile files for ${name}, but could not confirm macOS Keychain removal from 'platonic profiles prune' output. Check Keychain Access for 'plato-db-install-secret/${name}' (service 'Plato')."
                else
                  warn "pruned profile files for ${name}, but could not confirm OS keyring removal from 'platonic profiles prune' output. Check your desktop keyring manager for 'plato-db-install-secret/${name}' (service 'Plato')."
                fi
                ;;
            esac
          else
            prune_rc=$?
            DATA_SKIPPED_RUNNING=1
            warn "skipping Platonic Search profile ${name} (${entry}): 'platonic profiles prune' exited with code ${prune_rc}, which indicates the profile is locked or in use by Zotero or a running Platonic Search process. Close Zotero and any running Platonic Search processes and re-run this uninstaller to remove remaining local data."
          fi
        else
          if [ -d "$entry" ] && [ ! -L "$entry" ]; then
            rm -rf -- "$entry"
            say "removed Platonic Search profile directory ${entry}"
          fi
          KEYRING_REMOVAL_SKIPPED=1
          if [ "$os_name" = "Darwin" ]; then
            warn "removed profile files for ${name}, but no Platonic CLI binary was available to clear its macOS Keychain entry. Open Keychain Access, search for 'plato-db-install-secret/${name}' (service 'Plato'), and delete it if present."
          else
            warn "removed profile files for ${name}, but no Platonic CLI binary was available to clear its OS keyring entry. Remove any 'plato-db-install-secret/${name}' entry (service 'Plato') in your desktop keyring manager or with 'secret-tool clear service Plato username plato-db-install-secret/${name}'."
          fi
        fi
      done

      if [ "$PLUGIN_ONLY" -eq 0 ] && [ "$DATA_SKIPPED_RUNNING" -eq 0 ]; then
        local licenses_dir="${config_root}/licenses"
        if [ -L "$licenses_dir" ]; then
          warn "refusing to remove symlink at ${licenses_dir}"
        elif [ -d "$licenses_dir" ]; then
          if [ "$DRY_RUN" -eq 1 ]; then
            say "dry run: would remove license notices in ${licenses_dir}"
          else
            local notice_name=""
            for notice_name in "THIRD-PARTY-NOTICES.txt" "LICENSE-FIRST-PARTY.txt"; do
              local notice_path="${licenses_dir}/${notice_name}"
              if [ -L "$notice_path" ]; then
                warn "refusing to remove symlink at ${notice_path}"
              elif [ -f "$notice_path" ]; then
                rm -f -- "$notice_path"
                say "removed ${notice_path}"
              fi
            done
            if rmdir -- "$licenses_dir" 2>/dev/null; then
              say "removed empty directory ${licenses_dir}"
            fi
          fi
        fi
      fi

      if [ "$DRY_RUN" -eq 0 ]; then
        if rmdir -- "$config_root" 2>/dev/null; then
          say "removed empty config directory ${config_root}"
        fi
      fi
    fi
  fi

  if [ "$DATA_SKIPPED_MULTI_PROFILE" -eq 0 ] && [ "$DATA_SKIPPED_RUNNING" -eq 0 ]; then
    if [ "$ALL_PROFILES" -eq 1 ] && [ -n "$RESOLVED_PROFILE_DIRS_LIST" ]; then
      local seen_data_dirs=""
      local pdir=""
      while IFS= read -r pdir; do
        [ -n "$pdir" ] || continue
        local p_data_dir=""
        p_data_dir=$(find_zotero_data_dir "$pdir" || true)
        [ -n "$p_data_dir" ] || continue
        case "
${seen_data_dirs}
" in
          *"
${p_data_dir}
"*) continue ;;
        esac
        if [ -z "$seen_data_dirs" ]; then
          seen_data_dirs="$p_data_dir"
        else
          seen_data_dirs="${seen_data_dirs}
${p_data_dir}"
        fi
        remove_plato_data_subdir "$p_data_dir"
      done <<< "$RESOLVED_PROFILE_DIRS_LIST"
    else
      remove_plato_data_subdir "$zotero_data_dir"
    fi
  fi
}

main() {
  parse_args "$@"

  if [ "$CLI_ONLY" -eq 0 ]; then
    uninstall_zotero_plugin
    if [ -n "$RESOLVED_PROFILE_DIRS_LIST" ]; then
      local udir=""
      while IFS= read -r udir; do
        [ -n "$udir" ] || continue
        remove_offline_user_js_policy "$udir"
      done <<< "$RESOLVED_PROFILE_DIRS_LIST"
    elif [ -n "$RESOLVED_PROFILE_DIR" ]; then
      remove_offline_user_js_policy "$RESOLVED_PROFILE_DIR"
    fi
    if [ "$KEEP_DATA" -eq 0 ]; then
      uninstall_local_data
    fi
  fi
  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    uninstall_cli_binary
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    if [ "$KEEP_DATA" -eq 1 ] || [ "$CLI_ONLY" -eq 1 ]; then
      say "dry run complete; no files were deleted. Your Zotero library and Platonic Search local data would remain untouched."
    elif [ "$DATA_SKIPPED_MULTI_PROFILE" -eq 1 ]; then
      if [ "$DATA_SKIPPED_MULTI_PROFILE_REASON" = "hash_dirs" ]; then
        say "dry run complete; no files were deleted. Multiple Platonic Search profiles were found, so profile databases and OS keyring entries would be preserved unless --all-profiles is passed."
      else
        say "dry run complete; no files were deleted. Multiple Zotero profiles were detected, so Platonic Search local data and OS keyring entries would be preserved unless --all-profiles is passed."
      fi
    else
      say "dry run complete; no files were deleted. Your Zotero library would remain untouched; Platonic Search local data, downloaded models, and encryption key would be removed."
    fi
  elif [ "$KEEP_DATA" -eq 1 ] || [ "$CLI_ONLY" -eq 1 ]; then
    say "uninstall complete. Your Zotero library and Platonic Search local data were preserved."
  elif [ "$DATA_SKIPPED_RUNNING" -eq 1 ]; then
    say "uninstall complete for uninstalled components. Zotero or a Platonic Search process was running (or a profile was locked), so Platonic Search local data was skipped; close Zotero and any running Platonic Search processes and re-run to remove remaining local data."
  elif [ "$DATA_SKIPPED_MULTI_PROFILE" -eq 1 ]; then
    if [ "$DATA_SKIPPED_MULTI_PROFILE_REASON" = "hash_dirs" ]; then
      say "uninstall complete for targeted components. Multiple Platonic Search profiles were found, so profile databases and OS keyring entries were preserved (see warning above)."
    else
      say "uninstall complete for targeted components. Multiple Zotero profiles were detected, so Platonic Search local data and OS keyring entries were preserved; pass --all-profiles to remove data across all profiles (see warning above)."
    fi
  elif [ "$KEYRING_REMOVAL_SKIPPED" -eq 1 ]; then
    say "uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed, but any remaining OS keyring entry could not be cleared automatically (see warning above)."
  elif [ "$KEYRING_KEPT_COUNT" -gt 0 ] && [ "$KEYRING_REMOVED_COUNT" -gt 0 ]; then
    say "uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed (some encryption keys were removed and some were kept)."
  elif [ "$KEYRING_KEPT_COUNT" -gt 0 ]; then
    say "uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed (encryption key kept)."
  elif [ "$KEYRING_REMOVED_COUNT" -gt 0 ]; then
    say "uninstall complete. Your Zotero library was untouched; Platonic Search local data, downloaded models, and encryption key were removed."
  else
    say "uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed (no encryption key was present)."
  fi
}

main "$@"
