# Security policy

## Supported versions

Only the latest release gets security fixes. Platonic Search 0.0.1 is the current release. Releases, issues, discussions, and private vulnerability reports live in `github.com/Platoverse/Platonic-Search`.

## Reporting a vulnerability

Report it privately through GitHub's private vulnerability reporting on `github.com/Platoverse/Platonic-Search`. Do not open a public issue. There is no email channel.

Please include:

- the Platonic Search and Zotero versions (Settings → Platonic Search shows the first, `platonic version` prints the command line's, and Help → About Zotero shows Zotero's)
- your operating system
- the steps to reproduce, and what happened
- the impact you expect

A report written with an AI tool is welcome if a person has reproduced the issue and confirms the steps.

## What to expect

- an acknowledgment within 3 business days
- a first assessment within 7 days
- a fix or a mitigation aimed for within 90 days

Platonic Search has no bug bounty. Reporters are credited in the release notes if they wish.

## Scope

In scope:

- the Zotero plugin
- the search engine (`plato-sidecar`), the attachment extractor (`plato-pdf-extract`), and their local surfaces: the HTTP API on Zotero's local server, the Platonic CLI (`platonic`), and the Platonic MCP server
- the install and uninstall scripts, the update feed, and the release files

Out of scope:

- Zotero itself (report it to Zotero)
- MCP clients, agents, and model providers that you configure yourself
- findings that need an attacker who already controls your user account

## The security model in short

Platonic Search sends no telemetry (the telemetry client inside ONNX Runtime is switched off). Outside slim `plato.xpi`'s single disclosed first-start `899 MB` encoder download from `huggingface.co` (eliminated by `plato-offline.xpi` or setting **Settings → Platonic Search → Encoder download** to **Never**), every outbound network path in Platonic Search stays off unless you trigger it. Three local surfaces read your library, and none of them writes to it.

- **The HTTP API** sits on Zotero's own local server (`127.0.0.1:23119`), under `/plato/api/v1/`. It is on by default. Each request needs a Bearer token that is made anew every time Zotero starts and kept in a file only your user account can read (`<profile>/local_api.token`, mode `0600` on Unix and a matching user ACL on Windows). A setting, off by default (**Settings → Platonic Search → Allow unauthenticated local HTTP access on 127.0.0.1:23119**), lets programs on your computer call the API without the token; while it is on, any non-browser program on your computer can read your library through these routes. Either way the API answers loopback `Host` names only, sends no CORS headers, stays inside its allowed folders, and refuses the files on its secret list. **Settings → Local read routes** turns off every route except `/plato/healthz`.
- **The Platonic CLI (`platonic`) and the Platonic MCP server** use that API while Zotero is open. When Zotero is closed they read the encrypted index directly, read-only, and refuse to open it while Zotero's search engine is running.
- **The local databases** (`plato.db`, plus `feeds_index.db` and `feeds_decisions.db` for New Papers) are encrypted at rest. The key is kept in your operating system's credential store.

The extractor that reads your PDF, clean HTML, `.epub`, and six Microsoft Office formats (`.docx`, `.pptx`, `.xlsx`/`.xlsb`, `.doc`, `.ppt`, `.xls`) (`plato-pdf-extract`) runs confined with outbound network access blocked; on Linux kernels without Landlock it skips native extraction and falls back to Zotero's cached text, on Linux kernels before 6.12 (Landlock ABI 6) it cannot block abstract UNIX sockets, on Linux kernels before 7.1 (Landlock ABI 9) it cannot block pathname (filesystem) UNIX sockets, its Linux process cap (`RLIMIT_NPROC`) is per-user rather than per-process-tree, and on macOS, Seatbelt confinement pairs with `RLIMIT_CPU` and a `proc_pid_rusage` resident-memory (RSS) watchdog rather than a kernel process-tree cap. What Platonic Search sends and what it stores is stated in the Privacy section of [POLICIES.md](POLICIES.md#privacy).
