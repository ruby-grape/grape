# Grape route throughput by version

Generated: 2026-12-25 17:29:03 CET  
Ruby: ruby 4.0.10 (2026-11-19 revision a704b7cd95) +PRISM [arm64-darwin27]  
Host: Darwin 27.2.0 arm64  
JIT modes benched: No JIT, YJIT, ZJIT

Single-threaded `Benchmark.ips`, 2s warmup + 5s measure. Each route shape has an independent table, so a static-route fast path cannot be mistaken for general request throughput. Released versions are benched once per Ruby and carried over; each run benches `master` again. Reproduce with `ruby benchmark/version_throughput/run.rb`.

## Static route

`GET /api/v1/hello` against one literal, path-versioned route.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 70,573 | 14.17 | — | — | 145,886 | 6.85 | — | — | +106.7% | 90,221 | 11.08 | — | — | +27.8% |
| 4.0.5 | 127,663 | 7.83 | +80.9% | +80.9% | 236,880 | 4.22 | +62.4% | +62.4% | +85.6% | 163,240 | 6.13 | +80.9% | +80.9% | +27.9% |
| 4.1.4 | 196,860 | 5.08 | +54.2% | +178.9% | 450,513 | 2.22 | +90.2% | +208.8% | +128.8% | 320,007 | 3.12 | +96.0% | +254.7% | +62.6% |
| 4.2.5 | 211,170 | 4.74 | +7.3% | +199.2% | 439,363 | 2.28 | -2.5% | +201.2% | +108.1% | 323,537 | 3.09 | +1.1% | +258.6% | +53.2% |
| 4.3.1 | 211,900 | 4.72 | +0.3% | +200.3% | 451,165 | 2.22 | +2.7% | +209.3% | +112.9% | 323,045 | 3.10 | -0.2% | +258.1% | +52.5% |
| master | 214,513 | 4.66 | +1.2% | +204.0% | 461,837 | 2.17 | +2.4% | +216.6% | +115.3% | 327,126 | 3.06 | +1.3% | +262.6% | +52.5% |

Over time, 3.3.9 → master: **+204.0%** without a JIT, **+216.6%** with YJIT, **+262.6%** with ZJIT.

## Parameterized route

`GET /api/v1/hello/42` against a path-versioned `get '/hello/:id'` route.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 67,534 | 14.81 | — | — | 133,397 | 7.50 | — | — | +97.5% | 86,349 | 11.58 | — | — | +27.9% |
| 4.0.5 | 113,869 | 8.78 | +68.6% | +68.6% | 220,498 | 4.54 | +65.3% | +65.3% | +93.6% | 150,361 | 6.65 | +74.1% | +74.1% | +32.0% |
| 4.1.4 | 165,768 | 6.03 | +45.6% | +145.5% | 336,435 | 2.97 | +52.6% | +152.2% | +103.0% | 237,711 | 4.21 | +58.1% | +175.3% | +43.4% |
| 4.2.5 | 167,706 | 5.96 | +1.2% | +148.3% | 342,387 | 2.92 | +1.8% | +156.7% | +104.2% | 255,166 | 3.92 | +7.3% | +195.5% | +52.2% |
| 4.3.1 | 165,866 | 6.03 | -1.1% | +145.6% | 339,768 | 2.94 | -0.8% | +154.7% | +104.8% | 253,148 | 3.95 | -0.8% | +193.2% | +52.6% |
| master | 165,692 | 6.04 | -0.1% | +145.3% | 343,475 | 2.91 | +1.1% | +157.5% | +107.3% | 246,118 | 4.06 | -2.8% | +185.0% | +48.5% |

Over time, 3.3.9 → master: **+145.3%** without a JIT, **+157.5%** with YJIT, **+185.0%** with ZJIT.

## Many static routes

