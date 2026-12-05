#!/usr/bin/env bash
# One-command uninstaller for Platonic Search on macOS and Linux.
# Removes the Platonic CLI (`platonic`) binary and/or the Platonic Search Zotero plugin while
# preserving your Zotero library and plato.db data.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.sh | bash
#   bash uninstall.sh [--cli-only | --plugin-only] [--profile <name-or-dir>]
#                     [--bin-dir <dir>] [--dry-run]
set -euo pipefail

PROG="plato-uninstall"
DEFAULT_ADDON_ID="plato@platoverse.github.io"
ADDON_ID="${PLATO_ADDON_ID:-$DEFAULT_ADDON_ID}"

CLI_ONLY=0
PLUGIN_ONLY=0
PROFILE_ARG=""
BIN_DIR="${HOME:-}/.local/bin"
DRY_RUN=0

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
Uninstall Platonic Search (the Platonic CLI `platonic` and the Platonic Search Zotero plugin).
Your Zotero library and plato.db data are preserved.

Usage:
  uninstall.sh [OPTIONS]

Options:
  --cli-only           Remove only the Platonic CLI (`platonic`) binary
  --plugin-only        Remove only the Platonic Search Zotero plugin (.xpi)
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

is_zotero_running() {
  local profile_dir="$1"

  if [ -e "${profile_dir}/parent.lock" ] || [ -e "${profile_dir}/.parentlock" ] || [ -L "${profile_dir}/lock" ]; then
    return 0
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

is_plato_owned_bin() {
  local target="$1"
  if [ -L "$target" ]; then
    local link_target=""
    link_target=$(readlink "$target" 2>/dev/null || true)
    case "$link_target" in
      *Platonic-Search*|*plato@*|*platonic-cli-*|*plato-cli-*|*rust-sidecar*|*/plato.app/*)
        return 0
        ;;
    esac
    if [ ! -e "$target" ]; then
      return 1
    fi
  fi
  [ -f "$target" ] || return 1
  if LC_ALL=C grep -F -a -q 'PLATO-BUILD-FACTS/1' "$target" 2>/dev/null; then
    return 0
  fi
  if [ -x "$target" ]; then
    local ver=""
    ver=$("$target" --version 2>/dev/null | head -n 1 || true)
    case "$ver" in
      "platonic "[0-9]*|"plato "[0-9]*)
        return 0
        ;;
    esac
    if "$target" self install-path --help >/dev/null 2>&1 \
      && ! "$target" __plato_ownership_probe__ >/dev/null 2>&1; then
      return 0
    fi
  fi
  return 1
}

plato_supports_subcommand() {
  local plato_bin="$1"
  local group="$2"
  local verb="$3"
  [ -x "$plato_bin" ] || return 1
  "$plato_bin" "$group" "$verb" --help >/dev/null 2>&1
}

uninstall_zotero_plugin() {
  local plato_bin="${BIN_DIR}/platonic"
  local profile_dir=""
  profile_dir=$(resolve_zotero_profile_optional "$PROFILE_ARG" || true)

  if [ -z "$profile_dir" ]; then
    if [ -n "$PROFILE_ARG" ]; then
      die "Zotero profile '${PROFILE_ARG}' not found"
    fi
    say "no Zotero profile found; skipping plugin removal"
    return 0
  fi

  local id_re='^[A-Za-z0-9._@-]+$'
  if [[ ! "$ADDON_ID" =~ $id_re ]] || [ "$ADDON_ID" = "." ] || [ "$ADDON_ID" = ".." ]; then
    die "unsafe add-on id: '${ADDON_ID}'"
  fi

  local xpi_target="${profile_dir}/extensions/${ADDON_ID}.xpi"
  local dir_target="${profile_dir}/extensions/${ADDON_ID}"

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
    if [ -n "$PROFILE_ARG" ]; then
      cmd+=(--profile "$PROFILE_ARG")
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
    elif [ -f "${profile_dir}/addonStartup.json.lz4" ]; then
      rm -f -- "${profile_dir}/addonStartup.json.lz4"
      say "cleared cached addonStartup.json.lz4 so Zotero rescans extensions/ on next startup"
    fi
  else
    say "Platonic Search plugin is not installed in ${profile_dir}/extensions"
  fi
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

main() {
  parse_args "$@"

  if [ "$CLI_ONLY" -eq 0 ]; then
    uninstall_zotero_plugin
  fi
  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    uninstall_cli_binary
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    say "dry run complete; no files were deleted. Your Zotero library and plato.db data remain untouched."
  else
    say "uninstall complete. Your Zotero library and plato.db data were preserved."
  fi
}

main "$@"
