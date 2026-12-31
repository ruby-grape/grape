# Grape route throughput by version

Generated: 2026-12-31 08:29:08 CET  
Ruby: ruby 4.1.0 (2026-12-25 revision 149c31e378) +PRISM [arm64-darwin27]  
Host: Darwin 27.3.0 arm64  
JIT modes benched: No JIT, YJIT, ZJIT

Single-threaded `Benchmark.ips`, 2s warmup + 5s measure. Each route shape has an independent table, so a static-route fast path cannot be mistaken for general request throughput. Released versions are benched once per Ruby and carried over; each run benches `master` again. Reproduce with `ruby benchmark/version_throughput/run.rb`.

## Static route

`GET /api/v1/hello` against one literal, path-versioned route.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 74,726 | 13.38 | — | — | 155,235 | 6.44 | — | — | +107.7% | 169,071 | 5.91 | — | — | +126.3% |
| 4.0.5 | 138,448 | 7.22 | +85.3% | +85.3% | 280,850 | 3.56 | +80.9% | +80.9% | +102.9% | 297,985 | 3.36 | +76.2% | +76.2% | +115.2% |
| 4.1.4 | 212,174 | 4.71 | +53.3% | +183.9% | 479,486 | 2.09 | +70.7% | +208.9% | +126.0% | 630,479 | 1.59 | +111.6% | +272.9% | +197.2% |
| 4.2.5 | 223,431 | 4.48 | +5.3% | +199.0% | 495,566 | 2.02 | +3.4% | +219.2% | +121.8% | 642,841 | 1.56 | +2.0% | +280.2% | +187.7% |
| 4.3.1 | 221,640 | 4.51 | -0.8% | +196.6% | 494,321 | 2.02 | -0.3% | +218.4% | +123.0% | 650,270 | 1.54 | +1.2% | +284.6% | +193.4% |
| master | 226,931 | 4.41 | +2.4% | +203.7% | 491,785 | 2.03 | -0.5% | +216.8% | +116.7% | 633,713 | 1.58 | -2.5% | +274.8% | +179.3% |

Over time, 3.3.9 → master: **+203.7%** without a JIT, **+216.8%** with YJIT, **+274.8%** with ZJIT.

## Parameterized route

`GET /api/v1/hello/42` against a path-versioned `get '/hello/:id'` route.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 70,380 | 14.21 | — | — | 140,505 | 7.12 | — | — | +99.6% | 150,495 | 6.64 | — | — | +113.8% |
| 4.0.5 | 123,243 | 8.11 | +75.1% | +75.1% | 245,653 | 4.07 | +74.8% | +74.8% | +99.3% | 267,111 | 3.74 | +77.5% | +77.5% | +116.7% |
| 4.1.4 | 168,165 | 5.95 | +36.5% | +138.9% | 348,716 | 2.87 | +42.0% | +148.2% | +107.4% | 415,897 | 2.40 | +55.7% | +176.4% | +147.3% |
| 4.2.5 | 181,526 | 5.51 | +7.9% | +157.9% | 371,621 | 2.69 | +6.6% | +164.5% | +104.7% | 440,548 | 2.27 | +5.9% | +192.7% | +142.7% |
| 4.3.1 | 178,372 | 5.61 | -1.7% | +153.4% | 355,906 | 2.81 | -4.2% | +153.3% | +99.5% | 438,853 | 2.28 | -0.4% | +191.6% | +146.0% |
| master | 178,490 | 5.60 | +0.1% | +153.6% | 374,314 | 2.67 | +5.2% | +166.4% | +109.7% | 428,784 | 2.33 | -2.3% | +184.9% | +140.2% |

Over time, 3.3.9 → master: **+153.6%** without a JIT, **+166.4%** with YJIT, **+184.9%** with ZJIT.

## Many static routes

