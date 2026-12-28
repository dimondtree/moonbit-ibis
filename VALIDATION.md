# MoonBit IBIS Validation & Verification Report (`VALIDATION.md`)

This document records the measured verification, independent SciPy oracle accuracy, cross-backend parity, packaging integrity, CLI contract coverage, and release performance for `dimondtree/ibis@0.1.0`.

## 1. Toolchain & Build Environment

- **Compiler**: `moonc v1.0.0-rc3+59b6157b9` (enforced via `tools/check-moonc-version.py`, floor `>= 1.0.0-rc1`)
- **CLI / Runtime**: Node.js `v24.18.0`, Python `3.13.9` (NumPy + SciPy offline oracle), MinGW GCC `14.2.0`
- **Targets verified**: `js`, `wasm-gc`, `native` (`--deny-warn` enforced on check, test, and release builds)

## 2. MoonBit Test Suite (3 Backends, `--deny-warn`)

All **38** MoonBit tests pass identically across `js`, `wasm-gc`, and `native` (with zero `unwrap()` calls and zero silent `Err(_) => ()` error-swallowing arms across library source files):

| Test File | Count | Scope Covered |
|---|---|---|
| `ibis_parser_test.mbt` | 4 | All 9 SI scale suffixes + physical dimension validation, lossless v5.1 round-trip, custom `[Comment Char]` + UTF-8/UTF-16 LE/BE BOM + CRLF + invalid UTF-8 rejection, fail-closed syntax/keyword/axis/pin-ref rejections |
| `ibis_solver_test.mbt` | 3 | Exact VCC-relative `[Pullup]`/`[Pulldown]` DC divider, analytic geometric Bergeron reflection series (`< 1e-12 V`), matched-impedance zero-overshoot & ESD clamp clipping |
| `ibis_invariants_wbtest.mbt` | 3 | Whitebox Brent cubic convergence & bracket auto-expansion (`< 1e-12`), ascending vs descending I-V evaluation (`< 1e-15`), `R_dut` series KCL divider (`< 1e-12`) |
| `ibis_audit_svg_test.mbt` | 5 | Clean fixtures IBISCHK certification (`< 0.1%` V-t residual), SI-unit twin `0.0` drift invariance, defective V-t mismatch / non-monotonic / dangling-pin fail-closed audits & `diff_ibis`, SSTL 1.8V overshoot & parallel termination, XML-escaped SVG & offline HTML generation |
| `ibis_conformance_test.mbt` | 4 | All 8 `Model_type` categories + `NA` corner fallback, split-rail `[Pullup/Pulldown/Clamp Reference]` offsets, clamp sign-inversion / zero-crossing / vacuous empty file fail-closed audits, Bergeron ringback violation & invalid parameter guards |
| `ibis_boundaries_test.mbt` | 15 | UTF-16 LE/BE BOM + CRLF/CR & malformed encoding rejections, extreme `f..T` 0-ULP SI suffix folding, `[Diff Pin]` 4/6-col skew metadata & dangling pin rejection, `Open_drain`/`Open_source`/`3-state`/`Terminator` audit & DC semantics, Pullup+Clamps negative-resistance audit & tolerance override, `[Ramp]` vs V-t slew discrepancy & missing `[Ramp]` warning, 3-corner Bergeron rising/falling ordering, `V_fixture_min`/`V_fixture_max` audit, descending I-V parity, multi-line metadata & next-line triplets, `diff_ibis` model/waveform regressions, SVG solver-error annotation, duplicate/malformed syntax guards, summary/enum parsers, full `R_dut`/`C_fixture`/`L_fixture` fixture round-trip |
| `README.mbt.md` (`mbt check`) | 4 | Executable end-to-end public API documentation tests |
| **Total** | **38** | **38 / 38 PASS on `js`, `wasm-gc`, and `native`** |

## 3. Independent Python 3 + NumPy / SciPy Oracle (`verification/verify_oracle.py`)

`verification/verify_oracle.py` implements an independent `.ibs` parser, `scipy.interpolate.interp1d` I-V evaluator, `scipy.optimize.brentq` nonlinear DC solver, and independent Bergeron transmission-line simulator. Measured results:

| Verification Gate | Sample Size | Measured Max Error | Threshold | Status |
|---|---|---|---|---|
| Verbatim OSI Apache-2.0 `LICENSE` SHA-256 | 11,358 B (LF) | `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30` | Exact match | PASS |
| SI Scaling & Custom `[Comment Char]` Invariance (`cmos33_io.ibs` vs `cmos33_io_si_twin.ibs`) | Full AST, I-V, DC, V-t, Bergeron | **`0.000e+00`** (both Python & MoonBit `diff`) | `< 1.0e-12` | PASS |
| Exact DC Load-Line Parity (`scipy.optimize.brentq`) | 21 nonlinear solves across 4 fixtures & 3 corners | **`1.101e-13 V`**, **`4.025e-16 A`** | `< 1.0e-11` | PASS |
| V-t vs I-V Steady-State Endpoint Parity (`scipy.optimize.brentq`) | 60 waveform-corners across all 6 fixtures (incl. defective) | **`1.377e-13 V`** | `< 1.0e-11` | PASS |
| Nonlinear Bergeron Lattice Reflection Parity (`scipy.optimize.brentq`) | 252 wave-bounce steps across 18 corner-runs (unterminated & terminated) | **`4.986e-14 V`**, **`3.504e-16 A`** | `< 1.0e-11` | PASS |
| 3-Backend Cross-Parity (`cmd/audit_suite`: `js` vs `wasm-gc` vs `native`) | 6 fixtures × 20 JSONL fields | **`0.000e+00`** | `< 1.0e-13` | PASS |

## 4. Packaging, CLI Contracts & Standalone Consumer Gates

- **Mooncakes Package Archive Gate (`moon package --list` + `tools/ci-package.py`)**:
  - Verifies archive structure, canonical paths, zero `_build`/`.git`/credential leaks, exact OSI Apache-2.0 `LICENSE` SHA-256, `NOTICE` attribution, and source byte parity.
  - Proves rejection of all **9 adversarial mutant archives** (`missing-readme`, `altered-license`, `missing-notice`, `credential`, `build-artifact`, `unsafe-path`, `missing-parser`, `stale-solver`, `extra-source`).
- **Node.js CLI Subprocess Contracts (`tools/ci-consumers.py`)**:
  - **27 / 27 PASS** covering `inspect`, `format`, `audit`, `dc-point`, `simulate`, `diff`, `render-svg`, `render-html`, `--stdin` / `-`, UTF-8 BOM + CRLF, UTF-16 LE BOM, invalid UTF-8 exit `2`, `--out --exclusive` atomic publish & collision protection, exit code `3` on audit/diff failures, non-ASCII space paths, and cross-CWD execution.
- **Standalone External Public Consumer (`tools/ci-public-consumer.py`)**:
  - Compiles and executes `examples/public_consumer/` in an isolated `moon work` workspace across `js`, `wasm-gc`, and `native` with `--deny-warn`.
  - Produces identical outputs across all 3 backends (`sstl_dc_high_v = 1.387798 V`, `sstl_max_overshoot_v = 582.94 mV`, `svg_bytes = 20805 B`, `html_bytes = 22061 B`, `si_twin_max_iv_delta = 0.0`, `si_twin_max_dc_delta = 0.0`).

## 5. End-to-End Release Performance (`tools/bench_perf.py`, `cmd/audit_suite`, 5-Run Median)

Measured under `moonc v1.0.0-rc3+59b6157b9` via `python tools/bench_perf.py` (1 warmup + 5 timed runs per backend). Workload: full parse + canonical round-trip + 3-corner IBISCHK audit (all I-V monotonicity, sweep coverage, V-t DC load-line endpoints) + 2×3-corner 12-bounce Bergeron reflection simulations across all 6 `.ibs` fixtures:

| Backend | Artifact | 5-Run Median Latency | Min Latency |
|---|---|---|---|
| **Native** | `_build/native/release/build/cmd/audit_suite/audit_suite.exe` | **`29.90 ms`** | `29.24 ms` |
| **Wasm-GC** | `_build/wasm-gc/release/build/cmd/audit_suite/audit_suite.wasm` (`moonrun`) | **`57.70 ms`** | `55.72 ms` |
| **JS** | `_build/js/release/build/cmd/audit_suite/audit_suite.js` (`node`) | **`113.41 ms`** | `112.04 ms` |
