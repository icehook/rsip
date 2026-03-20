# RSIP Tiered Architecture Plan — Revised

**Plan ID:** `rsip-ua-phases-tiered` | **Status:** `approved` | **Created:** 2026-03-20

---

## Revised Objective

Implement a **clear, opt-in two-tier architecture** for RSIP in a single repository,
with a parse-first developer path.

- **Core Tier** (Phases 0–1): Messaging and parsing (Ruby 2.4+, zero runtime dependencies)
- **Agent Tier** (Phases 2–5): SIP User Agent with networking (Ruby 3.3+, optional async dependencies)

Developers choose what they need. Both tiers are first-class, production-ready,
and explicit in code and documentation.

---

## Architecture Overview

### Core Tier: `require "rsip"`

**What it includes:**

- Message parsing (RFC 3261 s.7)
- SIP URI handling (RFC 3261 s.19)
- Headers, dialog, transactions, auth, DNS resolver, SDP, registrar (read-only), proxy helpers
- **NEW:** SIP MESSAGE support (RFC 3428)

**Ruby requirement:** 2.4+  
**Runtime dependencies:** activesupport, hashie, multi_json (existing)  
**Network I/O:** None  
**Use cases:** Parsing SIP messages, embedded in libraries, analyzing traffic, non-UA applications

### Agent Tier: `require "rsip/agent"`

**What it adds:**

- UDP/TCP/WebSocket transport (RFC 3261, RFC 7118)
- Registration client with auth (RFC 3261 s.10)
- Outbound/NAT traversal (RFC 5626)
- Public Agent API with config DSL and events
- Thread-safe external interface via async

**Ruby requirement:** 3.3+  
**Optional runtime dependencies:** async (2.0+), async-io, async-websocket, io-event  
**Network I/O:** Yes (fibers + async)  
**Entry point:** `lib/rsip/agent.rb` (version check, conditional requires, clear LoadError on Ruby < 3.3)  
**Use cases:** Standalone SIP user agents, headless messaging services, embedded agents in Ruby 3.3+ apps

### Version Check & Clear Error Messages

```ruby
# lib/rsip/agent.rb (first line)
if RUBY_VERSION < "3.3"
  raise LoadError,
    "RSIP::Agent requires Ruby >= 3.3 for Fiber.scheduler support. " \
    "Core parsing and protocol classes (RSIP::Message, RSIP::Transaction, etc.) " \
    "are available on Ruby >= 2.4 via `require \"rsip\"` with zero network I/O overhead."
end

require "async"
require "async/io"
# ... rest of agent tier requires
```

---

## Phase-by-Phase Breakdown

| Phase | Tier | Scope | Duration | Tasks |
|-------|------|-------|----------|-------|
| **0** | Core | Ruby 2.4 compatibility (keyword_init, ranges, transform_keys) | 1–2 weeks | 4 |
| **1** | Core | MESSAGE method support (builder, Content-Type, specs) | 1 week | 4 |
| **2** | Agent | Async transport (UDP, TCP, WSS, manager, Via) | 3–4 weeks | 7 |
| **3** | Agent | Registration client (state machine, auth, re-reg) | 2–3 weeks | 4 |
| **4** | Agent | Outbound (RFC 5626, flow, keep-alive, negotiation) | 2 weeks | 4 |
| **5** | Agent | Public API (config, lifecycle, messaging, security, E2E) | 3–4 weeks | 7 |
| | | **TOTAL** | **12–16 weeks** | **30 tasks** |

---

## Gemspec Dependencies Strategy (Approved)

```ruby
# rsip.gemspec

Gem::Specification.new do |spec|
  # ... metadata ...

  # CORE TIER: Always required, zero-dependency (except listed)
  spec.add_runtime_dependency "activesupport", "~> 4.0"
  spec.add_runtime_dependency "multi_json", ">= 1.1"
  spec.add_runtime_dependency "hashie", ">= 2.1.1"

  # AGENT TIER: Dependency requirements are declared in gemspec.
  # Agent code remains explicit opt-in via require "rsip/agent".
  spec.add_runtime_dependency "async", "~> 2.0"
  spec.add_runtime_dependency "async-io", "~> 1.0"
  spec.add_runtime_dependency "async-websocket", "~> 0.26"
  spec.add_runtime_dependency "io-event", "~> 1.0"

  spec.required_ruby_version = ">= 2.4"  # Core tier minimum
  # Note: Agent tier requires Ruby >= 3.3; enforced at require "rsip/agent"
