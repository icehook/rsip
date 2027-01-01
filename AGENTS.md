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

## Redis-ready serialization

RSIP has no Redis dependency and never will — the core tier stays dependency-free. But
stateful objects MUST be designed for easy serialization to and reconstruction from a
pure-Ruby Hash, because production deployments will persist or distribute state. The
serialization contract makes Redis-backed deployments straightforward (see
`docs/infrastructure_companions.md` for the full analysis).

Every stateful object MUST have two methods:

| Method | Purpose | Example output |
|---|---|---|
| `to_h` | Export full state as a Hash with String keys | `{ "state" => "confirmed", "call_id" => "...", ... }` |
| `from_h` or keyword constructor | Rebuild from the same Hash shape | `Dialog.new(call_id: h["call_id"], ...)` |

Rules:

1. **`to_h` always uses String keys.** `JSON.dump(obj.to_h)` must work without custom
   serialization. Every value must be JSON-native (String, Integer, nil, Array, Hash,
   true, false) or implement its own `to_h` recursively. No Proc, Mutex, or IO.

2. **Round-trip must preserve content.** The constructor or `from_h` must accept the
   exact Hash shape `to_h` returns.

3. **`Result` structs are hashable** (`Result.new(:a, []).to_h` → `{ state: :a,
   actions: [] }`) but produce Symbol keys. For Redis storage, wrap with a helper:
   ```ruby
   def result_to_json(result)
     JSON.dump({ "state" => result.state.to_s, "actions" => result.actions })
   end
   ```

4. **Exclude transient runtime state.** Mutex, ConditionVariable, sockets, and handler
   procs do not belong in `to_h`. Capture only domain state. Re-create runtime objects
   after construction.

5. **Raw SIP message data is not sufficient.** `SIPRequest#serialize` returns wire
   format, discarding parsed state. `to_h` is the structured export; `serialize` is the
   wire export. Use `to_h` for Redis.

6. **Every `to_h` carries a version key** (`"version" => 1`) so serialized state can be
   migrated forward if the object's shape changes.

Existing coverage:

| Object | `to_h` | `from_h` / hash constructor | Gap |
|---|---:|---:|---|
| `SIPURI` | ✅ | `SIPURI.new(attributes)` ✅ | — |
| `SIPURI::SIPUser` | ✅ | `SIPUser.new(attributes)` ✅ | — |
| `TelURI` | ✅ | `TelURI.new(attributes)` | — |
| `SIPRequest` | ✅ | `SIPRequest.new(data, heading, headers)` partial; `Message.from_h(h)` ✅ | Binary bodies are base64-encoded in `to_h` with `"body_encoding" => "base64"` and decoded by `from_h`. Version key is `"version_key" => 1`, not `"version" => 1`, to avoid colliding with the SIP `"version" => "2.0"` field. |
| `SIPResponse` | ✅ | `SIPResponse.new(data, heading, headers)` partial; `Message.from_h(h)` ✅ | Same as `SIPRequest`. |
| `Dialog` | ✅ | `Dialog.from_h(h)` ✅ | — |
| `Registration::Client` | ✅ | `Registration::Client.from_h(h)` ✅ | — |
| `RegistrationSet` | ✅ | `RegistrationSet.from_h(h)` ✅ | — |
| `Outbound::Flow` | ✅ | keyword constructor ✅ | — |
| `Outbound::KeepAlive` | ✅ | keyword constructor ✅ | — |
| `ReferSubscription` | ✅ | keyword constructor ✅ | — |
| `Subscription` | ✅ | keyword constructor ✅ | — |
| Transaction FSMs (×4) | ✅ | keyword constructor ✅ | — |
| `Result` structs | Partial (Struct#to_h) | Struct.new(keyword_args) ✅ | Symbol keys, not string keys |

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
- Infrastructure companions for production deployments: `docs/infrastructure_companions.md`.

## Agent skills

- Issue tracker: GitHub Issues via `gh`. See `docs/agents/issue-tracker.md`.
- Triage labels: five canonical roles. See `docs/agents/triage-labels.md`.
- Domain docs: single-context layout at the repo root. See `docs/agents/domain.md`.
- No adding Co-Authored-By lines in commits; all contributions are tracked via the issue tracker and PRs.
- If Co-Authored-By lines are present in comments, they will be removed.