#!/usr/bin/env bash
# One-command installer for Platonic Search on macOS (Apple silicon) and Linux (x86_64).
# Installs both the standalone Platonic CLI (`platonic`) and the Platonic Search Zotero plugin
# after fail-closed SHA256SUMS verification.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.sh | bash
#   bash install.sh [--version <X.Y.Z>] [--cli-only | --plugin-only]
#                   [--profile <name-or-dir>] [--bin-dir <dir>] [--dry-run]
#                   [--base-url <url>] [--proxy <url>] [--cacert <path>]
#   bash install.sh [--offline | --offline-dir <dir>] [--allow-encoder-download]
#   bash install.sh --download-offline <dir> [--offline-xpi] [--include-reranker] [--all-platforms]
set -euo pipefail

PROG="plato-install"
RELEASE_REPO="Platoverse/Platonic-Search"
if [ -n "${PLATO_API_BASE:-}" ]; then
  case "${PLATO_API_BASE%/}" in
    */releases/latest) GITHUB_API_LATEST="${PLATO_API_BASE%/}" ;;
    *) GITHUB_API_LATEST="${PLATO_API_BASE%/}/repos/${RELEASE_REPO}/releases/latest" ;;
  esac
else
  GITHUB_API_LATEST="https://api.github.com/repos/${RELEASE_REPO}/releases/latest"
fi
if [ -n "${PLATO_RELEASE_BASE:-}" ]; then
  GITHUB_RELEASES_BASE="${PLATO_RELEASE_BASE%/}"
else
  GITHUB_RELEASES_BASE="https://github.com/${RELEASE_REPO}/releases"
fi
RAW_SCRIPTS_HOST="https://raw.githubusercontent.com/${RELEASE_REPO}"

# The semantic encoder's weights are two files of one conversion, hosted by the project at a pinned revision: the
# text weights and the page-image weights. The optional reranker's are one file.
ENCODER_FILENAME="text_backbone.onnx_data"
DEFAULT_ENCODER_BYTES="698957824"
DEFAULT_ENCODER_SHA256="8af83fc048ae8c31bd2eb93ecc74d2eeb4f19208c185279be7d48589fced8a8e"
DEFAULT_ENCODER_URL="https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/text_backbone.onnx_data"

VISION_FILENAME="vision_tower.onnx_data"
DEFAULT_VISION_BYTES="200258560"
DEFAULT_VISION_SHA256="3df1d5248abd29d8e28c56e0ebb4f0dd17b9441d958730832a8082f52b46c614"
DEFAULT_VISION_URL="https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/vision_tower.onnx_data"

RERANKER_FILENAME="model.onnx_data"
DEFAULT_RERANKER_BYTES="280347648"
DEFAULT_RERANKER_SHA256="ef606b281cf51d91dfbde8ea6fb98c29bb3ec40c919113c3c6d4a0075a125100"
DEFAULT_RERANKER_URL="https://huggingface.co/Platoverse/granite-embedding-reranker-english-r2-onnx-fp16/resolve/fd6f57f6236f48581bc9a6b17180d5b3716bac02/model.onnx_data"

VERSION=""
CLI_ONLY=0
PLUGIN_ONLY=0
PROFILE_ARG=""
BIN_DIR="${HOME:-}/.local/bin"
DRY_RUN=0
BASE_URL=""
BASE_URL_EXPLICIT=0
PROXY_URL=""
CACERT_PATH=""
OFFLINE_MODE=0
OFFLINE_EXPLICIT=0
OFFLINE_DIR=""
ALLOW_ENCODER_DOWNLOAD=0
DOWNLOAD_OFFLINE_DIR=""
OFFLINE_XPI=0
INCLUDE_RERANKER=0
ALL_PLATFORMS=0
ENCODER_SHA256=""
ENCODER_BYTES=""
VISION_SHA256=""
VISION_BYTES=""
RERANKER_SHA256=""
RERANKER_BYTES=""
FOUND_MODEL_PATH=""
STAGE_CLEANUP_PATH=""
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
  --version <X.Y.Z>         Install a specific release version (default: latest)
  --cli-only                Install only the Platonic CLI (`platonic`) binary
  --plugin-only             Install only the Platonic Search Zotero plugin (.xpi)
  --profile <name>          Target Zotero profile name or directory path
  --bin-dir <dir>           Directory for the `platonic` binary (default: ~/.local/bin)
  --dry-run                 Show planned actions without modifying any files
  --base-url <url>          Override release download base URL (https://, http://, or file://)
  --proxy <url>             Route HTTPS/HTTP requests through a proxy URL (http://, https://, socks5://, socks5h://)
  --cacert <path>           Use a custom CA bundle PEM file instead of curl's default CA bundle (include system CAs if needed; never disables TLS checks)
  --offline                 Force offline installation from a local verified bundle (zero network calls)
  --offline-dir <dir>       Install offline from a specific local bundle directory (zero network calls)
  --allow-encoder-download  In offline mode, do not lock encoder downloads off in user.js
  --download-offline <dir>  Download and verify a self-contained offline bundle into <dir>
  --offline-xpi             Fetch self-contained plato-offline.xpi instead of plato.xpi and external encoder weights
  --include-reranker        Include the optional reranker in --download-offline
  --all-platforms           Include Linux, macOS, and Windows CLI archives in --download-offline
  -h, --help                Show this help message and exit
EOF
}

cleanup() {
  if [ -n "${STAGE_CLEANUP_PATH:-}" ] && [ -f "$STAGE_CLEANUP_PATH" ]; then
    rm -f -- "$STAGE_CLEANUP_PATH"
  fi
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
        BASE_URL_EXPLICIT=1
        shift 2
        ;;
      --base-url=*)
        BASE_URL="${1#--base-url=}"
        [ -n "$BASE_URL" ] || usage_error "--base-url requires a non-empty value"
        BASE_URL_EXPLICIT=1
        shift
        ;;
      --proxy)
        [ "$#" -ge 2 ] || usage_error "--proxy requires a URL"
        PROXY_URL="$2"
        shift 2
        ;;
      --proxy=*)
        PROXY_URL="${1#--proxy=}"
        [ -n "$PROXY_URL" ] || usage_error "--proxy requires a non-empty URL"
        shift
        ;;
      --cacert)
        [ "$#" -ge 2 ] || usage_error "--cacert requires a file path"
        CACERT_PATH="$2"
        shift 2
        ;;
      --cacert=*)
        CACERT_PATH="${1#--cacert=}"
        [ -n "$CACERT_PATH" ] || usage_error "--cacert requires a non-empty file path"
        shift
        ;;
      -k|--insecure)
        usage_error "TLS verification cannot be disabled; pass --cacert <path> to use a custom CA bundle PEM file"
        ;;
      --offline)
        OFFLINE_MODE=1
        OFFLINE_EXPLICIT=1
        shift
        ;;
      --offline-dir)
        [ "$#" -ge 2 ] || usage_error "--offline-dir requires a value"
        OFFLINE_DIR="$2"
        OFFLINE_MODE=1
        OFFLINE_EXPLICIT=1
        shift 2
        ;;
      --offline-dir=*)
        OFFLINE_DIR="${1#--offline-dir=}"
        [ -n "$OFFLINE_DIR" ] || usage_error "--offline-dir requires a non-empty value"
        OFFLINE_MODE=1
        OFFLINE_EXPLICIT=1
        shift
        ;;
      --allow-encoder-download)
        ALLOW_ENCODER_DOWNLOAD=1
        shift
        ;;
      --download-offline)
        [ "$#" -ge 2 ] || usage_error "--download-offline requires a directory path"
        DOWNLOAD_OFFLINE_DIR="$2"
        shift 2
        ;;
      --download-offline=*)
        DOWNLOAD_OFFLINE_DIR="${1#--download-offline=}"
        [ -n "$DOWNLOAD_OFFLINE_DIR" ] || usage_error "--download-offline requires a non-empty directory path"
        shift
        ;;
      --offline-xpi)
        OFFLINE_XPI=1
        shift
        ;;
      --include-reranker)
        INCLUDE_RERANKER=1
        shift
        ;;
      --all-platforms)
        ALL_PLATFORMS=1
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

  if [ -n "$DOWNLOAD_OFFLINE_DIR" ] && [ "$OFFLINE_EXPLICIT" -eq 1 ]; then
    usage_error "--download-offline cannot be used with --offline or --offline-dir"
  fi

  if [ "$OFFLINE_EXPLICIT" -eq 1 ] && [ "$BASE_URL_EXPLICIT" -eq 1 ]; then
    usage_error "--offline/--offline-dir cannot be used together with --base-url"
  fi

  if [ -z "$DOWNLOAD_OFFLINE_DIR" ] && [ "$INCLUDE_RERANKER" -eq 1 ]; then
    usage_error "--include-reranker can only be used with --download-offline <dir>"
  fi

  if [ -z "$DOWNLOAD_OFFLINE_DIR" ] && [ "$ALL_PLATFORMS" -eq 1 ]; then
    usage_error "--all-platforms can only be used with --download-offline <dir>"
  fi

  if [ -n "$DOWNLOAD_OFFLINE_DIR" ] && [ "$ALLOW_ENCODER_DOWNLOAD" -eq 1 ]; then
    usage_error "--allow-encoder-download cannot be used with --download-offline"
  fi

  if [ "$CLI_ONLY" -eq 1 ] && [ "$INCLUDE_RERANKER" -eq 1 ]; then
    usage_error "--include-reranker cannot be used with --cli-only"
  fi

  if [ "$CLI_ONLY" -eq 1 ] && [ "$OFFLINE_XPI" -eq 1 ]; then
    usage_error "--offline-xpi cannot be used with --cli-only"
  fi

  if [ -n "$PROXY_URL" ]; then
    case "$PROXY_URL" in
      http://*|https://*|socks5://*|socks5h://*) ;;
      *) usage_error "--proxy must start with http://, https://, socks5://, or socks5h://" ;;
    esac
    case "$PROXY_URL" in
      *[[:space:]]*) usage_error "--proxy URL must not contain whitespace" ;;
    esac
  fi

  if [ -n "$CACERT_PATH" ]; then
    if [ ! -f "$CACERT_PATH" ] || [ ! -r "$CACERT_PATH" ] || [ ! -s "$CACERT_PATH" ]; then
      usage_error "--cacert must point to an existing, readable, non-empty CA bundle file: $CACERT_PATH"
    fi
  fi

  if [ -z "$DOWNLOAD_OFFLINE_DIR" ] && [ -z "$BIN_DIR" ] && [ "$PLUGIN_ONLY" -eq 0 ]; then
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

