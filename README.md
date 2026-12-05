# Platonic Search

*Search your Zotero library by concepts, on your own computer — ranked #1 across 35 benchmark slices, answers in milliseconds, and keeps working when Zotero is closed.*

Platonic Search adds search to Zotero. A button beside the quick search opens a panel that finds your words, and passages by concept, in the metadata and full text of your library (My Library, and the group libraries you choose). Query in plain prose — test a hypothesis, trace a relationship between variables, or find the mechanism behind a claim — alongside exact, fielded, and citation queries. Everything runs locally: no uploads, no API keys, no per-seat inference cost. The **Platonic CLI (`platonic`)** and **Platonic MCP** server bring the same search to your terminal, your analysis scripts, and AI agents. Versioned workspaces for each item — tracking your manuscripts, drafts, data, and code with a commit for every run — are in development.

---

## Why Platonic Search

Reference-manager search matches literal substrings, so it misses a paper that expresses a concept, hypothesis, or mechanism in different words. Cloud AI tools upload unpublished manuscripts and confidential notes to someone else's servers. Community MCP bridges give up retrieval quality, crash safety, or offline access. Platonic Search is one native Rust engine that avoids all three:

- **Search by concept, ranked #1 overall.** Platonic Search finds the papers and PDF passages that address your concept, hypothesis, variable relationship, or mechanism even when they share none of your query terms. It combines contextual multi-window dense embeddings (local INT8), calibrated BM25 with convex hybrid fusion, proximity scoring, typo tolerance, and an optional local cross-encoder reranker. Across **35 scored benchmark slices** from 29 academic, scientific, long-context, multilingual, math, and code corpora, it has the highest mean `nDCG@10`: **`0.6632`** with the reranker and **`0.6499`** by default, both ahead of every FP32 GPU reference model tested (`pplx-embed-context-v2-0.6b`, `Qwen3-Embedding-0.6B`, `Reason-ModernColBERT`, `GTE-ModernColBERT`). On a 16,000-item scholarly Zotero library it scores **`0.6848`** (**`0.7261`** with the reranker), nearly double `zotero-mcp` (`0.3720`) and Zotero's quick search (`0.3646`).
- **Works when Zotero is closed.** While Zotero is open, the CLI and MCP server reach it over token-authenticated local HTTP (`1A`). When Zotero is closed, they switch automatically to a read-only offline one-shot engine (`2A`) over Platonic Search's own AEGIS-256-encrypted `plato.db` mirror, and release it as soon as they finish, so reopening Zotero never collides. Plugin-only MCP servers stop when Zotero closes, and scripts that read `zotero.sqlite` directly risk lock and WAL conflicts. Platonic Search **never opens `zotero.sqlite`**.
- **Fast on a laptop.** Median queries take `4.6 ms` (`p99 = 6.8 ms`) on a T4 GPU and `6.4 ms` (`p99 = 15.5 ms`) on a 6 GB laptop RTX 2060 while indexing runs alongside (`0` errors). A custom `bucket f960` memory scheduler holds GPU memory flat at `1.03–1.39 GiB` with `0` OOMs across 200,000+ documents, where naive schedulers exceed `3.7 GiB` and crash on 6 GB consumer GPUs. On 12,480-token papers, GPU indexing is `4.82×` faster with `18.1×` less memory (`1.03 GiB` vs `18.69 GiB`); CPU-only search uses a `142 MiB` working set (`20 KB/item`).
- **Locked down by default.** Live access goes through Zotero's official APIs; offline access reads the encrypted mirror, with its key held in the OS keystore. Local endpoints enforce strict loopback `Host` checks, zero CORS, a per-boot Bearer token (`0600` / Windows ACL), symlink and root containment, a secret-file denylist, and a tamper-evident audit chain (`platonic audit verify`).
- **Tested to hold up.** `12,000+` automated tests across Rust and TypeScript, cross-OS CI, `0 / 75` shutdown crashes on Windows and Linux, a `23.6 h` continuous soak (`25,470` RPCs, `0` errors, `0 KiB` high-water-mark memory growth, flat `2.85 ms` `p99`), and bit-identical rankings (`0.000000` spread) across independent GPU runs.

