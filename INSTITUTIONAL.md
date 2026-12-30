# Institutional Security, Privacy, and Air-Gapped Deployment Packet

*Reference packet for university IT security teams, hospital information security reviewers, Institutional Review Boards (IRBs), procurement offices, and Data Protection Officers evaluating Platonic Search `0.0.1`.*

This document describes the architecture, network boundaries, offline deployment procedure, security controls, and accessibility status of Platonic Search `0.0.1`. It complements [README.md](README.md), [POLICIES.md](POLICIES.md), [SECURITY.md](SECURITY.md), [VERIFY.md](VERIFY.md), and [BENCHMARKS.md](BENCHMARKS.md).

---

## 1. Executive Overview and Architecture Boundary

Platonic Search adds local keyword and concept search, local journal-feed ranking (**New Papers**), a command-line interface (**Platonic CLI**, `platonic`), and a read-only Model Context Protocol server (**Platonic MCP**, `platonic mcp serve`) to Zotero 10 and 11.

Every processing stage runs on the user's workstation. Platoverse operates zero backend servers, requires no user accounts or API keys, collects no telemetry or crash reports (ONNX Runtime's built-in telemetry client is switched off at startup), and outside slim `plato.xpi`'s single disclosed first-start `899 MB` encoder download from `huggingface.co/Platoverse` (eliminated by `plato-offline.xpi` or setting *Encoder download* to *Never*), every outbound network path stays off unless you trigger it.

| Component | Runtime role and boundary |
| --- | --- |
| **Zotero add-on (`plato.xpi` / `plato-offline.xpi`)** | Runs inside Zotero 10.0 and 11.0 (`10.0` to `11.0.*`) with **zero third-party runtime JavaScript dependencies**. Renders the search panel, New Papers view, and Settings pane; synchronizes library metadata from Zotero's API to the local search engine; registers read-only loopback HTTP routes under `/plato/api/v1/` on Zotero's local server (`127.0.0.1:23119`). |
| **Search engine (`plato-sidecar`)** | Local native Rust daemon spawned by the add-on (or invoked read-only via `plato-sidecar oneshot` when Zotero is closed). Runs ONNX Runtime `1.32.0` locally for contextual embeddings and optional cross-encoder reranking. **Never opens `zotero.sqlite`.** |
| **Attachment extractor (`plato-pdf-extract`)** | Confined native Rust subprocess that extracts text from local PDF, clean HTML, `.epub`, and six Microsoft Office formats (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`, including presentation speaker notes, with exact `?page=N` PDF jumps) with outbound network access blocked, falling back to Zotero's cached text when needed. |
| **Encrypted local indexes** | `<profile>/plato.db` (rebuildable library search index), `<profile>/feeds_index.db` (rebuildable New Papers feed ranking cache), and `<profile>/feeds_decisions.db` (durable New Papers Save/Dismiss/feedback ledger), all three encrypted at rest with **AEGIS-256** authenticated encryption. Encryption keys are held in the operating system's credential store (`Plato` / `plato-db-install-secret/<profile-hash>`). None of these databases is transmitted or synced. |
| **Platonic CLI (`platonic`) and Platonic MCP (`platonic mcp serve`)** | Strictly read-only local surfaces (14 read-only `platonic_*` MCP tools, all `openWorldHint: false`, including `platonic_get_context` and `platonic context` CLI parity for active Zotero selection and open reader PDF tab and page while cleanly reporting `available: false` when Zotero is closed; all 14 tools publish compact JSON Schema `outputSchema` and `structuredContent` gated to MCP `>= 2025-06-18`, with compact Markdown `content` fallback for older or content-first clients and clean `isError: true` error envelopes; plus 15 `platonic://` resources and templates — 7 static and 8 templates — and 4 prompts). While Zotero is running they call the loopback HTTP API with a per-boot Bearer token; when Zotero is closed they open `plato.db` read-only and refuse access while Zotero's search engine holds the live lock. `platonic cite` and `platonic_cite` also embed Typst's pure-Rust CSL 1.0.2 processor (`hayagriva 0.10.1` and `citationberg 0.7.0`, compiled into `platonic` and excluded from `plato-sidecar`) with 80 bundled official CSL styles (93 aliases) and 63 bundled CSL locales plus read-only loading of locally installed `<Zotero dataDir>/styles/*.csl` styles (including 1-hop offline dependent styles, with zero network egress), rendering plain-text, sanitized HTML, or Markdown in-text citations and formatted bibliographies — including `document` mode (`--clusters` / `clusters`) numbering, `ibid.` / `ibid-with-locator`, shortened subsequent notes, sorting, and disambiguation — offline with Zotero open or closed alongside the 11 structured export formats (including `ris`), 3 inline styles (`pandoc`, `latex`, `typst`), `platonic cite --missing`, and `platonic cite --audit`. Portable stdio configurations for 53 supported MCP clients (including DeepSeek Harness and Feynman) are generated, installed, or removed offline via `platonic mcp config <client> [--install\|--uninstall]` (comment-preserving removal with `.bak` backup and ownership fingerprinting), `platonic mcp print-config`, or the Settings detected-app picker with 1-click **Add to app**, **Remove from app**, and **Copy MCP config**, with zero Bearer tokens written into client config files. |

---

## 2. Air-Gapped and Zero-Network Deployment Guide (Zero Initial Outbound Call)

In a standard online installation, the slim `plato.xpi` (~115 MiB) downloads its pinned 899 MB semantic encoder weights (two files) once on first start from `huggingface.co/Platoverse` (and its file-storage CDN redirects), and downloads the optional 280 MB reranker only if the user explicitly opts in. For air-gapped environments, each release also publishes a single-file `plato-offline.xpi` (~965 MiB) that bundles the 899 MB semantic encoder weights once inside `assets/sidecar/shared/encoders/<sha256>/` (stored uncompressed and extracted locally into `<zotero-data-dir>/plato/encoders/<sha256>/` on first start).

Institutions operating air-gapped networks, clinical workstations, or strict egress policies can deploy Platonic Search with **zero outbound network traffic from Platonic Search's own processes on target machines — including zero initial IP-address transfer to `huggingface.co`** — using Option A, Option B, or Option C below (Zotero's own built-in add-on update checks and optional sync are governed separately through Zotero preferences; see below).