# Run curl with optional --proxy and --cacert (replaces curl's default CA bundle; never disables TLS).
run_curl() {
  local -a cmd=(curl)
  if [ -n "$PROXY_URL" ]; then
    cmd+=(--proxy "$PROXY_URL")
  fi
  if [ -n "$CACERT_PATH" ]; then
    cmd+=(--cacert "$CACERT_PATH")
  fi
  cmd+=("$@")
  "${cmd[@]}"
}

decode_file_url_path() {
  local raw="$1"
  raw="${raw#file://}"
  case "$raw" in
    localhost/*) raw="${raw#localhost}" ;;
  esac
  case "$raw" in
    *%[0-9a-fA-F][0-9a-fA-F]*)
      PLATO_URI_RAW="$raw" awk '
        BEGIN {
          s = ENVIRON["PLATO_URI_RAW"]
          out = ""
          n = length(s)
          i = 1
          while (i <= n) {
            c = substr(s, i, 1)
            if (c == "%" && i + 2 <= n && substr(s, i + 1, 2) ~ /^[0-9a-fA-F][0-9a-fA-F]$/) {
              hex = tolower(substr(s, i + 1, 2))
              hi = index("0123456789abcdef", substr(hex, 1, 1)) - 1
              lo = index("0123456789abcdef", substr(hex, 2, 1)) - 1
              val = hi * 16 + lo
              if (val == 0) exit 2
              out = out sprintf("%c", val)
              i += 3
            } else {
              out = out c
              i += 1
            }
          }
          printf "%s", out
        }
      ' || die "invalid percent-encoded file:// URL: $1"
      ;;
    *)
      printf '%s' "$raw"
      ;;
  esac
}

fetch_file() {
  local url="$1"
  local dest="$2"
  local allow_local="$3"

  if [ "$OFFLINE_MODE" -eq 1 ]; then
    die "internal error: network fetch attempted in offline mode (${url})"
  fi

  case "$url" in
    file://*)
      if [ "$allow_local" -ne 1 ]; then
        die "file:// URLs are only permitted with --base-url"
      fi
      local src_path=""
      src_path=$(decode_file_url_path "$url")
      [ -f "$src_path" ] || die "local source file not found: $src_path"
      cp -- "$src_path" "$dest"
      ;;
    http://*)
      if [ "$allow_local" -ne 1 ]; then
        die "plain http:// URLs are only permitted with --base-url"
      fi
      require_curl
      run_curl -fsSL --retry 2 --retry-delay 1 -o "$dest" "$url" \
        || die "failed to download: $url"
      ;;
    https://*)
      require_curl
      run_curl -fsSL --proto '=https' --tlsv1.2 --retry 3 --retry-delay 1 -o "$dest" "$url" \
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

extract_tag_from_release_url() {
  local raw_url="$1"
  case "$raw_url" in
    */releases/tag/*)
      local extracted="${raw_url##*/releases/tag/}"
      extracted="${extracted%%\?*}"
      extracted="${extracted%%#*}"
      extracted="${extracted%%/*}"
      printf '%s\n' "$extracted"
      ;;
  esac
}

resolve_latest_version_github() {
  if [ "$OFFLINE_MODE" -eq 1 ]; then
    die "internal error: GitHub release lookup attempted in offline mode"
  fi
  require_curl
  local tag=""
  local latest_url="${GITHUB_RELEASES_BASE}/latest"
  local release_allow_local=0
  if [ -n "${PLATO_RELEASE_BASE:-}" ]; then
    release_allow_local=1
  fi

  # 1. Rate-limit-free HTTP redirect on releases/latest (reads Location: /releases/tag/vX.Y.Z
  #    without consuming api.github.com's 60 req/hr shared-NAT quota).
  local -a head_opts=(-fsS -I)
  case "$latest_url" in
    https://*)
      head_opts+=(--proto '=https' --tlsv1.2)
      ;;
    http://*)
      [ "$release_allow_local" -eq 1 ] || die "plain http:// URLs are only permitted with --base-url or PLATO_RELEASE_BASE"
      ;;
    *)
      head_opts=()
      ;;
  esac
  if [ "${#head_opts[@]}" -gt 0 ]; then
    local headers=""
    headers=$(run_curl "${head_opts[@]}" "$latest_url" 2>/dev/null || true)
    if [ -n "$headers" ]; then
      local location=""
      location=$(printf '%s\n' "$headers" | awk '
        /^[Ll][Oo][Cc][Aa][Tt][Ii][Oo][Nn]:/ {
          sub(/^[^:]*:[[:space:]]*/, "")
          sub(/\r$/, "")
          sub(/[[:space:]]+$/, "")
          loc = $0
        }
        END { if (loc != "") print loc }
      ')
      if [ -n "$location" ]; then
        tag=$(extract_tag_from_release_url "$location")
      fi
    fi
  fi

  if [ -z "$tag" ] && [ "${#head_opts[@]}" -gt 0 ]; then
    local -a follow_opts=(-fsSL -o /dev/null -w '%{url_effective}')
    case "$latest_url" in
      https://*) follow_opts+=(--proto '=https' --tlsv1.2) ;;
    esac
    local effective_url=""
    effective_url=$(run_curl "${follow_opts[@]}" "$latest_url" 2>/dev/null || true)
    if [ -n "$effective_url" ]; then
      tag=$(extract_tag_from_release_url "$effective_url")
    fi
  fi

  # 2. Fall back to GitHub Releases API only if the redirect check fails.
  if [ -z "$tag" ]; then
    local -a api_opts=(-fsSL -H "Accept: application/vnd.github+json")
    case "$GITHUB_API_LATEST" in
      https://*)
        api_opts+=(--proto '=https' --tlsv1.2)
        ;;
      http://*)
        if [ -z "${PLATO_API_BASE:-}" ]; then
          api_opts=()
        fi
        ;;
      *)
        api_opts=()
        ;;
    esac
    if [ "${#api_opts[@]}" -gt 0 ]; then
      local api_json=""
      api_json=$(run_curl "${api_opts[@]}" "$GITHUB_API_LATEST" 2>/dev/null || true)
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
    fi
  fi

  # 3. Final rate-limit-free fallback: infer version from latest/download/SHA256SUMS.
  if [ -z "$tag" ]; then
    local latest_sums="${TMP_DIR}/latest-SHA256SUMS"
    fetch_file "${GITHUB_RELEASES_BASE}/latest/download/SHA256SUMS" "$latest_sums" "$release_allow_local"
    tag=$(infer_version_from_sums "$latest_sums" "$TRIPLE")
    if [ -z "$tag" ]; then
      tag=$(infer_any_version_from_sums "$latest_sums")
    fi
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