---

## In your research workflow

| Task | How Platonic Search helps |
|---|---|
| **Literature review** | Map a field with `platonic search` / `platonic deep-search` and collection, year, tag, and item-type filters, finding studies that support, qualify, or contradict a hypothesis whatever their terminology or language. Export evidence tables (`csv`, `csv-excel`, `tsv`, `jsonl`) or literature notes (`markdown-note`). |
| **Writing papers and reports** | Pull page-anchored passages into your editor or AI writing assistant through any of 21 MCP clients, without pasting whole PDFs into context. |
| **Quotes and citations** | Check a verbatim quote on its exact page (`zotero://open-pdf/...?page=N`) with `platonic passages`, then cite it with `platonic cite` in `bibtex`, `csl-json`, `hayagriva` (Typst), or `markdown`, or inline in `pandoc`, `latex`, or `typst` style. |
| **Source checks** | Audit a draft's claims against local full text, DOIs, citation keys, and Zotero metadata to catch misattributions and page-number slips, with no network calls and reproducible rankings (`0.000000` spread). |
| **Statistical analysis** | Pipe RFC 4180 `csv`, Excel-safe `csv-excel`, `tsv`, `json`, or `jsonl` into **R (`mcptools`), Python, Stata, MATLAB, Wolfram, SPSS, SAS, DuckDB, Polars, or Excel**, live or while Zotero is closed. |

---

## How it compares

| Capability | Zotero built-in search | Typical Python/Node Zotero MCPs | Plugin-only Zotero MCPs | **Platonic Search** |
|---|---|---|---|---|
| **16k Zotero library accuracy (`MIRA`, `nDCG@10`)** | `0.3646` (quick) / `0.3428` (all-fields) | `0.3720` (`zotero-mcp`) | Unbenchmarked / external model | **`0.6848` default · `0.7261` w/ reranker** |
| **Search by concept** | Substring / exact metadata only | Separate vector DB; often dumps full PDFs | Varies; often requires OpenAI/Ollama | **Contextual INT8 dense + BM25 + convex fusion + optional local reranker + `zotero://open-pdf/...?page=N`** |
| **`zotero.sqlite` safety** | Native | Frequently opens `zotero.sqlite` directly (WAL lag / lock risk) | Native | **Never opens `zotero.sqlite`** (official live API + AEGIS-256 encrypted `plato.db` mirror) |
| **Works when Zotero is closed** | No | Requires fragile direct DB / WAL snapshot | **No** (stops when Zotero closes) | **Yes** — automatic live (`1A`) ↔ read-only offline one-shot (`2A`) fallback |
| **Runtime & startup** | In-app only | 700 MB–2 GB Python/Node/ChromaDB stack | JS worker inside Zotero | **Single zero-dep native Rust `platonic` CLI (CI-gated `<= 3.5 MiB` Win / `<= 4.5 MiB` Unix, instant startup)** |
| **AI agent MCP footprint** | None | Often 30–40+ tools (~7,700+ schema tokens) | 3–32 tools; unauthenticated `:23119` | **10 read-only tools (`openWorldHint: false`), 9 `platonic://` resources, 4 prompts, `--skill` guide, 21-client installer** |
| **Local security & auditability** | Local app | Plaintext env keys / local files | Unauthenticated localhost HTTP | **AEGIS-256 encrypted DB, `0600` Bearer token, zero CORS, secret denylist, hash-chained `audit verify`** |
| **Scholarly & statistical export** | GUI export | JSON / basic BibTeX | Basic BibTeX / CSL | **10 lossless formats** (BibTeX, CSL-JSON, Typst Hayagriva, Markdown notes, RFC 4180 CSV, Excel-safe `csv-excel`, TSV, JSON/JSONL) |

