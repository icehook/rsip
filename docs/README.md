# RSIP Documentation

This directory contains detailed documentation for the RSIP gem that goes beyond the
project-level overview in the root `README.md`. Each document covers a specific subsystem,
architectural concern, or usage pattern in depth.

If you are new to the project, start with the root [README.md](../README.md) for installation,
quick start, and a full API overview, then return here for deeper reference material.

The core supports Ruby >= 2.7. The optional agent entry point requires Ruby >= 3.3 and the
async dependencies declared by the consuming application. Loading the agent does not start
network I/O; the application supplies transport integration and timer execution.

## Choose a Reading Path

| Goal | Start with | Continue with |
| --- | --- | --- |
| Parse or build a SIP message | [Quick start](../README.md#quick-start) | [Parsing modes](../README.md#parsing-modes), [URI handling](../README.md#uri-handling) |
| Add a SIP extension | [Extension guide](extensions.md) | [RFC coverage](rfc_index.md) |
| Connect a user agent | [Agent guide](agent.md) | [Transport guide](transport.md), [security boundaries](security.md) |
| Extend the library | [Architecture reference](architecture_blueprint.md) | [Contribution workflow](../README.md#contributing) |
| Operate several workers | [Infrastructure explanation](infrastructure_companions.md) | [Security model](security.md) |
| Measure a change | [Benchmark guide](benchmarking.md) | [Development commands](../README.md#development) |

---

## Document Index

| File | Type | Description |
| --- | --- | --- |
| [architecture_blueprint.md](architecture_blueprint.md) | Reference | Complete architectural reference: module hierarchy, parsing pipeline, data structures, layer dependencies, ADRs, and extension patterns |
| [extensions.md](extensions.md) | How-to | Build and read PRACK, REFER, Replaces, UPDATE, SUBSCRIBE/NOTIFY, session timers, Reason, and Privacy; drive subscription state |
| [infrastructure_companions.md](infrastructure_companions.md) | Explanation | Application-owned state, persistence, timers, queues, and message distribution |
| [agent.md](agent.md) | How-to | Configure lifecycle, callbacks, sender integration, registration, and outbound flows |
| [transport.md](transport.md) | How-to | Set up UDP, TCP, TLS, SCTP, WebSocket, and inbound message handling |
| [security.md](security.md) | Explanation | Core and agent security controls, limitations, and application responsibilities |
| [rfc_index.md](rfc_index.md) | Reference | Every RFC's implementation status, priority tier, source files, and known deviations |
| [benchmarking.md](benchmarking.md) | How-to | Run the current benchmark, record a reproducible measurement, and interpret historical data |

### Supporting Material

| Path | Description |
| --- | --- |
| `rfc/` | 33 RFC text files for offline cross-checking, listed in `rfc_index.md`. Excluded from linting; never edit them. |
| `agents/` | Repo conventions for AI coding assistants (issue tracker, triage labels, domain docs). Not end-user documentation. |

---

## Documentation Conventions

All documentation for RSIP lives in one of two places:

- **`/README.md`** (root) -- installation, quick start, and a comprehensive API reference for
end users of the gem. Keep it example-driven and scannable.
- **`/docs/`** (this directory) -- deeper guides, architectural explanations, security models,
and reference material that would make the root README unwieldy.

`AGENTS.md` and `.agents/` are guidance for AI coding assistants and are not end-user documentation.

### File Naming

- All documentation files use **lowercase snake_case** with a `.md` extension.
  - Correct: `digest_auth.md`, `proxy_usage.md`, `transaction_fsm.md`
  - Avoid: `DigestAuth.md`, `PROXY_USAGE.MD`, `transaction-fsm.md`

### Diataxis Document Types

Every document should serve exactly one primary purpose. Use the
[Diataxis framework](https://diataxis.fr/) to identify the right type before writing:

| Type | Question it answers | Example |
| ------ | --------------------- | --------- |
| **Tutorial** | "How do I learn this from scratch?" | "Getting started with SIP parsing in RSIP" |
| **How-to guide** | "How do I accomplish X?" | "How to build and send a SIP INVITE" |
| **Reference** | "What does X do / what are all the options?" | Full method and constant listing |
| **Explanation** | "Why does this work the way it does?" | "Understanding lazy vs. eager header parsing" |

Do not mix types in the same document. If a topic needs both a step-by-step guide and a full
option listing, write two separate files and link between them.

### Markdown Practices

**Headings**

- Use a single `# H1` for the document title only.
- Structure content with `## H2` sections and `### H3` sub-sections.
- Do not skip heading levels (no jumping from `##` to `####`).

**Code blocks**

Always specify a language tag on fenced code blocks:

````markdown
```ruby
msg = RSIP::Message.parse(raw)
```
````

Use `ruby` for Ruby code, `yaml` for YAML, `text` for SIP message samples, and `shell` for
command-line instructions.

**Links**

- Use relative paths for links within the repository:
`[Architecture](architecture_blueprint.md)` not a full GitHub URL.
- Link to specific sections with anchor fragments when pointing a reader to a sub-topic:
`[Parsing pipeline](architecture_blueprint.md#24-parse-time-data-flow)`

**Tables**

Use tables for structured reference information (option lists, return types, event names).
Keep table rows short enough to read without horizontal scrolling.

**Line length**

Wrap prose at 100 characters per line. Code examples and tables are exempt.

**Emphasis**

- Use `**bold**` for UI labels, key terms on first use, and warnings.
- Use `_italic_` sparingly, only for light emphasis or titles.
- Do not use bold for entire sentences; it reduces signal value.

---

## Adding a New Document

1. **Choose a type.** Decide which Diataxis quadrant the document belongs to before writing
a single line (see the table above).

2. **Name the file.** Use lowercase snake_case: `your_topic.md`.

3. **Open with a clear title and one-sentence orientation** so readers know immediately
what they are reading and whether it is what they need.

4. **Add it to the index.** Update the [Document Index](#document-index) table in this file
with the filename, type, and a one-line description.

5. **Link from related documents.** If the new document is a deeper dive on a topic
introduced elsewhere (e.g., in the root `README.md` or the Architecture Blueprint), add a
`See also:` link in those documents pointing to yours.

6. **Check before committing:**
   - All code examples run without error against the current gem version. Run them; do not
     assume. A snippet that no longer matches a method signature is worse than no snippet.
   - RFC section citations are accurate (cross-reference against `rfc/rfc3261.txt`).
   - Implementation-status claims match `rfc_index.md`, and `rfc_index.md` matches the code.
   - No heading levels are skipped.
   - All fenced code blocks have a language tag, and every fence is closed. An unclosed fence
     silently swallows the rest of the document on GitHub.
   - Table separator rows use the padded form (`| --- | --- |`).
