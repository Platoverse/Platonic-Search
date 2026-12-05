#!/usr/bin/env bash
# One-command installer for Platonic Search on macOS (Apple silicon) and Linux (x86_64).
# Installs both the standalone Platonic CLI (`platonic`) and the Platonic Search Zotero plugin
# after fail-closed SHA256SUMS verification.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.sh | bash
#   bash install.sh [--version <X.Y.Z>] [--cli-only | --plugin-only]
#                   [--profile <name-or-dir>] [--bin-dir <dir>] [--dry-run]
#                   [--base-url <url>]
set -euo pipefail

PROG="plato-install"
RELEASE_REPO="Platoverse/Platonic-Search"
GITHUB_API_LATEST="https://api.github.com/repos/${RELEASE_REPO}/releases/latest"
GITHUB_RELEASES_BASE="https://github.com/${RELEASE_REPO}/releases"

VERSION=""
CLI_ONLY=0
PLUGIN_ONLY=0
PROFILE_ARG=""
BIN_DIR="${HOME:-}/.local/bin"
DRY_RUN=0
BASE_URL=""
TMP_DIR=""
OS_NAME=""
ARCH_NAME=""
TRIPLE=""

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
Install Platonic Search (the Platonic CLI `platonic` and the Platonic Search Zotero plugin).

Usage:
  install.sh [OPTIONS]

Options:
  --version <X.Y.Z>    Install a specific release version (default: latest)
  --cli-only           Install only the Platonic CLI (`platonic`) binary
  --plugin-only        Install only the Platonic Search Zotero plugin (.xpi)
  --profile <name>     Target Zotero profile name or directory path
  --bin-dir <dir>      Directory for the `platonic` binary (default: ~/.local/bin)
  --dry-run            Show planned actions without modifying any files
  --base-url <url>     Override release download base URL (https://, http://, or file://)
  -h, --help           Show this help message and exit
EOF
}

cleanup() {
  if [ -n "${TMP_DIR:-}" ] && [ -d "$TMP_DIR" ]; then
    rm -rf -- "$TMP_DIR"
  fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --version)
        [ "$#" -ge 2 ] || usage_error "--version requires a value"
        VERSION="$2"
        shift 2
        ;;
      --version=*)
        VERSION="${1#--version=}"
        [ -n "$VERSION" ] || usage_error "--version requires a non-empty value"
        shift
        ;;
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
      --base-url)
        [ "$#" -ge 2 ] || usage_error "--base-url requires a value"
        BASE_URL="$2"
        shift 2
        ;;
      --base-url=*)
        BASE_URL="${1#--base-url=}"
        [ -n "$BASE_URL" ] || usage_error "--base-url requires a non-empty value"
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

  if [ -z "$BIN_DIR" ] && [ "$PLUGIN_ONLY" -eq 0 ]; then
    die "cannot determine default --bin-dir (HOME is unset); pass --bin-dir <dir>"
  fi
}

normalize_version() {
  local raw="$1"
  raw="${raw#v}"
  local ver_re='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$'
  if [[ ! "$raw" =~ $ver_re ]]; then
    die "invalid release version: '$1' (expected X.Y.Z)"
  fi
  printf '%s\n' "$raw"
}

detect_platform() {
  OS_NAME="${PLATO_INSTALL_OS:-$(uname -s)}"
  ARCH_NAME="${PLATO_INSTALL_ARCH:-$(uname -m)}"

  case "$OS_NAME" in
    Linux)
      case "$ARCH_NAME" in
        x86_64|amd64)
          TRIPLE="x86_64-unknown-linux-gnu"
          ;;
        *)
          die "unsupported Linux architecture '$ARCH_NAME' (supported Unix targets: Linux x86_64, macOS arm64 on Apple silicon)"
          ;;
      esac
      ;;
    Darwin)
      case "$ARCH_NAME" in
        arm64|aarch64)
          TRIPLE="aarch64-apple-darwin"
          ;;
        *)
          die "unsupported macOS architecture '$ARCH_NAME' (supported macOS target: Apple silicon arm64)"
          ;;
      esac
      ;;
    *)
      die "unsupported operating system '$OS_NAME' (for Windows x64, use install.ps1; supported Unix targets: Linux x86_64, macOS arm64)"
      ;;
  esac
}

require_curl() {
  command -v curl >/dev/null 2>&1 || die "curl is required but was not found on PATH"
}