---

## Who it's for

- **Universities, journals, and researchers.** Reproducible rankings across sessions, quotes checked on the exact PDF page, and references ready for LaTeX, Typst, Pandoc, and Quarto.
- **Enterprise, government, and privacy-first teams.** Platonic Search runs on-device or on-premises, and air-gapped once the pinned model is cached; setting *Encoder download* to *Never* stops all further downloads. Unpublished manuscripts, peer reviews, and clinical or proprietary data stay encrypted at rest with AEGIS-256, with zero cloud telemetry and no data ever sent to a cloud service.
- **Agent builders and developers.** A dual-era (`2026-07-28` + legacy) stdio MCP server under the `"Platonic"` key, a CLI with `--json` / `--jsonl` / `--fields` output, bounded passage windows that respect an agent's context budget, and one-command absolute-path setup for **21 AI and IDE clients**.

---

## Benchmarks

**Retrieval quality (`35` scored dataset slices across `29` academic, long-context, multilingual, math, and code corpora + external benchmarks, `nDCG@10`):**

| Rank | System | Mean `nDCG@10` | Paired comparison (Holm-adjusted) |
| --- | --- | ---: | --- |
| `#1` | **Platonic Search + optional local reranker (INT8)** | **`0.6632`** | Rank `#1` overall |
| `#2` | **Platonic Search default (INT8 hybrid, no reranker)** | **`0.6499`** | Rank `#2`, ahead of every FP32 GPU reference model on mean |
| `#3` | `pplx-embed-context-v2-0.6b` (FP32 GPU) | `0.6452` | Statistically tied with Platonic Search + reranker (`p = 0.67`) |
| `#4` | `Qwen3-Embedding-0.6B` (FP32 GPU) | `0.6249` | Statistically tied (`p = 0.67`) |
| `#5` | `Reason-ModernColBERT` (FP32 GPU) | `0.6017` | Platonic Search + reranker wins `+0.0615` (`24W/11L`, `p = 0.0084`) |
| `#6` | `GTE-ModernColBERT` (FP32 GPU) | `0.5920` | Platonic Search + reranker wins `+0.0712` (`26W/9L`, `p = 0.00089`) |
| `#7` | `pplx-embed-context-v1-0.6b` dense-only (FP32 GPU) | `0.5838` | Platonic Search + reranker wins `+0.0794` (`29W/6L`, `p = 2.1e-5`) |
| `#8` | Okapi BM25 | `0.5494` | Platonic Search default wins `+0.1005` (`29W/6L`, `p = 0.00015`) |

- **Zotero library comparison (16,000-item MIRA scholarly library, `nDCG@10`):** Platonic Search **`0.6848`** (**`0.7261`** with reranker) vs `zotero-mcp` (`0.3720`) and Zotero built-in quick/all-fields search (`0.3646` / `0.3428`).
- **Query latency (under concurrent indexing):** `p50 = 4.6 ms / p99 = 6.8 ms` (T4 GPU, `0` errors) · `p50 = 6.4 ms / p99 = 15.5 ms` (6 GB laptop RTX 2060, `N=3,340`, `0` errors).
- **Indexing & footprint:** `720–743 tok/s` at `1.03–1.12 GiB` flat VRAM (T4, `0` OOM across 200,000+ docs); `229–259 tok/s` at `1.39 GiB` VRAM (laptop RTX 2060); `129–256 tok/s` CPU (`142 MiB` working set, `20 KB/item`); `12,480`-token long paper `4.82×` faster and `18.1×` less memory on GPU (`29.3 s` / `1.03 GiB` vs `141.4 s` / `18.69 GiB`).
- **Soak, shutdown & reproducibility:** `0 / 75` shutdown crashes across Windows & Linux; `23.6 h` continuous soak (`25,470` RPCs, `0` errors, `0 KiB` HWM leak, `p99 = 2.85 ms` flat); bit-identical rankings (`0.000000` spread) across independent GPU runs and `0.0010` median CPU-vs-GPU parity.