### Option A — Turnkey Offline Bundle (recommended for fleets, USB media, and internal file shares)

1. On a single networked staging computer, assemble a verified offline folder containing `plato.xpi`, the platform CLI archive, `SHA256SUMS`, `THIRD-PARTY-NOTICES.txt`, `SBOM.cdx.json`, `INNER-BINARIES.sha256`, the install/uninstall scripts, and the pinned semantic encoder weights:

   - **macOS (Apple silicon) and Linux x64:**

     ```sh
     curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.sh | bash -s -- --download-offline ./platonic-search-offline
     ```

   - **Windows x64 (PowerShell):**

     ```powershell
     Invoke-WebRequest https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 -OutFile install.ps1
     powershell -ExecutionPolicy Bypass -File .\install.ps1 -DownloadOffline .\platonic-search-offline
     ```

     In `RemoteSigned` Group Policy environments, run `Unblock-File .\install.ps1` before running the script.

   By default, `--download-offline` / `-DownloadOffline` fetches the staging computer's own platform CLI archive and the 899 MB semantic encoder. Pass `--all-platforms` (`install.sh`) or `-AllPlatforms` (`install.ps1`) to bundle CLI archives for all three platforms (Windows x64, macOS Apple silicon, and Linux x64) for mixed-OS fleets, and pass `--include-reranker` or `-IncludeReranker` to include the optional 280 MB reranker.

2. Transfer the `./platonic-search-offline` (or `.\platonic-search-offline`) folder to air-gapped target workstations via approved media or an internal file share.
3. On each target workstation, close Zotero and run `bash install.sh` (macOS/Linux) or `powershell -ExecutionPolicy Bypass -File .\install.ps1` (Windows; run `Unblock-File .\install.ps1` first under `RemoteSigned` Group Policy) from the local installer file inside that folder with no additional flags (or pass `--offline` / `--offline-dir <dir>` or `-Offline` / `-OfflineDir <dir>`). On a fresh sideloaded install, start Zotero, open **Tools → Plugins**, and click **Enable** once on Platonic Search.

When invoked from a local installer file inside an offline bundle directory, the installer automatically detects the local files beside that script (piped installers such as `curl ... | bash` or `irm ... | iex` never auto-detect files in the current working directory; pass `--offline` to `bash install.sh`, or download `install.ps1` and run `powershell -ExecutionPolicy Bypass -File .\install.ps1 -Offline`), prefers `plato-offline.xpi` when present alongside `SHA256SUMS` (falling back to `plato.xpi`), verifies `SHA256SUMS` and every model SHA-256 digest fail-closed, stages the verified model files into `<zotero-data-dir>/plato/encoders/<sha256>/`, installs the Platonic CLI and Zotero add-on, and writes the outbound-download lock into the Zotero profile's `user.js`:

```js
user_pref("extensions.plato.egress.encoderFetch", "denied");
```

### Option B — Single-File Air-Gapped Add-On (`plato-offline.xpi`)

For standalone air-gapped workstations where running a shell installer is unnecessary or restricted:

