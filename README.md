# MoonBit IBIS (`dimondtree/ibis`)

Clean-room, zero-FFI pure MoonBit 1.0 implementation of the **ANSI/EIA-656 IBIS (`.ibs`, Versions 3.2 / 4.2 / 5.1)** semiconductor I/O buffer behavioral model codec, **IBISCHK-style physical compliance auditor**, **exact nonlinear DC load-line solver**, **lossless transmission-line Bergeron reflection simulator**, and **offline SVG/HTML Signal Integrity visualization suite**.

- **Zero third-party runtime dependencies**: depends only on `moonbitlang/core` (`math`, `string`).
- **3-Backend parity**: verified identically across `js`, `wasm-gc`, and `native` with `--deny-warn` on `moonc v1.0.0-rc3` (CI floor `>= 1.0.0-rc1`, 48 tests passing across all 3 targets, zero `unwrap()` panic calls in library code).
- **Fail-closed engineering**: line-numbered syntax diagnostics, strict UTF-8 & UTF-16 LE/BE BOM decoding, zero-allocation UTF-16 hot-path lexing, 0-ULP decimal-exponent SI suffix folding (`T, G, M, k, m, u, n, p, f`), exact ANSI/EIA-656 VCC-relative `[Pullup]`/`[POWER Clamp]` coordinate sign convention ($V_{\text{table}} = V_{\text{ref}} - V_{\text{out}}$), fail-closed Open-Drain/Open-Source floating-node guards, and anti-vacuous audit certificates.
- **Independent SciPy oracle verification**: cross-checked against Python 3 + NumPy + SciPy (`scipy.optimize.brentq`, `scipy.interpolate.interp1d`) to `<= 1.51e-13 V` across 30 DC operating points, 78 V-t endpoints, and 342 nonlinear Bergeron wave-bounce steps across all 7 fixtures.

