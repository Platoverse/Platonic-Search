# Verify a download

Each release carries nine files: `plato.xpi` (~115 MiB), the single-file air-gapped `plato-offline.xpi` (~965 MiB), the three standalone Platonic CLI archives, `INNER-BINARIES.sha256`, `THIRD-PARTY-NOTICES.txt`, `SBOM.cdx.json`, and `SHA256SUMS` (the sha256 of every other file of the release). When a release is published, this
repository's [attest workflow](.github/workflows/attest.yml) downloads the release's files, checks each one against
`SHA256SUMS`, and signs an attestation that names every file and its sha256 as a file of that release.

The one-command installers check `SHA256SUMS` automatically: they download `SHA256SUMS`, verify each downloaded file
against it, and stop if one does not match. Offline bundle auto-detection runs only when you invoke a local installer
file (`bash install.sh` or `powershell -ExecutionPolicy Bypass -File .\install.ps1`) sitting beside `SHA256SUMS` and
the local bundle; piped installers (`curl ... | bash` or `irm ... | iex`) never auto-detect files in your current
working directory. To install offline from a local bundle beside the script or in your current directory, pass
`--offline` on macOS and Linux (`bash install.sh --offline` or `curl -fsSL ... | bash -s -- --offline`), or pass
`--offline-dir <dir>` to use a bundle in another directory; on Windows download `install.ps1`
(`Invoke-WebRequest https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 -OutFile install.ps1`,
plus `Unblock-File .\install.ps1` under `RemoteSigned` Group Policy) and run
`powershell -ExecutionPolicy Bypass -File .\install.ps1 -Offline` (or `-OfflineDir <dir>` for another directory),
because `irm ... | iex` cannot accept script parameters. In offline mode, the installers prefer `plato-offline.xpi` when
it is present alongside `SHA256SUMS`, falling back to `plato.xpi`.

To pin an online installer run to a release tag instead of floating `main`, fetch the script from that tag and pass the
version explicitly:

- macOS and Linux: `curl -fsSL https://raw.githubusercontent.com/Platoverse/Platonic-Search/v0.0.1/install.sh | bash -s -- --version 0.0.1`
- Windows (PowerShell): `Invoke-WebRequest https://raw.githubusercontent.com/Platoverse/Platonic-Search/v0.0.1/install.ps1 -OutFile install.ps1` followed by `powershell -ExecutionPolicy Bypass -File .\install.ps1 -Version 0.0.1` (run `Unblock-File .\install.ps1` first under `RemoteSigned` Group Policy)

You can check a download yourself in two ways. The first also tells you who attested it.

## With the GitHub CLI

You need the [GitHub CLI](https://cli.github.com) and a GitHub account (`gh auth login`). In the folder you downloaded
`plato.xpi` to:

```sh
gh attestation verify plato.xpi --repo Platoverse/Platonic-Search --signer-workflow Platoverse/Platonic-Search/.github/workflows/attest.yml --predicate-type https://in-toto.io/attestation/release/v0.1
```

It prints a verification-succeeded line when this repository's attest workflow attested the file. The same command, with
another file's name (for example `plato-offline.xpi`, `INNER-BINARIES.sha256`, `SBOM.cdx.json`, `THIRD-PARTY-NOTICES.txt`,
`platonic-cli-v<version>-x86_64-pc-windows-msvc.zip`,
`platonic-cli-v<version>-x86_64-unknown-linux-gnu.tar.gz`, or `platonic-cli-v<version>-aarch64-apple-darwin.tar.gz`), checks
any other file of a release. With `--format json` it also shows the release the
attestation names, as `pkg:github/platoverse/platonic-search@<tag>`.

Keep `--predicate-type`. Without it the command looks for SLSA build provenance, which these releases do not have (see
below), and fails.

### Repository identity

GitHub gives every repository and every organization a number that does not change when it is renamed. These are ours:

| What | Name today | Number |
| --- | --- | --- |
| Repository | `Platoverse/Platonic-Search` | `1438677361` |
| Organization | `Platoverse` | `344275705` |

The certificate behind each attestation carries both numbers. To print them, add this to the command above:

```sh
--format json --jq '.[].verificationResult.signature.certificate | {sourceRepositoryIdentifier, sourceRepositoryOwnerIdentifier}'
```

If the repository is ever renamed, the names on this page change and the numbers stay. A file whose attestation carries
other numbers does not come from this repository, whatever its name. `https://api.github.com/repositories/1438677361`
answers with the name the repository has now.

## With SHA256SUMS

Download `SHA256SUMS` from the same release, into the same folder. Keeping `SHA256SUMS` and `plato.xpi` in your
downloads folder does not trigger offline mode for piped installers (see above).

- Windows, in PowerShell: `Get-FileHash plato.xpi -Algorithm SHA256`, or in Command Prompt:
  `certutil -hashfile plato.xpi SHA256`. Compare the hash it prints with the line for `plato.xpi` in `SHA256SUMS`. The
  case of the letters does not matter.
