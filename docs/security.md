# RSIP Agent Tier Security Model

## Overview

This document describes the security posture of the RSIP Agent tier (Ruby >= 3.3 optional feature set for user agent functionality). It defines what the Agent tier protects against and what it explicitly does NOT protect against.

## Design Principles

1. **Fail-safe defaults**: Configuration validation is eager and comprehensive. Invalid configurations raise errors immediately, not at runtime.
2. **Credential isolation**: Sensitive data (passwords, auth tokens) is never logged, printed, or exposed via `inspect`.
3. **Explicit over implicit**: Security-relevant parameters are explicit (e.g., `sip.credentials` is a plain Hash with known keys, not a magic lookup function).
4. **Defense in depth**: Multiple layers of validation (format, range, type) prevent injection and DOS attacks.

## Threat Model

### 1. Credential Handling (PROTECTED)

**Threat**: Credentials accidentally logged or exposed in debug output.

**Protection**:

- Configuration `inspect` method is overridden to hide internal structure.
- Validation error messages never include actual credential values.
- Agent `inspect` method is overridden to hide configuration details.
- Credentials are stored in plaintext in memory (not encrypted); this is intentional because
  they are used immediately by the transport layer.

**Limitations**:

- If a debugger or core dump captures the Ruby process, credentials in memory are not protected.
- Ruby's String objects can be inspected via `irb` if the application is running in an interactive session.
- If the YAML config file is world-readable, credentials in the file are exposed.

**Mitigation**:

- Restrict file permissions on YAML config files: `chmod 600 config.yml`
- Do not run Agent tier processes under untrusted or shared user accounts.
- Use a secrets management system (e.g., HashiCorp Vault, AWS Secrets Manager) if credentials must be rotated frequently.

### 2. URI Parsing and Injection (PROTECTED)

**Threat**: Malformed or attacker-controlled URIs cause parsing errors or trigger unexpected behavior.

**Protection**:

- All URI configuration fields (`sip.aor`, `sip.outbound_proxy`, `transport.wss_url`) are validated using the core RSIP URI parser.
- Invalid URIs raise `RSIP::SIPError` with a clear message.
- Message recipient URIs (`send_message(to_uri, ...)`) are validated by the core RSIP message builder.
- YAML loading uses `Psych.safe_load(aliases: false)` to prevent YAML injection and alias bombs.

**Limitations**:

- The Agent tier does not sanitize URIs for log output. If you log SIP messages (via `sip_trace: true` in config), URIs are logged in plaintext.
- URL injection is not possible via config because all URLs are validated as SIP URIs, not arbitrary strings.
- The transport layer may still encounter malformed URIs from the SIP network (received in Via, Route, etc.). These are passed to the core Transaction and Dialog layers for handling.

**Mitigation**:

- Never enable `sip_trace: true` in production unless logs are strictly protected.
- The core transaction/dialog layer already handles malformed received headers defensively.

### 3. Timeout and Retry Limits (PROTECTED)

**Threat**: DOS attacks via unbounded retries, excessive resource consumption, or infinite loops.

**Protection**:

- Registration max auth retries: **3 attempts** (`Registration::Client::DEFAULT_MAX_AUTH_RETRIES`).
- Keep-alive interval: **configurable, minimum 1 second, default 25 seconds**.
- Command and event queues are bounded by available memory; no artificial global limit, but queue processing happens every 50ms in the run loop.
- DNS cache TTL is configurable and defaults to 60 seconds.
- Register expires defaults to 3600 seconds (1 hour), minimum configuration prevents values <= 0.

**Limitations**:

- If an attacker controls the SIP proxy, they can respond with repeated 401/407 challenges to
  exhaust the retry budget. Once exhausted, registration fails and an event is emitted; the
  application must decide what to do next.
- If the network is extremely slow, the 50ms event loop granularity could lead to queueing delays under extreme load (1000+ messages/second).
- No explicit request/rate-limiting: the application can call `send_message` as many times as want, and each is queued. The queue is only bounded by heap size.

**Mitigation**:

- Implement application-level rate limiting if needed: track `send_message` calls per second and reject or queue excess requests at the application layer.
- The registration retry limit is intentional: after max retries, emit `:registration_failed` and let the application decide to retry later, exponentially back off, or fail.
- Monitor queue sizes via `handler_errors` array and custom metrics if needed.