end
```

**Approved decision:** Agent dependencies are declared in gemspec. Parse-first remains the primary developer path, and agent behavior remains explicit opt-in via require "rsip/agent".

---

## Directory Structure

```
lib/rsip/
  ├── rsip.rb                    # Core tier entry point (always loaded)
  ├── agent.rb                   # Agent tier entry point (opt-in)
  ├── version.rb
  ├── exceptions.rb
  ├── message/                   # CORE: parsing, MESSAGE support
  │   ├── parser.rb
  │   ├── sip_request.rb
  │   ├── sip_response.rb
  │   ├── message_helper.rb      # NEW: MESSAGE builder (Phase 1)
  │   ├── headers/
  │   ├── body.rb
  │   ├── framing.rb
  │   └── ...
  ├── transaction/               # CORE: state machines
  ├── dialog.rb                  # CORE: dialog state machine
  ├── auth/                      # CORE: digest auth
  ├── proxy/                     # CORE: proxy helpers
  ├── registrar.rb               # CORE: in-memory registrar
  ├── resolver/                  # CORE: DNS resolution
  ├── sdp.rb                     # CORE: SDP parsing
  ├── response_code.rb           # CORE: RFC 3261 codes
  ├── grammar.rb                 # CORE: ABNF validation
  ├── tree.rb                    # CORE: prefix trees
  │
  └── agent/                     # AGENT TIER: Everything below requires Ruby 3.3+
      ├── version_check.rb       # Ensure Ruby >= 3.3 (loaded by agent.rb)
      ├── configuration.rb       # Config DSL
      ├── configuration/
      │   ├── sip.rb
      │   ├── transport.rb
      │   └── logging.rb
      ├── lifecycle.rb           # run, start, stop
      ├── event_loop.rb          # Event dispatcher
      ├── transport/             # NEW: UDP, TCP, WebSocket
      │   ├── manager.rb
      │   ├── udp.rb
      │   ├── tcp.rb
      │   └── websocket.rb
      ├── registration/          # NEW: Registration client
      │   ├── client.rb
      │   └── state_machine.rb
      └── outbound/              # NEW: RFC 5626 outbound
          ├── flow.rb
          └── keep_alive.rb
```

---

## Code Isolation & Clear Boundaries

### lib/rsip.rb (Core Entry Point)

```ruby
# Load core tier components
require "rsip/version"
require "rsip/exceptions"
# ... all core tier requires
# NO conditional `:ruby33` requires
# NO `require "rsip/agent"`  (developer does this explicitly)
```

### lib/rsip/agent.rb (Agent Entry Point)

```ruby
# FIRST: Version check (fail fast if Ruby < 3.3)
if RUBY_VERSION < "3.3"
  raise LoadError, "RSIP::Agent requires Ruby >= 3.3..."
end

# SECOND: Load async and agent tier
require "async"
require "async/io"
require "rsip/agent/version_check"  # Belt and suspenders
require "rsip/agent/configuration"
require "rsip/agent/lifecycle"
require "rsip/agent/event_loop"
require "rsip/transport/manager"
require "rsip/registration/client"
require "rsip/outbound/flow"
require "rsip/outbound/keep_alive"

module RSIP
  class Agent
    # ... public API ...
  end
end
```

---

## Developer Experience: Three Scenarios

### Scenario 1: Parsing Only (Recommended Default)

```ruby
# Gemfile (no special config)
gem "rsip"

# Production code
require "rsip"
msg = RSIP::Message.parse(sip_string)
puts "Received: #{msg.method} from #{msg.from}"
```

**What's loaded:** Core tier only (~500 KB, zero runtime deps beyond activesupport)  
**Ruby requirement:** 2.4+  
**Network I/O:** None (safe for embedded use)

### Scenario 2: Full SIP UA (Standalone)

```ruby
# Gemfile
gem "rsip"
gem "async", "~> 2.0"
gem "async-io"
gem "async-websocket"

# Production code
require "rsip"
require "rsip/agent"

agent = RSIP::Agent.new do |c|
  c.sip { |sip| sip.aor = "sip:alice@example.com"; ... }
  c.on(:message) { |msg| puts msg.body }
end

agent.run  # Blocks; runs event loop forever
```

**What's loaded:** Core tier + Agent tier (~1 MB including async)  
**Ruby requirement:** 3.3+  
**Network I/O:** Full async/fiber-based transport

### Scenario 3: Parsing in Rails (Legacy Ruby)

```ruby
# Gemfile
gem "rails", "~> 6.0"  # Uses Ruby 2.7
gem "rsip"             # Only core tier, zero extra deps

# app/models/sip_message.rb
class SIPMessage
  def self.parse_incoming(raw_sip)
    parsed = RSIP::Message.parse(raw_sip)
    {
      method: parsed.method,
      from: parsed.from.user,
      body: parsed.body
    }
  end