- macOS: `shasum -a 256 -c SHA256SUMS --ignore-missing`. A `shasum` older than 6.01 (December 2017; `shasum --version`
  prints its version) does not know `--ignore-missing`. Check the one file with
  `grep -E '[ *]plato\.xpi$' SHA256SUMS | shasum -a 256 -c`, which needs no option beyond `-c`.
- Linux: `sha256sum -c SHA256SUMS --ignore-missing`

For `plato-offline.xpi`, `INNER-BINARIES.sha256`, or a CLI archive, substitute its file name in place of `plato.xpi`.

With `--ignore-missing`, each file you downloaded is listed with `OK`, and the files you did not download are skipped.
The `grep` form checks `plato.xpi` alone. A line that ends in `FAILED` means the file is not the one the release lists.

## Inner binary hashes (`INNER-BINARIES.sha256`)

Each release publishes `INNER-BINARIES.sha256` (`# INNER-BINARIES.sha256 v1`), itself covered by `SHA256SUMS` and by
the Sigstore release attestation above. It lists the lowercase flat SHA-256 digest of every bundled executable and
shared library inside `plato.xpi`, `plato-offline.xpi`, and all three standalone CLI archives:

```text
<flat_sha256>  <archive>:<inner_path>  [authenticode-sha256=<pe_sha256>]
```

Windows `.exe` and `.dll` entries also carry `authenticode-sha256=<pe_sha256>` (the Microsoft PE/COFF Authenticode image
hash) so institutional administrators can build Windows AppLocker and Windows Defender Application Control (WDAC)
file-hash rules directly from the attested manifest.

## Pinned model weights

`plato-sidecar` checks downloaded or pre-staged model files against compiled-in SHA-256 digests before loading them.
Auditors and air-gapped staging scripts can verify files under `<zotero-data-dir>/plato/encoders/<sha256>/` against the
pinned immutable revisions below:

- **Semantic encoder** (`Platoverse/pplx-embed-v2-context-0.6b-onnx-int8`, our conversion of
  `perplexity-ai/pplx-embed-v2-context-0.6b`, MIT; bundled inside `plato-offline.xpi` and downloaded once on first start
  by `plato.xpi`). Its weights are two files:
  - File: `text_backbone.onnx_data` (`698,957,824` bytes), for text
    - SHA-256: `8af83fc048ae8c31bd2eb93ecc74d2eeb4f19208c185279be7d48589fced8a8e`
    - URL: `https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/text_backbone.onnx_data`
  - File: `vision_tower.onnx_data` (`200,258,560` bytes), for page images
    - SHA-256: `3df1d5248abd29d8e28c56e0ebb4f0dd17b9441d958730832a8082f52b46c614`
    - URL: `https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/vision_tower.onnx_data`
- **Optional reranker** (`Platoverse/granite-embedding-reranker-english-r2-onnx-fp16`, our conversion of
  `ibm-granite/granite-embedding-reranker-english-r2`, Apache-2.0; off by default):
  - File: `model.onnx_data` (`280,347,648` bytes)
    - SHA-256: `ef606b281cf51d91dfbde8ea6fb98c29bb3ec40c919113c3c6d4a0075a125100`
    - URL: `https://huggingface.co/Platoverse/granite-embedding-reranker-english-r2-onnx-fp16/resolve/fd6f57f6236f48581bc9a6b17180d5b3716bac02/model.onnx_data`

The models' graphs, tokenizers, and configuration files are small and ship inside every `plato.xpi` and
`plato-offline.xpi`.

## What a check shows

- The GitHub CLI check shows that the file's sha256 is a subject of an attestation signed with a certificate that names
  this repository's attest workflow, and that the signature is in Sigstore's public transparency log.
  It does not show that the workflow checked anything. The workflow's text, in this repository, says that it signs the
  files only after it has downloaded them from the release and checked each one against that release's `SHA256SUMS`.
- The `SHA256SUMS` check shows that the file is the one the release lists. `SHA256SUMS` comes from the same release
  page as the file, so this check finds a damaged or incomplete download, not a file replaced on the page together with
  its line. The GitHub CLI check covers `SHA256SUMS` too: run it with `SHA256SUMS` in place of `plato.xpi`.

## What it does not show

- How the file was built. Platonic Search is built in a private repository, by its release workflow, and the files are published
  here afterwards. The attestation is made after publication, by this repository's workflow, so it covers the
  published file, not the build. It is not build provenance and claims no SLSA build level.
- That the file is safe to run. GitHub says so of every attestation: "artifact attestations are not a guarantee that an
  artifact is secure".
- Anything about a file added to a release, or replaced, after the release was attested. Such a file has no
  attestation, and the GitHub CLI check fails for it.
- Anything about the install and uninstall scripts (`install.sh`, `uninstall.sh`, `install.ps1`, `uninstall.ps1`). They
  are read from this repository's `main` branch, not from a release, and are not attested.

`gh release verify` and `gh release verify-asset` check a different attestation, the one GitHub makes for an immutable
release. These releases are not immutable, so use `gh attestation verify`.
