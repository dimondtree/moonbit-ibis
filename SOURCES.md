# Data, Specification, and Verification Provenance (`SOURCES.md`)

All source files, reference standards, fixtures, and offline verification tools in `dimondtree/ibis` are classified below under the three-tier provenance taxonomy.

## 1. Technical Standards & Algorithms (Clean-Room Specification Implementation)

| Artifact / Standard | Provenance Tier | Reference / Legal Basis | Scope Used in `dimondtree/ibis` |
|---|---|---|---|
| ANSI/EIA-656 IBIS v3.2 / v4.2 / v5.1 Specification | Tier 3 — Public Technical Standard (Uncopyrightable Format/Equations) | IBIS Open Forum (`https://ibis.org/ver3.2/`, `https://ibis.org/ver4.2/`, `https://ibis.org/ver5.1/`) | `.ibs` lexical grammar, `[Comment Char]`, 9 SI scale suffixes (`T..f`), VCC-relative `[Pullup]`/`[POWER Clamp]` sign convention, `[Ramp]`, `[Rising/Falling Waveform]`, and IBISCHK-style DC endpoint / monotonicity rules. Clean-room implementation with zero copied code. |
| Brent's Bracketed Root-Finding Algorithm | Tier 3 — Published Mathematical Algorithm | R. P. Brent, *Algorithms for Minimization without Derivatives* (Prentice-Hall, 1973) | Exact DC load-line and nonlinear Bergeron wave-intersection solver (`solver.mbt`). |
| Bergeron Characteristic-Wave Transmission-Line Method | Tier 3 — Published Physics Algorithm | L. Bergeron (1949); H. Johnson & M. Graham, *High-Speed Digital Design* (Prentice-Hall, 1993) | Exact discrete-bounce lossless transmission-line reflection simulator (`bergeron.mbt`) with nonlinear driver I-V and receiver ESD clamp diodes. |

## 2. Test Fixtures & Sample Models (`examples/` & `fixtures.mbt`)

Every `.ibs` file shipped in this repository is **Tier 1 — Original Synthetic** (authored from first-principles transistor/diode analytical I-V and smooth hyperbolic-tangent V-t equations specifically for `dimondtree/ibis`, released under Apache-2.0). Zero third-party semiconductor vendor `.ibs` files are copied or bundled.

| File / Fixture | Provenance Tier | License | Engineering Purpose |
|---|---|---|---|
| `examples/cmos33_io.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Clean IBIS v5.1 3.3V CMOS I/O buffer (`CMOS33_IO`) + input receiver (`CMOS33_IN`), `[Package]`, `[Pin]`, `[Diff Pin]`, 3-corner I-V, `[Ramp]`, and 4 fixture-consistent `[Rising/Falling Waveform]` tables. Passes all IBISCHK-style checks. |
| `examples/cmos33_io_si_twin.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Exact physical twin of `cmos33_io.ibs` re-expressed in `mV`, `mA`, `ps`, `kohm`, `pF`, `nH`, and custom `[Comment Char] !_char` to prove SI-unit scaling & comment-char invariance to `< 1e-12`. |
| `examples/sstl18_fast.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Clean IBIS v4.2 1.8V low-impedance fast SSTL driver (`SSTL18_FAST`) + clamped receiver (`SSTL18_RX`); produces pronounced overshoot, ESD clamp conduction, and ringback on unterminated 65-ohm PCB traces. |
| `examples/i2c_opendrain.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Clean IBIS v3.2 3.3V `Open_drain` buffer (`I2C_OD`) with `[Pulldown]` + `[GND Clamp]` (no `[Pullup]`) and external 1 kΩ pull-up fixture waveforms. |
| `examples/ddr3_selector.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Clean IBIS v5.1 1.5V programmable DDR3 I/O bank (`DDR3_DQ_40OHM`, `DDR3_DQ_60OHM`, `SMBUS_IO`) exercising `[Model Selector]`, `[Model Spec]` (3-corner thresholds & static/dynamic overshoot limits), split `C_comp_*` die capacitances, differential output `NA` `vdiff`, and `I/O_open_drain`. |
| `examples/defect_vt_mismatch.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Intentionally defective model whose `[Rising Waveform]` steady-state endpoint deviates by `> 12%` from the `[Pullup]`/`[Pulldown]` DC load-line solution; validates fail-closed `certified = false` and CLI exit code `3`. |
| `examples/defect_nonmonotonic.ibs` | Tier 1 — Original Synthetic | Apache-2.0 | Intentionally defective model containing a negative-resistance glitch in `[Pulldown]`, insufficient sweep coverage, and an unreferenced `[Pin]` model name; validates fail-closed referential integrity and combined I-V monotonicity audit. |

## 3. Offline Verification Oracle (`verification/`)

| Tool | Provenance Tier | License | Isolation Boundary |
|---|---|---|---|
| `verification/verify_oracle.py` | Tier 1 — Original Verification Script | Apache-2.0 | Uses installed Python 3 + NumPy + SciPy (`scipy.optimize.brentq`, `scipy.interpolate.interp1d`) strictly offline as an independent numerical reference oracle during local tests and CI. Never linked into or packaged with `dimondtree/ibis` (mechanically excluded via `.moonignore` and enforced by `tools/verify-package.py` + `tools/ci-package.py`). |
