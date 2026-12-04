# How Plato is tested

Every change runs the same gates on the developer's machine, through git hooks, and on CI (Linux, macOS and Windows runners).

## What runs

- **TypeScript:** the plugin's suite (vitest), lints and a type check.
- **Rust:** the sidecar's suite (cargo-nextest), clippy with warnings as errors, and a dependency ban list.
- **Property tests:** proptest, among them the audit chain's round trip.
- **Deterministic simulation:** a harness that runs the sidecar's I/O through fakes with injected faults, so a failure
  replays exactly.
- **Mutation campaigns:** the lints and tests are checked by planting defects and confirming that each one is caught.
- **End to end:** specs that run inside a development copy of Zotero 10.

## Release tooling (xtask)

The release tool's tests are gated on `PLATO_XTASK_REAL_FILES`: when set to a folder, it must contain the real ELF/Mach-O
payloads and debug files under the paths the tests expect (for example `x86_64-unknown-linux-gnu/plato-sidecar` and its
`.debug`, plus the Mach-O `.dSYM` bundle); the tests armed by it are `elf_real_payload_parses_as_pie`,
`elf_pair_real_linux_sidecar_passes`, `macho_sig_pages_real_adhoc`, `macho_sig_pages_real_adhoc_one_byte`,
`macho_sig_pages_real_team_cms`, `macho_sig_pages_oracle_adhoc_count`, `macho_sig_pages_oracle_team_cms_count`,
`run_leaves_no_new_file_in_folder`, `run_passing_payload_succeeds`, and `closure_on_the_real_linux_payload_folder`.
Without `PLATO_XTASK_REAL_FILES` those tests print `SKIPPED` and pass.

## Replaying a simulation failure

A seed sweep prints its base key. To replay it at the same commit:

```sh
PLATO_SIM_SWEEP_SEED=<base key> PLATO_SIM_SEEDS=<count> \
  cargo test --release --features 'fault-injection sim' --test sim -- --nocapture seed_sweep
```

A failing seed is saved as a regression file in the repository, so it replays from then on.

## Compatibility with Zotero

A weekly canary job checks Zotero's beta channel, so a breaking change in Zotero shows up before it reaches users.