`GET /api/v1/resource199`, the last of 200 literal, path-versioned routes.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 13,352 | 74.89 | — | — | 16,782 | 59.59 | — | — | +25.7% | 17,124 | 58.40 | — | — | +28.2% |
| 4.0.5 | 17,564 | 56.93 | +31.5% | +31.5% | 21,287 | 46.98 | +26.8% | +26.8% | +21.2% | 21,428 | 46.67 | +25.1% | +25.1% | +22.0% |
| 4.1.4 | 218,088 | 4.59 | +1141.7% | +1533.3% | 458,404 | 2.18 | +2053.4% | +2631.5% | +110.2% | 610,522 | 1.64 | +2749.2% | +3465.3% | +179.9% |
| 4.2.5 | 221,304 | 4.52 | +1.5% | +1557.4% | 487,213 | 2.05 | +6.3% | +2803.2% | +120.2% | 623,827 | 1.60 | +2.2% | +3543.0% | +181.9% |
| 4.3.1 | 218,369 | 4.58 | -1.3% | +1535.5% | 471,260 | 2.12 | -3.3% | +2708.1% | +115.8% | 633,840 | 1.58 | +1.6% | +3601.5% | +190.3% |
| master | 227,062 | 4.40 | +4.0% | +1600.6% | 472,604 | 2.12 | +0.3% | +2716.1% | +108.1% | 628,213 | 1.59 | -0.9% | +3568.6% | +176.7% |

Over time, 3.3.9 → master: **+1600.6%** without a JIT, **+2716.1%** with YJIT, **+3568.6%** with ZJIT.

## Many parameterized routes

`GET /api/v1/resource199/42`, the last of 200 path-versioned `get '/resourceN/:id'` routes.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 11,495 | 87.00 | — | — | 14,014 | 71.36 | — | — | +21.9% | 14,108 | 70.88 | — | — | +22.7% |
| 4.0.5 | 14,477 | 69.08 | +25.9% | +25.9% | 17,132 | 58.37 | +22.2% | +22.2% | +18.3% | 17,290 | 57.84 | +22.5% | +22.5% | +19.4% |
| 4.1.4 | 149,089 | 6.71 | +929.8% | +1197.0% | 306,414 | 3.26 | +1688.6% | +2086.5% | +105.5% | 353,234 | 2.83 | +1943.0% | +2403.7% | +136.9% |
| 4.2.5 | 162,617 | 6.15 | +9.1% | +1314.7% | 324,933 | 3.08 | +6.0% | +2218.6% | +99.8% | 364,144 | 2.75 | +3.1% | +2481.0% | +123.9% |
| 4.3.1 | 159,409 | 6.27 | -2.0% | +1286.8% | 314,331 | 3.18 | -3.3% | +2143.0% | +97.2% | 354,140 | 2.82 | -2.7% | +2410.1% | +122.2% |
| master | 161,455 | 6.19 | +1.3% | +1304.6% | 313,325 | 3.19 | -0.3% | +2135.8% | +94.1% | 366,190 | 2.73 | +3.4% | +2495.5% | +126.8% |

Over time, 3.3.9 → master: **+1304.6%** without a JIT, **+2135.8%** with YJIT, **+2495.5%** with ZJIT.

## Configuration

`Grape.config` as `bench.rb` read it on every pass, after `app.rb` turned `lint` and `instrumentation` off. A version benched before the configuration was recorded shows none.

| Setting | 3.3.9 | 4.0.5 | 4.1.4 | 4.2.5 | 4.3.1 | master |
| --- | --- | --- | --- | --- | --- | --- |
| param_builder | `:hash_with_indifferent_access` | `:hash_with_indifferent_access` | `:hash_with_indifferent_access` | `:hash_with_indifferent_access` | `:hash_with_indifferent_access` | `:hash_with_indifferent_access` |
| lint | `false` | `false` | `false` | `false` | `false` | `false` |
| warn_on_helper_overrides | `false` | `false` | `false` | `false` | `false` | `false` |
| raise_rendering_errors | — | `false` | `false` | `false` | `false` | `false` |
| raise_rescue_handler_errors | — | — | `false` | `false` | `false` | `false` |
| allow_undeclared_params | — | — | — | `true` | `true` | `true` |
| instrumentation | — | — | — | `false` | `false` | `false` |

**Notifications.** Nothing in the benchmark subscribes to Grape's notifications. A version with the `instrumentation` setting, from 4.2.0, runs with it off and publishes none. A version without it, every release before 4.2.0, still asks ActiveSupport whether anyone listens before each one, and that question is part of its row's time.

## Dependencies

The gems each version ran against, recorded by `bench.rb` on every pass. A version in bold differs from `master`'s; a newer json or rack moves throughput too, so check this table before reading a delta as Grape's. A version benched before gems were recorded shows none.

