# Policies

## What stays stable

These surfaces are public. A release that changes one in a breaking way says so first in its notes, with what to do:

- the Platonic CLI (`platonic`), including its JSON output
- the HTTP API under `/plato/api/v1/` on Zotero's local server
- the Platonic MCP tool names (`platonic_*`) and resource URIs (`platonic://`)
- the layout of the local index, and of each item's history once it ships
- the address of the update manifest

## Versions

Platonic Search uses Semantic Versioning. The wire protocol between the plugin and the search engine carries its own integer schema version, separate from the product's version.

## What each release carries

Releases are published in the public repository `Platoverse/Platonic-Search`. Each release carries:

- the slim Zotero add-on (`plato.xpi`, ~115 MiB)
- the single-file air-gapped Zotero add-on (`plato-offline.xpi`, ~965 MiB, bundling the pinned 899 MB semantic encoder weights)
- the standalone Platonic CLI archives (`platonic-cli-v<version>-x86_64-pc-windows-msvc.zip`, `platonic-cli-v<version>-x86_64-unknown-linux-gnu.tar.gz`, `platonic-cli-v<version>-aarch64-apple-darwin.tar.gz`)
- the inner binary hash manifest (`INNER-BINARIES.sha256`, covering every bundled executable and shared library plus Windows Authenticode PE SHA-256 hashes)
- the third-party notices of every bundled component (`THIRD-PARTY-NOTICES.txt`)
- a deterministic CycloneDX 1.6 software bill of materials (`SBOM.cdx.json`)
- a `SHA256SUMS` file listing the release's other eight files, which `sha256sum -c` reads

The update manifests (`update.json`, and `update-beta.json` for a pre-release) are not part of a release. They are assets of one rolling prerelease named `release`, which each release updates, and slim `plato.xpi`'s update address names it (`plato-offline.xpi` declares `https://offline.invalid/plato/update.json`, in the reserved RFC 6761 `.invalid` domain, so Zotero's update check for it reaches no server).

## Platforms

| Tier | Platform | What it means |
| --- | --- | --- |
| 1 | Windows x64 | The search engine for Windows x64 is built by the release workflow (`dist`), its Rust tests run on a Windows runner (`rust-windows-gnullvm`, `test-windows`), and the whole add-on has been run in Zotero on Windows. |
| 2 | Linux x64 | The search engine for Linux x64 is built by the release workflow (`dist-linux-x64`, max `GLIBC_2.28`), its Rust tests run on a Linux runner (`rust`), and the Linux-only slim add-on (`37.25 MiB`, opt-in reranker, zero orphan processes on exit) has been live-verified on Linux x64 in Zotero; the published 3-OS universal `plato.xpi` is ~115 MiB. |
| 3 | macOS on Apple silicon | The search engine for macOS on Apple silicon is built by the release workflow, its Rust tests run on a macOS runner, and no one has yet run the whole add-on on a real Mac. |

Tier 1 has been built, tested, and run as a whole; tier 2 the same, on fewer machines; tier 3 has been built and tested, but not yet run as a whole. On Linux arm64 and on Intel Macs the add-on installs and reports that search is not available on that computer yet.

## Zotero

Platonic Search 0.0.1 supports Zotero 10.0 and 11.0 (`10.0` to `11.0.*`) and has been live-verified on Zotero 10.0.10 and Zotero 11.0 GA (`BuildID=20261221185920`, following earlier 11.0 beta verification).

## Privacy