1. On a staging computer, download `plato-offline.xpi` (~965 MiB) and `SHA256SUMS` from the release page and verify `plato-offline.xpi` per [VERIFY.md](VERIFY.md).
2. Transfer `plato-offline.xpi` to the air-gapped workstation and install it in Zotero via **Tools → Plugins → gear icon → Install Add-on From File...** (or drag and drop it onto **Tools → Plugins**).
3. On first start, `plato-offline.xpi` extracts its bundled 899 MB semantic encoder weights into `<zotero-data-dir>/plato/encoders/<sha256>/` locally, verifies their SHA-256 digest without contacting the network, and suppresses the optional reranker card automatically. Setting **Encoder download** to **Never** in **Settings → Platonic Search** (or writing `user_pref("extensions.plato.egress.encoderFetch", "denied");` in `<zotero-profile>/user.js`) also suppresses the optional reranker card automatically and blocks any outbound model download on slim installs.

### Option C — Manual and MDM Pre-Staging Table

For configuration management systems (SCCM, Intune, Jamf, Ansible, Nix, or gold workstation images), download and hash-verify the pinned model files on a staging host and place them at the exact SHA-256-keyed cache paths below.

| Asset | License | Exact filename | Exact bytes | Verified SHA-256 digest | Target path on workstation |
| --- | --- | --- | ---: | --- | --- |
| **Semantic encoder, text weights** (`pplx-embed-v2-context-0.6b`, int8) | MIT | `text_backbone.onnx_data` | `698,957,824` | `8af83fc048ae8c31bd2eb93ecc74d2eeb4f19208c185279be7d48589fced8a8e` | `<zotero-data-dir>/plato/encoders/8af83fc048ae8c31bd2eb93ecc74d2eeb4f19208c185279be7d48589fced8a8e/text_backbone.onnx_data` |
| **Semantic encoder, page-image weights** (the same conversion) | MIT | `vision_tower.onnx_data` | `200,258,560` | `3df1d5248abd29d8e28c56e0ebb4f0dd17b9441d958730832a8082f52b46c614` | `<zotero-data-dir>/plato/encoders/3df1d5248abd29d8e28c56e0ebb4f0dd17b9441d958730832a8082f52b46c614/vision_tower.onnx_data` |
| **Optional reranker** (`granite-embedding-reranker-english-r2`, fp16) | Apache-2.0 | `model.onnx_data` | `280,347,648` | `ef606b281cf51d91dfbde8ea6fb98c29bb3ec40c919113c3c6d4a0075a125100` | `<zotero-data-dir>/plato/encoders/ef606b281cf51d91dfbde8ea6fb98c29bb3ec40c919113c3c6d4a0075a125100/model.onnx_data` |

Pinned staging URLs (immutable revisions, never floating branch pointers):

- **Semantic encoder (`text_backbone.onnx_data`):**
  `https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/text_backbone.onnx_data`
- **Semantic encoder (`vision_tower.onnx_data`):**
  `https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/vision_tower.onnx_data`
- **Optional reranker (`model.onnx_data`):**
  `https://huggingface.co/Platoverse/granite-embedding-reranker-english-r2-onnx-fp16/resolve/fd6f57f6236f48581bc9a6b17180d5b3716bac02/model.onnx_data`

Both repositories are ours. They hold ONNX conversions of Perplexity's and IBM's published models, made without
retraining; `THIRD-PARTY-NOTICES.txt` names each original, its revision, its license, and what the conversion changed. The
models' graphs, tokenizers, and configuration files are small and ship inside the add-on.

Add the following preference lock to `<zotero-profile>/user.js` so no workstation ever initiates an outbound model download:

```js
user_pref("extensions.plato.egress.encoderFetch", "denied");
```

#### How cache-first verification and keyword-only mode work

- **Local cache before network:** When Zotero starts the packed add-on, the add-on's payload loader checks `<zotero-data-dir>/plato/encoders/<sha256>/<filename>` for an exact byte-length match before considering any download path. When the pre-staged file is present, it is placed in the active payload directory without invoking any downloader or consulting the network: as a hard link to the cached file (`fsutil.exe hardlink create` on Windows NTFS, `ln` on macOS and Linux), or as a local copy where a hard link cannot be made. Endpoint process monitoring may record these `fsutil.exe` or `ln` launches. `plato-sidecar` then verifies the file's full SHA-256 digest against its compiled pin before loading the model.
- **Keyword-only mode with zero model staging:** If `extensions.plato.egress.encoderFetch` is set to `"denied"` and no encoder weights are staged, Platonic Search blocks all model downloads and operates in local keyword-only mode (weighted BM25, proximity scoring, typo tolerance, exact, fielded, and citation queries) with zero outbound requests.
- **Zotero's own network activity:** Zotero's built-in add-on update checks, optional Zotero Sync, and user-subscribed RSS/Atom feeds are initiated by Zotero itself and are controlled separately through Zotero's own preferences and institutional deployment policies. `plato-offline.xpi` names `https://offline.invalid/plato/update.json` as its update address; the `.invalid` domain is reserved (RFC 6761) and does not resolve, so Zotero's update check for this add-on reaches no server, though the operating system may still send a DNS query for the name. `plato.xpi` keeps the release update address.

#### Managed fleet deployment, institutional TLS proxies, and Windows AppLocker / WDAC

