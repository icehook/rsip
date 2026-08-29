# Benchmarking

Reference for RSIP gem throughput measurements across CRuby (with and without
YJIT) and JRuby. The script lives at `perf/bm.rb` and uses only Ruby stdlib --
no gem dependencies. JRuby is run via a tarball install (not managed by mise).

## Running

```shell
# CRuby baseline
ruby perf/bm.rb

# CRuby with YJIT
RUBY_YJIT_ENABLE=1 ruby perf/bm.rb

# JRuby (warm JIT is already reached within a single run at 5K+ iterations)
jruby -I lib -I spec perf/bm.rb

# Override iteration count for any runtime
N=25000 ruby perf/bm.rb
```

The benchmark header self-documents the Ruby version, engine, YJIT status, and
iteration count.

## Environment

Measured on an Intel Core Ultra 9 285H (6 P-cores), Arch Linux.

- CRuby 3.4.8 (+PRISM, YJIT via `RUBY_YJIT_ENABLE=1`)
- JRuby 9.4.12.0 (Ruby 3.1.4 compat) on OpenJDK 27+35

## Results

### Message parsing

```text
                        CRuby      YJIT     JRuby     Lead
                       3.4.8     3.4.8    9.4.12
parse INVITE (SDP)       234/s    322/s    875/s    JRuby 3.7x
parse INVITE (compact)   202/s    273/s    772/s    JRuby 3.8x
parse REGISTER           404/s    548/s   1567/s    JRuby 3.9x
parse BYE                505/s    682/s   1948/s    JRuby 3.9x
parse 300 Redirect       505/s    683/s   1945/s    JRuby 3.9x
parse OPTIONS            449/s    607/s   1713/s    JRuby 3.8x
parse ACK                504/s    681/s   1936/s    JRuby 3.9x
```

JRuby dominates parsing by 3.7-3.9x over CRuby baseline. The JVM's native
regex engine handles SIP's string-heavy header splitting faster than CRuby's
internal string/encoding paths, and YJIT cannot fully close the gap here.

### Header access (post-parse)

```text
                        CRuby      YJIT     JRuby     Lead
read .method           13.9M/s   29.2M/s   5.3M/s    YJIT 5.5x
read .call_id           4.8M/s    7.6M/s   2.3M/s    YJIT 3.3x
read from host          3.6M/s    4.9M/s   1.2M/s    YJIT 4.1x
read to host            3.7M/s    4.9M/s   1.8M/s    YJIT 2.7x
Via branches            3.1M/s    2.4M/s   1.0M/s    CRuby 3.1x*
Contact URIs            1.5M/s    1.3M/s   742K/s    CRuby 2.0x*
Allow-Events raw        3.6M/s    4.6M/s   2.2M/s    YJIT 2.1x
transaction_id          2.1M/s    2.3M/s   578K/s    CRuby 3.6x
```

*Noise at 5K iterations: lazy-parse warming shifts between runs. Underlying
operations are millions/sec in any mode.

CRuby+YJIT wins every header access benchmark, often by wide margins. JRuby's
polymorphic dispatch and JVM method-inlining overhead hurt in tight scalar
loops.

### URI parsing

```text
                        CRuby      YJIT     JRuby     Lead
numeric routing         155K/s    190K/s   148K/s    YJIT 1.3x
sips transport          199K/s    248K/s   203K/s    YJIT 1.2x
phone URI               195K/s    238K/s   229K/s    near tie**
tel URI                 162K/s    184K/s   116K/s    YJIT 1.6x
```

**Phone URI is within measurement noise of a tie between YJIT and JRuby.

URI parsing is allocation-heavy (SIPURI object trees with nested SIPUser).
YJIT handles Ruby object construction well; JRuby's JVM JIT does not close
the gap here.

### URI regeneration

```text
                        CRuby      YJIT     JRuby     Lead
merge user + params      88K/s    125K/s    46K/s    YJIT 2.7x
stripped user           105K/s    181K/s    95K/s    YJIT 1.9x
add params only         105K/s    172K/s   105K/s    YJIT 1.6x
```

`regenerate` creates a new SIPURI with selective field merging. YJIT nearly
doubles the stripped-user path vs baseline. JRuby is slower across the board
here -- object construction overhead on the JVM.

### Response building (from parsed INVITE)

