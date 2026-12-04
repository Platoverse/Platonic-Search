# Plato

*Search your Zotero library by words and by meaning, on your computer*

Plato adds search to Zotero. A button beside the quick search opens a panel that finds your words, and passages by their
meaning, in the metadata and full text of your library (My Library, and the group libraries you choose). It runs on your computer. Versioned workspaces for each
item, with a commit for every run, are in development.

This repository carries Plato's releases. Plato is proprietary software ([licensing](#license)); third-party notices ship
with each release.

## Install

Plato needs Zotero 10.0 (`10.0` to `10.0.*`; Zotero 11 betas also load the add-on, and stable Zotero 11.0 support follows Zotero 11.0 GA).

Plato's search engine is not code-signed or notarized yet:

- **Windows 11:** check that Smart App Control is off before you install Plato — while it is on, Windows blocks unsigned
  binaries with no per-app override (Zotero and your library keep working, and Plato shows a banner). Change it in
  Windows Security → App & browser control → Smart App Control settings
  (https://support.microsoft.com/topic/what-is-smart-app-control-285ea03d-fa88-4d56-882e-6698afdb7003); Microsoft says
  recent Windows updates let you turn it back on without reinstalling Windows; on some PCs (in S mode, or with optional
  diagnostic data turned off) turning it back on takes a reset of Windows.
- **macOS (Apple silicon):** the search engine carries an ad-hoc signature only. If Gatekeeper blocks it on first start,
  open System Settings → Privacy & Security and choose **Open Anyway**.

### Option 1 — One-Command CLI Install (Recommended)

Installs **both** the `plato` CLI and the Platonic Search Zotero plugin in one command, verifying `SHA256SUMS` before installing anything:

- **Windows x64 (PowerShell):**

  ```powershell
  irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 | iex
  ```

- **macOS (Apple silicon) and Linux x64:**

  ```sh
  curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.sh | bash
  ```

Close Zotero before running the one-command installer (Zotero 10 does not hot-load files dropped into `extensions/` while open; the installer checks `parent.lock`/`.parentlock`, refuses to sideload while Zotero is running, and clears the cached `addonStartup.json.lz4` on a closed profile so Zotero scans `extensions/` on next startup). On a fresh install, start Zotero, open Tools → Plugins, and click **Enable** on Platonic Search (Zotero disables newly sideloaded plugins until you click Enable once — or drag `plato.xpi` onto Tools → Plugins while Zotero is open for instant zero-restart activation). Upgrades of an already-enabled installation activate automatically on next start.

To uninstall both later (your Zotero library and `plato.db` data are preserved):

- **Windows x64 (PowerShell):**

  ```powershell
  irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.ps1 | iex
  ```

- **macOS and Linux:**

  ```sh
  curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.sh | bash
  ```

### Option 2 — Zotero Plugin Install (`plato.xpi`)

1. Download `plato.xpi` from the [latest release](../../releases/latest).
2. In Zotero, open Tools → Plugins and drag the file onto the Plugins window.

Dragging `plato.xpi` onto **Tools → Plugins** while Zotero is open activates immediately with zero restart, and installing `plato.xpi` also installs the `plato` CLI automatically onto your user `PATH` (configurable in **Settings → Plato**).

### Option 3 — Manual Standalone CLI Archive

Each release also ships standalone `plato` command-line archives (`config`, `profiles`, `capabilities export`, `audit verify`, `doctor`, `schema`, `completions`, `build-facts`, `version`, with `--json` / `--output-format` and `NO_COLOR` support) alongside `plato.xpi`:

- **Windows x64:** `plato-cli-v<version>-x86_64-pc-windows-msvc.zip`
- **Linux x64:** `plato-cli-v<version>-x86_64-unknown-linux-gnu.tar.gz`
- **macOS (Apple silicon):** `plato-cli-v<version>-aarch64-apple-darwin.tar.gz`

Extract the archive for your platform, run `plato self install-path` (or put `plato` / `plato.exe` on your `PATH`), and run `plato plugin install plato.xpi` to install the Zotero plugin.

To check any download (`plato.xpi` or a `plato-cli` archive) before you install or run it, see [VERIFY.md](VERIFY.md).

At the first start, Plato downloads its 706 MB semantic encoder once, from a pinned version, and checks its fingerprint.
An optional ~300 MB second-pass reranker is downloaded only if you opt in at the one-time first-install prompt
(defaulting to *Skip for now (faster)*) or later in **Settings → Plato → Second-pass reranker**; setting *Encoder
download* to *Never* blocks both downloads. A `full` build, which carries them and makes no download, is not published.

### Local access modes

Plato exposes read-only local access to your encrypted `plato.db` index and mirrored Zotero metadata (never opening `zotero.sqlite`) in three modes:

| Mode | When active | Auth required | Host check, zero CORS, & secret-file denylist | Intended clients |
| --- | --- | --- | --- | --- |
| **Default local HTTP (`1A`, token)** | Zotero running (`localApi.allowUnauthenticated` = `false`, default) | `0600` per-boot Bearer token (`<profile>/local_api.token`) | Yes (strict loopback `Host`, zero CORS, root containment, secret/DB denylist) | `plato` CLI, MCP servers, and token-aware scripts |
| **Opt-in unauthenticated HTTP (`1A`, `:23119`)** | Zotero running (`localApi.allowUnauthenticated` = `true` in Settings → Plato) | None on `127.0.0.1:23119` | Yes (strict loopback `Host`, zero CORS, root containment, secret/DB denylist) | Direct `curl`, Stata, MATLAB, Wolfram, and Excel callers without a token header |
| **Offline one-shot (`2A`)** | Zotero closed (live-sidecar lock not held) | OS user profile & key custody (`plato-sidecar oneshot`, strictly read-only) | Yes (refuses with `SIDECAR_LIVE_USE_HTTP` when Zotero is live; same root containment & denylist) | `plato` CLI and offline local scripts when Zotero is not running |

### CLI, MCP server, agent skills, and export formats

- **Search, passages, and citations:** `plato search`, `plato deep-search`, `plato items`, `plato item`, `plato passages`, `plato collections`, `plato files list|read`, `plato cite`, `plato open`, `plato status`, `plato doctor`, `plato config`, `plato profiles`, `plato audit verify`, `plato schema`, and `plato completions` (`bash`, `zsh`, `fish`, `powershell`, `elvish`). All commands support machine-readable `--json`, `--jsonl`, `--output-format`, and `--fields`.
- **10 export formats (plus inline cite styles):** `bibtex` (raw UTF-8, LaTeX-escaped prose), `csl-json`, `hayagriva` (Typst YAML), `markdown`, `markdown-note` (vendor-neutral literature notes with YAML frontmatter and `zotero://` links), `csv` (RFC 4180 BOM-less UTF-8 LF for Stata/R/Python/SPSS/SAS/MATLAB/Wolfram), `csv-excel` (UTF-8 BOM + CRLF + formula-injection guard), `tsv`, `json`, and `jsonl`, plus inline `pandoc`, `latex`, and `typst` citation styles.
- **MCP server and 21-client installer:** `plato mcp serve` runs a read-only stdio MCP server (dual-era `2026-07-28` + legacy: 10 tools with `openWorldHint: false`, 9 resources/templates, and 4 prompts including `literature_note`). Generate or install absolute-path client configuration with `plato mcp config <client|all> [--install]` across 21 supported MCP clients (including Claude Code, Claude Desktop, Codex, Cursor, Windsurf, Zed, VS Code, Gemini CLI, R `mcptools`, and 12 more — run `plato mcp config --help` for the full list).
- **Agent skills:** `plato --skill` prints the bundled agent skill guide; `plato skill setup|status|remove|show [--agent agents|claude|hermes|antigravity|all]` manages skill installation cleanly.

## Platforms

| Platform | Status |
| --- | --- |
| Windows x64 | The search engine for Windows x64 is built by the release workflow (`dist`), its Rust tests run on a Windows runner (`rust-windows-gnullvm`, `test-windows`), and the whole add-on has been run in Zotero on Windows. |
| Linux x64 | The search engine for Linux x64 is built by the release workflow (`dist-linux-x64`, max `GLIBC_2.28`), its Rust tests run on a Linux runner (`rust`), and the slim add-on (`37.25 MiB`, opt-in reranker, zero orphan processes on exit) has been live-verified on Linux x64 in Zotero `10.0.8` and `11.0-beta.7+14c988cdf`. |
| macOS on Apple silicon | The search engine for macOS on Apple silicon is built by the release workflow, its Rust tests run on a macOS runner, and no one has yet run the whole add-on on a real Mac. |

The first release's search engine runs on Windows x64, macOS 14 or later on Apple silicon, and Linux x64 on glibc 2.28 or later; on Linux arm64 and on Intel Macs the add-on installs and reports that search is not available on that computer yet.

## Report a bug

Inside Zotero, use **Help → Report Plato Issue…** (or **Report issue** in Settings → Plugin behavior) to pre-fill the bug
form with your Plato version, Zotero version, OS, and the latest Plato debug lines; a preview dialog shows the exact text
before anything leaves your machine. Or open an issue directly with the bug form, which asks for the steps that show the
problem, Zotero's debug output and, if you can, the build facts that `plato-sidecar.exe build-facts` prints on Windows, or
`plato-sidecar build-facts` prints on macOS and Linux (the form says where that file is).

For a security problem, do not open an issue. Follow [SECURITY.md](SECURITY.md).

## Questions

Ask in [Discussions](../../discussions).

## More

- [POLICIES.md](POLICIES.md): what stays stable, versions, platforms and privacy.
- [TESTING.md](TESTING.md): how Plato is tested.
- [VERIFY.md](VERIFY.md): how to check a download.
- [CITATION.cff](CITATION.cff): how to cite Plato.

## License

Plato — including the Zotero plugin, the search engine (the sidecar), the `plato` command line and the MCP server — is
proprietary software. The third-party notices (`THIRD-PARTY-NOTICES.txt`) ship with each release.