has_sha256_entry() {
  local sums_file="$1"
  local filename="$2"
  awk -v target="$filename" '
    BEGIN { found = 0 }
    {
      sub(/\r$/, "")
      if (length($0) < 67) next
      h = substr($0, 1, 64)
      sep = substr($0, 65, 2)
      if (h !~ /^[0-9a-fA-F]+$/ || (sep != "  " && sep != " *")) next
      name = substr($0, 67)
      sub(/^\.\//, "", name)
      if (name == target) {
        found = 1
        exit 0
      }
    }
    END { exit(found ? 0 : 1) }
  ' "$sums_file"
}

infer_any_version_from_sums() {
  local sums_file="$1"
  awk '
    {
      sub(/\r$/, "")
      if (length($0) < 67) next
      h = substr($0, 1, 64)
      sep = substr($0, 65, 2)
      if (h !~ /^[0-9a-fA-F]+$/ || (sep != "  " && sep != " *")) next
      name = substr($0, 67)
      sub(/^\.\//, "", name)
      prefix = "platonic-cli-v"
      if (index(name, prefix) != 1) next
      rest = substr(name, length(prefix) + 1)
      if (sub(/-x86_64-unknown-linux-gnu\.tar\.gz$/, "", rest) ||
          sub(/-aarch64-apple-darwin\.tar\.gz$/, "", rest) ||
          sub(/-x86_64-pc-windows-msvc\.zip$/, "", rest)) {
        if (rest != "") {
          print rest
          exit 0
        }
      }
    }
  ' "$sums_file"
}

file_size_bytes() {
  local path="$1"
  stat -c%s "$path" 2>/dev/null \
    || stat -f%z "$path" 2>/dev/null \
    || wc -c < "$path" | awk '{ print $1 }'
}

resolve_pinned_model_digests() {
  local hex_re='^[0-9a-fA-F]{64}$'

  if [ -n "${PLATO_TEST_ENCODER_SHA256:-}" ]; then
    if [[ ! "$PLATO_TEST_ENCODER_SHA256" =~ $hex_re ]]; then
      die "invalid PLATO_TEST_ENCODER_SHA256 (expected 64 hex characters)"
    fi
    ENCODER_SHA256=$(printf '%s' "$PLATO_TEST_ENCODER_SHA256" | tr '[:upper:]' '[:lower:]')
    ENCODER_BYTES=""
  else
    ENCODER_SHA256="$DEFAULT_ENCODER_SHA256"
    ENCODER_BYTES="$DEFAULT_ENCODER_BYTES"
  fi

  if [ -n "${PLATO_TEST_VISION_SHA256:-}" ]; then
    if [[ ! "$PLATO_TEST_VISION_SHA256" =~ $hex_re ]]; then
      die "invalid PLATO_TEST_VISION_SHA256 (expected 64 hex characters)"
    fi
    VISION_SHA256=$(printf '%s' "$PLATO_TEST_VISION_SHA256" | tr '[:upper:]' '[:lower:]')
    VISION_BYTES=""
  else
    VISION_SHA256="$DEFAULT_VISION_SHA256"
    VISION_BYTES="$DEFAULT_VISION_BYTES"
  fi

  if [ -n "${PLATO_TEST_RERANKER_SHA256:-}" ]; then
    if [[ ! "$PLATO_TEST_RERANKER_SHA256" =~ $hex_re ]]; then
      die "invalid PLATO_TEST_RERANKER_SHA256 (expected 64 hex characters)"
    fi
    RERANKER_SHA256=$(printf '%s' "$PLATO_TEST_RERANKER_SHA256" | tr '[:upper:]' '[:lower:]')
    RERANKER_BYTES=""
  else
    RERANKER_SHA256="$DEFAULT_RERANKER_SHA256"
    RERANKER_BYTES="$DEFAULT_RERANKER_BYTES"
  fi
}

resolve_script_dir() {
  local src="${BASH_SOURCE[0]:-}"
  case "$src" in
    ""|"-"|/dev/stdin|/dev/fd/*|/proc/self/fd/*)
      return 1
      ;;
  esac
  if [ -f "$src" ]; then
    (cd -- "$(dirname -- "$src")" 2>/dev/null && pwd)
    return 0
  fi
  return 1
}

has_matching_cli_archive() {
  local dir="$1"
  local triple="$2"
  local f=""
  for f in "${dir}"/platonic-cli-*-"${triple}".tar.gz; do
    if [ -f "$f" ] && [ ! -L "$f" ]; then
      return 0
    fi
  done
  return 1
}

is_offline_bundle_dir() {
  local dir="$1"
  [ -n "$dir" ] && [ -d "$dir" ] || return 1
  [ -f "${dir}/SHA256SUMS" ] && [ ! -L "${dir}/SHA256SUMS" ] && [ -s "${dir}/SHA256SUMS" ] || return 1
  if [ -f "${dir}/plato-offline.xpi" ] && [ ! -L "${dir}/plato-offline.xpi" ]; then
    return 0
  fi
  if [ -f "${dir}/plato.xpi" ] && [ ! -L "${dir}/plato.xpi" ]; then
    return 0
  fi
  if has_matching_cli_archive "$dir" "$TRIPLE"; then
    return 0
  fi
  return 1
}

detect_local_offline_dir() {
  local allow_pwd="${1:-0}"
  local script_dir=""
  script_dir=$(resolve_script_dir || true)

  local -a offline_candidates=()
  if [ -n "$script_dir" ]; then
    offline_candidates+=("$script_dir" "${script_dir}/offline")
  fi
  if [ "$allow_pwd" -eq 1 ]; then
    local pwd_dir=""
    pwd_dir=$(pwd)
    if [ -n "$pwd_dir" ]; then
      offline_candidates+=("$pwd_dir" "${pwd_dir}/offline")
    fi
  fi

  local cand=""
  for cand in "${offline_candidates[@]+"${offline_candidates[@]}"}"; do
    [ -n "$cand" ] || continue
    if is_offline_bundle_dir "$cand"; then
      (cd -- "$cand" && pwd)
      return 0
    fi
  done
  return 1
}

copy_local_verified_source() {
  local src="$1"
  local dest="$2"
  local label="$3"

  if [ -L "$src" ]; then
    die "refusing symlink in offline bundle for ${label}: ${src}"
  fi
  if [ ! -f "$src" ]; then
    die "required file '${label}' not found in offline bundle: ${src}"
  fi
  cp -- "$src" "$dest"
}

locate_offline_model() {
  local bundle_dir="$1"
  local filename="$2"
  local expected_sha="$3"
  FOUND_MODEL_PATH=""

  local direct="${bundle_dir}/${filename}"
  if [ -L "$direct" ]; then
    die "refusing symlink in offline bundle for ${filename}: ${direct}"
  fi
  if [ -e "$direct" ]; then
    [ -f "$direct" ] || die "expected regular file for ${filename} in offline bundle: ${direct}"
    FOUND_MODEL_PATH="$direct"
    return 0
  fi

  local enc_root="${bundle_dir}/encoders"
  if [ -L "$enc_root" ]; then
    die "refusing symlink in offline bundle: ${enc_root}"
  fi
  local enc_dir="${enc_root}/${expected_sha}"
  if [ -L "$enc_dir" ]; then
    die "refusing symlink in offline bundle: ${enc_dir}"
  fi
  local nested="${enc_dir}/${filename}"
  if [ -L "$nested" ]; then
    die "refusing symlink in offline bundle for ${filename}: ${nested}"
  fi
  if [ -e "$nested" ]; then
    [ -f "$nested" ] || die "expected regular file for ${filename} in offline bundle: ${nested}"
    FOUND_MODEL_PATH="$nested"
    return 0
  fi

  return 0
}

verify_pinned_model() {
  local file_path="$1"
  local filename="$2"
  local expected_sha="$3"
  local expected_bytes="$4"

  if [ -L "$file_path" ]; then
    die "refusing symlink for model file ${filename}: ${file_path}"
  fi
  [ -f "$file_path" ] || die "model file ${filename} not found: ${file_path}"
  [ -s "$file_path" ] || die "model file ${filename} is empty: ${file_path}"

  if [ -n "$expected_bytes" ]; then
    local actual_bytes=""
    actual_bytes=$(file_size_bytes "$file_path")
    if [ "$actual_bytes" != "$expected_bytes" ]; then
      printf '%s: ERROR: size verification failed for %s\n' "$PROG" "$filename" >&2
      printf '  expected: %s bytes\n' "$expected_bytes" >&2
      printf '  actual:   %s bytes\n' "$actual_bytes" >&2
      die "refusing to install unverified model file"
    fi
  fi

  local actual=""
  actual=$(sha256_file "$file_path")
  if [ -z "$actual" ] || [ "$actual" != "$expected_sha" ]; then
    printf '%s: ERROR: SHA-256 verification failed for %s\n' "$PROG" "$filename" >&2
    printf '  expected: %s\n' "$expected_sha" >&2
    printf '  actual:   %s\n' "$actual" >&2
    die "refusing to install unverified model file"
  fi
  say "verified SHA-256 for ${filename}"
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
          if (nxt == "\\" || nxt == "\"" || nxt == "\047" || nxt == "/") {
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

assert_no_symlink_target_chain() {
  local data_dir="$1"
  local sha="$2"
  local filename="$3"

  local p1="${data_dir}/plato"
  local p2="${p1}/encoders"
  local p3="${p2}/${sha}"
  local p4="${p3}/${filename}"
  local p=""
  for p in "$p1" "$p2" "$p3" "$p4"; do
    if [ -L "$p" ]; then
      die "refusing to write model through symlink: ${p}"
    fi
  done
  for p in "$p1" "$p2" "$p3"; do
    if [ -e "$p" ] && [ ! -d "$p" ]; then
      die "expected directory in model staging path, found non-directory: ${p}"
    fi
  done
  if [ -e "$p4" ] && [ ! -f "$p4" ]; then
    die "expected regular file at model destination, found non-regular entry: ${p4}"
  fi
}

stage_verified_model() {
  local src_path="$1"
  local data_dir="$2"
  local sha="$3"
  local filename="$4"

  assert_no_symlink_target_chain "$data_dir" "$sha" "$filename"
  if [ -L "$src_path" ] || [ ! -f "$src_path" ]; then
    die "refusing invalid model source: ${src_path}"
  fi

  local target_dir="${data_dir}/plato/encoders/${sha}"
  local target_file="${target_dir}/${filename}"

  if [ -f "$target_file" ] && [ ! -L "$target_file" ]; then
    local existing_sha=""
    existing_sha=$(sha256_file "$target_file")
    if [ "$existing_sha" = "$sha" ]; then
      say "verified existing pre-staged ${filename} at ${target_file}"
      return 0
    fi
  fi

  mkdir -p -- "$target_dir"
  local stage_path=""
  stage_path=$(mktemp "${target_dir}/.${filename}.tmp.XXXXXX") \
    || die "failed to create staging file in ${target_dir}"
  STAGE_CLEANUP_PATH="$stage_path"
  if ! cp -- "$src_path" "$stage_path"; then
    rm -f -- "$stage_path"
    STAGE_CLEANUP_PATH=""
    die "failed to copy ${filename} into ${target_dir}"
  fi
  local staged_sha=""
  staged_sha=$(sha256_file "$stage_path")
  if [ -z "$staged_sha" ] || [ "$staged_sha" != "$sha" ]; then
    rm -f -- "$stage_path"
    STAGE_CLEANUP_PATH=""
    die "SHA-256 verification failed after copying ${filename} into ${target_dir}; refusing to finalize"
  fi
  chmod 0644 "$stage_path"
  if ! mv -f -- "$stage_path" "$target_file"; then
    rm -f -- "$stage_path"
    STAGE_CLEANUP_PATH=""
    die "failed to finalize ${target_file}"
  fi
  STAGE_CLEANUP_PATH=""
  say "staged verified ${filename} to ${target_file}"
}

configure_offline_user_js() {
  local profile_dir="$1"
  local user_js="${profile_dir}/user.js"
  local comment_line='// Platonic Search offline install: block outbound model downloads.'
  local pref_line='user_pref("extensions.plato.egress.encoderFetch", "denied");'

  if [ -L "$user_js" ]; then
    die "refusing to modify symlink at ${user_js}"
  fi
  if [ -e "$user_js" ] && [ ! -f "$user_js" ]; then
    die "refusing to modify non-regular file at ${user_js}"
  fi

  local stage_path=""
  if [ ! -f "$user_js" ]; then
    stage_path=$(mktemp "${profile_dir}/.user.js.tmp.XXXXXX") \
      || die "failed to create staging file in ${profile_dir}"
    STAGE_CLEANUP_PATH="$stage_path"
    printf '%s\n%s\n' "$comment_line" "$pref_line" > "$stage_path"
    chmod 0644 "$stage_path"
    mv -f -- "$stage_path" "$user_js"
    STAGE_CLEANUP_PATH=""
    say "locked offline egress policy in ${user_js}"
    return 0
  fi

  local state=""
  state=$(awk '
    BEGIN { count = 0; denied_count = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*["\047]extensions\.plato\.egress\.encoderFetch["\047][[:space:]]*,/) {
        count++
        if (line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*"extensions\.plato\.egress\.encoderFetch"[[:space:]]*,[[:space:]]*"denied"[[:space:]]*\)[[:space:]]*;[[:space:]]*$/) {
          denied_count++
        }
      }
    }
    END {
      if (count == 1 && denied_count == 1) print "already_denied"
      else if (count > 0) print "needs_update"
      else print "needs_append"
    }
  ' "$user_js")

  if [ "$state" = "already_denied" ]; then
    say "offline egress policy already set in ${user_js}"
    return 0
  fi

  stage_path=$(mktemp "${profile_dir}/.user.js.tmp.XXXXXX") \
    || die "failed to create staging file in ${profile_dir}"
  STAGE_CLEANUP_PATH="$stage_path"

  local use_crlf=0
  local cr_count=""
  cr_count=$(LC_ALL=C tr -cd '\r' < "$user_js" | wc -c | awk '{ print $1 }')
  if [ "${cr_count:-0}" -gt 0 ]; then
    use_crlf=1
  fi

  if [ "$state" = "needs_update" ]; then
    if ! PLATO_USERJS_REPL="$pref_line" PLATO_USERJS_CRLF="$use_crlf" awk '
      BEGIN {
        repl = ENVIRON["PLATO_USERJS_REPL"]
        eol = (ENVIRON["PLATO_USERJS_CRLF"] == "1") ? "\r" : ""
        emitted = 0
      }
      {
        line = $0
        sub(/\r$/, "", line)
        if (line ~ /^[[:space:]]*user_pref[[:space:]]*\([[:space:]]*["\047]extensions\.plato\.egress\.encoderFetch["\047][[:space:]]*,/) {
          if (emitted == 0) {
            printf "%s%s\n", repl, eol
            emitted = 1
          }
        } else {
          printf "%s%s\n", line, eol
        }
      }
    ' "$user_js" > "$stage_path"; then
      rm -f -- "$stage_path"
      STAGE_CLEANUP_PATH=""
      die "failed to update ${user_js}"
    fi
  else
    if ! PLATO_USERJS_CMT="$comment_line" PLATO_USERJS_REPL="$pref_line" PLATO_USERJS_CRLF="$use_crlf" awk '
      BEGIN {
        cmt = ENVIRON["PLATO_USERJS_CMT"]
        repl = ENVIRON["PLATO_USERJS_REPL"]
        eol = (ENVIRON["PLATO_USERJS_CRLF"] == "1") ? "\r" : ""
      }
      {
        line = $0
        sub(/\r$/, "", line)
        printf "%s%s\n", line, eol
      }
      END {
        printf "%s%s\n", cmt, eol
        printf "%s%s\n", repl, eol
      }
    ' "$user_js" > "$stage_path"; then
      rm -f -- "$stage_path"
      STAGE_CLEANUP_PATH=""
      die "failed to update ${user_js}"
    fi
  fi

  chmod 0644 "$stage_path"
  mv -f -- "$stage_path" "$user_js"
  STAGE_CLEANUP_PATH=""
  say "locked offline egress policy in ${user_js}"
}

copy_strip_quarantine() {
  local src="$1"
  local dest="$2"
  if [ "$OS_NAME" = "Darwin" ] && [ "$(uname -s)" = "Darwin" ]; then
    cp -X -- "$src" "$dest"
  else
    cp -- "$src" "$dest"
  fi
  if [ "$OS_NAME" = "Darwin" ] && command -v xattr >/dev/null 2>&1; then
    xattr -d com.apple.quarantine "$dest" 2>/dev/null || true
  fi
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

  case "$OS_NAME" in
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

place_file_atomic() {
  local src="$1"
  local dest_dir="$2"
  local name="$3"
  local mode="$4"
  local target="${dest_dir}/${name}"

  if [ -L "$target" ]; then
    die "refusing to overwrite symlink at ${target}"
  fi
  local stage=""
  stage=$(mktemp "${dest_dir}/.${name}.tmp.XXXXXX") \
    || die "failed to create staging file in ${dest_dir}"
  STAGE_CLEANUP_PATH="$stage"
  if ! copy_strip_quarantine "$src" "$stage"; then
    rm -f -- "$stage"
    STAGE_CLEANUP_PATH=""
    die "failed to copy ${name} into ${dest_dir}"
  fi
  chmod "$mode" "$stage"
  if ! mv -f -- "$stage" "$target"; then
    rm -f -- "$stage"
    STAGE_CLEANUP_PATH=""
    die "failed to finalize ${target}"
  fi
  STAGE_CLEANUP_PATH=""
}

try_fetch_optional_file() {
  local url="$1"
  local dest="$2"
  local allow_local="$3"

  if [ "$OFFLINE_MODE" -eq 1 ]; then
    die "internal error: network fetch attempted in offline mode (${url})"
  fi

  case "$url" in
    file://*)
      [ "$allow_local" -eq 1 ] || return 1
      local src_path=""
      src_path=$(decode_file_url_path "$url")
      [ -f "$src_path" ] && [ ! -L "$src_path" ] || return 1
      cp -- "$src_path" "$dest"
      return 0
      ;;
    http://*)
      [ "$allow_local" -eq 1 ] || return 1
      command -v curl >/dev/null 2>&1 || return 1
      run_curl -fsSL --retry 1 -o "$dest" "$url" 2>/dev/null && [ -s "$dest" ] && return 0
      rm -f -- "$dest"
      return 1
      ;;
    https://*)
      command -v curl >/dev/null 2>&1 || return 1
      run_curl -fsSL --proto '=https' --tlsv1.2 --retry 2 --retry-delay 1 -o "$dest" "$url" 2>/dev/null && [ -s "$dest" ] && return 0
      rm -f -- "$dest"
      return 1
      ;;
    *)
      if [ "$allow_local" -eq 1 ] && [ -f "$url" ] && [ ! -L "$url" ]; then
        cp -- "$url" "$dest"
        return 0
      fi
      return 1
      ;;
  esac
}

download_and_verify_model() {
  local url="$1"
  local dest_dir="$2"
  local filename="$3"
  local expected_sha="$4"
  local expected_bytes="$5"
  local allow_local="$6"

  local target="${dest_dir}/${filename}"
  if [ -L "$target" ]; then
    die "refusing to overwrite symlink at ${target}"
  fi

  if [ -f "$target" ] && [ ! -L "$target" ]; then
    local existing_sha=""
    existing_sha=$(sha256_file "$target")
    if [ "$existing_sha" = "$expected_sha" ]; then
      if [ -z "$expected_bytes" ] || [ "$(file_size_bytes "$target")" = "$expected_bytes" ]; then
        say "verified existing ${filename} in ${dest_dir}"
        return 0
      fi
    fi
  fi

  local stage=""
  stage=$(mktemp "${dest_dir}/.${filename}.tmp.XXXXXX") \
    || die "failed to create staging file in ${dest_dir}"
  STAGE_CLEANUP_PATH="$stage"
  say "downloading ${filename}..."
  if ! (fetch_file "$url" "$stage" "$allow_local"); then
    rm -f -- "$stage"
    STAGE_CLEANUP_PATH=""
    exit 1
  fi
  if ! (verify_pinned_model "$stage" "$filename" "$expected_sha" "$expected_bytes"); then
    rm -f -- "$stage"
    STAGE_CLEANUP_PATH=""
    exit 1
  fi
  chmod 0644 "$stage"
  if ! mv -f -- "$stage" "$target"; then
    rm -f -- "$stage"
    STAGE_CLEANUP_PATH=""
    die "failed to finalize ${target}"
  fi
  STAGE_CLEANUP_PATH=""
}

run_download_offline() {
  local dest_dir="$DOWNLOAD_OFFLINE_DIR"

  if [ -L "$dest_dir" ]; then
    die "refusing symlink destination for --download-offline: ${dest_dir}"
  fi
  if [ -e "$dest_dir" ] && [ ! -d "$dest_dir" ]; then
    die "--download-offline target exists and is not a directory: ${dest_dir}"
  fi

  resolve_pinned_model_digests

  local effective_base="$BASE_URL"
  if [ -z "$effective_base" ] && [ -n "${PLATO_DOWNLOAD_BASE_URL:-}" ]; then
    effective_base="$PLATO_DOWNLOAD_BASE_URL"
  fi

  local allow_local=0
  local download_base=""
  local sums_path="${TMP_DIR}/SHA256SUMS"

  if [ -n "$effective_base" ]; then
    allow_local=1
    download_base="${effective_base%/}"
    if [ -n "$VERSION" ]; then
      VERSION=$(normalize_version "$VERSION")
    else
      fetch_file "${download_base}/SHA256SUMS" "$sums_path" 1
      VERSION=$(infer_version_from_sums "$sums_path" "$TRIPLE")
      if [ -z "$VERSION" ]; then
        VERSION=$(infer_any_version_from_sums "$sums_path")
      fi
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
    if [ -n "${PLATO_RELEASE_BASE:-}" ]; then
      allow_local=1
    fi
  fi

  local -a cli_archives=()
  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    if [ "$ALL_PLATFORMS" -eq 1 ]; then
      cli_archives=(
        "platonic-cli-v${VERSION}-x86_64-unknown-linux-gnu.tar.gz"
        "platonic-cli-v${VERSION}-aarch64-apple-darwin.tar.gz"
        "platonic-cli-v${VERSION}-x86_64-pc-windows-msvc.zip"
      )
    else
      cli_archives=("platonic-cli-v${VERSION}-${TRIPLE}.tar.gz")
    fi
  fi

  local encoder_url="$DEFAULT_ENCODER_URL"
  local encoder_allow_local=0
  if [ -n "${PLATO_ENCODER_URL:-}" ]; then
    encoder_url="$PLATO_ENCODER_URL"
    encoder_allow_local=1
  fi

  local vision_url="$DEFAULT_VISION_URL"
  local vision_allow_local=0
  if [ -n "${PLATO_VISION_URL:-}" ]; then
    vision_url="$PLATO_VISION_URL"
    vision_allow_local=1
  fi

  local reranker_url="$DEFAULT_RERANKER_URL"
  local reranker_allow_local=0
  if [ -n "${PLATO_RERANKER_URL:-}" ]; then
    reranker_url="$PLATO_RERANKER_URL"
    reranker_allow_local=1
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    say "dry run: mode=download-offline version=v${VERSION} dest=${dest_dir}"
    say "dry run: release base=${download_base}"
    say "dry run: would download SHA256SUMS"
    local dry_arch=""
    for dry_arch in "${cli_archives[@]+"${cli_archives[@]}"}"; do
      say "dry run: would download and verify ${dry_arch}"
    done
    if [ "$CLI_ONLY" -eq 0 ]; then
      if [ "$OFFLINE_XPI" -eq 1 ]; then
        say "dry run: would download and verify plato-offline.xpi (self-contained; skips external encoder fetch)"
      else
        say "dry run: would download and verify plato.xpi"
        say "dry run: would download and verify ${ENCODER_FILENAME} (sha256=${ENCODER_SHA256})"
        say "dry run: would download and verify ${VISION_FILENAME} (sha256=${VISION_SHA256})"
      fi
      if [ "$INCLUDE_RERANKER" -eq 1 ]; then
        say "dry run: would download and verify ${RERANKER_FILENAME} (sha256=${RERANKER_SHA256})"
      fi
    fi
    say "dry run: would download and verify THIRD-PARTY-NOTICES.txt, SBOM.cdx.json, and INNER-BINARIES.sha256 against SHA256SUMS, and include install/uninstall scripts"
    say "dry run complete; no files were modified"
    exit 0
  fi

  if [ ! -f "$sums_path" ]; then
    fetch_file "${download_base}/SHA256SUMS" "$sums_path" "$allow_local"
  fi
  [ -s "$sums_path" ] || die "downloaded SHA256SUMS is empty"

  local -a verified_release_files=()
  local arch_name=""
  for arch_name in "${cli_archives[@]+"${cli_archives[@]}"}"; do
    say "downloading ${arch_name}..."
    fetch_file "${download_base}/${arch_name}" "${TMP_DIR}/${arch_name}" "$allow_local"
    verify_sha256 "$sums_path" "${TMP_DIR}/${arch_name}" "$arch_name"
    verified_release_files+=("$arch_name")
  done

  if [ "$CLI_ONLY" -eq 0 ]; then
    local stage_xpi_name="plato.xpi"
    if [ "$OFFLINE_XPI" -eq 1 ]; then
      stage_xpi_name="plato-offline.xpi"
    fi
    say "downloading ${stage_xpi_name}..."
    fetch_file "${download_base}/${stage_xpi_name}" "${TMP_DIR}/${stage_xpi_name}" "$allow_local"
    verify_sha256 "$sums_path" "${TMP_DIR}/${stage_xpi_name}" "$stage_xpi_name"
    verified_release_files+=("$stage_xpi_name")
  fi

  local opt_file=""
  for opt_file in "THIRD-PARTY-NOTICES.txt" "SBOM.cdx.json" "INNER-BINARIES.sha256"; do
    if has_sha256_entry "$sums_path" "$opt_file"; then
      say "downloading ${opt_file}..."
      fetch_file "${download_base}/${opt_file}" "${TMP_DIR}/${opt_file}" "$allow_local"
      verify_sha256 "$sums_path" "${TMP_DIR}/${opt_file}" "$opt_file"
      verified_release_files+=("$opt_file")
    fi
  done

  local script_dir=""
  script_dir=$(resolve_script_dir || true)
  local -a staged_scripts=()
  local script_name=""
  for script_name in "install.sh" "install.ps1" "uninstall.sh" "uninstall.ps1"; do
    local script_tmp="${TMP_DIR}/${script_name}"
    if [ -n "${PLATO_SCRIPTS_BASE_URL:-}" ]; then
      fetch_file "${PLATO_SCRIPTS_BASE_URL%/}/${script_name}" "$script_tmp" 1
      staged_scripts+=("$script_name")
    elif [ "$allow_local" -eq 1 ]; then
      if try_fetch_optional_file "${download_base}/${script_name}" "$script_tmp" 1; then
        staged_scripts+=("$script_name")
      elif [ -n "$script_dir" ] && [ -f "${script_dir}/${script_name}" ] && [ ! -L "${script_dir}/${script_name}" ]; then
        cp -- "${script_dir}/${script_name}" "$script_tmp"
        staged_scripts+=("$script_name")
      fi
    else
      say "downloading ${script_name}..."
      fetch_file "${RAW_SCRIPTS_HOST}/v${VERSION}/${script_name}" "$script_tmp" 0
      staged_scripts+=("$script_name")
    fi
  done

  mkdir -p -- "$dest_dir"

  if [ "$CLI_ONLY" -eq 0 ]; then
    if [ "$OFFLINE_XPI" -eq 0 ]; then
      download_and_verify_model "$encoder_url" "$dest_dir" "$ENCODER_FILENAME" "$ENCODER_SHA256" "$ENCODER_BYTES" "$encoder_allow_local"
      download_and_verify_model "$vision_url" "$dest_dir" "$VISION_FILENAME" "$VISION_SHA256" "$VISION_BYTES" "$vision_allow_local"
    fi
    if [ "$INCLUDE_RERANKER" -eq 1 ]; then
      download_and_verify_model "$reranker_url" "$dest_dir" "$RERANKER_FILENAME" "$RERANKER_SHA256" "$RERANKER_BYTES" "$reranker_allow_local"
    fi
  fi

  local rel_file=""
  for rel_file in "${verified_release_files[@]+"${verified_release_files[@]}"}"; do
    place_file_atomic "${TMP_DIR}/${rel_file}" "$dest_dir" "$rel_file" 0644
  done

  for script_name in "${staged_scripts[@]+"${staged_scripts[@]}"}"; do
    local script_mode=0644
    case "$script_name" in
      *.sh) script_mode=0755 ;;
    esac
    place_file_atomic "${TMP_DIR}/${script_name}" "$dest_dir" "$script_name" "$script_mode"
  done

  # Place SHA256SUMS last so it acts as the atomic bundle-completion marker.
  place_file_atomic "$sums_path" "$dest_dir" "SHA256SUMS" 0644

  say "offline bundle ready in ${dest_dir}"
  if [ "$ALL_PLATFORMS" -eq 1 ]; then
    say "Copy this folder to an air-gapped computer and run 'bash install.sh' (macOS/Linux) or 'powershell -ExecutionPolicy Bypass -File .\\install.ps1' (Windows; under RemoteSigned GPOs run 'Unblock-File .\\install.ps1' first) with no extra flags and no internet access."
  else
    local staged_os_label="Linux"
    if [ "$OS_NAME" = "Darwin" ]; then
      staged_os_label="macOS"
    fi
    say "Copy this folder to an air-gapped ${staged_os_label} computer and run 'bash install.sh' with no extra flags and no internet access. Pass --all-platforms to stage macOS, Linux, and Windows CLI archives for mixed-OS fleets."
  fi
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
  candidates=$(PLATO_PROFILE_BASE="$base_dir" PLATO_PROFILE_WANT="$requested" awk '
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
      base = ENVIRON["PLATO_PROFILE_BASE"]
      want = ENVIRON["PLATO_PROFILE_WANT"]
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
  local profile_dir="$1"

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
  "$plato_bin" "$group" "$verb" --help >/dev/null 2>&1
}

locate_extracted_notice() {
  local extract_dir="$1"
  local archive_folder="$2"
  local bin_dir_in_extract="$3"
  local filename="$4"
  local cand=""
  for cand in \
    "${bin_dir_in_extract}/${filename}" \
    "${extract_dir}/${archive_folder}/${filename}" \
    "${extract_dir}/${filename}"; do
    if [ -f "$cand" ] && [ ! -L "$cand" ] && [ -s "$cand" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

validate_licenses_dir_target() {
  local config_root="$1"
  if [ -L "$config_root" ]; then
    die "refusing to install license notices through symlink: ${config_root}"
  fi
  if [ -e "$config_root" ] && [ ! -d "$config_root" ]; then
    die "expected directory at ${config_root}, found non-directory"
  fi
  local licenses_dir="${config_root}/licenses"
  if [ -L "$licenses_dir" ]; then
    die "refusing to install license notices through symlink: ${licenses_dir}"
  fi
  if [ -e "$licenses_dir" ] && [ ! -d "$licenses_dir" ]; then
    die "expected directory at ${licenses_dir}, found non-directory"
  fi
  local notice_name=""
  for notice_name in "THIRD-PARTY-NOTICES.txt" "LICENSE-FIRST-PARTY.txt"; do
    if [ -L "${licenses_dir}/${notice_name}" ]; then
      die "refusing to overwrite symlink at ${licenses_dir}/${notice_name}"
    fi
  done
}

install_cli_licenses() {
  local notices_src="$1"
  local license_src="$2"
  local config_root="$3"

  if [ -z "$notices_src" ] && [ -z "$license_src" ]; then
    return 0
  fi
  if [ -z "$config_root" ] || [ "$config_root" = "/" ]; then
    warn "could not determine Platonic Search config directory; skipping installation of license notices"
    return 0
  fi

  local licenses_dir="${config_root}/licenses"
  mkdir -p -- "$licenses_dir"
  if [ -n "$notices_src" ]; then
    place_file_atomic "$notices_src" "$licenses_dir" "THIRD-PARTY-NOTICES.txt" 0644
    say "installed THIRD-PARTY-NOTICES.txt to ${licenses_dir}/THIRD-PARTY-NOTICES.txt"
  fi
  if [ -n "$license_src" ]; then
    place_file_atomic "$license_src" "$licenses_dir" "LICENSE-FIRST-PARTY.txt" 0644
    say "installed LICENSE-FIRST-PARTY.txt to ${licenses_dir}/LICENSE-FIRST-PARTY.txt"
  fi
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
  local src_bin_dir=""
  src_bin_dir=$(dirname -- "$src_bin")
  local notices_src=""
  local license_src=""
  notices_src=$(locate_extracted_notice "$extract_dir" "$archive_folder" "$src_bin_dir" "THIRD-PARTY-NOTICES.txt" || true)
  license_src=$(locate_extracted_notice "$extract_dir" "$archive_folder" "$src_bin_dir" "LICENSE-FIRST-PARTY.txt" || true)

  local config_root=""
  if [ -n "$notices_src" ] || [ -n "$license_src" ]; then
    config_root=$(find_plato_config_root || true)
    if [ -n "$config_root" ] && [ "$config_root" != "/" ]; then
      validate_licenses_dir_target "$config_root"
    fi
  fi

  if [ -e "${BIN_DIR}/platonic" ] || [ -L "${BIN_DIR}/platonic" ]; then
    if ! is_plato_owned_bin "${BIN_DIR}/platonic"; then
      die "refusing to overwrite non-Plato file at ${BIN_DIR}/platonic (move/remove it or pass --bin-dir <dir>)"
    fi
  fi

  mkdir -p -- "$BIN_DIR"
  local stage_path=""
  stage_path=$(mktemp "${BIN_DIR}/.plato-cli.tmp.XXXXXX") \
    || die "failed to create staging file in ${BIN_DIR}"
  STAGE_CLEANUP_PATH="$stage_path"
  copy_strip_quarantine "$src_bin" "$stage_path"
  chmod 0755 "$stage_path"
  mv -f -- "$stage_path" "${BIN_DIR}/platonic"
  STAGE_CLEANUP_PATH=""
  say "installed Platonic CLI to ${BIN_DIR}/platonic"

  install_cli_licenses "$notices_src" "$license_src" "$config_root"

  if plato_supports_subcommand "${BIN_DIR}/platonic" self install-path; then
    if "${BIN_DIR}/platonic" self install-path --bin-dir "$BIN_DIR" >/dev/null 2>&1; then
      say "configured user PATH via 'platonic self install-path'"
      case ":${PATH:-}:" in
        *":${BIN_DIR}:"*)
          return 0
          ;;
      esac
    fi
  fi

  case ":${PATH:-}:" in
    *":${BIN_DIR}:"*)
      say "${BIN_DIR} is already on your PATH"
      ;;
    *)
      case "${SHELL:-}" in
        */fish)
          say "add ${BIN_DIR} to your PATH in fish by running:"
          printf '  fish_add_path "%s"\n' "$BIN_DIR"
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
      ;;
  esac
}

install_zotero_plugin() {
  local xpi_path="$1"
  local addon_id="$2"
  local profile_dir="$3"
  local plato_bin="${BIN_DIR}/platonic"

  if is_zotero_running "$profile_dir"; then
    warn "Zotero is currently running. Cannot install the plugin while Zotero is open, because Zotero only loads new extensions on startup."
    die "close Zotero and re-run the installer — or drag plato.xpi onto Tools → Plugins while Zotero is open to install without restarting"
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
        say "cleared Zotero's extension startup cache so it picks up Platonic Search on next launch"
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
  if [ -L "$ext_dir" ]; then
    die "refusing to install plugin through symlinked extensions directory: ${ext_dir}"
  fi
  mkdir -p -- "$ext_dir"
  local target_xpi="${ext_dir}/${addon_id}.xpi"
  if [ -L "$target_xpi" ]; then
    die "refusing to overwrite symlink at ${target_xpi}"
  fi
  local stage_xpi=""
  stage_xpi=$(mktemp "${ext_dir}/.${addon_id}.xpi.tmp.XXXXXX") \
    || die "failed to create staging file in ${ext_dir}"
  STAGE_CLEANUP_PATH="$stage_xpi"

  copy_strip_quarantine "$xpi_path" "$stage_xpi"
  chmod 0644 "$stage_xpi"
  mv -f -- "$stage_xpi" "$target_xpi"
  STAGE_CLEANUP_PATH=""
  say "installed Platonic Search Zotero plugin to ${target_xpi}"

  # Zotero inherits Gecko 140's extensions.startupScanScopes = 0, so intact
  # addonStartup.json.lz4 causes startup to skip <profile>/extensions/. Removing
  # the cache while Zotero is closed forces Gecko to regenerate it and rescan.
  if [ -f "${profile_dir}/addonStartup.json.lz4" ] && [ ! -L "${profile_dir}/addonStartup.json.lz4" ]; then
    rm -f -- "${profile_dir}/addonStartup.json.lz4"
    say "cleared Zotero's extension startup cache so it picks up Platonic Search on next launch"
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

  if [ -n "$DOWNLOAD_OFFLINE_DIR" ]; then
    run_download_offline
    exit 0
  fi

  # Zero-flag offline bundle auto-detection when no download base URL was configured.
  if [ "$OFFLINE_EXPLICIT" -eq 1 ]; then
    if [ -n "$OFFLINE_DIR" ]; then
      [ -d "$OFFLINE_DIR" ] || die "offline bundle directory not found: ${OFFLINE_DIR}"
      OFFLINE_DIR=$(cd -- "$OFFLINE_DIR" && pwd)
      if [ -L "${OFFLINE_DIR}/SHA256SUMS" ]; then
        die "refusing symlink in offline bundle for SHA256SUMS: ${OFFLINE_DIR}/SHA256SUMS"
      fi
      if [ ! -f "${OFFLINE_DIR}/SHA256SUMS" ] || [ ! -s "${OFFLINE_DIR}/SHA256SUMS" ]; then
        die "SHA256SUMS not found in offline bundle directory: ${OFFLINE_DIR}"
      fi
    else
      local detected=""
      detected=$(detect_local_offline_dir 1 || true)
      if [ -z "$detected" ]; then
        die "--offline was requested, but no local bundle (SHA256SUMS plus plato-offline.xpi, plato.xpi, or CLI archive) was found next to the script or in the current directory; pass --offline-dir <dir> or prepare one with --download-offline <dir>"
      fi
      OFFLINE_DIR="$detected"
    fi
    OFFLINE_MODE=1
    say "installing offline from ${OFFLINE_DIR} (no network requests)"
  elif [ "$BASE_URL_EXPLICIT" -eq 0 ] && [ -z "${PLATO_DOWNLOAD_BASE_URL:-}" ]; then
    local auto_dir=""
    auto_dir=$(detect_local_offline_dir 0 || true)
    if [ -n "$auto_dir" ]; then
      OFFLINE_MODE=1
      OFFLINE_DIR="$auto_dir"
      say "detected local offline bundle at ${OFFLINE_DIR}; installing offline (no network requests)"
    fi
  fi

  local allow_local=0
  local download_base=""
  local sums_path="${TMP_DIR}/SHA256SUMS"
  local xpi_name="plato.xpi"
  if [ "$OFFLINE_XPI" -eq 1 ]; then
    xpi_name="plato-offline.xpi"
  fi
  local using_offline_xpi=0
  local encoder_src=""
  local vision_src=""
  local reranker_src=""

  if [ "$OFFLINE_MODE" -eq 1 ]; then
    resolve_pinned_model_digests
    copy_local_verified_source "${OFFLINE_DIR}/SHA256SUMS" "$sums_path" "SHA256SUMS"
    [ -s "$sums_path" ] || die "offline SHA256SUMS is empty: ${OFFLINE_DIR}/SHA256SUMS"

    if [ -n "$VERSION" ]; then
      VERSION=$(normalize_version "$VERSION")
    elif [ "$PLUGIN_ONLY" -eq 0 ]; then
      VERSION=$(infer_version_from_sums "$sums_path" "$TRIPLE")
      [ -n "$VERSION" ] || die "could not infer version for ${TRIPLE} from ${OFFLINE_DIR}/SHA256SUMS; pass --version <X.Y.Z>"
      VERSION=$(normalize_version "$VERSION")
    else
      VERSION=$(infer_version_from_sums "$sums_path" "$TRIPLE")
      if [ -z "$VERSION" ]; then
        VERSION=$(infer_any_version_from_sums "$sums_path")
      fi
      if [ -n "$VERSION" ]; then
        VERSION=$(normalize_version "$VERSION")
      else
        VERSION="offline"
      fi
    fi

    if [ "$CLI_ONLY" -eq 0 ]; then
      local offline_xpi_candidate="${OFFLINE_DIR}/plato-offline.xpi"
      if [ -L "$offline_xpi_candidate" ]; then
        die "refusing symlink in offline bundle for plato-offline.xpi: ${offline_xpi_candidate}"
      fi
      if [ -e "$offline_xpi_candidate" ]; then
        [ -f "$offline_xpi_candidate" ] || die "expected regular file for plato-offline.xpi in offline bundle: ${offline_xpi_candidate}"
        xpi_name="plato-offline.xpi"
        using_offline_xpi=1
      elif [ "$OFFLINE_XPI" -eq 1 ]; then
        die "required file 'plato-offline.xpi' not found in offline bundle: ${offline_xpi_candidate}"
      else
        locate_offline_model "$OFFLINE_DIR" "$ENCODER_FILENAME" "$ENCODER_SHA256"
        encoder_src="$FOUND_MODEL_PATH"
        locate_offline_model "$OFFLINE_DIR" "$VISION_FILENAME" "$VISION_SHA256"
        vision_src="$FOUND_MODEL_PATH"
      fi
      locate_offline_model "$OFFLINE_DIR" "$RERANKER_FILENAME" "$RERANKER_SHA256"
      reranker_src="$FOUND_MODEL_PATH"
    fi
  else
    local effective_base="$BASE_URL"
    if [ -z "$effective_base" ] && [ -n "${PLATO_DOWNLOAD_BASE_URL:-}" ]; then
      effective_base="$PLATO_DOWNLOAD_BASE_URL"
    fi

    if [ -n "$effective_base" ]; then
      allow_local=1
      download_base="${effective_base%/}"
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
      if [ -n "${PLATO_RELEASE_BASE:-}" ]; then
        allow_local=1
      fi
    fi
  fi

  local cli_folder="platonic-cli-v${VERSION}-${TRIPLE}"
  local cli_archive="${cli_folder}.tar.gz"

  if [ "$DRY_RUN" -eq 1 ]; then
    local display_ver="v${VERSION}"
    if [ "$VERSION" = "offline" ]; then
      display_ver="offline"
    fi
    say "dry run: platform=${OS_NAME}/${ARCH_NAME} (${TRIPLE}) version=${display_ver}"
    if [ "$OFFLINE_MODE" -eq 1 ]; then
      say "dry run: mode=offline bundle=${OFFLINE_DIR} (zero network requests)"
      if [ "$PLUGIN_ONLY" -eq 0 ]; then
        say "dry run: would verify ${cli_archive} from ${OFFLINE_DIR} and install to ${BIN_DIR}/platonic"
      fi
      if [ "$CLI_ONLY" -eq 0 ]; then
        local dry_profile=""
        dry_profile=$(resolve_zotero_profile "$PROFILE_ARG")
        local dry_data_dir=""
        dry_data_dir=$(find_zotero_data_dir "$dry_profile" || true)
        say "dry run: would verify ${xpi_name} from ${OFFLINE_DIR}, install into ${dry_profile}/extensions/, and refresh Zotero's extension cache"
        if [ "$using_offline_xpi" -eq 1 ]; then
          say "dry run: ${xpi_name} bundles ${ENCODER_FILENAME} and ${VISION_FILENAME}; would skip external semantic encoder staging"
        elif [ -n "$dry_data_dir" ]; then
          if [ -n "$encoder_src" ]; then
            say "dry run: would verify and stage ${ENCODER_FILENAME} to ${dry_data_dir}/plato/encoders/${ENCODER_SHA256}/${ENCODER_FILENAME}"
          fi
          if [ -n "$vision_src" ]; then
            say "dry run: would verify and stage ${VISION_FILENAME} to ${dry_data_dir}/plato/encoders/${VISION_SHA256}/${VISION_FILENAME}"
          fi
        fi
        if [ -n "$reranker_src" ] && [ -n "$dry_data_dir" ]; then
          say "dry run: would verify and stage ${RERANKER_FILENAME} to ${dry_data_dir}/plato/encoders/${RERANKER_SHA256}/${RERANKER_FILENAME}"
        fi
        if [ "$ALLOW_ENCODER_DOWNLOAD" -eq 0 ]; then
          say "dry run: would set extensions.plato.egress.encoderFetch to \"denied\" in ${dry_profile}/user.js"
        fi
        if is_zotero_running "$dry_profile"; then
          warn "Zotero is currently running; close Zotero before installing the plugin, or drag ${xpi_name} onto Tools → Plugins while Zotero is open."
        fi
      fi
    else
      say "dry run: release base=${download_base}"
      say "dry run: would download and verify SHA256SUMS (${download_base}/SHA256SUMS)"
      if [ "$PLUGIN_ONLY" -eq 0 ]; then
        say "dry run: would download ${cli_archive}, verify SHA-256, and install to ${BIN_DIR}/platonic"
      fi
      if [ "$CLI_ONLY" -eq 0 ]; then
        local dry_profile=""
        dry_profile=$(resolve_zotero_profile "$PROFILE_ARG")
        say "dry run: would download ${xpi_name}, verify SHA-256, install into ${dry_profile}/extensions/, and refresh Zotero's extension cache"
        if is_zotero_running "$dry_profile"; then
          warn "Zotero is currently running; close Zotero before installing the plugin, or drag ${xpi_name} onto Tools → Plugins while Zotero is open."
        fi
      fi
    fi
    say "dry run complete; no files were modified"
    exit 0
  fi

  local cli_archive_path="${TMP_DIR}/${cli_archive}"
  local xpi_path="${TMP_DIR}/${xpi_name}"

  if [ "$OFFLINE_MODE" -eq 1 ]; then
    if [ "$PLUGIN_ONLY" -eq 0 ]; then
      copy_local_verified_source "${OFFLINE_DIR}/${cli_archive}" "$cli_archive_path" "$cli_archive"
    fi
    if [ "$CLI_ONLY" -eq 0 ]; then
      copy_local_verified_source "${OFFLINE_DIR}/${xpi_name}" "$xpi_path" "$xpi_name"
    fi
  else
    if [ ! -f "$sums_path" ]; then
      fetch_file "${download_base}/SHA256SUMS" "$sums_path" "$allow_local"
    fi
    [ -s "$sums_path" ] || die "downloaded SHA256SUMS is empty"

    if [ "$PLUGIN_ONLY" -eq 0 ]; then
      say "downloading ${cli_archive}..."
      fetch_file "${download_base}/${cli_archive}" "$cli_archive_path" "$allow_local"
    fi

    if [ "$CLI_ONLY" -eq 0 ]; then
      say "downloading ${xpi_name}..."
      fetch_file "${download_base}/${xpi_name}" "$xpi_path" "$allow_local"
    fi
  fi

  # Fail-closed verification: verify EVERY artifact (and any local offline model)
  # BEFORE extracting or writing anything to the user's machine.
  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    verify_sha256 "$sums_path" "$cli_archive_path" "$cli_archive"
  fi
  if [ "$CLI_ONLY" -eq 0 ]; then
    verify_sha256 "$sums_path" "$xpi_path" "$xpi_name"
  fi
  if [ "$OFFLINE_MODE" -eq 1 ] && [ "$CLI_ONLY" -eq 0 ]; then
    if [ -n "$encoder_src" ]; then
      verify_pinned_model "$encoder_src" "$ENCODER_FILENAME" "$ENCODER_SHA256" "$ENCODER_BYTES"
    fi
    if [ -n "$vision_src" ]; then
      verify_pinned_model "$vision_src" "$VISION_FILENAME" "$VISION_SHA256" "$VISION_BYTES"
    fi
    if [ -n "$reranker_src" ]; then
      verify_pinned_model "$reranker_src" "$RERANKER_FILENAME" "$RERANKER_SHA256" "$RERANKER_BYTES"
    fi
  fi

  # Validate plugin manifest, Zotero profile, and closed-profile lock state
  # BEFORE writing either target so a running Zotero never leaves a half-installed
  # state or a stale addonStartup.json.lz4 cache.
  local addon_id=""
  local profile_dir=""
  local zotero_data_dir=""
  if [ "$CLI_ONLY" -eq 0 ]; then
    local manifest_json="${TMP_DIR}/manifest.json"
    extract_manifest_from_xpi "$xpi_path" "$manifest_json"
    addon_id=$(parse_addon_id "$manifest_json")
    profile_dir=$(resolve_zotero_profile "$PROFILE_ARG")
    if is_zotero_running "$profile_dir"; then
      warn "Zotero is currently running. Cannot install the plugin while Zotero is open, because Zotero only loads new extensions on startup."
      die "close Zotero and re-run the installer, pass --cli-only for the CLI alone, or drag plato.xpi onto Tools → Plugins while Zotero is open"
    fi
    if [ -L "${profile_dir}/extensions" ]; then
      die "refusing to install plugin through symlinked extensions directory: ${profile_dir}/extensions"
    fi
    if [ -L "${profile_dir}/extensions/${addon_id}.xpi" ]; then
      die "refusing to overwrite symlink at ${profile_dir}/extensions/${addon_id}.xpi"
    fi
    if [ "$OFFLINE_MODE" -eq 1 ]; then
      if [ -n "$encoder_src" ] || [ -n "$vision_src" ] || [ -n "$reranker_src" ]; then
        zotero_data_dir=$(find_zotero_data_dir "$profile_dir" || true)
        [ -n "$zotero_data_dir" ] || die "could not determine Zotero data directory; set PLATO_ZOTERO_DATA_DIR or HOME"
        while [ "${zotero_data_dir%/}" != "$zotero_data_dir" ] && [ "$zotero_data_dir" != "/" ]; do
          zotero_data_dir="${zotero_data_dir%/}"
        done
        if [ -n "$encoder_src" ]; then
          assert_no_symlink_target_chain "$zotero_data_dir" "$ENCODER_SHA256" "$ENCODER_FILENAME"
        fi
        if [ -n "$vision_src" ]; then
          assert_no_symlink_target_chain "$zotero_data_dir" "$VISION_SHA256" "$VISION_FILENAME"
        fi
        if [ -n "$reranker_src" ]; then
          assert_no_symlink_target_chain "$zotero_data_dir" "$RERANKER_SHA256" "$RERANKER_FILENAME"
        fi
      fi
      if [ "$ALLOW_ENCODER_DOWNLOAD" -eq 0 ]; then
        if [ -L "${profile_dir}/user.js" ]; then
          die "refusing to modify symlink at ${profile_dir}/user.js"
        fi
        if [ -e "${profile_dir}/user.js" ] && [ ! -f "${profile_dir}/user.js" ]; then
          die "refusing to modify non-regular file at ${profile_dir}/user.js"
        fi
      fi
    fi
  fi

  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    install_cli_binary "$cli_archive_path" "$cli_folder"
  fi
  if [ "$CLI_ONLY" -eq 0 ]; then
    install_zotero_plugin "$xpi_path" "$addon_id" "$profile_dir"
    if [ "$OFFLINE_MODE" -eq 1 ]; then
      if [ "$using_offline_xpi" -eq 1 ]; then
        say "using self-contained ${xpi_name} (bundles ${ENCODER_FILENAME} and ${VISION_FILENAME}); skipping external semantic encoder staging"
      else
        if [ -n "$encoder_src" ]; then
          stage_verified_model "$encoder_src" "$zotero_data_dir" "$ENCODER_SHA256" "$ENCODER_FILENAME"
        else
          say "no local semantic encoder (${ENCODER_FILENAME}) found in ${OFFLINE_DIR}; skipping model pre-staging (prepare a complete bundle with --download-offline <dir>, or pass --allow-encoder-download to permit in-Zotero downloads)"
        fi
        if [ -n "$vision_src" ]; then
          stage_verified_model "$vision_src" "$zotero_data_dir" "$VISION_SHA256" "$VISION_FILENAME"
        elif [ -n "$encoder_src" ]; then
          say "no page-image weights (${VISION_FILENAME}) found in ${OFFLINE_DIR}; prepare a complete bundle with --download-offline <dir>"
        fi
      fi
      if [ -n "$reranker_src" ]; then
        stage_verified_model "$reranker_src" "$zotero_data_dir" "$RERANKER_SHA256" "$RERANKER_FILENAME"
      fi
      if [ "$ALLOW_ENCODER_DOWNLOAD" -eq 0 ]; then
        configure_offline_user_js "$profile_dir"
      fi
    fi
  fi

  if [ "$OS_NAME" = "Darwin" ]; then
    say "macOS note: binaries carry an ad-hoc signature. If Gatekeeper blocks first run, open System Settings -> Privacy & Security -> Open Anyway."
  fi

  if [ "$PLUGIN_ONLY" -eq 0 ]; then
    say "Next step: run 'platonic status' (or 'platonic doctor') to verify your setup."
  fi
}

main "$@"