### 4. Thread-Safety (PROTECTED)

**Threat**: Concurrent access from multiple threads causes race conditions, dropped messages, or corrupted state.

**Protection**:

- All shared state is guarded by `@state_mutex` (Mutex) and `@state_cv` (ConditionVariable).
- Message queue (`@command_queue`) and event queue (`@event_queue`) are thread-safe collections protected by the mutex.
- `send_message` is safe to call from any thread; it enqueues a command and signals the run loop.
- Event handlers can be registered (`on`) from any thread.
- `stop` is safe to call from multiple threads concurrently.

**Limitations**:

- The Agent run loop *must* be single-threaded. Events and messages are processed sequentially in the order they're enqueued.
- If the application's event handler calls blocking I/O (e.g., make an HTTP request), the entire run loop blocks; subsequent messages are queued but not processed until the handler completes.
- Handler exceptions are isolated (don't crash the loop), but handler code must be defensive.

**Mitigation**:

- Keep event handlers brief and non-blocking. Use `emit_async` if cross-thread signaling is needed.
- Document that the Agent is designed for single-threaded I/O event loop; pair it with a thread pool if the application has blocking operations.

### 5. Signal Handling (PROTECTED - EXPLICIT)

**Threat**: Abrupt shutdown without cleanup leaves resources (sockets, timers) open.

**Protection**:

- `Agent#stop(timeout)` gracefully signals the run loop to stop.
- The run loop exits cleanly after processing any pending commands/events.
- To integrate with Unix signal handling (SIGTERM, SIGINT):

  ```ruby
  agent = RSIP::Agent.new(config)
  
  Signal.trap("TERM") { agent.stop(1) }
  Signal.trap("INT")  { agent.stop(1) }
  
  agent.run
  ```

- The transport layer (TCP/WSS connections) will close sockets during stop via the async reactor shutdown.

**Limitations**:

- The Agent tier does NOT automatically handle signals. Signal.trap setup is the application's responsibility.
- If `stop` is called with a timeout and the run loop doesn't exit within that time, `stop` returns anyway (thread is still running).
- Pending network I/O may be interrupted mid-send, causing the proxy to receive partial messages (this is expected SIP behavior and the proxy should handle it).

**Mitigation**:

- Applications must register signal handlers explicitly (see example above).
- Use a reasonable timeout for `stop` (e.g., 1-5 seconds) to allow cleanup but not hang indefinitely.
- Document the signal handling pattern in application code.

### 6. Error Message Information Leakage (PROTECTED)

**Threat**: Error messages reveal internal state, software versions, or configuration details to attackers.

**Protection**:

- Validation errors list the problematic field (e.g., `sip.aor is required`) but never expose the actual invalid value.
- Transport and message send errors are caught and re-emitted via `:message_failed` callback with only `id`, `to`, and a generic error string.
- No stack traces or internal state are exposed in callback payloads.
- Configuration errors are aggregated and listed together (not fail-fast), so attackers can't probe one field at a time.

**Limitations**:

- If the application logs the full error object from an exception, sensitive details *may* leak via the exception message or backtrace. This is the application's responsibility.
- The RSIP version is visible in the gem metadata and Gemfile.lock, but not exposed in error messages.

**Mitigation**:

- Log only the error message, not the full exception object.
- Do not expose raw Exception#backtrace to the network or logs.

## Out-of-Scope: What the Agent Does NOT Protect

1. **Confidentiality of SIP messages in transit**: The Agent does not mandate an encrypted
   transport. Using UDP or plain TCP means messages are unencrypted on the wire. Configure
   `transport.protocols = %i[wss]` to require WebSocket Secure, or use `RSIP::Transport::TLS` for SIP
   over TLS.

2. **Authentication of the SIP proxy**: Over WSS, hostname and certificate verification are whatever
   Async::WebSocket provides; the Agent adds nothing. `RSIP::Transport::TLS` is stricter: its default
   `OpenSSL::SSL::SSLContext` uses `VERIFY_PEER` and runs `post_connection_check` against the target
   host after the handshake. That default is only as good as the context you pass, so a supplied
   `:ssl_context` with `VERIFY_NONE`, or a `:connector` lambda (which bypasses SSL wrapping entirely),
   removes the protection. On any transport where verification is skipped, a man-in-the-middle proxy
   can impersonate the SIP server.

3. **Replay attack prevention**: The Agent does not implement nonce-based replay prevention. The core RSIP auth layer supports RFC 7616 digest auth (used in REGISTER), which provides nonce-based protection, but the Agent itself does not add application-level replay defense.

4. **Rate limiting**: The Agent does not implement per-peer rate limiting. Malicious peers can flood the Agent with INVITE or MESSAGE requests; the transaction layer queues them, but they consume memory. Applications must implement rate limiting if needed.

5. **Resource exhaustion**:
   - Creating many concurrent dialogs (one per INVITE) can exhaust memory.
   - Creating many CRLF keep-alives (one per Flow) can exhaust file descriptors (sockets).
   - Long-running registration refresh timers can accumulate if not cleaned up.
   - Applications must monitor resource usage and implement cleanup.

6. **Denial of service via REFER/redirection**: If the SIP network sends a REFER with a malicious URI, the Agent will follow it only if the application implements REFER handling (which is not built-in). The core registrar handles REFER, but Agent does not.

7. **Cryptographic strength**: `RSIP::Auth` supports the RFC 8760 SHA-256 and SHA-512-256 algorithms
   alongside RFC 7616 MD5, and negotiates across multiple challenges. Which one is used is still the
   proxy's choice: it picks the algorithm in the challenge and the Agent answers in kind. An MD5-only
   proxy gets an MD5 response, and MD5 is not cryptographically strong. For FIPS or comparable
   requirements, verify that the proxy actually offers SHA-256.

## Verification and Testing

All security properties are verified by `/spec/agent/security_spec.rb`, which includes:

- Credential inspection tests (confirm `inspect` hides secrets)
- URI injection tests (confirm malformed/injection URIs are rejected)
- Timeout/retry limit tests (confirm DOS-prevention bounds)
- Error message tests (confirm no info leakage)
- Thread-safety tests (confirm concurrent operations are safe)
- Signal handling tests (confirm graceful shutdown)
- YAML loading tests (confirm alias/injection prevention)

## Recommendations for Production Deployment

1. **Use an encrypted transport**: set `transport.protocols = %i[wss]`, or use
   `RSIP::Transport::TLS` (`require "rsip/transport/tls"`) for SIP over TLS on port 5061.
2. **Keep certificate verification on**: leave the TLS transport's default `VERIFY_PEER` context in
   place. Never ship `VERIFY_NONE` or a bare `:connector` lambda outside tests.
3. **Restrict file permissions**: `chmod 600` on YAML config files.
4. **Monitor resource usage**: Track queue sizes, open sockets, memory usage.
5. **Implement signal handling**: Register SIGTERM and SIGINT handlers to gracefully shut down.
6. **Log securely**: Do not log full exception backtraces or credential payloads.
7. **Use secrets management**: Retrieve credentials from a vault instead of plaintext YAML if they're rotated frequently.
8. **Rate limit at app level**: Implement per-source or per-peer limits if necessary.
9. **Test failure modes**: Verify that network errors, auth failures, and timeouts are handled gracefully.

## RFC References

- **RFC 8760**: SIP Digest Access Authentication (SHA-256 and SHA-512-256 algorithms)
- **RFC 7616**: HTTP Digest Authentication (MD5 digest auth used in REGISTER, obsoleting RFC 2617)
- **RFC 3261**: SIP: Session Initiation Protocol (core state machines, auth, transaction handling)
- **RFC 5626**: SIP Outbound (keep-alive, flow handling)
- **RFC 7118**: SIP WebSocket specification (WSS transport)

---

Verify the claims above rather than trusting this section: `bundle exec rspec
spec/agent/security_spec.rb`.

## See Also

- [agent.md](agent.md) -- agent tier guide: lifecycle, callbacks, and configuration
- [transport.md](transport.md) -- transport layer setup and RFC compliance notes
- [architecture_blueprint.md](architecture_blueprint.md) -- full gem architecture reference
