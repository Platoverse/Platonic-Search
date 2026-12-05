# Policies

## What stays stable

These surfaces are public. A release that changes one in a breaking way says so first in its notes, with what to do:

- the Platonic CLI (`platonic`), including its JSON output
- the HTTP API under `/plato/api/v1/` on Zotero's local server
- the Platonic MCP tool names (`platonic_*`) and resource URIs (`platonic://`)
- the layout of each item's history and of the local index
- the address of the update manifest

## Versions

Plato uses Semantic Versioning. The wire protocol between the plugin and the sidecar carries its own integer schema version,
separate from the product's version.

## What each release carries

Releases are published in the public repository `Platoverse/Platonic-Search`. Each release carries:

- the XPI
- the standalone Platonic CLI archives (`platonic-cli-v<version>-x86_64-pc-windows-msvc.zip`, `platonic-cli-v<version>-x86_64-unknown-linux-gnu.tar.gz`, `platonic-cli-v<version>-aarch64-apple-darwin.tar.gz`)
- the third-party notices of every bundled component (`THIRD-PARTY-NOTICES.txt`)
- a SHA256SUMS of the release's other files, which `sha256sum -c` reads

The update manifests (`update.json`, and `update-beta.json` for a pre-release) are not part of a release. They are assets of one
rolling prerelease named `release`, which each release updates, and the XPI's update address names it.

## Platforms

| Tier | Platform | What it means |
| --- | --- | --- |
| 1 | Windows x64 | The search engine for Windows x64 is built by the release workflow (`dist`), its Rust tests run on a Windows runner (`rust-windows-gnullvm`, `test-windows`), and the whole add-on has been run in Zotero on Windows. |
| 2 | Linux x64 | The search engine for Linux x64 is built by the release workflow (`dist-linux-x64`, max `GLIBC_2.28`), its Rust tests run on a Linux runner (`rust`), and the slim add-on (`37.25 MiB`, opt-in reranker, zero orphan processes on exit) has been live-verified on Linux x64 in Zotero. |
| 3 | macOS on Apple silicon | The search engine for macOS on Apple silicon is built by the release workflow, its Rust tests run on a macOS runner, and no one has yet run the whole add-on on a real Mac. |

## Zotero

Plato runs on Zotero 10.0 (`10.0` to `10.0.*`; live-verified on Zotero 10.0.8 and 11.0-beta.7; ready to advance to `11.0.*` when Zotero 11.0 GA ships).

## Privacy

- Plato sends no telemetry and no crash reports.
- At the first start, when *Encoder download* is *Allowed*, Plato downloads its 706 MB semantic encoder weights once from
  a pinned Hugging Face revision (`perplexity-ai`) and checks their fingerprint. The optional ~300 MB second-pass reranker
  graph (`TahaRauf`, ~1.0 GB combined if both are downloaded) is downloaded only if you opt in at the one-time
  first-install prompt (defaulting to *Skip for now (faster)*) or later in **Settings → Plato → Second-pass reranker**.
  Setting *Encoder download* to *Never* blocks both downloads, and turning the reranker off preserves any already-cached
  300 MB file in `<dataDir>/plato/encoders/<sha256>` so re-enabling it later requires no network request. A `full` build,
  which makes no download, is not published.
- By design, every other outbound connection stays off until you allow it.
- Your index stays on your machine. Each item's history travels only through Zotero's own file sync.
- Plato registers read-only HTTP routes under `/plato/api/v1/` on Zotero's local server (`127.0.0.1:23119`). They are
  loopback-only and on by default, with no token in 0.0.1, so any non-browser program on your computer can read your
  library through them (Zotero drops browser requests carrying a `Mozilla/*` `User-Agent` or an `Origin` header unless
  `Zotero-Allowed-Request` is also sent). Turn them off in Settings → Local read routes
  (`extensions.plato.httpApi.localReadRoutes`); `/plato/healthz` stays answered while they are off.

## Security

Follow [SECURITY.md](SECURITY.md).