---

## Install

Works with Zotero 10.0 (`10.0.*`; also tested on `11.0-beta.7`).

### Option 1 — One-Command CLI Install (Recommended)

Installs **both** the Platonic CLI (`platonic`) and the Platonic Search Zotero plugin in one command:

- **Windows x64 (PowerShell):**

  ```powershell
  irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 | iex
  ```

- **macOS (Apple silicon) and Linux x64:**

  ```sh
  curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.sh | bash
  ```

Close Zotero before running the one-command installer. On a fresh install, start Zotero, open Tools → Plugins, and click **Enable** on Platonic Search (or drag `plato.xpi` onto Tools → Plugins while Zotero is open for instant zero-restart activation). Upgrades of an already-enabled installation activate automatically on next start.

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

Dragging `plato.xpi` onto **Tools → Plugins** while Zotero is open activates immediately with zero restart, and installing `plato.xpi` also installs the Platonic CLI (`platonic`) automatically onto your user `PATH` (configurable in **Settings → Plato**).

- **Manual / CLI-only downloads:** Standalone compiled `platonic` binaries (`platonic-cli-v<version>-{x86_64-pc-windows-msvc.zip,x86_64-unknown-linux-gnu.tar.gz,aarch64-apple-darwin.tar.gz}`) also ship in each [release](../../releases/latest) alongside `SHA256SUMS` — unpack, run `platonic self install-path`, and optionally `platonic plugin install plato.xpi`.

At the first start, Platonic Search downloads its 706 MB semantic encoder once, from a pinned version, and checks its fingerprint.
An optional ~300 MB second-pass reranker is downloaded only if you opt in at the one-time first-install prompt
(defaulting to *Skip for now (faster)*) or later in **Settings → Plato → Second-pass reranker**; setting *Encoder
download* to *Never* blocks both downloads. A `full` build, which carries them and makes no download, is not published.

### Local access modes

Platonic Search exposes read-only local access to your encrypted `plato.db` index and mirrored Zotero metadata (never opening `zotero.sqlite`) in three modes:

| Mode | When active | Auth required | Host check, zero CORS, & secret-file denylist | Intended clients |
| --- | --- | --- | --- | --- |
| **Default local HTTP (`1A`, token)** | Zotero running (`localApi.allowUnauthenticated` = `false`, default) | `0600` per-boot Bearer token (`<profile>/local_api.token`) | Yes (strict loopback `Host`, zero CORS, root containment, secret/DB denylist) | Platonic CLI (`platonic`), Platonic MCP, and token-aware scripts |
| **Opt-in unauthenticated HTTP (`1A`, `:23119`)** | Zotero running (`localApi.allowUnauthenticated` = `true` in Settings → Plato) | None on `127.0.0.1:23119` | Yes (strict loopback `Host`, zero CORS, root containment, secret/DB denylist) | Direct `curl`, Stata, MATLAB, Wolfram, and Excel callers without a token header |
| **Offline one-shot (`2A`)** | Zotero closed (live-sidecar lock not held) | OS user profile & key custody (`plato-sidecar oneshot`, strictly read-only) | Yes (refuses with `SIDECAR_LIVE_USE_HTTP` when Zotero is live; same root containment & denylist) | Platonic CLI (`platonic`) and offline local scripts when Zotero is not running |

### Platonic CLI, Platonic MCP, agent skills, and export formats