> **Published on mooncakes.io**: `dimondtree/ibis@0.2.1` is live at [mooncakes.io/docs/dimondtree/ibis](https://mooncakes.io/docs/dimondtree/ibis) (`build_status: success`, `.moonignore` zero-leakage archive) — install via `moon add dimondtree/ibis@0.2.1` (verified green on GitHub Actions CI [Run 52668158187](https://github.com/dimondtree/moonbit-ibis/actions/runs/52668158187)).

---

## Core Capabilities

1. **ANSI/EIA-656 v3.2 / v4.2 / v5.1 Core Codec (`parser.mbt`, `units.mbt`, `writer.mbt`)**
   - Full header metadata (`[IBIS Ver]`, `[File Name]`, `[File Rev]`, `[Date]`, `[Source]`, `[Notes]`, `[Disclaimer]`, `[Copyright]`, custom `[Comment Char]`, mandatory `[End]`).
   - Component & selector blocks: `[Component]`, `[Manufacturer]` (inline or next-line), `[Package]` (`R_pkg`/`L_pkg`/`C_pkg`), `[Pin]` (3- or 6-column with optional per-pin parasitics), `[Diff Pin]` (including `NA` `vdiff`/`tdelay_typ` for differential outputs), and `[Model Selector]` for programmable multi-drive-strength I/O banks.
   - Model blocks: all **15** standard ANSI/EIA-656 `Model_type` categories (`Input`, `Output`, `I/O`, `3-state`, `Open_drain`, `Open_sink`, `Open_source`, `I/O_open_drain`, `I/O_open_sink`, `I/O_open_source`, `Input_ECL`, `Output_ECL`, `I/O_ECL`, `3-state_ECL`, `Terminator`), `Polarity`, `Enable`, `Vinl`/`Vinh`/`Vmeas`/`Cref`/`Rref`/`Vref`/`C_comp`, IBIS v4.0+ split `C_comp_pullup`/`C_comp_pulldown`/`C_comp_power_clamp`/`C_comp_gnd_clamp`, `[Model Spec]` (14 3-corner threshold & static/dynamic overshoot limits), `[Temperature Range]`, `[Voltage Range]`, `[Pullup/Pulldown/POWER Clamp/GND Clamp Reference]`, and real-world vendor idioms (optional `=`/whitespace, lowercase unit words, optional table headers).
   - Full 3-corner (`Typ`/`Min`/`Max`, supporting `NA` fallback) I-V tables (`[Pulldown]`, `[Pullup]`, `[GND Clamp]`, `[POWER Clamp]`), `[Ramp]`, and multiple `[Rising Waveform]` / `[Falling Waveform]` V-t tables (`R_fixture`, `V_fixture`, `V_fixture_min`, `V_fixture_max`, `C_fixture`, `L_fixture`, `R_dut`, `L_dut`, `C_dut`).
   - Lossless canonical writer (`format_ibis`) with `parse_ibis(format_ibis(f)) == Ok(f)`.
2. **IBISCHK-Style Physical Compliance Auditor & Snapshot Diff (`audit.mbt`)**
   - Component, `[Pin]`, `[Diff Pin]`, and `[Model Selector]` referential integrity (`POWER`/`GND`/`NC` reserved; detects `PIN_MODEL_REF`, `DIFF_PIN_REF`, `MODEL_SELECTOR_REF`, `MODEL_SPEC_ORDER`).
   - Voltage/time axis strict monotonicity and ANSI/EIA-656 sweep coverage (`[-Vcc, 2*Vcc]` for Pulldown/Pullup, `[-Vcc, Vcc]` for GND Clamp, `[-Vcc, 0]` for POWER Clamp).
   - Combined I-V monotonicity (`Pulldown+Clamps`, `Pullup+Clamps`, `Clamps-Only`) across all 3 corners to detect negative-resistance glitches.
   - **Golden IBISCHK V-t / I-V DC Endpoint Check**: solves exact nonlinear Brent DC load-line endpoints for every waveform fixture across `Typ`/`Min`/`Max` and checks start/end discrepancy against configurable percentage and absolute mV tolerances.
   - Clamp zero-crossing/passivity and `[Ramp]` vs V-t 20%–80% slew cross-check.
   - `diff_ibis`: compares baseline vs candidate `.ibs` models across I-V, DC load-line points, V-t waveforms, and Bergeron overshoot/undershoot.
3. **Nonlinear DC Load-Line Solver & Bergeron Reflection Simulator (`solver.mbt`, `bergeron.mbt`)**
   - Bracketed Brent root-finder (`1e-13 V` tolerance) on piecewise-linear I-V tables with automatic bracket expansion.
   - Discrete-bounce lossless transmission-line Bergeron lattice simulator `(Z0, Td)` supporting nonlinear driver I-V, nonlinear receiver ESD clamp diodes, optional far-end parallel termination `(rx_r_term_ohm, rx_v_term_v)`, fail-closed Open-Drain/Open-Source termination guards, overshoot, undershoot, `[Model Spec]` `S_overshoot_high`/`S_overshoot_low` compliance violation flags, peak clamp current, settling time, and `Vinh`/`Vinl` ringback margin across all 3 PVT corners.
4. **Offline SVG Dashboard & Single-File HTML SI Audit Report (`svg.mbt`)**
   - Pure MoonBit XML-escaped 3-panel SVG dashboard (Combined I-V + 50 Ω DC load lines & Q-points, V-t waveforms + exact Brent DC endpoint markers, 3-corner Bergeron reflection waveforms + `Vinh`/`Vinl` bands).
   - Standalone offline HTML SI Audit Report embedding the SVG dashboard, 3-corner Bergeron metrics, V-t endpoint verification table, and itemized IBISCHK findings.

---

## Quick Start

### Build, Test & Verify (All 3 Backends)

```bash
moon fmt --check
moon check --target all --deny-warn
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target native --deny-warn
moon build --target js --release --deny-warn
moon build --target wasm-gc --release --deny-warn
moon build --target native --release --deny-warn
python3 tools/bench_perf.py
```

### Runnable MoonBit Demos (`cmd/*`)

```bash
moon run cmd/main --target wasm-gc
moon run cmd/audit_suite --target native
moon run cmd/render_svg --target js > si_dashboard.svg
moon run cmd/render_html --target wasm-gc > si_report.html
```

### Zero-Dependency Node.js CLI (`tools/ibis.cjs`)

After building the JS foreign library (`moon build --target js --release`), all commands emit versioned JSON (`"schema": "moonbit.ibis.v1"`) with deterministic exit codes (`0` pass, `2` input/IO/syntax error, `3` audit/diff gate fail):

```bash
# Structural inspection (file or --stdin / -)
node tools/ibis.cjs inspect examples/cmos33_io.ibs

# IBISCHK-style compliance gate (exit 0 for clean, exit 3 for defective)
node tools/ibis.cjs audit examples/cmos33_io.ibs
node tools/ibis.cjs audit examples/defect_vt_mismatch.ibs

# Exact 3-corner Brent DC operating point
node tools/ibis.cjs dc-point --model CMOS33_IO --state high --r-load 50 --v-term 0 --corner all examples/cmos33_io.ibs

# 3-corner lossless Bergeron reflection screening (65-ohm PCB trace)
node tools/ibis.cjs simulate --driver SSTL18_FAST --receiver SSTL18_RX --z0 65 --td-ns 0.8 --bounces 14 --corner all examples/sstl18_fast.ibs

# Snapshot regression diff (0.0 drift on SI-unit twin; exit 3 on regression)
node tools/ibis.cjs diff --v-tol 1e-12 --i-tol 1e-12 examples/cmos33_io.ibs examples/cmos33_io_si_twin.ibs

# Offline SVG dashboard & standalone HTML audit report (with atomic --exclusive publish)
node tools/ibis.cjs render-svg --out si_dashboard.svg --exclusive examples/cmos33_io.ibs
node tools/ibis.cjs render-html --z0 65 --out si_report.html --exclusive examples/sstl18_fast.ibs
```

---

## Documentation & Verification Index

- Executable API guide (`mbt check` doc-tests): [README.mbt.md](README.mbt.md)
- Measured validation, SciPy oracle bounds & benchmarks: [VALIDATION.md](VALIDATION.md)
- Data, standard, and fixture provenance: [SOURCES.md](SOURCES.md)
- Proposal & ecosystem positioning: [PROPOSAL.md](PROPOSAL.md)
- License & attribution: [LICENSE](LICENSE), [NOTICE](NOTICE)

## License

Licensed under the Apache License, Version 2.0 (verbatim OSI text in [LICENSE](LICENSE); see [NOTICE](NOTICE)).
