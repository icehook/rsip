# RSIP Documentation

This directory contains detailed documentation for the RSIP gem that goes beyond the
project-level overview in the root `README.md`. Each document covers a specific subsystem,
architectural concern, or usage pattern in depth.

If you are new to the project, start with the root [README.md](../README.md) for installation,
quick start, and a full API overview, then return here for deeper reference material.

---

## Document Index

| File | Type | Description |
|------|------|-------------|
| [architecture_blueprint.md](architecture_blueprint.md) | Reference | Complete architectural reference: module hierarchy, parsing pipeline, data structures, layer dependencies, and extension patterns |
| [agent.md](agent.md) | How-to + Reference | Agent tier guide: lifecycle (`run`/`start`/`stop`), event callbacks, YAML configuration, and MESSAGE sending |
| [rfc_implementation_audit.md](rfc_implementation_audit.md) | Reference | Catalog of every RFC claimed or cited by the repo, with an audit of actual implementation scope |
| [transport.md](transport.md) | How-to + Reference | Transport layer: UDP, TCP, and WebSocket setup, automatic transport selection, inbound message handling |
| [security.md](security.md) | Explanation | Agent tier security model: credential handling, URI validation, threat model, and known limitations |
| [rfc_index.md](rfc_index.md) | Reference | Index of all relevant RFCs with implementation status, priority tier, and source file mapping |
| [benchmarking.md](benchmarking.md) | How-to + Reference | Throughput measurements across CRuby, YJIT, and JRuby; how to run `perf/bm.rb` |

### Supporting Material

| Path | Description |
|------|-------------|
| `rfc/` | Source text files for every RFC listed in `rfc_implementation_audit.md` |
| `rfc_index.md` | Full RFC index with implementation status and source file mapping |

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
|------|---------------------|---------|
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
  `[Architecture](Project_Architecture_Blueprint.md)` not a full GitHub URL.
- Link to specific sections with anchor fragments when pointing a reader to a sub-topic:
  `[Parsing pipeline](Project_Architecture_Blueprint.md#22-parse-time-data-flow)`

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
   - All code examples run without error against the current gem version.
   - RFC section citations are accurate (cross-reference against `rfc/rfc3261.txt`).
   - No heading levels are skipped.
   - All fenced code blocks have a language tag.