- **Institutional TLS-inspecting proxies and custom root CAs:** On an internet-connected machine, the add-on fetches the pinned encoder through Zotero's HTTP downloader using Mozilla's NSS certificate store. Zotero sets `security.enterprise_roots.enabled` to `true` by default (importing OS-trusted enterprise root CAs on Windows and macOS; Linux workstations and environments where that preference is disabled require custom root CAs to be imported into Zotero's NSS certificate store). For installer staging or online runs behind institutional proxies or custom CAs, `install.sh` accepts `--proxy <url>` and `--cacert <path>` (note that `curl`'s `--cacert` replaces its default system CA bundle rather than appending to it, so pass a combined CA bundle when needed; `-k` / `--insecure` is rejected), and `install.ps1` accepts `-Proxy <url>` and `-ProxyUseDefaultCredentials` (which requires `-Proxy`). Behind strict firewalls, Option A, Option B, or Option C offline deployment avoids runtime downloads altogether.
- **Fleet `.xpi` rollout on Zotero desktop:** Unlike Firefox Enterprise, Zotero desktop does not support `distribution/policies.json` `ExtensionSettings` silent force-installs. Managed fleets deploy `plato.xpi` (or `plato-offline.xpi`) by staging it into each target Zotero profile's `extensions/` folder named `<addon-id>.xpi` (matching `applications.zotero.id` inside `manifest.json`, which `install.sh`, `install.ps1`, and `platonic plugin install` perform automatically) while Zotero is closed (clearing `addonStartup.json.lz4`), and either configuring `extensions.autoDisableScopes` in managed preferences or having each user click **Enable** once in **Tools → Plugins**.
- **Windows AppLocker and WDAC (unsigned `v0.0.1`):** Because `v0.0.1` binaries are not yet Authenticode-signed, AppLocker and Windows Defender Application Control (WDAC) publisher rules cannot match them. Organizations enforcing AppLocker or WDAC require SHA-256 file-hash rules across the unpacked executables and DLLs (`platonic.exe`, `plato-sidecar.exe`, `plato-pdf-extract.exe`, `onnxruntime.dll`, `onnxruntime_providers_webgpu.dll`, `dxcompiler.dll`, and the bundled `vcrt` runtime DLLs). Each release publishes `INNER-BINARIES.sha256` (`# INNER-BINARIES.sha256 v1`, verified via `SHA256SUMS` and Sigstore release attestations), listing both the flat SHA-256 digest of every bundled executable and shared library across `plato.xpi`, `plato-offline.xpi`, and all three CLI archives and the Microsoft PE/COFF Authenticode image hash (`authenticode-sha256=<pe_sha256>`) for every Windows `.exe` and `.dll` so administrators can build AppLocker and WDAC hash rules directly until binary code signing ships in a later release.

---

## 3. No-BAA and No-DPA Vendor Architecture Statement

For university procurement teams, hospital information security reviewers, and European or UK Data Protection Officers evaluating whether a Business Associate Agreement (BAA) or Data Processing Agreement (DPA) with Platoverse is applicable:

- **No vendor infrastructure or data access:** Platonic Search is local-only desktop software. Platoverse operates no cloud search backend, no hosted storage, no authentication service, no analytics collector, and no crash-reporting endpoint. Platoverse never receives, transmits, stores, or has technical access to user libraries, PDF, HTML, `.epub`, or Microsoft Office (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) attachments, notes, search queries, protected health information (PHI), or personal data. All data remains exclusively within the institution's local endpoint custody.
- **Clear attribution of external network boundaries:**
  1. **Zotero (host application):** Standard add-on update checks, optional Zotero Sync, and RSS/Atom feed fetches are initiated by Zotero, not Platonic Search.
  2. **One-time pinned model download (eliminated via Section 2):** When *Encoder download* is left *Allowed* on an internet-connected machine, the add-on fetches pinned read-only model weight files once from `huggingface.co/Platoverse` (and its file-storage CDN redirects). Pre-staging the files and setting `extensions.plato.egress.encoderFetch` to `"denied"` removes this network call altogether.
  3. **User-triggered actions:** Clicking **Save** in New Papers instructs Zotero's web translator to fetch the article page (**Save listing only** fetches nothing); clicking **Open GitHub** in **Report issue** opens a pre-filled issue with user-reviewed text on `github.com`; and connecting an external AI assistant through Platonic MCP (`platonic mcp serve`) sends only the passages that assistant requests, governed by the institution's or user's existing relationship with that AI provider.

---

## 4. Paste-Ready IRB Data Security Plan (DSP) Paragraph

Researchers may adapt the paragraph below directly into Institutional Review Board data security plans:

> Literature discovery and local full-text search for this protocol use Platonic Search (`0.0.1`), a local-only Zotero 10 and 11 add-on and native search engine that runs entirely on institutional workstations with no vendor-operated servers, cloud accounts, or telemetry. Platonic Search never opens Zotero's primary database (`zotero.sqlite`) and extracts PDF, HTML, `.epub`, and Microsoft Office (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) text locally inside a confined helper process (`plato-pdf-extract`) with outbound network access blocked. Derived search, feed, and feed-decision databases (`plato.db`, `feeds_index.db`, and `feeds_decisions.db`) are stored exclusively on the local workstation under AEGIS-256 authenticated encryption, with key custody delegated to the operating system's native credential store. Workstations are provisioned with `plato-offline.xpi` or pre-staged, SHA-256-verified model files and `extensions.plato.egress.encoderFetch` locked to `"denied"`, eliminating all outbound model-download traffic during use. At study closeout or software removal, Platonic Search's default zero-residue uninstall (when removing an enabled add-on, disabling and removing it within the same Zotero session, or running `uninstall.sh` / `uninstall.ps1`) removes all local encrypted databases, warm caches, staged models, and OS credential-store keys without modifying the underlying Zotero library.

---

## 5. Paste-Ready EU and UK GDPR DPIA Architectural Summary

Data Protection Officers and project leads may incorporate the architectural summary below into a Data Protection Impact Assessment (DPIA):

- **Controller-only local processing:** All text extraction, semantic indexing, ranking, and query execution occur locally on workstations controlled by the data controller. Platoverse operates no backend processing infrastructure and receives zero personal data, special-category data, or telemetry from deployed workstations.
- **Elimination of third-party IP-address transfer:** By deploying the offline bundle (Section 2, Option A), installing the single-file `plato-offline.xpi` (Option B), or pre-staging the SHA-256-verified model files alongside `user_pref("extensions.plato.egress.encoderFetch", "denied");` (Option C), Platonic Search's own processes make zero outbound HTTPS requests on startup, avoiding initial IP-address transfer to `huggingface.co` or its CDN providers (Zotero's own built-in add-on update checks remain governed separately through Zotero's preferences).
- **Technical minimization and endpoint controls:** Platonic Search stores only derived local databases (`plato.db`, `feeds_index.db`, and `feeds_decisions.db`) encrypted at rest with AEGIS-256 and keys kept in the OS credential store. Local loopback HTTP endpoints (`127.0.0.1:23119/plato/api/v1/`) are strictly read-only, require a per-boot user-restricted Bearer token (`0600` on Unix, matching user ACL on Windows) by default, emit zero CORS headers, enforce loopback `Host` validation, restrict file reads to allowed directories, and apply a secret-file denylist. All local read routes except `/plato/healthz` can be switched off in Settings.
- **Default-on zero-residue erasure:** Removing an enabled Platonic Search add-on through Zotero **Tools → Plugins** (or disabling and removing it within the same Zotero session), or running `uninstall.sh` / `uninstall.ps1`, destroys local indexes, warm caches, downloaded models, and OS credential-store encryption keys by default while leaving the user's Zotero library untouched. If Platonic Search is disabled, Zotero is restarted, and the add-on is then removed, Zotero does not invoke disabled add-on cleanup hooks; re-enable it before removing or run `uninstall.sh` / `uninstall.ps1` (or `platonic profiles prune`) to clear remaining local files and credentials.

---

## 6. HECVAT-Lite Screening Summary (EDUCAUSE HECVAT 4)

EDUCAUSE HECVAT 4 consolidated the former HECVAT 3 Full, Lite, and On-Premise spreadsheets into one unified workbook that includes an Artificial Intelligence (AI) domain; institutions run Lite-scope screenings by filtering that unified workbook. The summary below maps Platonic Search `0.0.1` to the core HECVAT 4 screening domains.