| Gem | 3.3.9 | 4.0.5 | 4.1.4 | 4.2.5 | 4.3.1 | master |
| --- | --- | --- | --- | --- | --- | --- |
| activesupport | 8.1.4.1 | 8.1.4.1 | 8.1.4.1 | 8.1.4.1 | 8.1.4.1 | 8.1.4.1 |
| base64 | 0.3.0 | 0.3.0 | 0.3.0 | 0.3.0 | 0.3.0 | 0.3.0 |
| benchmark-ips | 2.15.1 | 2.15.1 | 2.15.1 | 2.15.1 | 2.15.1 | 2.15.1 |
| bigdecimal | 4.1.4 | 4.1.4 | 4.1.4 | 4.1.4 | 4.1.4 | 4.1.4 |
| bundler | 4.1.4 | 4.1.4 | 4.1.4 | 4.1.4 | 4.1.4 | 4.1.4 |
| concurrent-ruby | 1.3.8 | 1.3.8 | 1.3.8 | 1.3.8 | 1.3.8 | 1.3.8 |
| connection_pool | 3.0.3 | 3.0.3 | 3.0.3 | 3.0.3 | 3.0.3 | 3.0.3 |
| did_you_mean | 2.0.0 | 2.0.0 | 2.0.0 | 2.0.0 | 2.0.0 | 2.0.0 |
| drb | 2.3.2 | 2.3.2 | 2.3.2 | 2.3.2 | 2.3.2 | 2.3.2 |
| dry-configurable | 1.4.1 | 1.4.1 | 1.4.1 | 1.4.1 | 1.4.1 | 1.4.1 |
| dry-core | 1.2.0 | 1.2.0 | 1.2.0 | 1.2.0 | 1.2.0 | 1.2.0 |
| dry-inflector | 1.3.1 | 1.3.1 | 1.3.1 | 1.3.1 | 1.3.1 | 1.3.1 |
| dry-logic | 1.6.1 | 1.6.1 | 1.6.1 | 1.6.1 | 1.6.1 | 1.6.1 |
| dry-types | 1.9.2 | 1.9.2 | 1.9.2 | 1.9.2 | 1.9.2 | 1.9.2 |
| i18n | 1.15.2 | 1.15.2 | 1.15.2 | 1.15.2 | 1.15.2 | 1.15.2 |
| json | 3.3.2 | 3.3.2 | 3.3.2 | 3.3.2 | 3.3.2 | 3.3.2 |
| logger | 1.7.0 | 1.7.0 | 1.7.0 | 1.7.0 | 1.7.0 | 1.7.0 |
| minitest | 6.1.0 | 6.1.0 | 6.1.0 | 6.1.0 | 6.1.0 | 6.1.0 |
| mustermann | 4.0.1 | 4.0.1 | 4.0.1 | 4.0.1 | 4.0.1 | 4.0.1 |
| prism | 2.3.0 | 2.3.0 | 2.3.0 | 2.3.0 | 2.3.0 | 2.3.0 |
| rack | 3.2.9 | 3.2.9 | 3.2.9 | 3.2.9 | 3.2.9 | 3.2.9 |
| securerandom | 0.4.1 | 0.4.1 | 0.4.1 | 0.4.1 | 0.4.1 | 0.4.1 |
| tzinfo | 2.0.6 | 2.0.6 | 2.0.6 | 2.0.6 | 2.0.6 | 2.0.6 |
| uri | 1.1.4 | 1.1.4 | 1.1.4 | 1.1.4 | 1.1.4 | 1.1.4 |
| zeitwerk | 2.8.4 | 2.8.4 | 2.8.4 | 2.8.4 | 2.8.4 | 2.8.4 |

## Notes
- All versions exercise the same route-shape APIs, kept stable in `app.rb`.
- `vs prev` compares throughput against the previous benched version and `vs <first>` against the oldest one in the same table; read those columns for improvement over time.
- Compare a route shape across versions, not i/s across route shapes: a change that speeds up one shape, such as a lookup for literal paths, need not move the others.
- Results are noisy at this scale (±5-8%); rerun if a number looks off.
- `<JIT> speedup` is that JIT's throughput against the No JIT pass on the same row.
- JIT passes use `ruby --yjit` and `ruby --zjit`; every pass shares the same Ruby binary. Only one JIT can be enabled at a time, so each gets its own pass.