- **Search, passages, and citations:** `platonic search`, `platonic deep-search`, `platonic items`, `platonic item`, `platonic passages`, `platonic collections`, `platonic files list|read`, `platonic cite`, `platonic open`, `platonic status`, `platonic doctor`, `platonic config`, `platonic profiles`, `platonic audit verify`, `platonic schema`, and `platonic completions` (`bash`, `zsh`, `fish`, `powershell`, `elvish`). All commands support machine-readable `--json`, `--jsonl`, `--output-format`, and `--fields`.
- **10 export formats (plus inline cite styles):** `bibtex` (raw UTF-8, LaTeX-escaped prose), `csl-json`, `hayagriva` (Typst YAML), `markdown`, `markdown-note` (vendor-neutral literature notes with YAML frontmatter and `zotero://` links), `csv` (RFC 4180, BOM-less UTF-8, LF), `csv-excel` (UTF-8 BOM + CRLF + formula-injection guard), `tsv`, `json`, and `jsonl`, plus inline `pandoc`, `latex`, and `typst` citation styles.
- **Platonic MCP server and 21-client installer:** `platonic mcp serve` runs a read-only stdio MCP server (dual-era `2026-07-28` + legacy: 10 `platonic_*` tools with `openWorldHint: false`, 9 `platonic://` resources/templates, and 4 prompts including `literature_note`). Generate or install absolute-path client configuration under the `"Platonic"` server key with `platonic mcp config <client|all> [--install]` across 21 supported MCP clients (including Claude Code, Claude Desktop, Codex, Cursor, Windsurf, Zed, VS Code, Gemini CLI, R `mcptools`, and 12 more — run `platonic mcp config --help` for the full list).
- **Agent skills:** `platonic --skill` prints the bundled agent skill guide; `platonic skill setup|status|remove|show [--agent agents|claude|hermes|antigravity|all]` manages skill installation cleanly.

## Platforms

| Platform | Status |
| --- | --- |
| Windows x64 | The search engine for Windows x64 is built by the release workflow (`dist`), its Rust tests run on a Windows runner (`rust-windows-gnullvm`, `test-windows`), and the whole add-on has been run in Zotero on Windows. |
| Linux x64 | The search engine for Linux x64 is built by the release workflow (`dist-linux-x64`, max `GLIBC_2.28`), its Rust tests run on a Linux runner (`rust`), and the slim add-on (`37.25 MiB`, opt-in reranker, zero orphan processes on exit) has been live-verified on Linux x64 in Zotero. |
| macOS on Apple silicon | The search engine for macOS on Apple silicon is built by the release workflow, its Rust tests run on a macOS runner, and no one has yet run the whole add-on on a real Mac. |

The first release's search engine runs on Windows x64, macOS 14 or later on Apple silicon, and Linux x64 on glibc 2.28 or later; on Linux arm64 and on Intel Macs the add-on installs and reports that search is not available on that computer yet.

## Troubleshooting

The search engine is not code-signed or notarized yet:

- **Windows 11:** Windows Smart App Control blocks unsigned apps with no "Open Anyway" button. Turn it off in *Windows Security → App & browser control → Smart App Control settings* before installing (on current Windows 11 you can switch it back on later without resetting, except in S mode or with optional diagnostics off).
- **macOS (Apple silicon):** the search engine carries an ad-hoc signature only. If Gatekeeper blocks it on first start, open *System Settings → Privacy & Security* and choose **Open Anyway**.

## Report a bug

Inside Zotero, use **Help → Report Plato Issue…** (or **Report issue** in Settings → Plugin behavior) to pre-fill the bug
form with your Platonic Search version, Zotero version, OS, and the latest debug lines; a preview dialog shows the exact text
before anything leaves your machine. Or open an issue directly with the bug form, which asks for the steps that show the
problem, Zotero's debug output and, if you can, the build facts that `plato-sidecar.exe build-facts` prints on Windows, or
`plato-sidecar build-facts` prints on macOS and Linux (the form says where that file is).

For a security problem, do not open an issue. Follow [SECURITY.md](SECURITY.md).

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

- [TESTING.md](TESTING.md): how Platonic Search is tested.
