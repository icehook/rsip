# AGENTS.md

Overrides machine-wide defaults on conflict.

RSIP is an open source Ruby gem that parses and builds SIP messages for carrier-grade telecom:
routing fields (ANI, RN, NPDI, dial codes) and compact headers. Full RFC 3261 compliance is a
non-goal. Where the RFC and real-world traffic disagree, real-world traffic wins.

## Commands

```bash
bundle exec rspec                          # all tests
bundle exec rspec path/to/spec.rb:42       # one file, or one example by line
bundle exec rubocop                        # lint (see Ruby style for how to read it)
yard doc                                   # docs -> doc/yard/ (gitignored; yard is not bundled)
yard stats --list-undoc                    # doc coverage
ruby perf/bm.rb                            # benchmarks
gem build rsip.gemspec                     # build
```

## Done

A change is done when every one of these holds. Verify each; do not assume it.

- `bundle exec rspec` passes.
- Every behavior change in the diff is covered by a spec.
- Every rule below that touches a file you edited has been applied to it.
- The diff contains nothing the task did not require.

## Surgical changes

Every edit is surgical: it touches what the task requires and nothing adjacent.

- Match the style already in the file. Leave untouched code untouched.
- Rename a public method or constant only behind a backward-compatible alias, with spec coverage.
- Changing a regex means re-checking it against the specs and the RFC grammar it derives from.
- Adding a header type means registering it in both `STANDARD_FORMAT` and `COMPACT_FORMAT`
  in `lib/rsip/message/headers/header.rb`.

## Ruby style

RuboCop carries pre-existing offenses across the tree, so a clean run is not the bar and never
was. Read it for the lines you touched and ignore the rest.

- Nest everything under `RSIP::`. `extend self` for namespace modules, classes for stateful objects.
- Double-quoted strings; hash rockets (`:key => value`) where the surrounding file uses them.
- Constants: SCREAMING_SNAKE_CASE, grouped at the top of the file, `.freeze` on arrays and strings,
  `%w[]` for word arrays, `%r{}` for regexes containing `/`.
- ASCII punctuation only, in code, comments, and docs.
- Files carry no `# frozen_string_literal: true` magic comment.

## Error handling

- `RSIP::SIPParserError`: unrecoverable malformed input.
- `RSIP::SIPError`: domain-level failure.
- Lenient parse failures return `nil`/`false` where that pattern is established.
- Parser paths let errors propagate.

## Parse contract

- **Lenient** (default): accept any method, status, and transport; return `nil` on unrecognized
  input. Tolerate malformed and non-UTF-8 URIs rather than raising.
- **Strict** (`:strict => true`): validate against RFC lists and raise `SIPParserError`.
- Preserve CRLF byte-for-byte through parse and serialize.
- Standard and compact header names both resolve: Via/v, From/f, To/t, Contact/m, Call-ID/i, CSeq/l.
- Headers parse lazily, on first `parsed_value`.
- `regenerate` returns a new object; the receiver is unchanged.
- Header maps and option hashes use `with_indifferent_access`.
- RFC values live in named constants.

## Architecture

| Tier | Entry point | Ruby | Scope |
| --- | --- | --- | --- |
| Core | `require "rsip"` | >= 3.0 | parsing, building, state machines |
| Agent | `require "rsip/agent"` | >= 3.3 | transport, registration, UA lifecycle |

Core code depends only on Core: parser, message, auth, proxy, and transaction logic stay free of
async gems and agent transport. The Agent tier is optional and degrades gracefully on `LoadError`
when async deps are absent.

```
Raw string -> Message.parse() -> SIPRequest | SIPResponse
                                   |
                           headers_by_key() -> Header  -> parsed_value (lazy)
                           request_uri()    -> SIPURI  -> SIPUser (with params)
```

## Testing

- Draw fixtures from `spec/support/blueprints.rb` by name.
- The suite mixes `should` and `expect`; the file you are in decides which.
- `shared_examples` for patterns repeated across header types, URIs, and response codes.
- Specs pass in any order; random order is configured.
- Edge cases worth reaching for first: compact headers, repeated headers, URI params, non-UTF-8
  input, request/response detection, transaction and dialog transitions.
- `:focus` is a dev-only tag; it comes off before commit.

## RFC citations

One format, everywhere:

```ruby
# RFC 3261 Section 17.2.3: transaction ID = branch + method.
```

- Every public method carries one in its YARD docstring.
- Every deliberate deviation carries one naming the section and the real-world reason for it.

## Docs

User-facing docs live in `/README.md` (quick start, API overview) and `/docs/` (deep guides).
Naming, Diataxis type, and the index entry every new doc needs: `docs/README.md`.

## Deeper reference

- Module hierarchy, per-class methods and constants, parse pipeline, layer dependencies,
  extension patterns: `docs/architecture_blueprint.md`.
- RFC coverage, implementation status, and known deviations: `docs/rfc_index.md`. It is the only
  RFC status record; do not start a second one.
- SIP extension helpers (PRACK, REFER, Replaces, UPDATE, SUBSCRIBE/NOTIFY, session timers,
  Reason, Privacy) and the subscription state machines: `docs/extensions.md`.
- Transport setup and agent lifecycle: `docs/transport.md`, `docs/agent.md`.
- Agent tier threat model: `docs/security.md`.

## Agent skills

- Issue tracker: GitHub Issues via `gh`. See `docs/agents/issue-tracker.md`.
- Triage labels: five canonical roles. See `docs/agents/triage-labels.md`.
- Domain docs: single-context layout at the repo root. See `docs/agents/domain.md`.
- No adding Co-Authored-By lines in commits; all contributions are tracked via the issue tracker and PRs.
- If Co-Authored-By lines are present in commits, they will be removed.
