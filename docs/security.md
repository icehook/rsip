# RSIP Security Model

This explanation describes the controls implemented by RSIP and the boundaries an application
must enforce. It covers the core on Ruby >= 2.7 and the optional agent tier on Ruby >= 3.3.
It is an implementation reference, not a claim of complete protection against hostile SIP traffic.

## Parsing and validation

The default parser is lenient for carrier interoperability. It accepts unknown methods, statuses,
and transports, and tolerates some malformed URI data. Percent-decoding and URI escaping are
serialization behavior, not a general input-sanitization boundary.

Use strict parsing when the application needs the supported RFC checks:

```ruby
require "rsip"

raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP 192.0.2.1;branch=z9hG4bKdoc\r\n" \
      "From: <sip:alice@example.com>;tag=a1\r\n" \
      "To: <sip:bob@example.com>\r\n" \
      "Call-ID: security-example\r\nCSeq: 1 INVITE\r\n" \
      "Content-Length: 0\r\n\r\n"
request = RSIP::Message.parse(raw, :strict => true)
request.method  # => "INVITE"
```

Strict mode checks known protocol lists and message constraints; it does not implement every
RFC requirement or an application trust policy. Unrecognized low-level parser input may return
`nil`, while `Message.parse` raises `RSIP::SIPError` when it cannot classify a message.
Malformed input in strict mode can raise `RSIP::SIPParserError`, a subclass of `SIPError`.

Agent configuration validates the AOR and outbound proxy using the core URI parser. WSS
configuration checks a `wss://` prefix. It does not validate WSS URLs as SIP URIs or prove that
a remote peer is trusted. The MESSAGE sender queues its target first; building and sending
happen when the command loop runs.

YAML configuration uses `YAML.safe_load(..., aliases: false)` and requires a mapping at the
root. Validation aggregates configuration errors. Treat error text as diagnostic data:
some errors include supplied hostnames, paths, or parser details.

## Credentials and logs

The agent, its configuration, and the SIP configuration section override `inspect` to avoid
dumping credentials. The identity configuration section also hides private-host allowlists.
These overrides do not redact arbitrary hashes, SIP messages, exception messages, or application
logs.

Credentials remain accessible through `configuration.sip.credentials` and remain in process
memory. Protect configuration files and application logs according to their contents.

Callback diagnostics also need application handling:

- `:message_failed` includes the sender exception's `message` verbatim as `:error`.
- `last_message_error` exposes the most recent sender exception.
- `handler_errors` records handler exceptions with `:event`, `:error`, `:message`, and `:time`.
- `handler_errors` is an error history, not a queue-size metric.

Redact sensitive fields before exposing these diagnostics outside the process. RSIP does not
provide a general logging-redaction service.

## Concurrency, queues, and shutdown

Agent commands, queued events, handler registration, and lifecycle flags use a mutex.
`emit` invokes handlers immediately in the calling thread. `emit_async` queues an event for
the runner thread. The same handler can therefore run concurrently if application code calls
`emit` from several threads.

Command and event queues are unbounded arrays. The loop waits for a signal or a 50 ms timeout,
then drains work. This is not a rate limit or a latency guarantee. Slow handlers and sender
callbacks block that runner. Handler exceptions are captured, but do not make the handler
non-blocking.

`Agent#stop(timeout)` signals the loop and joins the background runner when one exists.
A join timeout can expire while the thread is still alive. Stopping the agent does not close
application-owned transports or cancel an external timer scheduler.

Handle operating-system signals in application code. Arrange for a normal application thread
to call `stop`; it uses a mutex and is not a trap-safe signal handler. Close the transports
you created after the runner has stopped, and define a shutdown policy for pending work.

The core transaction registry and state machines do not add distributed locks or general
thread safety. Applications sharing them between threads must synchronize access.

## Transport confidentiality and authentication

UDP and plain TCP send SIP content without encryption. The TLS transport wraps TCP in OpenSSL.
Its default context sets `VERIFY_PEER`, sends SNI, and calls `post_connection_check(host)`.
A caller-supplied context controls trust-store and certificate settings.

