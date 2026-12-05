# Verify a download

Each release carries `SHA256SUMS`, the sha256 of every other file of the release. When a release is published, this
repository's [attest workflow](.github/workflows/attest.yml) downloads the release's files, checks each one against
`SHA256SUMS`, and signs an attestation that names every file and its sha256 as a file of that release.

You can check a download in two ways. The first also tells you who attested it.

## With the GitHub CLI

You need the [GitHub CLI](https://cli.github.com) and a GitHub account (`gh auth login`). In the folder you downloaded
`plato.xpi` to:

```sh
gh attestation verify plato.xpi --repo Platoverse/Platonic-Search --signer-workflow Platoverse/Platonic-Search/.github/workflows/attest.yml --predicate-type https://in-toto.io/attestation/release/v0.1
```

It prints `✓ Verification succeeded!` when this repository's attest workflow attested the file. The same command, with
another file's name (for example `platonic-cli-v<version>-x86_64-pc-windows-msvc.zip`,
`platonic-cli-v<version>-x86_64-unknown-linux-gnu.tar.gz`, or `platonic-cli-v<version>-aarch64-apple-darwin.tar.gz`), checks
any other file of a release. With `--format json` it also shows the release the
attestation names, as `pkg:github/platoverse/platonic-search@<tag>`.

Keep `--predicate-type`. Without it the command looks for SLSA build provenance, which these releases do not have (see
below), and fails.

## With SHA256SUMS

Download `SHA256SUMS` from the same release, into the same folder.

- Windows, in PowerShell: `Get-FileHash plato.xpi -Algorithm SHA256`, or in Command Prompt:
  `certutil -hashfile plato.xpi SHA256`. Compare the hash it prints with the line for `plato.xpi` in `SHA256SUMS`. The
  case of the letters does not matter.
- macOS: `shasum -a 256 -c SHA256SUMS --ignore-missing`. A `shasum` older than 6.01 (December 2017; `shasum --version`
  prints its version) does not know `--ignore-missing`. Check the one file with
  `grep -E '[ *]plato\.xpi$' SHA256SUMS | shasum -a 256 -c`, which needs no option beyond `-c`.
- Linux: `sha256sum -c SHA256SUMS --ignore-missing`

With `--ignore-missing`, each file you downloaded is listed with `OK`, and the files you did not download are skipped.
The `grep` form checks `plato.xpi` alone. A line that ends in `FAILED` means the file is not the one the release lists.

## What a check shows

- The GitHub CLI check shows that the file's sha256 is a subject of an attestation signed with a certificate that names
  this repository's attest workflow, and that the signature is in Sigstore's public transparency log.
  It does not show that the workflow checked anything. The workflow's text, in this repository, says that it signs the
  files only after it has downloaded them from the release and checked each one against that release's `SHA256SUMS`.
- The `SHA256SUMS` check shows that the file is the one the release lists. `SHA256SUMS` comes from the same release
  page as the file, so this check finds a damaged or incomplete download, not a file replaced on the page together with
  its line. The GitHub CLI check covers `SHA256SUMS` too: run it with `SHA256SUMS` in place of `plato.xpi`.

## What it does not show

- How the file was built. Plato is built in a private repository, by its release workflow, and the files are published
  here afterwards. The attestation is made after publication, by this repository's workflow, so it covers the
  published file, not the build. It is not build provenance and claims no SLSA build level.
- That the file is safe to run. GitHub says so of every attestation: "artifact attestations are not a guarantee that an
  artifact is secure".
- Anything about a file added to a release, or replaced, after the release was attested. Such a file has no
  attestation, and the GitHub CLI check fails for it.

`gh release verify` and `gh release verify-asset` check a different attestation, the one GitHub makes for an immutable
release. These releases are not immutable, so use `gh attestation verify`.
