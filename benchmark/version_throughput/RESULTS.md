# Grape route throughput by version

Generated: 2026-12-13 13:45:37 CET  
Ruby: ruby 4.0.10 (2026-11-19 revision a704b7cd95) +PRISM [arm64-darwin27]  
Host: Darwin 27.2.0 arm64  
JIT modes benched: No JIT, YJIT, ZJIT

Single-threaded `Benchmark.ips`, 2s warmup + 5s measure. Each route shape has an independent table, so a static-route fast path cannot be mistaken for general request throughput. Released versions are benched once per Ruby and carried over; each run benches `master` again. Reproduce with `ruby benchmark/version_throughput/run.rb`.

## Static route

`GET /api/v1/hello` against one literal, path-versioned route.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.5 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.5 | 68,636 | 14.57 | — | — | 139,338 | 7.18 | — | — | +103.0% | 84,632 | 11.82 | — | — | +23.3% |
| 4.0.1 | 122,054 | 8.19 | +77.8% | +77.8% | 226,185 | 4.42 | +62.3% | +62.3% | +85.3% | 149,066 | 6.71 | +76.1% | +76.1% | +22.1% |
| 4.1.0 | 198,219 | 5.04 | +62.4% | +188.8% | 414,059 | 2.42 | +83.1% | +197.2% | +108.9% | 318,469 | 3.14 | +113.6% | +276.3% | +60.7% |
| master | 219,407 | 4.56 | +10.7% | +219.7% | 487,254 | 2.05 | +17.7% | +249.7% | +122.1% | 338,011 | 2.96 | +6.1% | +299.4% | +54.1% |

Over time, 3.3.5 → master: **+219.7%** without a JIT, **+249.7%** with YJIT, **+299.4%** with ZJIT.

## Parameterized route

`GET /api/v1/hello/42` against a path-versioned `get '/hello/:id'` route.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.5 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.5 | 64,107 | 15.60 | — | — | 126,820 | 7.89 | — | — | +97.8% | 80,326 | 12.45 | — | — | +25.3% |
| 4.0.1 | 110,256 | 9.07 | +72.0% | +72.0% | 210,280 | 4.76 | +65.8% | +65.8% | +90.7% | 140,234 | 7.13 | +74.6% | +74.6% | +27.2% |
| 4.1.0 | 157,055 | 6.37 | +42.4% | +145.0% | 307,272 | 3.25 | +46.1% | +142.3% | +95.6% | 230,826 | 4.33 | +64.6% | +187.4% | +47.0% |
| master | 176,582 | 5.66 | +12.4% | +175.4% | 350,239 | 2.86 | +14.0% | +176.2% | +98.3% | 258,423 | 3.87 | +12.0% | +221.7% | +46.3% |

Over time, 3.3.5 → master: **+175.4%** without a JIT, **+176.2%** with YJIT, **+221.7%** with ZJIT.

## Many static routes

`GET /api/v1/resource199`, the last of 200 literal, path-versioned routes.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.5 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.5 | 12,958 | 77.17 | — | — | 15,072 | 66.35 | — | — | +16.3% | 13,584 | 73.61 | — | — | +4.8% |
| 4.0.1 | 16,842 | 59.38 | +30.0% | +30.0% | 19,184 | 52.13 | +27.3% | +27.3% | +13.9% | 18,141 | 55.12 | +33.5% | +33.5% | +7.7% |
| 4.1.0 | 201,191 | 4.97 | +1094.6% | +1452.6% | 437,315 | 2.29 | +2179.5% | +2801.5% | +117.4% | 294,232 | 3.40 | +1521.9% | +2066.0% | +46.2% |
| master | 209,405 | 4.78 | +4.1% | +1516.0% | 464,303 | 2.15 | +6.2% | +2980.5% | +121.7% | 329,693 | 3.03 | +12.1% | +2327.0% | +57.4% |

Over time, 3.3.5 → master: **+1516.0%** without a JIT, **+2980.5%** with YJIT, **+2327.0%** with ZJIT.

## Many parameterized routes

`GET /api/v1/resource199/42`, the last of 200 path-versioned `get '/resourceN/:id'` routes.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT (i/s) | μs/req | vs prev | vs 3.3.5 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.5 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.5 | 11,415 | 87.61 | — | — | 13,051 | 76.62 | — | — | +14.3% | 11,967 | 83.56 | — | — | +4.8% |
| 4.0.1 | 14,162 | 70.61 | +24.1% | +24.1% | 15,816 | 63.23 | +21.2% | +21.2% | +11.7% | 15,101 | 66.22 | +26.2% | +26.2% | +6.6% |
| 4.1.0 | 142,194 | 7.03 | +904.1% | +1145.7% | 260,853 | 3.83 | +1549.3% | +1898.7% | +83.4% | 192,769 | 5.19 | +1176.5% | +1510.8% | +35.6% |
| master | 157,317 | 6.36 | +10.6% | +1278.2% | 303,273 | 3.30 | +16.3% | +2223.8% | +92.8% | 213,564 | 4.68 | +10.8% | +1684.6% | +35.8% |

Over time, 3.3.5 → master: **+1278.2%** without a JIT, **+2223.8%** with YJIT, **+1684.6%** with ZJIT.

## Dependencies

The gems each version ran against, recorded by `bench.rb` on every pass. A version in bold differs from `master`'s; a newer json or rack moves throughput too, so check this table before reading a delta as Grape's. A version benched before gems were recorded shows none.

| Gem | master |
| --- | --- |
| activesupport | 8.1.3.1 |
| base64 | 0.3.0 |
| benchmark-ips | 2.15.1 |
| bigdecimal | 4.1.3 |
| bundler | 4.0.20 |
| concurrent-ruby | 1.3.8 |
| connection_pool | 3.0.2 |
| drb | 2.2.3 |
| dry-configurable | 1.4.0 |
| dry-core | 1.2.0 |
| dry-inflector | 1.3.1 |
| dry-logic | 1.6.0 |
| dry-types | 1.9.1 |
| i18n | 1.15.2 |
| json | 3.0.2 |
| logger | 1.7.0 |
| minitest | 6.0.6 |
| mustermann | 4.0.0 |
| prism | 1.9.0 |
| rack | 3.2.7 |
| securerandom | 0.4.1 |
| tzinfo | 2.0.6 |
| uri | 1.1.1 |
| zeitwerk | 2.8.3 |

## Notes
- All versions exercise the same route-shape APIs, kept stable in `app.rb`.
- `vs prev` compares throughput against the previous benched version and `vs <first>` against the oldest one in the same table; read those columns for improvement over time.
- Compare a route shape across versions, not i/s across route shapes: a change that speeds up one shape, such as a lookup for literal paths, need not move the others.
- Results are noisy at this scale (±5-8%); rerun if a number looks off.
- `<JIT> speedup` is that JIT's throughput against the No JIT pass on the same row.
- JIT passes use `ruby --yjit` and `ruby --zjit`; every pass shares the same Ruby binary. Only one JIT can be enabled at a time, so each gets its own pass.