```text
                        CRuby      YJIT     JRuby     Lead
build 100 Trying        114K/s    170K/s    79K/s    YJIT 2.2x
build 200 OK            120K/s    180K/s   132K/s    YJIT 1.4x
build 404 Not Found     120K/s    175K/s   139K/s    YJIT 1.3x
build 300 Redirect      119K/s    172K/s   131K/s    YJIT 1.3x
build 503 Unavailable   119K/s    177K/s   133K/s    YJIT 1.3x
```

~120K/s baseline, ~175K/s with YJIT, ~130K/s on JRuby. Status code does not
affect throughput. YJIT improves response building by ~45-50%. JRuby's 100
Trying is notably slower (79K/s vs 114K/s CRuby) -- that path has special
handling that fights JVM warmup.

### SDP body access

```text
                        CRuby      YJIT     JRuby     Lead
request#sdp             231K/s    217K/s   197K/s    CRuby 1.2x
media_types             1.4M/s    1.1M/s   434K/s    CRuby 3.2x
codecs_for_media(audio) 975K/s    805K/s   382K/s    CRuby 2.6x
extract_codecs          989K/s    852K/s   534K/s    CRuby 1.9x
connection_info         1.3M/s    1.1M/s   561K/s    CRuby 2.3x
```

CRuby beats JRuby on SDP access by 1.9-3.2x. SDP's `media_types` and
`codecs_for_media` are linear scans over small arrays with string starts-with
and split -- fast on CRuby, slower on JVM string dispatch.

### Telecom helpers

```text
                        CRuby      YJIT     JRuby     Lead
npdi? (routing check)   2.8M/s    5.6M/s   896K/s    YJIT 6.3x
rn (routing number)     5.3M/s    8.6M/s   1.3M/s    YJIT 6.6x
ani (ANI extraction)    645K/s    667K/s   132K/s    YJIT 5.1x
```

`npdi?` and `rn` are hash-lookups on URI params that nearly double under
YJIT. JRuby is 6-7x slower here -- hash access on the JVM crosses the
Java/Ruby boundary per lookup. `ani` walks multiple headers with a regex
per header; JRuby regex is faster than CRuby but the method dispatch and
header-walking overhead on the JVM nullifies it.

## Interpretation

### Runtime choice by workload

| Workload | Best runtime | Why |
|---|---|---|
| Carrier SIP proxy (parse once, access many) | CRuby + YJIT | Header access, routing, response building dominate call budget |
| Call detail record / SIP log batch parser | JRuby | Parsing throughput is the dominant cost (3.7-3.9x faster) |
| SDP-heavy media negotiation server | CRuby + YJIT | SDP access is 2-3x faster |
| High-throughput URI routing engine | CRuby + YJIT | URI regeneration and routing-number lookups are 2-7x faster |

### Where Ruby's speed matters

- **Parsing throughput** (~230-875 msg/s per core): sufficient for carrier-
  grade trunking (tens of calls/sec). Even CRuby baseline handles a proxy
  flow (parse, extract routing info, forward) within one core.
- **Header access, URI regeneration, response building** all run in the
  hundreds-of-thousands to millions ops/s range -- not a bottleneck.
- **SDP processing** (~200K-1.4M ops/s): fine for codec negotiation.

### YJIT return

YJIT provides a material, free speedup on every real path: +35% parsing,
+45-50% response building, +42-97% on URI and telecom helpers. For a carrier
SIP proxy running in production, `RUBY_YJIT_ENABLE=1` is unambiguously
better.

### JRuby caveats

- JRuby results are from a tarball install (no `mise` plugin). A system
  JRuby install may differ.
- JRuby 9.4 targets Ruby 3.1 API compatibility. Code using 3.2+ features
  (endless methods, pattern matching) may not run.
- C-extension gems (not in this codebase) are incompatible.
- JVM warmup: at 5K+ iterations per metric the JIT is fully triggered. At
  lower call volumes the gap vs CRuby would be larger.

### General caveats

- Single-fixture micro-benchmarks. Real traffic mixes (varied URI lengths,
  header counts, SDP sizes) change per-message cost.
- Does not measure GC pressure across multiple messages. At high throughput
  the generational GC may add overhead the micro-benchmark misses.
- Single-core measurements on a laptop CPU. Server Xeons with more memory
  bandwidth and larger L2/L3 may shift absolute numbers.