When constructing a custom context, configure peer verification explicitly:

```ruby
require "rsip"
require "rsip/transport"
require "rsip/transport/tcp"
require "rsip/transport/tls"

context = OpenSSL::SSL::SSLContext.new
context.verify_mode = OpenSSL::SSL::VERIFY_PEER
context.set_params
tls = RSIP::Transport::TLS.new(:ssl_context => context)
```

A `:connector` lambda bypasses TLS socket construction entirely. It is intended for test
doubles and specialized integration; it does not add encryption.

The WebSocket transport delegates connection establishment to its async client or a supplied
factory. The agent does not add a separate certificate-validation policy to that client.
Configuring `transport.protocols` does not automatically construct sockets or connect the
agent's sender callback to them.

TCP limits buffered incomplete frames using `MAX_BUFFER_SIZE` (1 MiB). This is not a global
memory limit: complete messages are extracted before that guard, and connection pools and
other queues have their own lifetimes. The application owns connection limits and cleanup.

## Identity verification

The core identity API performs local cryptographic and certificate checks without downloading
credentials:

- `Passport.verify` requires a P-256 key and verifies the signature before accepting claims.
- `Passport.decode` only decodes structure. A decoded token is not an authenticated identity.
- `VerificationService.verify` checks the SIP Identity header, claims, signature, and supplied
certificate/trust inputs.
- `CertificateValidator` checks X.509 paths, supported extensions, TN authorization, and
supplied revocation status. SPC authorization can require an application callback.

The agent-tier `CredentialFetcher` adds HTTPS retrieval. It rejects redirects, validates
resolved addresses, rejects reserved/private destinations by default, and pins a validated
address while preserving the hostname for TLS verification. An exact hostname in
`allowed_private_hosts` changes that policy for that hostname.

Defaults include a 3 s open timeout, 5 s read timeout, 1 MiB response limit, 300 s cache TTL,
and a cache capacity of 1,024 entries. Revocation policy defaults to `:hard_fail`.
`:soft_fail` and `:disabled` deliberately change the treatment of unavailable status.
The application supplies trust anchors and decides what a failed verification means for a call.

These identity controls do not authenticate every SIP header, prevent every replay, or make
an arbitrary peer trustworthy. Digest authentication and PASSporT validation serve different
purposes; neither is an application-wide authorization system.

## Application responsibilities

Define limits and policies for the deployment's actual traffic:

- Admission control, per-peer rate limits, connection limits, and message-size limits.
- Authorization for methods, redirects, REFER targets, and caller-provided routing data.
- Trust stores, certificate refresh, revocation policy, and credential access.
- Timer ownership, duplicate handling, persistence, and recovery after a worker fails.
- Redaction and retention for logs, CDRs, SIP traces, and exception histories.
- Shutdown and cleanup of sockets, timers, background threads, and external clients.

RSIP does not automatically follow REFER, operate a media pipeline, or implement a complete
proxy/registrar authorization policy. The in-memory registrar processes REGISTER bindings;
it is not a REFER service.

## Verification

The tests cover specific implemented properties, not the absence of all vulnerabilities:

```shell
bundle exec rspec spec/agent/security_spec.rb spec/agent/configuration_spec.rb
bundle exec rspec spec/lib/rsip/transport/tcp_spec.rb spec/lib/rsip/transport/tls_spec.rb
bundle exec rspec spec/lib/rsip/auth/identity
bundle exec rspec spec/lib/rsip/agent/identity/credential_fetcher_spec.rb
```

Agent tests require Ruby >= 3.3. Live transport tests require local socket access.

## See Also

- [Agent guide](agent.md) for lifecycle and callback contracts
- [Transport guide](transport.md) for connection setup and framing
- [Infrastructure companions](infrastructure_companions.md) for ownership and persistence
- [RFC index](rfc_index.md) for implemented sections and known deviations
