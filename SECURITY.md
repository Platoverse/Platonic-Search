# Security policy

## Supported versions

Only the latest release gets security fixes.

Plato 0.0.1 is the current release line. Releases, Issues, Discussions, and private vulnerability reports live in the public releases repository named below.

## Reporting a vulnerability

Report it privately through GitHub's private vulnerability reporting on the public releases repository,
`github.com/Platoverse/Platonic-Search`. Do not open a public issue. There is no email channel.

Please include:

- the Plato and Zotero versions (`plato-sidecar.exe build-facts` on Windows, or `plato-sidecar build-facts` on macOS and Linux, prints Plato's; the `plato` command line does not ship in 0.0.1)
- your operating system
- the steps to reproduce, and what happened
- the impact you expect

A report written with an AI tool is welcome if a person has reproduced the issue and confirms the steps.

## What to expect

- an acknowledgment within 3 business days
- a first assessment within 7 days
- a fix or a mitigation aimed for within 90 days

Plato has no bug bounty. Reporters are credited in the release notes if they wish.

## Scope

In scope:

- the Zotero plugin
- the sidecar and its local surfaces: the HTTP API on Zotero's local server, the MCP transports and the `plato` command line
- the update feed and the release files

Out of scope:

- Zotero itself (report it to Zotero)
- MCP servers, agents and model providers that you configure yourself
- code that you run on purpose through Plato's runners (Stata, Python, R, Julia, a terminal): running it is the feature
- findings that need an attacker who already controls your user account

## The security model in short

By design, every outbound network path stays off until you allow it, and Plato sends no telemetry. The local surfaces stay on
your machine: in 0.0.1 that is the read-only HTTP API on Zotero's own local server (`127.0.0.1:23119`). It takes no token in
0.0.1, as Zotero's own local API takes none, so any non-browser program on your computer can read your library through it
(Plato leaves `allowRequestsFromUnsafeWebContent` unset, so Zotero's server drops requests carrying a `Mozilla/*` `User-Agent`
or an `Origin` header unless `Zotero-Allowed-Request` is also sent). The token comes with the first routes that write. These
routes are on by default (unlike Zotero's own local API, which is off by default); Settings → Local read routes turns them
off, and the health check stays answered while they are off. Owner-only pipes or Unix sockets that take your operating-system
identity are designed, not built yet. `plato.db` is encrypted at rest. What Plato sends and what it stores is stated in the
Privacy section of [POLICIES.md](POLICIES.md#privacy).
