# Benchmarking

This how-to guide explains how to run the checked-in RSIP benchmark and interpret its output.
It also preserves a small historical comparison whose original harness is no longer present.

## Run the current benchmark

Install the gem's dependencies, then run from the repository root:

```shell
bundle install
bundle exec ruby perf/bm.rb
```

For a Ruby build with YJIT available:

```shell
RUBY_YJIT_ENABLE=1 bundle exec ruby perf/bm.rb
```

For JRuby, use a bundle installed for that runtime:

```shell
jruby -S bundle install
jruby -S bundle exec ruby perf/bm.rb
```

The script requires RSIP, stdlib `benchmark`, and `spec/support/blueprints.rb`. RSIP's runtime
dependencies must be installed. It does not need RSpec merely to load the message fixtures.

## Workloads and output

`perf/bm.rb` currently runs four fixed workloads:

| Label | Iterations | Operation |
| --- | --- | --- |
| `parsing 100000 invites` | 100,000 | Parse the `INVITE` fixture, including its SDP body |
| `build 1000000 responses` | 1,000,000 | Call `build_sip_response(1000)` on a parsed request |
| `parse 1000000 sip_uris` | 1,000,000 | Parse a URI with routing parameters |
| `regenerate 1000000 sip_uris` | 1,000,000 | Replace the username and merge URI parameters |

The response workload uses the literal status code `1000`. It exercises lenient response
construction, not a standard SIP response code or a set of response classes.

Ruby's `Benchmark.bm` prints user CPU time, system CPU time, total CPU time, and elapsed
wall-clock time. It does not print operations per second, a runtime header, or per-header
access measurements. For throughput, divide the workload's iteration count by elapsed time.

There is no `N` environment-variable override in the checked-in script. To change iteration
counts for an investigation, make that adjustment explicitly in a separate experimental copy
and record it with the results.

## Record a reproducible run

Capture the following alongside output:

- Git commit and whether the working tree contains changes.
- Ruby engine, version, build options, and whether YJIT is active.
- Dependency versions and the bundle used for that runtime.
- CPU, operating system, workload iteration counts, and background load.
- Several repetitions, including the policy for warmup and outliers.

Run `ruby -v` or `jruby -v` explicitly; the benchmark does not capture it for you.
Compare the same source revision, fixtures, and dependency set. A Ruby version that loads
RSIP successfully is not automatically validated for every optional transport or agent feature.

## Historical comparison

Earlier documentation recorded these rates on an Intel Core Ultra 9 285H running Arch Linux.
The recorded runtimes were CRuby 3.4.8, CRuby 3.4.8 with YJIT, and JRuby 9.4.12.0.

The original source revision and expanded benchmark harness were not recorded here. These
figures are historical context, not measurements of the current release. The current
`perf/bm.rb` does not reproduce the per-operation rows below.

| Historical operation | CRuby | YJIT | JRuby |
| --- | --- | --- | --- |
| Parse INVITE with SDP | 234/s | 322/s | 875/s |
| Read cached method | 13.9M/s | 29.2M/s | 5.3M/s |
| Parse numeric routing URI | 155K/s | 190K/s | 148K/s |
| Regenerate user and params | 88K/s | 125K/s | 46K/s |
| Build 200 OK | 120K/s | 180K/s | 132K/s |
| Read routing number | 5.3M/s | 8.6M/s | 1.3M/s |

Do not infer the cause of a runtime difference from this table alone. Separate profiling is
needed to attribute time to regexes, allocation, garbage collection, or JIT behavior.
The measurements also do not establish production call capacity or broker/network latency.

## See Also

- [README development commands](../README.md#development)
- [Parser architecture](architecture_blueprint.md#32-rsipmessageparser------regex-parser-module)
- [RFC coverage](rfc_index.md) for protocol behavior that a throughput number does not establish