- Platonic Search sends no telemetry and no crash reports; the telemetry client inside ONNX Runtime is switched off.
- Zotero's own add-on update check runs as it does for every add-on; that request is Zotero's. For `plato-offline.xpi`, the update address is `https://offline.invalid/plato/update.json` (RFC 6761), so Zotero's update check for it reaches no server.
- At the first start, when *Encoder download* is *Allowed*, Platonic Search downloads its 899 MB semantic encoder weights once, as two files, from a pinned revision of `Platoverse/pplx-embed-v2-context-0.6b-onnx-int8` on Hugging Face (following its file-storage CDN redirects) and checks the fingerprint of each. They are Platonic Search's conversion of Perplexity's `perplexity-ai/pplx-embed-v2-context-0.6b`. The optional 280 MB reranker weights, from a pinned revision of `Platoverse/granite-embedding-reranker-english-r2-onnx-fp16` (Platonic Search's conversion of IBM's `ibm-granite/granite-embedding-reranker-english-r2`; 1.2 GB combined if both are downloaded), are downloaded only if you opt in at the one-time first-install card (defaulting to *Not now*) or later in **Settings → Platonic Search → Reranker**. Setting *Encoder download* to *Never* blocks both downloads and suppresses the optional reranker card automatically, and turning the reranker off preserves any already-cached 280 MB file in `<dataDir>/plato/encoders/<sha256>` so re-enabling it later requires no network request. For air-gapped environments, each release also publishes `plato-offline.xpi` (~965 MiB), which bundles the 899 MB semantic encoder weights inside the archive, suppresses the optional reranker card automatically, and makes no outbound model download.
- By design, every other outbound connection stays off until you allow it.
- Some requests happen because you ask: **Save** in New Papers asks Zotero's web translator to load the article page (**Save listing only** fetches nothing), **Report issue** sends the previewed text you approve to `github.com` only when you choose **Open GitHub**, and an AI assistant you connect through Platonic MCP receives the passages it asks for under that assistant's provider terms.
- Your search index (`plato.db`), local New Papers feed index (`<profile>/feeds_index.db`), and durable New Papers decision ledger (`<profile>/feeds_decisions.db`) stay encrypted on your machine and are never transmitted or synced.
- Uninstalling an enabled Platonic Search add-on through Zotero **Tools → Plugins** (or disabling and removing it within the same Zotero session), or running `uninstall.ps1` / `uninstall.sh`, removes Platonic Search's local data (`plato.db`, `feeds_index.db`, `feeds_decisions.db`, warm cache), downloaded models (`899 MB–1.2 GB`), and OS credential-store encryption key (`Plato` / `plato-db-install-secret/<profile-hash>`) by default; your Zotero library is never touched. If you disable Platonic Search, restart Zotero, and then remove it, Zotero does not invoke disabled add-on cleanup hooks; re-enable it first or run `uninstall.ps1` / `uninstall.sh` (or `platonic profiles prune`) to clear remaining local files and credentials. To keep your local index and downloaded models across a reinstall, uncheck **Remove Platonic Search data, models, and encryption key on uninstall** in **Settings → Platonic Search** before removing the add-on, or pass `-KeepData` (`uninstall.ps1`) / `--keep-data` (`uninstall.sh`). For manual removal, delete your per-profile folder (`%APPDATA%\Plato\config\<profile-hash>` on Windows, `$XDG_CONFIG_HOME/plato/<profile-hash>` or `~/.config/plato/<profile-hash>` on Linux, `~/Library/Application Support/Plato/<profile-hash>` on macOS), `<zotero-data-dir>/plato/`, and the credential-store entry.
- The attachment extractor (`plato-pdf-extract`) runs confined with outbound network access blocked; on Linux kernels without Landlock it skips native extraction and falls back to Zotero's cached text, on Linux kernels before 6.12 (Landlock ABI 6) it cannot block abstract UNIX sockets, on Linux kernels before 7.1 (Landlock ABI 9) it cannot block pathname (filesystem) UNIX sockets, its Linux process cap (`RLIMIT_NPROC`) is per-user rather than per-process-tree, and on macOS, Seatbelt confinement pairs with `RLIMIT_CPU` and a `proc_pid_rusage` resident-memory (RSS) watchdog rather than a kernel process-tree cap.
- Platonic Search registers read-only HTTP routes under `/plato/api/v1/` on Zotero's local server (`127.0.0.1:23119`). They are loopback-only and on by default, requiring a Bearer token made anew at each start and readable only by your user account (`<profile>/local_api.token`, mode `0600` on Unix and a matching user ACL on Windows), with strict loopback `Host` checks, zero CORS headers, folder containment, and a secret-file denylist. An opt-in toggle in Settings (**Allow unauthenticated local HTTP access on 127.0.0.1:23119**, `extensions.plato.localApi.allowUnauthenticated`, off by default) allows loopback callers without a token header while keeping those guards active. Turn every route except `/plato/healthz` off in **Settings → Local read routes** (`extensions.plato.httpApi.localReadRoutes`).

## Licensing

Platonic Search (the Zotero plugin, the search engine, the Platonic CLI, and the Platonic MCP server) is proprietary software ([LICENSE-FIRST-PARTY.txt](LICENSE-FIRST-PARTY.txt)). Third-party license notices for bundled components ship in `THIRD-PARTY-NOTICES.txt`, and public documentation in the release archive is licensed under CC-BY-4.0 ([LICENSE-DOCS-CC-BY-4.0.txt](LICENSE-DOCS-CC-BY-4.0.txt)).

## Security

Follow [SECURITY.md](SECURITY.md).