| Control domain | Platonic Search `0.0.1` posture |
| --- | --- |
| **Deployment model** | Local desktop Zotero 10 and 11 add-on (`plato.xpi` ~115 MiB slim or `plato-offline.xpi` ~965 MiB single-file air-gapped build), native local search engine (`plato-sidecar`), confined extractor (`plato-pdf-extract`), standalone Platonic CLI (`platonic`), and local stdio Platonic MCP server. Zero vendor-hosted cloud services. |
| **Data residency** | Endpoint-only. `plato.db`, `feeds_index.db`, and `feeds_decisions.db` remain on the local workstation and are never transmitted or synced (`plato.db` and `feeds_index.db` rebuild on reinstall; `feeds_decisions.db` stores durable New Papers Save/Dismiss/feedback choices). |
| **Artificial Intelligence (HECVAT 4 AI domain)** | Local-only, read-only inference over pinned ONNX retrieval models (our int8 conversion of `perplexity-ai/pplx-embed-v2-context-0.6b`, MIT; optional fp16 conversion of `ibm-granite/granite-embedding-reranker-english-r2`, Apache-2.0, off by default). No generative LLM is bundled or called, no cloud AI endpoint is contacted by Platonic Search, no user data is used for training or fine-tuning, and every model file is verified against compiled-in SHA-256 pins before loading. |
| **Telemetry and logging** | Zero telemetry and zero crash reporting; ONNX Runtime's telemetry client is disabled at startup. Outside slim `plato.xpi`'s single disclosed first-start `899 MB` encoder download (eliminated by `plato-offline.xpi` or setting *Encoder download* to *Never*), every outbound network path in Platonic Search stays off unless you trigger it. Capability permission decisions and future governed mutations are recorded in a local tamper-evident audit log (`audit.jsonl`, verified offline via `platonic audit verify`); read-only local search and HTTP or offline read requests are not logged there. |
| **Encryption at rest** | AEGIS-256 authenticated encryption for `plato.db`, `feeds_index.db`, and `feeds_decisions.db`. Key material is stored in the operating system's credential store (Windows Credential Manager, macOS Keychain, or Linux Secret Service). |
| **Local loopback authentication** | Read-only HTTP routes on Zotero's loopback server (`127.0.0.1:23119/plato/api/v1/`) require a per-boot Bearer token (`<profile>/local_api.token`, mode `0600` on Unix and matching user ACL on Windows) by default, enforce strict loopback `Host` validation, emit zero CORS headers, enforce folder containment, and block secret files. An opt-in unauthenticated toggle (`extensions.plato.localApi.allowUnauthenticated`) is off by default; **Settings → Local read routes** disables all routes except `/plato/healthz`. |
| **Attachment confinement** | `plato-pdf-extract` extracts PDF, clean HTML, `.epub`, and six Microsoft Office formats (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) inside a confined helper with outbound network access blocked. Known OS boundaries: on Linux kernels without Landlock it skips native extraction and falls back to Zotero's cached text; on Linux kernels before 6.12 (Landlock ABI 6) it cannot block abstract UNIX sockets, on Linux kernels before 7.1 (Landlock ABI 9) it cannot block pathname (filesystem) UNIX sockets, and its process cap (`RLIMIT_NPROC`) is per-user rather than per-process-tree; on macOS, Seatbelt confinement pairs with `RLIMIT_CPU` and a `proc_pid_rusage` resident-memory (RSS) watchdog rather than a kernel process-tree cap. |
| **Supply chain and SBOM** | `plato.xpi` bundles zero third-party runtime JavaScript dependencies. Full bundled open-source, runtime, embedded-data, and model notices ship in `THIRD-PARTY-NOTICES.txt`. Each release ships a deterministic CycloneDX 1.6 JSON SBOM (`SBOM.cdx.json`) with SPDX or named license metadata covering all `855` third-party components (`841` external Rust crates across the whole workspace `Cargo.lock`, including build, development, `xtask`, and feature-gated `labs` crates, `0` runtime JavaScript dependencies, `11` native libraries, statically linked runtimes, embedded SIL OFL-1.1 font families, and embedded CSL data including the MinGW-w64 runtime, Rust standard library, Liberation Fonts, STIX Two Math, and the Citation Style Language styles and locales archive under CC BY-SA 3.0 via `hayagriva 0.10.1`, and `3` ML model components with pinned SHA-256 digests). By comparison, `THIRD-PARTY-NOTICES.txt` lists the `627` target-filtered normal Rust crates compiled into the three shipped binaries across all three release triples (accounting for the `214`-crate scope difference between the full-workspace SBOM and the shipped runtime notices after gating optional `labs` crates out of default release builds), alongside those `11` native libraries, runtimes, embedded font families, and embedded CSL data and `3` model components. Every release ships `SHA256SUMS`, `INNER-BINARIES.sha256`, and post-publication Sigstore in-toto Release attestations covering all nine release assets (including `plato-offline.xpi` and `SBOM.cdx.json`) verifiable per [VERIFY.md](VERIFY.md). |
| **Vulnerability disclosure** | Private vulnerability reporting through GitHub Security Advisories in `Platoverse/Platonic-Search`. Target response windows: acknowledgment within 3 business days, first assessment within 7 days, fix or mitigation within 90 days. See [SECURITY.md](SECURITY.md). |
| **Binary code signing status** | **Unsigned in `v0.0.1`.** Windows 11 Smart App Control blocks unsigned executables with no "Open Anyway" option (see [README.md](README.md#troubleshooting)), and Windows AppLocker or WDAC environments can build file-hash rules directly from the attested `INNER-BINARIES.sha256` manifest (flat SHA-256 and Windows Authenticode PE SHA-256; see Section 2). macOS Apple silicon binaries carry an ad-hoc signature requiring *System Settings → Privacy & Security → Open Anyway* on first launch; because ad-hoc signatures identify each build by its code hash rather than a persistent developer identity (Apple TN3127), upgrading to a newer release may prompt once for macOS Keychain permission so the updated `plato-sidecar` binary can read its existing encryption key, and packaged add-on testing on a real Mac is pending. Windows Authenticode signing and Apple Developer notarization are planned for a later release. |
| **Clean removal and decommissioning** | Default-on zero-residue removal when removing an enabled add-on via Zotero **Tools → Plugins** (or disabling and removing it within the same Zotero session) or running `uninstall.sh` / `uninstall.ps1` deletes local databases, warm caches, downloaded models (`899 MB–1.2 GB`), and OS credential-store keys while leaving Zotero libraries untouched. If Platonic Search is disabled, Zotero is restarted, and the add-on is then removed, Zotero does not invoke disabled add-on cleanup hooks; re-enable it first or run `uninstall.sh` / `uninstall.ps1` (or `platonic profiles prune`) to clear remaining local files and credentials. Manual cleanup locations are documented in [POLICIES.md](POLICIES.md#privacy). |
| **Licensing** | First-party software is proprietary ([LICENSE-FIRST-PARTY.txt](LICENSE-FIRST-PARTY.txt)); public documentation and release archive metadata are CC-BY-4.0 ([LICENSE-DOCS-CC-BY-4.0.txt](LICENSE-DOCS-CC-BY-4.0.txt)); third-party open-source components and models follow `THIRD-PARTY-NOTICES.txt`. |

---

## 7. Accessibility Conformance Summary (ITI VPAT 2.5Rev / WCAG 2.2 AA Baseline)

This is a preliminary self-assessment against the ITI VPAT 2.5Rev (WCAG 2.2 AA) baseline; Platonic Search `0.0.1` has not yet undergone a formal third-party accessibility audit. Scope is limited to Platonic Search's own UI surfaces inside Zotero (the search panel, New Papers view, and Settings pane); Zotero's host application chrome, PDF reader, and menus are governed by Zotero itself. The table below distinguishes capabilities verified in `v0.0.1` from areas not yet evaluated, without overstating conformance.

| Evaluation area | Status in `v0.0.1` | Evidence and scope notes |
| --- | --- | --- |
| **Keyboard navigation** | Verified in `v0.0.1` | Keyboard traversal across the search popover, result list, New Papers view, and Settings pane; Enter selects an item, Ctrl+Enter (Windows/Linux) or ⌘↵ (macOS) opens the matching attachment or annotation in Zotero, and Escape closes the popover. |
| **Semantic markup and ARIA state** | Verified in `v0.0.1` | Semantic XUL/HTML controls with localized labels and explicit ARIA selection state (such as `aria-selected` on active navigation tabs). |
| **OS High Contrast / Forced Colors** | Verified in `v0.0.1` | Custom accent styling is guarded with `@media (forced-colors: none)` so operating-system forced-colors palettes remain intact and readable. |
| **Native light and dark themes** | Verified in `v0.0.1` | Uses native Zotero and OS chrome variables across light and dark appearances. |
| **Localization and right-to-left (RTL) layout** | Verified in `v0.0.1` | 55 interface locales (Zotero 10's 48 built-in locales, Serbian Latin `sr-Latn-RS` added in Zotero 11, and 6 additional scholarly and regional translations), including 4 RTL layouts (`ar`, `fa`, `he-IL`, `ur`) built with logical CSS properties (zero physical left/right box properties), `:dir(rtl)` directional mirroring, and balanced Unicode BiDi isolates. |
| **Screen readers (NVDA, JAWS, VoiceOver, Orca)** | Not Evaluated | End-to-end assistive-technology passes across NVDA, JAWS, VoiceOver, and Orca have not been conducted for `v0.0.1`. |
| **Full WCAG 2.2 AA criterion audit** | Not Evaluated | Complete criterion-by-criterion evaluation (including live-region verbosity during incremental indexing, focus restoration edge cases, and voice-control or switch-access operation) has not been performed for `v0.0.1`. |

Accessibility issues and institutional evaluation feedback can be filed in `Platoverse/Platonic-Search` Issues.

---

## 8. Readiness Sheet for IT, Security, and Procurement

One page of answers to the questions a software review asks first. Each row says where things stand in `0.0.1`, including what
is missing.

### Where each item stands

| Item | What it covers | Status in `0.0.1` |
| --- | --- | --- |
| **Privacy statement** | What is stored, where, and what leaves the computer ([POLICIES.md](POLICIES.md#privacy)) | Available |
| **Documented network egress** | Every host Platonic Search contacts by itself, when, and how to turn it off (below) | Available |
| **Managed settings** | `user.js` can fix model downloads (`extensions.plato.egress.encoderFetch`, Section 2) and the local read routes (`extensions.plato.httpApi.localReadRoutes`) for a fleet | Available |
| **Offline deployment** | Single-file add-on, offline bundle, or pre-staged files (Section 2) | Available |
| **Release verification** | `SHA256SUMS`, `INNER-BINARIES.sha256`, and signed attestations ([VERIFY.md](VERIFY.md)) | Available |
| **Software bill of materials** | CycloneDX 1.6, with every model file's SHA-256 digest (`SBOM.cdx.json`) | Available |
| **Vulnerability reporting** | Private reports and target response times ([SECURITY.md](SECURITY.md)) | Available |
| **Code signing** | Windows Authenticode and Apple notarization | Not in `0.0.1`; planned |
| **Independent security audit** | A review by an outside firm | None yet |
| **SOC 2 or ISO 27001** | Controls of a hosted service | None. Platoverse hosts no service and holds no customer data |

### Network allowlist

Platonic Search contacts one service by itself. Everything else in Section 3 is Zotero's own traffic or something a person
clicks.

| Host | What is requested | When | How to turn it off |
| --- | --- | --- | --- |
| `huggingface.co`, under `/Platoverse/` only, and the content-delivery host it redirects each file to (`us.aws.cdn.hf.co` when we checked on 12 December 2026) | Two encoder files (699 MB and 200 MB), and one reranker file (280 MB) | The encoder once, at the first start. The reranker only after someone turns it on | Set *Encoder download* to *Never*, or install `plato-offline.xpi` |

The request carries the file's path and Zotero's own `User-Agent`. It carries nothing from the library and no identifier. The
content-delivery host is Hugging Face's choice and can change, so an allowlist by host name should admit the hosts
`huggingface.co` redirects to, or the files should be staged as in Section 2.

### How a downloaded file is checked

1. The add-on writes the download to a temporary file, checks its size and its SHA-256 digest, and only then gives it its
   final name. A file that fails is removed.
2. The search engine checks the digest again, against the value compiled into it, before it loads the file.

Both checks use the digests in Section 2. A file replaced on the server, or changed on the way, is refused.

### Telemetry, transport, and storage

- **No telemetry and no crash reports.** There is no analytics code to switch off. The telemetry client inside ONNX Runtime is
  disabled at startup.
- **Loopback only.** The local read routes listen on `127.0.0.1` and on no other interface, and require a token that changes at
  every start.
- **Encrypted index.** The three local databases use AEGIS-256 with a 256-bit key kept in the operating system's credential
  store. On x86-64 processors with AES-NI, the AEGIS-256 implementation in the vendored database engine uses the
  processor's AES instructions, detected at run time, and falls back to software on other processors; the file format is
  the same either way ([BENCHMARKS.md](BENCHMARKS.md), Section 9B: `0.17 s` against `1.52 s` for `50,000` pages of
  4 KiB). Platonic Search claims no FIPS 140-3 validation.

### Post-quantum cryptography

Post-quantum questions concern key exchange and signatures. The table says which algorithm each part uses today.

| Part | Algorithm | Post-quantum today |
| --- | --- | --- |
| Model download, key exchange | TLS 1.3 with the hybrid X25519MLKEM768 exchange, where both ends offer it | Yes, in our check |
| Model download, server certificate | RSA | No |
| Integrity of model files | SHA-256 digests compiled into the search engine | Not affected: no signature or key exchange is involved |
| Local databases | AEGIS-256 with 256-bit keys | Not affected: symmetric encryption with 256-bit keys |
| Release attestations | Sigstore, ECDSA P-256 | No |
| Local read routes | HTTP on `127.0.0.1`, no TLS | Not applicable: the traffic stays on the computer |

- **Who makes the connection.** Zotero does, with its own network code, which is Firefox's. Zotero 10 is built on Firefox ESR
  140 and Zotero 11 on Firefox ESR 153, where the hybrid exchange is on by default. The search engine, the extractor, and the CLI are built without a TLS
  library and open no connection to the internet. ONNX Runtime's library carries one for its telemetry client, which is
  switched off.
- **What we checked.** On 12 December 2026, `huggingface.co` and its content-delivery host both accepted a connection that
  offered X25519MLKEM768 and nothing else. Both belong to Hugging Face, and this can change.
- **An inspecting proxy ends the connection.** Behind one, the key exchange to the outside is the proxy's, not Zotero's.
- **What a recorded download would reveal.** Which public model file was fetched. The library, the queries, and the index are
  never in that traffic, so there is nothing of theirs to decrypt later.
- **What is still classical.** The signatures: server certificates and release attestations. Both wait on their issuers, and we
  will say so here when they change.

---

## Related Public Documents

- [README.md](README.md) — product overview, installation, troubleshooting, and benchmarks summary
- [POLICIES.md](POLICIES.md) — privacy statement, supported platforms, stable surfaces, and licensing
- [SECURITY.md](SECURITY.md) — security model and private vulnerability reporting policy
- [VERIFY.md](VERIFY.md) — download verification with `SHA256SUMS` and Sigstore attestations
- [BENCHMARKS.md](BENCHMARKS.md) — December 2026 retrieval, latency, memory, and stability methodology
- [TESTING.md](TESTING.md) — automated test and release verification posture