`GET /api/v1/resource199`, the last of 200 literal, path-versioned routes.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 13,607 | 73.49 | — | — | 15,446 | 64.74 | — | — | +13.5% | 14,179 | 70.53 | — | — | +4.2% |
| 4.0.5 | 17,082 | 58.54 | +25.5% | +25.5% | 19,514 | 51.24 | +26.3% | +26.3% | +14.2% | 18,372 | 54.43 | +29.6% | +29.6% | +7.5% |
| 4.1.4 | 202,771 | 4.93 | +1087.0% | +1390.2% | 432,702 | 2.31 | +2117.4% | +2701.5% | +113.4% | 308,471 | 3.24 | +1579.0% | +2075.5% | +52.1% |
| 4.2.5 | 211,309 | 4.73 | +4.2% | +1453.0% | 444,846 | 2.25 | +2.8% | +2780.1% | +110.5% | 315,224 | 3.17 | +2.2% | +2123.1% | +49.2% |
| 4.3.1 | 208,004 | 4.81 | -1.6% | +1428.7% | 444,770 | 2.25 | -0.0% | +2779.6% | +113.8% | 316,962 | 3.16 | +0.6% | +2135.4% | +52.4% |
| master | 206,303 | 4.85 | -0.8% | +1416.2% | 450,744 | 2.22 | +1.3% | +2818.3% | +118.5% | 332,951 | 3.00 | +5.0% | +2248.1% | +61.4% |

Over time, 3.3.9 → master: **+1416.2%** without a JIT, **+2818.3%** with YJIT, **+2248.1%** with ZJIT.

## Many parameterized routes

`GET /api/v1/resource199/42`, the last of 200 path-versioned `get '/resourceN/:id'` routes.

| Version | No JIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT (i/s) | μs/req | vs prev | vs 3.3.9 | YJIT speedup | ZJIT (i/s) | μs/req | vs prev | vs 3.3.9 | ZJIT speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3.3.9 | 11,702 | 85.45 | — | — | 13,578 | 73.65 | — | — | +16.0% | 12,200 | 81.96 | — | — | +4.3% |
| 4.0.5 | 14,366 | 69.61 | +22.8% | +22.8% | 16,155 | 61.90 | +19.0% | +19.0% | +12.5% | 15,369 | 65.07 | +26.0% | +26.0% | +7.0% |
| 4.1.4 | 144,885 | 6.90 | +908.5% | +1138.1% | 287,287 | 3.48 | +1678.3% | +2015.8% | +98.3% | 196,228 | 5.10 | +1176.8% | +1508.4% | +35.4% |
| 4.2.5 | 150,116 | 6.66 | +3.6% | +1182.8% | 303,959 | 3.29 | +5.8% | +2138.5% | +102.5% | 213,577 | 4.68 | +8.8% | +1650.6% | +42.3% |
| 4.3.1 | 148,656 | 6.73 | -1.0% | +1170.3% | 294,474 | 3.40 | -3.1% | +2068.7% | +98.1% | 213,377 | 4.69 | -0.1% | +1648.9% | +43.5% |
| master | 154,661 | 6.47 | +4.0% | +1221.6% | 306,574 | 3.26 | +4.1% | +2157.8% | +98.2% | 207,982 | 4.81 | -2.5% | +1604.7% | +34.5% |

Over time, 3.3.9 → master: **+1221.6%** without a JIT, **+2157.8%** with YJIT, **+1604.7%** with ZJIT.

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
| bundler | **4.0.21** | **4.0.21** | **4.0.21** | **4.0.21** | **4.0.21** | 4.0.20 |
| concurrent-ruby | 1.3.8 | 1.3.8 | 1.3.8 | 1.3.8 | 1.3.8 | 1.3.8 |
| connection_pool | 3.0.3 | 3.0.3 | 3.0.3 | 3.0.3 | 3.0.3 | 3.0.3 |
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
| zeitwerk | 2.8.3 | 2.8.3 | 2.8.3 | 2.8.3 | 2.8.3 | 2.8.3 |

## Notes
- All versions exercise the same route-shape APIs, kept stable in `app.rb`.
- `vs prev` compares throughput against the previous benched version and `vs <first>` against the oldest one in the same table; read those columns for improvement over time.
- Compare a route shape across versions, not i/s across route shapes: a change that speeds up one shape, such as a lookup for literal paths, need not move the others.
- Results are noisy at this scale (±5-8%); rerun if a number looks off.
- `<JIT> speedup` is that JIT's throughput against the No JIT pass on the same row.
- JIT passes use `ruby --yjit` and `ruby --zjit`; every pass shares the same Ruby binary. Only one JIT can be enabled at a time, so each gets its own pass.
