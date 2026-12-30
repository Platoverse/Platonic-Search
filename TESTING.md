# How Platonic Search is tested

Changes are checked by git hooks on the developer's machine and by CI on Linux, macOS, and Windows.

## What runs

- **The plugin (TypeScript):** unit tests, a type check, and lints.
- **The search engine (Rust):** unit and integration tests, compiler lints with warnings treated as errors, and a dependency ban list.
- **Property tests:** generated inputs for invariants that must hold across every run, including the audit log's round trip.
- **Deterministic simulation:** the engine runs its input and output through stand-ins that inject faults, so any failure replays from its seed.
- **Planted defects:** checks are verified by planting deliberate defects and confirming each one is caught.
- **End to end:** the packaged add-on (`plato.xpi` and `plato-offline.xpi`) installed and run inside a separate development copy of Zotero (6/6 packed-install E2E and 19/19 lifecycle checks verified live on Zotero `10.0.11` and `11.0` GA).

The source repository is private. [POLICIES.md](POLICIES.md#platforms) lists, platform by platform, what has been built, tested, and run.

## Compatibility with Zotero

A daily job checks against Zotero's beta channel, so a breaking change in Zotero shows up before it reaches users.
