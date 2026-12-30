# Platonic Search

*Search your Zotero library by concept, on your own computer, with Zotero open or closed.*

<p align="center"><img src="assets/platonic-search-social-cover.svg" alt="Platonic Search — Finds ideas, by passage, by page in your Zotero library, offline" width="100%"></p>

Platonic Search adds search to Zotero. A button beside Zotero's quick search opens a panel that finds your words, and passages by concept, in the metadata and full text of your library (My Library, and the group libraries you choose). Ask in plain prose, or use exact, fielded, and citation queries.

Everything runs on your computer. Your PDF, HTML, `.epub`, and six Microsoft Office formats (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) are read locally, nothing from your library is uploaded, and no API key is needed. **New Papers** ranks what arrives in the Zotero feeds you follow against what you already have. The **Platonic CLI (`platonic`)** and the **Platonic MCP** server bring the same search and feed ranking to your terminal, your analysis scripts, and AI assistants.

Versioned workspaces for each item are in development and are not part of this release.

## What it does

Zotero's own search matches the words you type in item fields, tags, notes, and indexed PDF text. It does not find a paper that makes the same point in different words. Platonic Search adds search by concept, and it does that work on your computer.

- **Finds ideas as well as words.** Each passage is embedded in its context and combined with keyword ranking (BM25), proximity scoring, typo tolerance, and non-Latin lexical folding (Arabic/Persian, Hebrew, Greek, and Cyrillic normalization alongside Latin diacritics). An optional cross-encoder **Reranker** is off by default. Results show the matching passage and open PDFs directly at the matching page (`?page=N`) in Zotero's reader (or open the matching attachment or annotation for other formats).
- **Reads attachments locally.** A confined Rust extractor (`plato-pdf-extract`, isolated from outbound network access) reads local PDF, clean HTML, `.epub`, and six Microsoft Office formats (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`, including presentation speaker notes), with per-page PDF recovery, `/PageLabels`, outlines, links, XMP metadata, running header and footer stripping, and table preservation, falling back to the text Zotero has cached when needed. Page labels and DOIs found in a PDF's XMP metadata and links are kept with the document and used in results, passages, item details, and DOI lookup.
- **Fits inside Zotero's reader and item pane.** A native **Similar & Cited By** section in Zotero's item pane lists related works and cited-by links with co-author bylines and right-to-left layout support, and selecting text inside Zotero's PDF reader offers an inline search action for that passage.
- **Works when Zotero is closed.** While Zotero is open, the Platonic CLI (`platonic`) and the Platonic MCP server reach it over local HTTP with a per-boot token. When Zotero is closed, they read Platonic Search's own AEGIS-256-encrypted index (`plato.db`) read-only and release it when they finish, so Zotero can open it again. Platonic Search never opens `zotero.sqlite`.
- **Ranks new papers locally.** Follow journals through Zotero's native feed reader and rank newly arrived entries against your library or active collection with zero outbound requests from Platonic Search, using a pure rebuildable AEGIS-256-encrypted cache (`feeds_index.db`) paired with a separate durable encrypted decisions database (`feeds_decisions.db`) so cache rebuilds never lose user decisions. Includes Smart Lenses (*All*, *Authors in your library*, *Methods*, *Last 7 days*, *Closest matches*), *Authors in your library* badges, **More like this / Less like this** relevance feedback with one-line **Undo**, local **Weekly digest** export (Markdown and CSV), and **Save**, zero-network **Save listing only**, and **Dismiss** with one-line **Undo**.
- **Locked down by default.** Local HTTP routes enforce strict loopback `Host` checks, zero CORS headers, a per-boot Bearer token (`0600` on Unix and a matching user ACL on Windows), folder containment, and a secret-file denylist. Encryption keys stay in your operating system's credential store; permission decisions and future workspace writes are recorded in a separate tamper-evident log (`platonic audit verify`), while local search and read requests are not logged there.
- **55 interface locales (including RTL).** The Zotero search panel, New Papers view, and Settings pane ship in 55 locales — covering Zotero 10's 48 built-in languages, Serbian Latin (`sr-Latn-RS`, added in Zotero 11), and 6 additional scholarly and regional translations (`bn`, `fil`, `hi-IN`, `ms`, `ur`, `yue`), including four right-to-left layouts (`ar`, `fa`, `he-IL`, `ur`).
- **Built for confidential workflows.** Once the pinned search model is cached, search needs no network, and setting *Encoder download* to *Never* stops further downloads. For research teams with IRB, clinical, or proprietary material, Platonic Search sends nothing from your library off your computer; passages you ask an AI assistant to read through Platonic MCP are handled under that assistant's provider terms. This is a first release and its programs are not code-signed yet; read [Known limits](#known-limits) before a managed rollout.

<p align="center"><img src="assets/platonic-search-pipeline.svg" alt="Platonic Search hybrid retrieval and passage pipeline" width="100%"></p>

## In your research workflow

| Task | How Platonic Search helps |
| --- | --- |
| **Literature review** | Map a field with `platonic search` or `platonic deep-search` (including `--tag`, collection, year, and item-type filters) to find studies that discuss a hypothesis in different terms, detect near-duplicate records with `platonic duplicates`, and inspect bounded excerpts with `platonic preview`. Export evidence tables (`csv`, `csv-excel`, `tsv`, `jsonl`) or literature notes (`markdown-note`). |
| **Writing papers and reports** | Pull bounded, source-anchored passages into your editor or AI assistant through any of 53 MCP clients, without pasting whole PDFs into context. |
| **Quotes and citations** | Inspect a matching passage and open its PDF directly at the matching page (`zotero://open-pdf/...?page=N`) with `platonic passages`, then render finished prose citations and formatted bibliographies offline with `platonic cite` (or `platonic_cite`) across 80 bundled CSL 1.0.2 styles (APA 7th, Chicago 18th, IEEE, Vancouver/NLM, MLA, Nature, AMA, ACS, Harvard, and more), 63 bundled CSL locales, and local `<Zotero dataDir>/styles/*.csl` styles — including plain text, sanitized HTML, or Markdown output, `platonic cite --missing` metadata completeness checks, and full `document` mode numbering, `ibid.`, shortened subsequent notes, sorting, and disambiguation — or export 11 structured formats (`bibtex`, `ris`, `csl-json`, `hayagriva`, `markdown`, `markdown-note`, `csv`, `csv-excel`, `tsv`, `json`, `jsonl`) and 3 inline styles (`pandoc`, `latex`, `typst`), with Zotero open or closed. |
| **Source checks** | Check a draft's claims against local full text, DOIs, citation keys, and Zotero metadata, with no network calls once the model is cached. |
| **Keeping up with journals** | Triage newly arrived articles from Zotero feeds you follow in **New Papers**, via `platonic feeds` (including `platonic feeds --digest`), or through `platonic_new_papers`, ranked locally against your library or active collection, with Smart Lenses, *Authors in your library* badges, **More like this / Less like this** feedback, local **Weekly digest** export (Markdown and CSV), and **Save**, zero-network **Save listing only**, and **Dismiss** with one-line **Undo**. |
| **Statistical analysis** | Pipe RFC 4180 `csv`, Excel-safe `csv-excel`, `tsv`, `json`, or `jsonl` into R (`mcptools`), Python, Stata, MATLAB, Wolfram, SPSS, SAS, DuckDB, Polars, Bloomberg (local Terminal workstations via Python `blpapi` and Excel `csv-excel`; cloud BQuant blocks localhost), or Excel, with Zotero open or closed. |

## Install

Works with Zotero 10.0 and 11.0 (`10.0` to `11.0.*`, verified on `10.0.11` and `11.0` GA).

Coming from EndNote, Mendeley, Paperpile, Citavi, BibDesk, or JabRef? Bring your references into Zotero with [Zotero's import guide](https://www.zotero.org/support/moving_to_zotero/). Platonic Search indexes them on your computer once they are there.

Before you install on Windows 11 or macOS, read [Troubleshooting](#troubleshooting): the search engine is not code-signed yet.

### Option 1: one command (recommended)

Installs **both** the Platonic CLI (`platonic`) and the Platonic Search Zotero plugin in one command. The installers check each download against the release's `SHA256SUMS` and stop if one does not match.

- **Windows x64 (PowerShell):**

  ```powershell
  irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 | iex
  ```

- **macOS (Apple silicon) and Linux x64:**

  ```sh
  curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.sh | bash
  ```

Close Zotero before running the one-command installer. On a fresh install, start Zotero, open **Tools → Plugins**, and click **Enable** on Platonic Search (or drag `plato.xpi` onto **Tools → Plugins** while Zotero is open so it starts at once, with no restart). Upgrades of an already-enabled installation activate automatically on next start.

If you prefer to inspect before running, pin to a specific release tag, or skip piped shell scripts, download `plato.xpi` (or single-file air-gapped `plato-offline.xpi`) and `SHA256SUMS` directly from the [latest release](../../releases/latest) and verify the checksum first — or run tag-pinned installer commands (see Option 2 and [VERIFY.md](VERIFY.md)).

To uninstall both later (removes Platonic Search's local data, downloaded models, and encryption key by default; your Zotero library is never touched):

- **Windows x64 (PowerShell):**

  ```powershell
  irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.ps1 | iex
  ```

- **macOS and Linux:**

  ```sh
  curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.sh | bash
  ```

**Local data on uninstall.** Uninstalling — either through Zotero **Tools → Plugins** or via `uninstall.ps1` / `uninstall.sh` — removes Platonic Search's local data (`plato.db`, `feeds_index.db`, `feeds_decisions.db`, warm cache), downloaded models (`899 MB–1.2 GB`), and encryption key by default; your Zotero library is never touched. Upgrades, downgrades, disabling the add-on, and closing Zotero leave all local data in place. Removing an enabled add-on (or disabling and removing it within the same Zotero session) runs this cleanup automatically; if you disable Platonic Search, restart Zotero, and then remove it, Zotero does not invoke disabled add-on cleanup hooks — re-enable Platonic Search before removing it, or run `uninstall.ps1` / `uninstall.sh` (or `platonic profiles prune`) to clear remaining local files and credentials. Removing the add-on inside Zotero clears only that Zotero profile's data and encryption key, whereas the machine-wide uninstaller removes all Platonic Search profiles unless you target a single profile on a multi-profile setup or pass `-KeepData` (`uninstall.ps1`) / `--keep-data` (`uninstall.sh`). To keep your local index and downloaded models across a reinstall, uncheck **Remove Platonic Search data, models, and encryption key on uninstall** in **Settings → Platonic Search** before removing the add-on, or pass `-KeepData` / `--keep-data`. If you ever need to clean up manually, delete three items: your per-profile folder (`%APPDATA%\Plato\config\<profile-hash>` on Windows, `$XDG_CONFIG_HOME/plato/<profile-hash>` or `~/.config/plato/<profile-hash>` on Linux, `~/Library/Application Support/Plato/<profile-hash>` on macOS), `<zotero-data-dir>/plato/`, and the OS credential-store entry (`Plato` / `plato-db-install-secret/<profile-hash>`). Your search index (`plato.db`) and feed cache (`feeds_index.db`) rebuild from Zotero if you reinstall, whereas removing the credential-store entry clears durable Save, Dismiss, and feedback history in `feeds_decisions.db`.

### Option 2: Zotero plugin (`plato.xpi` or `plato-offline.xpi`)

1. Download `plato.xpi` (`~115 MiB`, slim) — or single-file air-gapped `plato-offline.xpi` (`~965 MiB`, carrying the pinned 899 MB semantic encoder weights) — from the [latest release](../../releases/latest).
2. In Zotero, open **Tools → Plugins** and drag the file onto the Plugins window.

Dragging `plato.xpi` (or `plato-offline.xpi`) onto **Tools → Plugins** while Zotero is open starts it at once, with no restart, and installing `plato.xpi` also installs the Platonic CLI (`platonic`) automatically onto your user `PATH` (configurable in **Settings → Platonic Search**). `plato-offline.xpi` and setting **Settings → Platonic Search → Encoder download** to **Never** both suppress the optional reranker card automatically so Zotero never initiates an outbound model download.

- **Manual or CLI-only downloads:** Each [release](../../releases/latest) publishes nine files: `plato.xpi`, `plato-offline.xpi`, three standalone compiled `platonic` archives (`platonic-cli-v<version>-{x86_64-pc-windows-msvc.zip,x86_64-unknown-linux-gnu.tar.gz,aarch64-apple-darwin.tar.gz}`), `INNER-BINARIES.sha256` (flat SHA-256 and Windows Authenticode PE SHA-256 hashes for shipped executables and shared libraries), `THIRD-PARTY-NOTICES.txt`, `SBOM.cdx.json`, and `SHA256SUMS`. For a manual CLI setup, unpack the archive, run `platonic self install-path`, and optionally `platonic plugin install plato.xpi`.
- **Offline and air-gapped installs:** Install single-file **`plato-offline.xpi` (`~965 MiB`)** directly (which extracts its bundled 899 MB encoder weights once into `<zotero-data-dir>/plato/encoders/<sha256>/` so later slim `plato.xpi` updates reuse them without re-downloading, and suppresses the optional reranker card automatically), or assemble a verified offline folder with `bash install.sh --download-offline ./platonic-search-offline` or `powershell -ExecutionPolicy Bypass -File .\install.ps1 -DownloadOffline .\platonic-search-offline` (in `RemoteSigned` Group Policy environments, run `Unblock-File .\install.ps1` first), then run the local `bash install.sh` or `powershell -ExecutionPolicy Bypass -File .\install.ps1` inside that folder on air-gapped machines with zero network calls; details in [INSTITUTIONAL.md](INSTITUTIONAL.md). `plato-offline.xpi` names an update address in the reserved `.invalid` domain (`https://offline.invalid/plato/update.json`, RFC 6761), so Zotero's update check for it reaches no server; to move to a later release, install that release's `plato-offline.xpi`.

At the first start, slim `plato.xpi` (`~115 MiB`) downloads its 899 MB semantic encoder once, as two files from a pinned revision under `huggingface.co/Platoverse` (and its file-storage CDN redirects), and checks their fingerprints: `text_backbone.onnx_data` (`698,957,824` bytes, SHA-256 `8af83fc048ae8c31bd2eb93ecc74d2eeb4f19208c185279be7d48589fced8a8e`) and `vision_tower.onnx_data` (`200,258,560` bytes, SHA-256 `3df1d5248abd29d8e28c56e0ebb4f0dd17b9441d958730832a8082f52b46c614`). Single-file `plato-offline.xpi` (`~965 MiB`) carries those encoder weights inside the archive and makes no download. An optional 280 MB **Reranker** (`model.onnx_data`, `280,347,648` bytes, SHA-256 `ef606b281cf51d91dfbde8ea6fb98c29bb3ec40c919113c3c6d4a0075a125100`, pinned at `https://huggingface.co/Platoverse/granite-embedding-reranker-english-r2-onnx-fp16/resolve/fd6f57f6236f48581bc9a6b17180d5b3716bac02/model.onnx_data`) is downloaded only if you opt in at the one-time first-install card (defaulting to *Not now*) or later in **Settings → Platonic Search → Reranker**; setting *Encoder download* to *Never* blocks every one of these downloads. Both models are our own ONNX conversions, of Perplexity's `pplx-embed-v2-context-0.6b` (MIT) and IBM's `granite-embedding-reranker-english-r2` (Apache-2.0).

**First search.** Click the Platonic Search button beside Zotero's quick search (or run `platonic search "your question"` in a terminal) and ask in plain prose; press Enter to select an item, or Ctrl+Enter on Windows and Linux (⌘↵ on macOS) to open PDFs directly at the matching page (`?page=N`) in Zotero's reader (or open the matching attachment or annotation for other formats). Keyword search works right away while meaning indexing catches up in the background.

## What leaves your computer

Platonic Search sends no telemetry, and the telemetry client inside ONNX Runtime is switched off. Search, ranking, and PDF, HTML, `.epub`, and Microsoft Office (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) text extraction run on your computer.

<p align="center"><img src="assets/platonic-search-architecture.svg" alt="Platonic Search local-first architecture" width="100%"></p>

| Who acts | What goes out |
| --- | --- |
| Platonic Search, once (slim `plato.xpi` only) | Downloads the 899 MB search model from `huggingface.co/Platoverse` (and its file-storage CDN redirects), and the optional 280 MB reranker only if you opt in. Single-file `plato-offline.xpi` bundles the 899 MB search model with zero download; setting *Encoder download* to *Never* blocks both models. |
| Zotero | Its add-on update check (for `plato-offline.xpi`, the update address is in the reserved `.invalid` domain and reaches no server), its own sync if you use it, and fetching the RSS or Atom feeds you follow. |
| You, **Save** in New Papers | Zotero's web translator loads the article page. **Save listing only** fetches nothing. |
| You, **Report issue** | The previewed text you approve goes to `github.com` only when you choose **Open GitHub**. |
| You, connecting an AI assistant | The passages that assistant requests through Platonic MCP go to its provider under that provider's terms. |

## Known limits

In `v0.0.1`, local ingestion and ranking include confined native Rust PDF, clean HTML, `.epub`, and six-format Microsoft Office (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) extraction (`plato-pdf-extract`, alongside Zotero metadata, notes, and annotations, with exact `?page=N` PDF jumps) and local **New Papers** feed ranking over your Zotero feeds without making outbound network requests. Current limits:

- **Scanned PDFs (text OCR planned for `v0.0.2`):** scanned-image PDFs without a text layer are searched visually as page images in `v0.0.1`; offline text OCR (built-in CPU OCR plus optional specialist models) is planned for `v0.0.2`.
- **Encrypted or DRM-protected attachments:** PDF, clean HTML, `.epub`, and six Microsoft Office formats (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) are extracted natively on your computer; password-protected PDFs and DRM-protected EPUBs cannot be extracted until unlocked.
- **Languages:** the rule that blends keyword and meaning matches for prose queries was tuned on English academic text. Lexical indexing folds Arabic/Persian, Hebrew, Greek, Cyrillic, and Latin diacritics locally, while cross-lingual semantic queries can behave differently. On `mira-q2-all` (200 English topic descriptions over primarily German records), the earlier default with the earlier encoder scored `0.3358` nDCG@10 against `0.3619` for dense-only, and in a test-harness run with the shipped encoder the blend scored `0.3815` against `0.4120` for the encoder alone ([BENCHMARKS.md](BENCHMARKS.md)). Setting `prose_rule = "rank"` under `[search.rrf]` in your configuration file switches back to rank-based blending.
- **Platforms:** Linux arm64 and Intel Macs are not supported in `v0.0.1`; the macOS Apple silicon search engine is built by the release workflow and its Rust tests run on a macOS runner, while full packaged add-on testing on a real Mac awaits the final release pass.
- **Code signing:** binaries are not yet code-signed or notarized (see [Troubleshooting](#troubleshooting)); `INNER-BINARIES.sha256` publishes flat SHA-256 and Windows Authenticode PE SHA-256 hashes for managed AppLocker and WDAC allowlists.
- **Disk space and indexing on 8 GB laptops:** plan for 899 MB for the semantic encoder in the cache that later versions reuse, 280 MB more for the optional reranker if you turn it on, the rest of the engine payload, and the encrypted index, whose size grows with your library. The engine's own folder holds hard links to the cached model files (`fsutil.exe hardlink create` on Windows NTFS, `ln` on macOS and Linux), so the weights are stored once; where a hard link cannot be made, they are copied, and the encoder then takes 1.8 GB (the reranker 560 MB). On Windows NTFS the links saved 899.2 MB ([BENCHMARKS.md](BENCHMARKS.md), Section 9B). On 8 GB laptops, background embedding of large libraries can take hours; indexing also pauses when OS idle or AC-power signals are unavailable, until you click **Index my library now** in **Settings → Platonic Search**.
- **Offline and air-gapped installs:** install single-file `plato-offline.xpi` (`~965 MiB`) directly (both `plato-offline.xpi` and setting *Encoder download* to *Never* suppress the optional reranker card automatically), pre-stage the two verified encoder files at `<zotero-data-dir>/plato/encoders/<sha256>/`, each in the folder named by its own pinned SHA-256 digest, or set *Encoder download* to *Never* for keyword-only search.
- **Scope:** `v0.0.1` covers local search, local New Papers ranking, the Platonic CLI, the Platonic MCP server, and local read-only HTTP routes; versioned per-item workspaces remain in development.
- **Licensing:** Platonic Search is proprietary software ([LICENSE-FIRST-PARTY.txt](LICENSE-FIRST-PARTY.txt)); third-party notices ship in `THIRD-PARTY-NOTICES.txt`, and public documentation in this archive is licensed under CC-BY-4.0 ([LICENSE-DOCS-CC-BY-4.0.txt](LICENSE-DOCS-CC-BY-4.0.txt)).

## Platforms

| Platform | Readiness | Details |
| --- | --- | --- |
| Windows x64 | Supported | The search engine for Windows x64 is built by the release workflow (`dist`), its Rust tests run on a Windows runner (`rust-windows-gnullvm`, `test-windows`), and the whole add-on has been run in Zotero on Windows. Automatic GPU acceleration uses WebGPU `0.6.0` (Direct3D 12) after a one-time `adapter-check` probe. Six of six end-to-end runs of the packaged add-on and 19/19 lifecycle checks passed on both Zotero `10.0.11` and Zotero `11.0` GA ([BENCHMARKS.md](BENCHMARKS.md), Section 9B). |
| Linux x64 | Supported | The search engine for Linux x64 is built by the release workflow (`dist-linux-x64`, max `GLIBC_2.28`), its Rust tests run on a Linux runner (`rust`), and the Linux-only slim add-on (`37.25 MiB`, opt-in reranker, zero orphan processes on exit) has been live-verified on Linux x64 in Zotero; the published 3-OS universal `plato.xpi` is ~115 MiB. Automatic GPU acceleration uses WebGPU `0.6.0` (Vulkan) after a one-time `adapter-check` probe. |
| macOS on Apple silicon | Built; not yet run on a real Mac | The search engine for macOS on Apple silicon is built by the release workflow, its Rust tests run on a macOS runner, and no one has yet run the whole add-on on a real Mac. Ships ONNX Runtime `1.32.0` with the WebGPU `0.6.0` plugin (`libonnxruntime_providers_webgpu.dylib`, Metal on macOS 14+ Apple silicon after `adapter-check` gating). |

The first release's search engine runs on Windows x64, macOS 14 or later on Apple silicon, and Linux x64 on glibc 2.28 or later (with ONNX Runtime `1.32.0` and WebGPU `0.6.0` across all three operating systems); on Linux arm64 and on Intel Macs the add-on installs and reports that search is not available on that computer yet.

## Troubleshooting

The search engine is not code-signed or notarized yet:

- **Windows 11:** Windows Smart App Control blocks unsigned apps with no "Open Anyway" button. Turn it off in *Windows Security → App & browser control → Smart App Control settings* before installing. It protects the whole computer, so if you would rather leave it on, wait for a signed release. On current Windows 11 you can switch it back on later without resetting, except on some PCs (in S mode, or with optional diagnostic data turned off), where turning it back on takes a reset of Windows.
- **macOS (Apple silicon):** the search engine carries an ad-hoc signature only. If Gatekeeper blocks it on first start, open *System Settings → Privacy & Security* and choose **Open Anyway**. Because an ad-hoc signature binds macOS Keychain access to each build's code hash rather than a persistent developer identity (Apple TN3127), upgrading to a newer release may prompt once for Keychain permission so the updated search engine can read its existing encryption key (choose **Always Allow** for that build). Note that no one has yet run the whole add-on on a real Mac.

## Report a bug

Inside Zotero, use **Help → Report Platonic Search Issue…** (or **Report issue** in **Settings → Plugin behavior**) to pre-fill the bug form with your Platonic Search version, Zotero version, OS, and the latest debug lines; a preview dialog shows the exact text before anything leaves your computer. You can also open an issue directly with the bug form, which asks for steps to reproduce, Zotero's debug output, and the output of `platonic doctor` (or `plato-sidecar.exe build-facts` on Windows and `plato-sidecar build-facts` on macOS and Linux).

For a security problem, do not open a public issue. Follow [SECURITY.md](SECURITY.md).

## Benchmarks

These figures describe test collections, not your library. The measure is nDCG@10, where 1.0 is a perfect first page.

**Release `0.0.1`: the compiled search engine with the shipped encoder** (`pplx-embed-v2-context-0.6b`, `INT8`; [BENCHMARKS.md, Section 9](BENCHMARKS.md#9-final-release-001-compiled-engine-and-runtime-verification))

| Test sets | Queries | Default (no reranker) | With the optional reranker (`0.70` blend) | For comparison |
| --- | ---: | ---: | ---: | --- |
| All 35 scored sets | 18,102 | 0.6877 | 0.6918 | Earlier default with the earlier encoder: 0.6499 |
| 34 sets without DOI lookups (`pub-q2` left out) | 17,808 | 0.6788 | 0.6830 | `pplx-embed-v2-context-0.6b` alone at FP32: 0.6544 |
| 31 local sets without DOI lookups or external ConTEB/BRIGHT | 17,540 | 0.7220 | 0.7264 | `pplx-embed-v2-context-0.6b` alone at FP32: 0.6957 (all 31 `int8` = `f32`) |
| 32 clusters (the four MIRA sets counted as one) | 18,102 | 0.6912 | 0.6954 | Earlier default with the earlier encoder: 0.6549 |

The reranker is off by default; the fourth column applies only if you turn it on in **Settings → Platonic Search → Reranker**. Nineteen sets ran on a Tesla T4 GPU (WebGPU on Vulkan) and 16 on the processor; with default search, `int8` and `f32` vector caches gave identical scores on the 32 sets where both were run. Two sets (`pub-q1`, `pub-q2`) were built by this project, and the shipped blend is the one that scored above the other blends of the Section 8 test harness on these same sets, so these means are not from an untouched test. The confidence interval and significance test for the 32-cluster comparison are in Section 9A.

**Earlier comparison (early December 2026; earlier encoder `pplx-embed-context-v1-0.6b`, development build on ONNX Runtime 1.31.0 and Rust 1.99.1).** These figures predate the release engine's scores above and are kept because they compare the earlier default with reference models.

| System | Mean nDCG@10 |
| --- | ---: |
| Platonic Search, default (no reranker) | 0.6499 |
| `pplx-embed-v2-context-0.6b` (FP32 GPU) | 0.6452 |
| `Qwen3-Embedding-0.6B` (FP32 GPU) | 0.6249 |
| `Reason-ModernColBERT` (FP32 GPU) | 0.6017 |
| `GTE-ModernColBERT` (FP32 GPU) | 0.5920 |
| `pplx-embed-context-v1-0.6b`, dense only (FP32 GPU) | 0.5838 |
| Okapi BM25 | 0.5494 |

The reference models ran at full precision on a graphics processor; row 6 (0.5838) is the reference harness running the earlier encoder at FP32 without keyword fusion (Platonic Search's own dense lane scored 0.5954). The earlier default was ahead of BM25 and of its own encoder used alone (Holm-adjusted p < 0.001). Against `pplx-embed-v2-context-0.6b` and `Qwen3-Embedding-0.6B` it was not ahead: its mean was 0.005 higher than `pplx-embed-v2-context-0.6b` (0.6499 vs 0.6452), but it scored lower on 22 of the 35 sets (12 higher, 1 tied at 0.4980, 22 lower at four decimals; 17 higher / 18 lower against `Qwen3-Embedding-0.6B`), and the mean lead came from one citation-lookup set built by this project (`pub-q2`, 294 queries including 151 DOIs); without it the means are 0.6399 and 0.6544. No significance test of the default against these two models was run. One test set (`qasper`) is excluded because folding identically titled records distorts its score; two of the 35 sets are the project's own publication set on which the blending weights were chosen, and four share the same 200 MIRA topic IDs (`mira-q1-all`, `mira-q1-de`, `mira-q1-en`, and `mira-q2-all`).

With the optional reranker, choosing each test set's top-scoring setting after scoring gives a benchmark-only, post-hoc mean of 0.6632, with reranker scores on 23 of the 35 sets (the other 12 reuse the default score). That post-hoc figure flatters the reranker and is not a single setting shipped in the product. The default blend is 0.7 and can be changed via `search.rerank.alpha_percent` (0–100, where 100 uses reranker order alone).

**One Zotero library: MIRA** (16,000 scholarly records, 200 topics — 151 German, 49 English — December 2026, earlier encoder)

| System | nDCG@10 |
| --- | ---: |
| Okapi BM25 over titles and abstracts | 0.7725 |
| Platonic Search + reranker, reranker-only order (`search.rerank.alpha_percent = 100`) | 0.7261 |
| Platonic Search + reranker, shipped default 0.7 blend (`search.rerank.alpha_percent = 70`) | 0.6730 |
| Platonic Search, default (no reranker) | 0.6556 |

Plain keyword matching (BM25) scored above every Platonic Search setting on this library. Relevance labels were model-judged over publications clicked in a lexical search engine, and roughly 75% of topics are in German.

**Speed and resources, release `0.0.1`** ([BENCHMARKS.md](BENCHMARKS.md), Section 9B). On a laptop RTX 2060 (6 GiB) under Windows 11 with Zotero 10.0.10 and a small library (3,540 vectors), warm repeat hybrid queries took 47.4 ms at the median and 52.7 ms at the 95th percentile with the default 5-minute vector cache; with **Never on**, which keeps no vectors in memory, warm repeat queries took 79.3 ms and 98.2 ms. The optional reranker, at the shipped batch size of 4, took **488.6 ms** per page on the same GPU against 3,306 ms on the processor for a 120-token candidate pool, and **1,208 ms** against 12,879 ms for full 512-token pages. On a Core i7-9750H, AEGIS-256 page cryptography for 50,000 pages of 4 KiB took 0.17 s with the processor's AES instructions and 1.52 s with the software fallback. On Windows NTFS, hard-linking the encoder files into the engine's folder instead of copying them saved 899.2 MB of disk (1.95 GB down to 1.05 GB). At library scale (`168,000 × 1,024-d` native `int8` vectors in an encrypted `225.9 MiB` `plato.db` with the shipped `pplx-embed-v2-context-0.6b` encoder on the same RTX 2060 laptop), fresh prose hybrid queries took 47.0 ms at the median (18.1 ms for the `168k` `int8` dense sweep plus FTS5 fusion), background encrypted preload finished in 1.56 s, and the 5-minute idle park released the 182.8 MiB vector cache down to 0 MiB. For bounded memory on larger libraries, full-precision vector caching (`cache_f32`) turns off above 25,000 vector rows, and on GPU hosts the fallback CPU query session releases after 90 s idle once background indexing settles. Across 220 queries under the three vector-cache settings on Zotero 10.0.10, handle and thread counts ended where they started and the engine exited with code 0 in 0.88–1.12 s. In a Linux network namespace with only a loopback interface (`unshare -rn`), no outbound packets were recorded; six of six end-to-end runs of the packaged add-on (preflight, denied/granted consent, Reader-close, busy shutdown drain with `plato.db` unlock, and zero-residue uninstall) and 19/19 lifecycle checks passed on both Zotero `10.0.11` and Zotero `11.0` GA.

**Earlier measurements ([BENCHMARKS.md](BENCHMARKS.md), Sections 1–7, earlier encoder).** In full hybrid search on a 6 GB laptop RTX 2060 (304 papers, 62 prose queries), queries took 167–186 ms on GPU and 2.0 s on CPU. In keyword-only runs without the semantic encoder loaded (304 records under concurrent indexing), median query time was 4.6 ms on a T4 GPU host and 6.4 ms on the laptop RTX 2060. Reranker timings on server processors were a few seconds per page (2.2–3.1 s on 8–16 vCPU server hosts; an earlier non-shipped Windows Tesla T4 `onnxruntime-directml 1.24.4` reference measured 720 ms, and a standalone single-laptop Python CPU script took a median of 16 s). None of 75 shutdown trials on Windows and Linux ended abnormally, and a 23.6-hour continuous soak (200 records, keyword-only) served 25,470 requests (including echo, status, and health calls) with zero errors while resident memory rose by 23 MiB; both ran without the semantic encoder or WebGPU loaded. A separate active-WebGPU teardown soak on Windows 11 RTX 2060 with both models loaded exited cleanly 25 / 25 times (every exit code 0, median 7.93 s, double `search.reset` 3 / 3 on `webgpu`, and 0 non-loopback sidecar sockets; Linux Vulkan and macOS Metal active-WebGPU teardown soaks remain unmeasured). Repeated runs produced identical scores across 12 repeated T4 GPU legs (CPU vs GPU differed by up to 0.009).

Full per-slice scores across all 35 scored slices (32 scored slices from 29 local corpora plus 3 external slices), sensitivity checks, and hardware details: [BENCHMARKS.md](BENCHMARKS.md).

## Local access modes

Platonic Search provides read-only local access to your encrypted `plato.db` index and mirrored Zotero metadata in three modes:

| Mode | When active | Authentication and clients |
| --- | --- | --- |
| **Default local HTTP (Bearer token)** | Zotero running (`localApi.allowUnauthenticated` = `false`, default) | Per-boot `0600` Bearer token (`<profile>/local_api.token`). Used by Platonic CLI (`platonic`), Platonic MCP, and token-aware scripts. |
| **Opt-in unauthenticated HTTP (`:23119`)** | Zotero running (`localApi.allowUnauthenticated` = `true` in Settings → Platonic Search) | None on `127.0.0.1:23119`. Intended for direct `curl`, Stata, MATLAB, Wolfram, and Excel callers without a token header. |
| **Offline one-shot (Zotero closed)** | Zotero closed (live-sidecar lock not held; refuses with `SIDECAR_LIVE_USE_HTTP` while Zotero is live) | OS user profile and keystore custody (`plato-sidecar oneshot`, read-only except opt-in `platonic doctor --repair`, which repairs `plato.db` while Zotero is closed). Used by Platonic CLI (`platonic`) and offline scripts. |

All three modes enforce strict loopback `Host` checks (for HTTP), zero CORS headers, folder containment, and a secret-file denylist. Platonic Search never opens `zotero.sqlite`.

## Platonic CLI, Platonic MCP, agent skills, and export formats

- **Search, feeds, passages, provenance, and citations:** `platonic search` (with optional `--include-feeds`), `platonic deep-search` (1–25 sub-queries, including `--tag`), `platonic feeds` (alias `new-papers`, including `--digest`, mirrored at `GET /plato/api/v1/feeds`), `platonic items`, `platonic item` (carrying lossless `meta_json` Zotero metadata), `platonic preview`, `platonic passages`, `platonic similar` (alias `find-similar`), `platonic duplicates`, `platonic vectors` (inspecting 3-tier vector provenance and collection centroids), `platonic collections`, `platonic files list|read`, `platonic cite` (including offline CSL 1.0.2 prose formatting, `platonic cite styles`, `--missing`, and `--audit <file>`), `platonic open`, `platonic context` (read-only active Zotero selection and open reader PDF tab and page when Zotero is open; cleanly reports `available: false` when Zotero is closed), `platonic status`, `platonic doctor` (including `--repair`, `--fix`, `--port`, and `--watch`), `platonic config`, `platonic profiles`, `platonic capabilities export`, `platonic audit verify`, `platonic schema`, `platonic completions` (`bash`, `zsh`, `fish`, `powershell`, `elvish`), `platonic plugin`, `platonic self`, `platonic build-facts`, and `platonic version`. All commands support machine-readable `--json`, `--jsonl`, `--output-format`, and `--fields`.
- **11 structured export formats (plus 3 inline cite styles):** `bibtex` (raw UTF-8, LaTeX-escaped prose), `ris`, `csl-json`, `hayagriva` (Typst YAML), `markdown`, `markdown-note` (vendor-neutral literature notes with YAML frontmatter and `zotero://` links), `csv` (RFC 4180, BOM-less UTF-8, LF), `csv-excel` (UTF-8 BOM + CRLF + formula-injection guard), `tsv`, `json`, and `jsonl`, plus inline `pandoc`, `latex`, and `typst` citation styles.
- **Offline CSL 1.0.2 prose formatting:** `platonic cite` and the read-only MCP tool `platonic_cite` (`openWorldHint: false`) render finished in-text citations and formatted bibliographies (plain text, sanitized HTML, or Markdown) offline with Zotero open or closed, powered by Typst's pure-Rust CSL 1.0.2 processor (`hayagriva 0.10.1` and `citationberg 0.7.0`, compiled into `platonic` and excluded from `plato-sidecar`). Ships 80 bundled official CSL styles (93 aliases including APA 7th, Chicago 18th author-date and notes/bibliography, IEEE, Vancouver/NLM, MLA, Nature, AMA, ACS, and Harvard) and 63 bundled CSL locales, plus locally installed `<Zotero dataDir>/styles/*.csl` styles (including 1-hop offline dependent styles, with zero network egress). Document mode (`--clusters` / `clusters`) handles cross-document citation numbering (`[1]`, `[2]`, `[1, 2]`), `ibid.` / `ibid-with-locator`, shortened subsequent notes, sorting, and disambiguation.
- **Platonic MCP server and 53-client installer:** `platonic mcp serve` runs a read-only stdio MCP server (dual-era `2026-07-28` and legacy: 14 `platonic_*` tools including `platonic_audit_citations`, `platonic_find_similar`, `platonic_get_context` for active Zotero selection and open reader PDF tab and page while cleanly reporting `available: false` when Zotero is closed, and `platonic_new_papers`, all with `openWorldHint: false`; all 14 tools publish compact JSON Schema `outputSchema` and `structuredContent` gated to MCP `>= 2025-06-18`, with compact Markdown `content` fallback for older or content-first clients and clean `isError: true` error envelopes; plus 15 `platonic://` resources and templates — 7 static and 8 templates — and 4 prompts including `literature_note`). Generate, install, or remove absolute-path client configuration under the `"Platonic"` server key with `platonic mcp config <client|all> [--install]` and `platonic mcp config <client> --uninstall [--yes]` (comment-preserving removal across all 53 supported apps with `.bak` backup and ownership fingerprinting), or print pure portable JSON with zero Bearer tokens via `platonic mcp print-config [client]` (also available via the detected-app picker with 1-click **Add to app**, **Remove from app**, and **Copy MCP config** in **Settings → Platonic Search**) across 53 supported MCP clients (run `platonic mcp config --help` for every target key, or `platonic mcp config --detect` to list the apps found on this computer).
- **Agent skills:** `platonic --skill` prints the bundled agent skill guide; `platonic skill setup|status|remove|show [--agent agents|claude|hermes|antigravity|all]` installs, checks, or removes the bundled skill guide.

## Supported tools, clients, and standard-protocol compatibility

Every surface below connects to the same local backend, live over Zotero's loopback HTTP API (`127.0.0.1:23119/plato/api/v1/`, per-boot Bearer token by default) or offline via `plato-sidecar oneshot` when Zotero is closed. Rows below distinguish **built-in and tested surfaces** from **standard-protocol and format-compatible tools** that read Platonic Search's standard HTTP, CLI, MCP, or export formats without requiring a custom plugin:

| Category | Support level | Tools and targets (alphabetical) |
| --- | --- | --- |
| **Platonic MCP tools (14, read-only)** | Built-in and tested | `platonic_audit_citations`, `platonic_cite`, `platonic_deep_search`, `platonic_find_similar`, `platonic_get_context`, `platonic_get_item`, `platonic_get_passages`, `platonic_list_collections`, `platonic_list_files`, `platonic_list_items`, `platonic_new_papers`, `platonic_read_file`, `platonic_search`, `platonic_status` (`openWorldHint: false`; compact JSON Schema `outputSchema` and `structuredContent` for MCP `>= 2025-06-18`, Markdown `content` fallback, and `isError: true` error envelopes) |
| **Platonic MCP resources (15) and prompts (4)** | Built-in and tested | Static resources (7): `platonic://audit/summary`, `platonic://citations/missing`, `platonic://collections`, `platonic://config`, `platonic://duplicates`, `platonic://items/recent`, `platonic://status`. Templates (8): `platonic://citations/missing/{limit}`, `platonic://collection/{key}`, `platonic://collection/{key}/centroid`, `platonic://duplicates/{kind}`, `platonic://file/{key}`, `platonic://folder/{scope}`, `platonic://item/{key}`, `platonic://item/{key}/vectors`. Prompts (4): `find_supporting_citations`, `library_overview`, `literature_note`, `literature_review` |
| **MCP client config targets (53 via `platonic mcp config`)** | Built-in config emitter for 53 clients (client count, schemas, and JSON/TOML/YAML atomic installers tested end-to-end) | Amp, Antigravity (App/IDE and CLI; 2 targets), AnythingLLM, Auggie, Claude Code, Claude Desktop, Cline, Codex (CLI / IDE / ChatGPT Desktop), Continue, Copilot CLI, Crush, Cursor, DeepSeek Harness, Devin CLI, Dive, Droid, Feynman, ForgeCode, Gemini CLI, Goose, Grok Build (`grok-cli`), Hermes, Jan, JetBrains Air, Junie, Jupyter AI, Kilo Code, Kimi Code, Kiro, LibreChat, LM Studio, marimo, Mirror CLI, Mistral Vibe, Muse Code, Neovim (`mcphub`), OpenClaw, OpenCode, OpenHands, Pi, Pine, Positron, Qoder, Qwen Code, R (`mcptools`), Roo, TRAE, VS Code (`vscode`, `vscode-legacy`), Warp, Windsurf, Zed |
| **Shell completions (5)** | Built-in and tested | `bash`, `elvish`, `fish`, `powershell`, `zsh` |
| **Writing, citation, and note workflows** | Built-in offline CSL 1.0.2 prose formatting and standard-format compatible exports (11 `platonic cite` structured exports plus 3 inline styles) | Offline CSL 1.0.2 citations and bibliographies (80 bundled styles, 63 bundled CSL locales, plus local `<Zotero dataDir>/styles/*.csl`), BibTeX / `biblatex` / `biber`, RIS, CSL-JSON, Hayagriva, LaTeX / Overleaf, Markdown and `markdown-note` (YAML frontmatter and `zotero://` links), Pandoc, Quarto, Typst (`tinymist`) |
| **Data, statistical, and HTTP tools** | Standard-protocol compatible (local HTTP API / CLI / MCP / RFC 4180 CSV, TSV, JSON, JSONL) | Bloomberg (local Terminal workstations via Python `blpapi`, Excel `csv-excel`, and DuckDB workflows; cloud BQuant blocks localhost), `curl`, DuckDB, Excel (`csv-excel` with UTF-8 BOM, CRLF, and formula-injection guard), Julia, Lean 4 (formal verification and Mathlib literature and theorem lookup via CLI/MCP), MATLAB, OpenRefine, Polars, Python (`pandas`, `polars`, `requests`), QGIS, R (`ellmer`, `httr`, `mcptools`, `rbbt`, Positron, RStudio), SAS, SPSS, Stata, Wolfram / Mathematica |

**Google Workspace, NotebookLM, and arXiv:** `v0.0.1` does not include direct Google Workspace, NotebookLM, or arXiv API connectors. Instead, export verified passages, citations, or Markdown notes locally (`platonic cite`, `platonic passages`, or `platonic search --output-format`) to copy or upload into Google Docs, Google Sheets, or NotebookLM yourself, and save arXiv papers into Zotero (via Zotero Connector or Add Item by Identifier) for local indexing.

## Cite

If you use Platonic Search in your research, please cite:

> Rauf, Taha (2026). *Platonic Search*. https://github.com/Platoverse/Platonic-Search

```bibtex
@software{rauf2026plato,
  author = {Rauf, Taha},
  title  = {Platonic Search},
  year   = {2026},
  url    = {https://github.com/Platoverse/Platonic-Search}
}
```

## More

- [POLICIES.md](POLICIES.md): platform readiness, Zotero compatibility, privacy commitments, release files, and licensing.
- [VERIFY.md](VERIFY.md): how to verify downloads with `SHA256SUMS`, `INNER-BINARIES.sha256`, and Sigstore attestations.
- [INSTITUTIONAL.md](INSTITUTIONAL.md): air-gapped deployment, No-BAA/No-DPA statement, IRB/GDPR summaries, HECVAT 4 screening summary, VPAT 2.5Rev baseline, and CycloneDX 1.6 SBOM (`SBOM.cdx.json`).
- [BENCHMARKS.md](BENCHMARKS.md): full December 2026 benchmark results, caveats, and hardware details.
- [TESTING.md](TESTING.md): how Platonic Search is tested.
- Project site: [platoverse.github.io](https://platoverse.github.io) · Updates: [@Platoverses](https://x.com/Platoverses) · Model cards and weights: [Hugging Face collection](https://huggingface.co/collections/Platoverse/platonic-search-6b2dbbdb3319fd33e86e4599).