end
```

**What's loaded:** Core tier only  
**Ruby requirement:** 2.7 (works fine)  
**Network I/O:** None (zero interference with Puma, Sidekiq)

---

## Testing Strategy

### Core Tier Tests (Phase 0–1)

- Run on Ruby 2.4, 2.7, 3.0, 3.2, 3.3 (full matrix)
- Include old-syntax compatibility tests (no `keyword_init`, no endless ranges)
- All ≥1400 existing specs pass

### Agent Tier Tests (Phase 2–5)

- Run on Ruby 3.3+ only
- Tagged with `:ruby33` or in separate `spec/agent/` directory
- CI skips these tests on Ruby < 3.3
- Include fiber/async-specific tests (not runnable on older Ruby)

### CI Configuration

```yaml
# .github/workflows/test.yml
jobs:
  core-tier:
    strategy:
      matrix:
        ruby: ["2.4", "2.7", "3.0", "3.2", "3.3"]
    runs-on: ubuntu-latest
    steps:
      - run: bundle exec rspec spec/lib/rsip/ --exclude-pattern "**/agent/**"

  agent-tier:
    strategy:
      matrix:
        ruby: ["2.4", "2.7", "3.0", "3.2", "3.3"]
    runs-on: ubuntu-latest
    steps:
      - run: bundle exec rspec spec/agent/
        if: matrix.ruby == '3.3'
```

---

## README / Documentation Structure

### Top-Level README Section: "Choose Your Path"

```markdown
## Installation & Usage

### Path 1: Message Parsing Only (Minimal, Production-Safe, Recommended Default)

```ruby
gem "rsip"
require "rsip"
msg = RSIP::Message.parse(raw_sip_string)
```

- **Ruby:** 2.4+
- **Dependencies:** Zero runtime overhead (only standard SIP parsing libs)
- **Use cases:** Embedded parsing, traffic analysis, non-UA apps
- **Size:** ~500 KB

### Path 2: Full SIP User Agent (Feature-Rich)

```ruby
gem "rsip"
gem "async", "~> 2.0"
require "rsip/agent"
agent = RSIP::Agent.new { ... }
agent.run
```

- **Ruby:** 3.3+
- **Dependencies:** async, async-io, async-websocket
- **Use cases:** Standalone UA, headless services, messaging bots
- **Size:** ~1 MB with async

### Mixing Both

Path 1 and Path 2 coexist in the same gem. Load what you need.

```

---

## Clear Separation in Docs

Create separate documentation files:
- `docs/PARSING.md` — Core tier: how to parse and work with SIP messages
- `docs/AGENT.md` — Agent tier: how to build and run a SIP user agent
- `docs/RFC_REFERENCE.md` — Lists which RFCs each tier implements

---

## Pre-Mortem: Tier-Specific Risks

### Core Tier Risks (Low)
- **Risk:** Ruby 2.4 compatibility break slips through (missing compat check in CI)
- **Mitigation:** Mandatory Ruby 2.4+ CI job; failing it blocks merge

### Agent Tier Risks (Medium)
- **Risk:** Developer loads `require "rsip/agent"` on Ruby 2.7; gets non-obvious error
- **Mitigation:** Clear error message from version check; README emphasizes "Agent requires Ruby 3.3+"
- **Risk:** Parse-only users may assume agent concepts are required for basic usage
- **Mitigation:** Parse-first README structure and first-run examples that only use `require "rsip"`

---

## Migration Path: From Single Tier to Multi-Gem (Future)

Keeping both tiers in one repo allows for a future split (if needed):

1. **Now:** Both in `rsip` gem (this plan)
2. **Future (optional):** Extract agent tier into `rsip-agent` gem that depends on `rsip ~> 1.0`
3. **Result:** Separate versioning, independent CI, cleaner boundaries

No lock-in. Clean extraction path if needed later.

---

## Next Steps

1. ✅ **Approve** this tier-based architecture
2. ✅ **Locked:** Dependency requirements are in gemspec
3. ✅ **Locked:** Documentation and examples are parse-first
4. ✅ **Locked:** CI skips agent-tier tests on non-3.3 jobs
5. **Proceed:** Execute Phase 0 (Ruby 2.4 compat) and Phase 1 (MESSAGE support)
6. **Then:** Execute agent-tier phases with strict Ruby 3.3 gating

---

**Decision Summary (Final):**
- Dependency strategy: gemspec
- Product positioning: parse-first
- CI behavior: skip agent tests on non-3.3 jobs