fetch_file() {
  local url="$1"
  local dest="$2"
  local allow_local="$3"

  case "$url" in
    file://*)
      if [ "$allow_local" -ne 1 ]; then
        die "file:// URLs are only permitted with --base-url"
      fi
      local src_path="${url#file://}"
      [ -f "$src_path" ] || die "local source file not found: $src_path"
      cp -- "$src_path" "$dest"
      ;;
    http://*)
      if [ "$allow_local" -ne 1 ]; then
        die "plain http:// URLs are only permitted with --base-url"
      fi
      require_curl
      curl -fsSL --retry 2 --retry-delay 1 -o "$dest" "$url" \
        || die "failed to download: $url"
      ;;
    https://*)
      require_curl
      curl -fsSL --proto '=https' --tlsv1.2 --retry 3 --retry-delay 1 -o "$dest" "$url" \
        || die "failed to download: $url"
      ;;
    *)
      if [ "$allow_local" -eq 1 ] && [ -f "$url" ]; then
        cp -- "$url" "$dest"
      else
        die "unsupported URL scheme: $url"
      fi
      ;;
  esac
}

infer_version_from_sums() {
  local sums_file="$1"
  local triple="$2"
  awk -v triple="$triple" '
    {
      sub(/\r$/, "")
      if (length($0) < 67) next
      h = substr($0, 1, 64)
      sep = substr($0, 65, 2)
      if (h !~ /^[0-9a-fA-F]+$/ || (sep != "  " && sep != " *")) next
      name = substr($0, 67)
      sub(/^\.\//, "", name)
      suffix = "-" triple ".tar.gz"
      prefix = "platonic-cli-v"
      if (index(name, prefix) == 1 && length(name) > length(prefix) + length(suffix)) {
        tail = substr(name, length(name) - length(suffix) + 1)
        if (tail == suffix) {
          ver = substr(name, length(prefix) + 1, length(name) - length(prefix) - length(suffix))
          print ver
          exit 0
        }
      }
    }
  ' "$sums_file"
}

resolve_latest_version_github() {
  require_curl
  local api_json=""
  local tag=""

  api_json=$(curl -fsSL --proto '=https' --tlsv1.2 \
    -H "Accept: application/vnd.github+json" \
    "$GITHUB_API_LATEST" 2>/dev/null || true)
  if [ -n "$api_json" ]; then
    tag=$(printf '%s\n' "$api_json" | awk '
      match($0, /"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"/) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^"tag_name"[[:space:]]*:[[:space:]]*"/, "", s)
        sub(/"$/, "", s)
        print s
        exit 0
      }
    ')
  fi

  if [ -z "$tag" ]; then
    local effective_url=""
    effective_url=$(curl -fsSL --proto '=https' --tlsv1.2 \
      -o /dev/null -w '%{url_effective}' \
      "${GITHUB_RELEASES_BASE}/latest" 2>/dev/null || true)
    case "$effective_url" in
      */releases/tag/*)
        tag="${effective_url##*/releases/tag/}"
        tag="${tag%%\?*}"
        tag="${tag%%#*}"
        ;;
    esac
  fi

  if [ -z "$tag" ]; then
    local latest_sums="${TMP_DIR}/latest-SHA256SUMS"
    fetch_file "${GITHUB_RELEASES_BASE}/latest/download/SHA256SUMS" "$latest_sums" 0
    tag=$(infer_version_from_sums "$latest_sums" "$TRIPLE")
  fi

  [ -n "$tag" ] || die "could not determine latest release version from ${RELEASE_REPO}; pass --version <X.Y.Z>"
  normalize_version "$tag"
}

sha256_file() {
  local path="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -- "$path" | awk '{ print tolower($1) }'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 -- "$path" | awk '{ print tolower($1) }'
  else
    die "neither sha256sum nor shasum was found; cannot verify downloads"
  fi
}

lookup_expected_sha256() {
  local sums_file="$1"
  local filename="$2"
  local result=""
  result=$(awk -v target="$filename" '
    BEGIN { found = 0; digest = ""; bad = 0 }
    {
      sub(/\r$/, "")
      if (length($0) < 67) next
      h = substr($0, 1, 64)
      sep = substr($0, 65, 2)
      if (h !~ /^[0-9a-fA-F]+$/ || (sep != "  " && sep != " *")) next
      h = tolower(h)
      name = substr($0, 67)
      sub(/^\.\//, "", name)
      if (name == target) {
        if (found == 1 && digest != h) {
          bad = 1
        }
        found = 1
        digest = h
      }
    }
    END {
      if (bad == 1) exit 3
      if (found == 0) exit 2
      print digest
    }
  ' "$sums_file") || {
    local rc=$?
    if [ "$rc" -eq 3 ]; then
      die "SHA256SUMS contains conflicting entries for '${filename}'; refusing to install"
    fi
    die "SHA256SUMS does not contain an entry for '${filename}'; refusing to install"
  }
  printf '%s\n' "$result"
}

verify_sha256() {
  local sums_file="$1"
  local file_path="$2"
  local filename="$3"
  local expected=""
  local actual=""

  expected=$(lookup_expected_sha256 "$sums_file" "$filename")
  actual=$(sha256_file "$file_path")

  if [ -z "$actual" ] || [ "$actual" != "$expected" ]; then
    printf '%s: ERROR: SHA-256 verification failed for %s\n' "$PROG" "$filename" >&2
    printf '  expected: %s\n' "$expected" >&2
    printf '  actual:   %s\n' "$actual" >&2
    die "refusing to install unverified files"
  fi
  say "verified SHA-256 for ${filename}"
}

extract_manifest_from_xpi() {
  local xpi_path="$1"
  local out_json="$2"

  if command -v unzip >/dev/null 2>&1; then
    unzip -p -- "$xpi_path" manifest.json > "$out_json" 2>/dev/null \
      || die "failed to read manifest.json from plato.xpi"
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$xpi_path" "$out_json" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "r") as zf:
    data = zf.read("manifest.json")
with open(sys.argv[2], "wb") as out:
    out.write(data)
PY
  else
    die "unzip or python3 is required to read manifest.json from plato.xpi"
  fi

  [ -s "$out_json" ] || die "manifest.json inside plato.xpi is empty"
}

parse_addon_id() {
  local manifest_path="$1"
  local addon_id=""

  if command -v python3 >/dev/null 2>&1; then
    addon_id=$(python3 - "$manifest_path" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as fh:
    doc = json.load(fh)
paths = (
    ("applications", "zotero", "id"),
    ("browser_specific_settings", "gecko", "id"),
    ("applications", "gecko", "id"),
    ("browser_specific_settings", "zotero", "id"),
)
for keys in paths:
    cur = doc
    for key in keys:
        if isinstance(cur, dict) and key in cur:
            cur = cur[key]
        else:
            cur = None
            break
    if isinstance(cur, str) and cur.strip():
        print(cur.strip())
        sys.exit(0)
sys.exit(1)
PY
    ) || true
  fi

  if [ -z "$addon_id" ]; then
    addon_id=$(awk '
      {
        sub(/\r$/, "")
        if ($0 ~ /"(zotero|gecko)"[[:space:]]*:/) {
          in_target = 1
        }
        if (in_target && match($0, /"id"[[:space:]]*:[[:space:]]*"[^"]+"/)) {
          s = substr($0, RSTART, RLENGTH)
          sub(/^"id"[[:space:]]*:[[:space:]]*"/, "", s)
          sub(/"$/, "", s)
          print s
          exit 0
        }
      }
    ' "$manifest_path")
  fi

  [ -n "$addon_id" ] || die "could not find add-on id in plato.xpi manifest.json"
  local id_re='^[A-Za-z0-9._@-]+$'
  if [[ ! "$addon_id" =~ $id_re ]] || [ "$addon_id" = "." ] || [ "$addon_id" = ".." ]; then
    die "unsafe add-on id in manifest.json: '$addon_id'"
  fi
  printf '%s\n' "$addon_id"
}

find_zotero_base_dir() {
  if [ -n "${PLATO_ZOTERO_PROFILES_DIR:-}" ]; then
    printf '%s\n' "$PLATO_ZOTERO_PROFILES_DIR"
    return 0
  fi

  case "$OS_NAME" in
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

resolve_zotero_profile() {
  local requested="$1"

  if [ -n "$requested" ] && [ -d "$requested" ]; then
    (cd -- "$requested" && pwd)
    return 0
  fi

  local base_dir=""
  base_dir=$(find_zotero_base_dir) || die "could not locate Zotero profiles directory"
  local ini_path="${base_dir}/profiles.ini"
  if [ ! -f "$ini_path" ]; then
    die "Zotero profiles.ini not found at '${ini_path}'. Open Zotero once to create a profile, or pass --profile <dir> (or --cli-only)."
  fi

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

  local chosen=""
  local cand=""
  while IFS= read -r cand; do
    [ -n "$cand" ] || continue
    if [ -d "$cand" ]; then
      chosen="$cand"
      break
    fi
  done <<< "$candidates"

  if [ -z "$chosen" ]; then
    if [ -n "$requested" ]; then
      die "Zotero profile '${requested}' not found in '${ini_path}'"
    fi
    die "no existing Zotero profile directory found in '${ini_path}'; pass --profile <dir>"
  fi

  printf '%s\n' "$chosen"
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

is_addon_already_enabled() {
  local profile_dir="$1"
  local addon_id="$2"
  local ext_json="${profile_dir}/extensions.json"
  [ -f "$ext_json" ] || return 1

  if command -v python3 >/dev/null 2>&1; then
    python3 - "$ext_json" "$addon_id" <<'PY'
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        doc = json.load(fh)
except Exception:
    sys.exit(1)
target = sys.argv[2]
addons = doc.get("addons") if isinstance(doc, dict) else None
if not isinstance(addons, list):
    sys.exit(1)
for entry in addons:
    if isinstance(entry, dict) and entry.get("id") == target:
        active = entry.get("active") is True
        not_disabled = (
            entry.get("userDisabled") is False
            and entry.get("appDisabled") is False
            and entry.get("softDisabled") is not True
        )
        if active or not_disabled:
            sys.exit(0)
        sys.exit(1)
sys.exit(1)
PY
    return $?
  fi

  # Conservative fallback without python3: require explicit active:true without userDisabled:true.
  awk -v target="\"id\":\"${addon_id}\"" '
    BEGIN { found = 0 }
    {
      gsub(/[[:space:]]+/, "", $0)
      if (index($0, target) > 0 && index($0, "\"active\":true") > 0 && index($0, "\"userDisabled\":true") == 0) {
        found = 1
      }
    }
    END { exit(found ? 0 : 1) }
  ' "$ext_json"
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

locate_extracted_cli() {
  local extract_dir="$1"
  local archive_folder="$2"
  local candidate=""

  if [ -f "${extract_dir}/${archive_folder}/platonic" ] && [ ! -L "${extract_dir}/${archive_folder}/platonic" ]; then
    candidate="${extract_dir}/${archive_folder}/platonic"
  elif [ -f "${extract_dir}/platonic" ] && [ ! -L "${extract_dir}/platonic" ]; then
    candidate="${extract_dir}/platonic"
  else
    candidate=$(find "$extract_dir" -maxdepth 2 -type f -name 'platonic' | head -n 1 || true)
  fi

  [ -n "$candidate" ] && [ -f "$candidate" ] && [ ! -L "$candidate" ] && [ -s "$candidate" ] \
    || die "verified CLI archive did not contain a valid 'platonic' binary"
  printf '%s\n' "$candidate"
}

install_cli_binary() {
  local archive_path="$1"
  local archive_folder="$2"
  local extract_dir="${TMP_DIR}/cli-extract"

  mkdir -p -- "$extract_dir"
  tar -xzf "$archive_path" -C "$extract_dir" \
    || die "failed to extract verified archive '${archive_path}'"

  local src_bin=""
  src_bin=$(locate_extracted_cli "$extract_dir" "$archive_folder")

  if [ -e "${BIN_DIR}/platonic" ] || [ -L "${BIN_DIR}/platonic" ]; then
    if ! is_plato_owned_bin "${BIN_DIR}/platonic"; then
      die "refusing to overwrite non-Plato file at ${BIN_DIR}/platonic (move/remove it or pass --bin-dir <dir>)"
    fi
  fi

  mkdir -p -- "$BIN_DIR"
  local stage_path="${BIN_DIR}/.plato-cli.tmp.$$"
  cp -- "$src_bin" "$stage_path"
  chmod 0755 "$stage_path"
  mv -f -- "$stage_path" "${BIN_DIR}/platonic"
  say "installed Platonic CLI to ${BIN_DIR}/platonic"

  if plato_supports_subcommand "${BIN_DIR}/platonic" self install-path; then
    if "${BIN_DIR}/platonic" self install-path --bin-dir "$BIN_DIR" >/dev/null 2>&1; then
      say "configured user PATH via 'platonic self install-path'"
      return 0
    fi
  fi

  case ":${PATH:-}:" in
    *":${BIN_DIR}:"*)
      say "${BIN_DIR} is already on your PATH"
      ;;
    *)
      local shell_rc="${HOME}/.profile"
      case "${SHELL:-}" in
        */zsh) shell_rc="${HOME}/.zshrc" ;;
        */bash) shell_rc="${HOME}/.bashrc" ;;
      esac
      say "add ${BIN_DIR} to your PATH by adding this line to ${shell_rc}:"
      printf '  export PATH="%s:$PATH"\n' "$BIN_DIR"
      ;;
  esac
}

install_zotero_plugin() {
  local xpi_path="$1"
  local addon_id="$2"
  local profile_dir="$3"
  local plato_bin="${BIN_DIR}/platonic"

  if is_zotero_running "$profile_dir"; then
    warn "Zotero is currently running (parent.lock/.parentlock active). Refusing to sideload while Zotero is open because Zotero does not hot-load files dropped into extensions/ and overwrites addonStartup.json.lz4 on exit."
    die "close Zotero and re-run the installer (or drag plato.xpi onto Tools → Plugins while Zotero is open for instant zero-restart activation)"
  fi

  local already_enabled=0
  if is_addon_already_enabled "$profile_dir" "$addon_id"; then
    already_enabled=1
  fi

  if plato_supports_subcommand "$plato_bin" plugin install; then
    local -a cmd=("$plato_bin" plugin install "$xpi_path")
    if [ -n "$PROFILE_ARG" ]; then
      cmd+=(--profile "$PROFILE_ARG")
    fi
    if "${cmd[@]+"${cmd[@]}"}"; then
      say "installed Platonic Search plugin via 'platonic plugin install'"
      if [ -f "${profile_dir}/addonStartup.json.lz4" ]; then
        rm -f -- "${profile_dir}/addonStartup.json.lz4"
        say "cleared cached addonStartup.json.lz4 so Zotero scans extensions/ on next startup"
      fi
      if [ "$already_enabled" -eq 1 ]; then
        say "Updated cleanly — start Zotero and Platonic Search will activate automatically."
      else
        say "Installed into your Zotero profile. Start Zotero, open Tools → Plugins, and click Enable on Platonic Search (Zotero disables newly sideloaded plugins until you click Enable once — or drag plato.xpi onto Tools → Plugins while Zotero is open for instant zero-restart activation)."
      fi
      return 0
    fi
  fi

  local ext_dir="${profile_dir}/extensions"
  mkdir -p -- "$ext_dir"
  local target_xpi="${ext_dir}/${addon_id}.xpi"
  local stage_xpi="${ext_dir}/.${addon_id}.xpi.tmp.$$"

  cp -- "$xpi_path" "$stage_xpi"
  chmod 0644 "$stage_xpi"
  mv -f -- "$stage_xpi" "$target_xpi"
  say "installed Platonic Search Zotero plugin to ${target_xpi}"

  # Zotero inherits Gecko 140's extensions.startupScanScopes = 0, so intact
  # addonStartup.json.lz4 causes startup to skip <profile>/extensions/. Removing
  # the cache while Zotero is closed forces Gecko to regenerate it and rescan.
  if [ -f "${profile_dir}/addonStartup.json.lz4" ]; then
    rm -f -- "${profile_dir}/addonStartup.json.lz4"
    say "cleared cached addonStartup.json.lz4 so Zotero scans extensions/ on next startup"
  fi

  if [ "$already_enabled" -eq 1 ]; then
    say "Updated cleanly — start Zotero and Platonic Search will activate automatically."
  else
    say "Installed into your Zotero profile. Start Zotero, open Tools → Plugins, and click Enable on Platonic Search (Zotero disables newly sideloaded plugins until you click Enable once — or drag plato.xpi onto Tools → Plugins while Zotero is open for instant zero-restart activation)."
  fi
}

main() {
  parse_args "$@"
  detect_platform

  TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/plato-install.XXXXXX") \
    || die "could not create temporary directory"

  local allow_local=0
  local download_base=""
  local sums_path="${TMP_DIR}/SHA256SUMS"

  if [ -n "$BASE_URL" ]; then
    allow_local=1
    download_base="${BASE_URL%/}"
    if [ -n "$VERSION" ]; then
      VERSION=$(normalize_version "$VERSION")
    else
      fetch_file "${download_base}/SHA256SUMS" "$sums_path" 1
      VERSION=$(infer_version_from_sums "$sums_path" "$TRIPLE")
      [ -n "$VERSION" ] || die "could not infer version from ${download_base}/SHA256SUMS; pass --version <X.Y.Z>"
      VERSION=$(normalize_version "$VERSION")
    fi
  else
    if [ -n "$VERSION" ]; then
      VERSION=$(normalize_version "$VERSION")
    else
      VERSION=$(resolve_latest_version_github)
    fi
    download_base="${GITHUB_RELEASES_BASE}/download/v${VERSION}"
  fi

  local cli_folder="platonic-cli-v${VERSION}-${TRIPLE}"
  local cli_archive="${cli_folder}.tar.gz"

  if [ "$DRY_RUN" -eq 1 ]; then
    say "dry run: platform=${OS_NAME}/${ARCH_NAME} (${TRIPLE}) version=v${VERSION}"
    say "dry run: release base=${download_base}"
    say "dry run: would download and verify SHA256SUMS (${download_base}/SHA256SUMS)"
    if [ "$PLUGIN_ONLY" -eq 0 ]; then
      say "dry run: would download ${cli_archive}, verify SHA-256, and install to ${BIN_DIR}/platonic"
    fi
    if [ "$CLI_ONLY" -eq 0 ]; then
      local dry_profile=""
      dry_profile=$(resolve_zotero_profile "$PROFILE_ARG")
      say "dry run: would download plato.xpi, verify SHA-256, install into ${dry_profile}/extensions/, and clear addonStartup.json.lz4"
      if is_zotero_running "$dry_profile"; then
        warn "Zotero is currently running (parent.lock/.parentlock active); close Zotero before installing the plugin (or drag plato.xpi onto Tools → Plugins while Zotero is open)."
      fi
    fi
    say "dry run complete; no files were modified"
    exit 0
  fi

  if [ ! -f "$sums_path" ]; then
    fetch_file "${download_base}/SHA256SUMS" "$sums_path" "$allow_local"
  fi
  [ -s "$sums_path" ] || die "downloaded SHA256SUMS is empty"

  local cli_archive_path="${TMP_DIR}/${cli_archive}"
  local xpi_path="${TMP_DIR}/plato.xpi"

  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    say "downloading ${cli_archive}..."
    fetch_file "${download_base}/${cli_archive}" "$cli_archive_path" "$allow_local"
  fi

  if [ "$CLI_ONLY" -eq 0 ]; then
    say "downloading plato.xpi..."
    fetch_file "${download_base}/plato.xpi" "$xpi_path" "$allow_local"
  fi

  # Fail-closed verification: verify EVERY downloaded artifact BEFORE extracting
  # or writing anything to the user's machine.
  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    verify_sha256 "$sums_path" "$cli_archive_path" "$cli_archive"
  fi
  if [ "$CLI_ONLY" -eq 0 ]; then
    verify_sha256 "$sums_path" "$xpi_path" "plato.xpi"
  fi

  # Validate plugin manifest, Zotero profile, and closed-profile lock state
  # BEFORE writing either target so a running Zotero never leaves a half-installed
  # state or a stale addonStartup.json.lz4 cache.
  local addon_id=""
  local profile_dir=""
  if [ "$CLI_ONLY" -eq 0 ]; then
    local manifest_json="${TMP_DIR}/manifest.json"
    extract_manifest_from_xpi "$xpi_path" "$manifest_json"
    addon_id=$(parse_addon_id "$manifest_json")
    profile_dir=$(resolve_zotero_profile "$PROFILE_ARG")
    if is_zotero_running "$profile_dir"; then
      warn "Zotero is currently running (parent.lock/.parentlock active). Refusing to sideload while Zotero is open because Zotero does not hot-load files dropped into extensions/ and overwrites addonStartup.json.lz4 on exit."
      die "close Zotero and re-run the installer (or pass --cli-only for the CLI alone, or drag plato.xpi onto Tools → Plugins while Zotero is open for instant zero-restart activation)"
    fi
  fi

  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    install_cli_binary "$cli_archive_path" "$cli_folder"
  fi
  if [ "$CLI_ONLY" -eq 0 ]; then
    install_zotero_plugin "$xpi_path" "$addon_id" "$profile_dir"
  fi

  if [ "$OS_NAME" = "Darwin" ]; then
    say "macOS note: binaries carry an ad-hoc signature. If Gatekeeper blocks first run, open System Settings -> Privacy & Security -> Open Anyway."
  fi
}

main "$@"
