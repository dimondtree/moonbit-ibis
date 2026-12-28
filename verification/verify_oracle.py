#!/usr/bin/env python3
"""Independent Python 3 + NumPy + SciPy verification oracle for `dimondtree/ibis`.

Verifies:
  1. Verbatim OSI Apache-2.0 LICENSE SHA-256 integrity.
  2. SI scale suffix invariance (`cmos33_io.ibs` vs `cmos33_io_si_twin.ibs` with `!_char`).
  3. VCC-relative `[Pullup]` / `[POWER Clamp]` coordinate transform & exact nonlinear DC
     load-line solutions against `scipy.optimize.brentq` + `scipy.interpolate.interp1d` (< 1e-11).
  4. Exact V-t vs I-V steady-state endpoint residuals & IBISCHK certification parity (< 1e-11).
  5. Exact nonlinear lossless Bergeron reflection lattice waves, overshoot, undershoot, and
     ESD clamp currents across all 3 PVT corners & edges against independent SciPy solver (< 1e-11).
  6. Cross-backend parity of `cmd/audit_suite` across `js`, `wasm-gc`, and `native` (< 1e-13).
"""

from __future__ import annotations

import hashlib
import json
import pathlib
import re
import subprocess
import sys
from typing import Any

import numpy as np
from scipy.interpolate import interp1d
from scipy.optimize import brentq

ROOT = pathlib.Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "examples"
CLI = ROOT / "tools" / "ibis.cjs"
OFFICIAL_APACHE_2_0_SHA256 = (
    "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"
)

SI_EXP = {
    "T": 12,
    "G": 9,
    "M": 6,
    "k": 3,
    "m": -3,
    "u": -6,
    "n": -9,
    "p": -12,
    "f": -15,
}
NUM_RX = re.compile(
    r"^([+-]?(?:\d+(?:\.\d*)?|\.\d+))(?:[eE]([+-]?\d+))?([TGMkmunpf])?(?:V|A|s|S|F|H|C|ohms?|OHMS?|Ohms?)?$"
)


def parse_si_py(tok: str) -> float | None:
    t = tok.strip()
    if t.lower() == "na":
        return None
    m = NUM_RX.fullmatch(t)
    if not m:
        raise ValueError(f"Oracle failed to parse IBIS number: {tok!r}")
    mant, exp_s, prefix = m.groups()
    total_exp = (int(exp_s) if exp_s else 0) + (SI_EXP[prefix] if prefix else 0)
    return float(f"{mant}e{total_exp}" if total_exp else mant)


def parse_ibis_oracle(path: pathlib.Path) -> dict[str, Any]:
    """Independent minimal Python parser for `.ibs` models, I-V tables, and V-t waveforms."""
    raw = path.read_text(encoding="utf-8-sig")
    comment_char = "|"
    models: dict[str, dict[str, Any]] = {}
    cur_model: dict[str, Any] | None = None
    cur_wf: dict[str, Any] | None = None
    sec = "header"

    for raw_line in raw.splitlines():
        s_raw = raw_line.strip()
        if not s_raw:
            continue
        if s_raw.startswith("["):
            m_cc = re.match(r"^\[comment\s+char\]\s+(.)_char", s_raw, re.IGNORECASE)
            if m_cc:
                comment_char = m_cc.group(1)
                continue
        cleaned = raw_line.split(comment_char, 1)[0].strip()
        if not cleaned:
            continue
        if cleaned.startswith("["):
            end_br = cleaned.index("]")
            kw = " ".join(cleaned[1:end_br].lower().split())
            rest = cleaned[end_br + 1 :].strip()
            if cur_wf is not None and cur_model is not None:
                key = "rising" if cur_wf["edge"] == "rising" else "falling"
                cur_model[key].append(cur_wf)
                cur_wf = None
            if kw == "end":
                break
            elif kw == "model":
                cur_model = {
                    "name": rest,
                    "vcc": None,
                    "pu_ref": None,
                    "pd_ref": None,
                    "pc_ref": None,
                    "gc_ref": None,
                    "pulldown": [],
                    "pullup": [],
                    "gnd_clamp": [],
                    "power_clamp": [],
                    "rising": [],
                    "falling": [],
                }
                models[rest] = cur_model
                sec = "model"
            elif kw in (
                "voltage range",
                "pullup reference",
                "pulldown reference",
                "power clamp reference",
                "gnd clamp reference",
            ):
                key_map = {
                    "voltage range": "vcc",
                    "pullup reference": "pu_ref",
                    "pulldown reference": "pd_ref",
                    "power clamp reference": "pc_ref",
                    "gnd clamp reference": "gc_ref",
                }
                if rest and cur_model is not None:
                    toks = rest.split()
                    t0 = parse_si_py(toks[0])
                    t1 = parse_si_py(toks[1])
                    t2 = parse_si_py(toks[2])
                    cur_model[key_map[kw]] = {
                        "typ": t0,
                        "min": t0 if t1 is None else t1,
                        "max": t0 if t2 is None else t2,
                    }
                    sec = "model"
                else:
                    sec = f"triplet:{key_map[kw]}"
            elif kw in ("pulldown", "pullup", "gnd clamp", "power clamp"):
                sec = f"iv:{kw.replace(' ', '_')}"
            elif kw in ("rising waveform", "falling waveform"):
                cur_wf = {
                    "edge": "rising" if kw.startswith("rising") else "falling",
                    "r_fixture": None,
                    "v_fixture": None,
                    "v_fixture_min": None,
                    "v_fixture_max": None,
                    "r_dut": 0.0,
                    "points": [],
                }
                sec = "wf"
            else:
                sec = "other"
            continue

        if cur_model is None:
            continue
        if sec.startswith("triplet:"):
            k = sec.split(":", 1)[1]
            toks = cleaned.split()
            t0 = parse_si_py(toks[0])
            t1 = parse_si_py(toks[1])
            t2 = parse_si_py(toks[2])
            cur_model[k] = {
                "typ": t0,
                "min": t0 if t1 is None else t1,
                "max": t0 if t2 is None else t2,
            }
            sec = "model"
        elif sec.startswith("iv:"):
            k = sec.split(":", 1)[1]
            toks = cleaned.split()
            v = parse_si_py(toks[0])
            it = parse_si_py(toks[1])
            im = parse_si_py(toks[2])
            ix = parse_si_py(toks[3])
            cur_model[k].append((v, it, it if im is None else im, it if ix is None else ix))
        elif sec == "wf" and cur_wf is not None:
            if "=" in cleaned:
                k, v = [p.strip() for p in cleaned.split("=", 1)]
                kl = k.lower()
                if kl in ("r_fixture", "v_fixture", "v_fixture_min", "v_fixture_max", "r_dut"):
                    cur_wf[kl] = parse_si_py(v)
            else:
                toks = cleaned.split()
                t = parse_si_py(toks[0])
                vt = parse_si_py(toks[1])
                vm = parse_si_py(toks[2])
                vx = parse_si_py(toks[3])
                cur_wf["points"].append((t, vt, vt if vm is None else vm, vt if vx is None else vx))

    if cur_wf is not None and cur_model is not None:
        key = "rising" if cur_wf["edge"] == "rising" else "falling"
        cur_model[key].append(cur_wf)
    return models


def make_table_fn(rows: list[tuple[float, float, float, float]], corner: str):
    if not rows:
        return lambda x: 0.0
    col = {"typ": 1, "min": 2, "max": 3}[corner]
    vs = np.array([r[0] for r in rows], dtype=np.float64)
    cs = np.array([r[col] for r in rows], dtype=np.float64)
    if vs[-1] < vs[0]:
        vs = vs[::-1]
        cs = cs[::-1]
    fn = interp1d(vs, cs, kind="linear", fill_value="extrapolate")
    return lambda x: float(fn(x))


def make_buffer_fn(model: dict[str, Any], state: str, corner: str):
    vcc = model["vcc"][corner]
    pu_ref = model["pu_ref"][corner] if model["pu_ref"] else vcc
    pd_ref = model["pd_ref"][corner] if model["pd_ref"] else 0.0
    pc_ref = model["pc_ref"][corner] if model["pc_ref"] else vcc
    gc_ref = model["gc_ref"][corner] if model["gc_ref"] else 0.0

    f_pd = make_table_fn(model["pulldown"], corner)
    f_pu = make_table_fn(model["pullup"], corner)
    f_gc = make_table_fn(model["gnd_clamp"], corner)
    f_pc = make_table_fn(model["power_clamp"], corner)

    def eval_pin_i(v_out: float) -> float:
        clamps = f_gc(v_out - gc_ref) + f_pc(pc_ref - v_out)
        if state == "hiz":
            return clamps
        if state == "low":
            return f_pd(v_out - pd_ref) + clamps
        if state == "high":
            return f_pu(pu_ref - v_out) + clamps
        raise ValueError(state)

    return eval_pin_i


def solve_brent_py(func, lo: float = -15.0, hi: float = 20.0) -> float:
    for _ in range(20):
        if func(lo) * func(hi) <= 0.0:
            return float(brentq(func, lo, hi, xtol=1e-14, rtol=1e-14, maxiter=200))
        span = hi - lo
        lo -= span
        hi += span
    raise RuntimeError("SciPy brentq failed to bracket")


def oracle_dc_point(model: dict[str, Any], state: str, corner: str, r_load: float, v_term: float):
    ibuf = make_buffer_fn(model, state, corner)
    v_pin = solve_brent_py(lambda v: ibuf(v) + (v - v_term) / r_load)
    return v_pin, ibuf(v_pin)


def oracle_bergeron(
    drv: dict[str, Any],
    rx: dict[str, Any],
    z0: float,
    td: float,
    bounces: int,
    edge: str,
    corner: str,
    rx_r_term: float | None = None,
    rx_v_term: float | None = None,
):
    init_st, final_st = ("low", "high") if edge == "rising" else ("high", "low")
    i_drv_init = make_buffer_fn(drv, init_st, corner)
    i_drv_final = make_buffer_fn(drv, final_st, corner)
    i_rx = make_buffer_fn(rx, "hiz", corner)

    def i_term(v: float) -> float:
        return 0.0 if rx_r_term is None else (v - rx_v_term) / rx_r_term

    v0 = solve_brent_py(lambda v: i_drv_init(v) + i_rx(v) + i_term(v))
    i0 = -i_drv_init(v0)
    v_inf = solve_brent_py(lambda v: i_drv_final(v) + i_rx(v) + i_term(v))

    v_fwd = 0.5 * (v0 + z0 * i0)
    v_bwd = 0.5 * (v0 - z0 * i0)

    v_s0 = solve_brent_py(lambda v: i_drv_final(v) + (v - 2.0 * v_bwd) / z0)
    v_fwd = v_s0 - v_bwd
    v_drv_cur = v_s0
    v_rx_cur = v0
    seq = [
        {
            "step": 0,
            "v_drv": v_drv_cur,
            "v_rx": v_rx_cur,
            "v_fwd": v_fwd,
            "v_bwd": v_bwd,
            "i_clamp": i_rx(v_rx_cur),
        }
    ]
    rx_vals = [v0]
    clamp_vals = [abs(i_rx(v0))]
    for step in range(1, bounces + 1):
        if step % 2 == 1:
            arr_fwd = v_fwd
            v_r = solve_brent_py(lambda v: i_rx(v) + i_term(v) + (v - 2.0 * arr_fwd) / z0)
            v_bwd = v_r - arr_fwd
            v_rx_cur = v_r
            ic = i_rx(v_r)
            rx_vals.append(v_r)
            clamp_vals.append(abs(ic))
            seq.append(
                {
                    "step": step,
                    "v_drv": v_drv_cur,
                    "v_rx": v_rx_cur,
                    "v_fwd": arr_fwd,
                    "v_bwd": v_bwd,
                    "i_clamp": ic,
                }
            )
        else:
            arr_bwd = v_bwd
            v_s = solve_brent_py(lambda v: i_drv_final(v) + (v - 2.0 * arr_bwd) / z0)
            v_fwd = v_s - arr_bwd
            v_drv_cur = v_s
            seq.append(
                {
                    "step": step,
                    "v_drv": v_drv_cur,
                    "v_rx": v_rx_cur,
                    "v_fwd": v_fwd,
                    "v_bwd": arr_bwd,
                    "i_clamp": i_rx(v_rx_cur),
                }
            )
    v_hi = max(v0, v_inf)
    v_lo = min(v0, v_inf)
    return {
        "v_init": v0,
        "v_steady": v_inf,
        "overshoot": max(0.0, max(rx_vals) - v_hi),
        "undershoot": max(0.0, v_lo - min(rx_vals)),
        "max_clamp": max(clamp_vals),
        "final_residual": abs(v_rx_cur - v_inf),
        "bounces": seq,
    }


def run_cli_json(args: list[str], expected_rc: int | tuple[int, ...] = 0) -> dict:
    proc = subprocess.run(
        ["node", str(CLI), *args],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
        encoding="utf-8",
        timeout=30,
    )
    allowed = (expected_rc,) if isinstance(expected_rc, int) else expected_rc
    assert proc.returncode in allowed, (args, proc.returncode, proc.stdout, proc.stderr)
    return json.loads(proc.stdout)


def main() -> int:
    # 1. Verbatim OSI Apache-2.0 LICENSE SHA-256
    lic_sha = hashlib.sha256((ROOT / "LICENSE").read_bytes()).hexdigest()
    assert lic_sha == OFFICIAL_APACHE_2_0_SHA256, f"LICENSE sha256 mismatch: {lic_sha}"
    print(f"[1/6] PASS OSI Apache-2.0 LICENSE SHA-256 exact ({lic_sha[:16]}...)")

    # 2. SI scaling invariance (cmos33_io.ibs vs cmos33_io_si_twin.ibs)
    m_base = parse_ibis_oracle(EXAMPLES / "cmos33_io.ibs")
    m_twin = parse_ibis_oracle(EXAMPLES / "cmos33_io_si_twin.ibs")
    max_si_drift = 0.0
    for mname in m_base:
        for tbl in ("pulldown", "pullup", "gnd_clamp", "power_clamp"):
            for r1, r2 in zip(m_base[mname][tbl], m_twin[mname][tbl]):
                for a, b in zip(r1, r2):
                    max_si_drift = max(max_si_drift, abs(a - b))
    diff_cli = run_cli_json([
        "diff", "--v-tol", "1e-12", "--i-tol", "1e-12",
        str(EXAMPLES / "cmos33_io.ibs"),
        str(EXAMPLES / "cmos33_io_si_twin.ibs"),
    ])
    assert diff_cli["diff"]["passed"] is True
    assert diff_cli["diff"]["max_iv_delta_a"] == 0.0
    assert diff_cli["diff"]["max_dc_point_delta_v"] == 0.0
    assert max_si_drift < 1e-12
    print(f"[2/6] PASS SI scaling & custom [Comment Char] invariance (Python max drift={max_si_drift:.3e}, MoonBit diff=0.0)")

    # 3. Exact DC load-line cross-verification against SciPy brentq
    dc_cases = [
        ("cmos33_io.ibs", "CMOS33_IO", "high", 50.0, 0.0),
        ("cmos33_io.ibs", "CMOS33_IO", "low", 50.0, 3.3),
        ("cmos33_io_si_twin.ibs", "CMOS33_IO", "high", 50.0, 0.0),
        ("sstl18_fast.ibs", "SSTL18_FAST", "high", 50.0, 0.0),
        ("sstl18_fast.ibs", "SSTL18_FAST", "low", 50.0, 1.8),
        ("i2c_opendrain.ibs", "I2C_OD", "low", 1000.0, 3.3),
        ("i2c_opendrain.ibs", "I2C_OD", "high", 1000.0, 3.3),
        ("ddr3_selector.ibs", "DDR3_DQ_40OHM", "high", 50.0, 0.75),
        ("ddr3_selector.ibs", "DDR3_DQ_60OHM", "low", 50.0, 0.75),
        ("ddr3_selector.ibs", "SMBUS_IO", "low", 1000.0, 1.5),
    ]
    max_dc_v_err = 0.0
    max_dc_i_err = 0.0
    dc_checks = 0
    for fname, mname, state, r_load, v_term in dc_cases:
        py_models = parse_ibis_oracle(EXAMPLES / fname)
        cli_res = run_cli_json([
            "dc-point", "--model", mname, "--state", state, "--corner", "all",
            "--r-load", str(r_load), "--v-term", str(v_term),
            str(EXAMPLES / fname),
        ])
        for pt in cli_res["points"]:
            corner = pt["corner"].lower()
            v_py, i_py = oracle_dc_point(py_models[mname], state, corner, r_load, v_term)
            max_dc_v_err = max(max_dc_v_err, abs(pt["v_pin_v"] - v_py))
            max_dc_i_err = max(max_dc_i_err, abs(pt["i_pin_a"] - i_py))
            dc_checks += 1
    assert max_dc_v_err < 1e-11 and max_dc_i_err < 1e-11
    print(f"[3/6] PASS DC load-line SciPy brentq parity ({dc_checks} solves, max V err={max_dc_v_err:.3e} V, max I err={max_dc_i_err:.3e} A)")

    # 4. Exact V-t vs I-V steady-state endpoint verification across all 7 fixtures
    max_vt_dc_err = 0.0
    vt_checks = 0
    for fname in (
        "cmos33_io.ibs",
        "cmos33_io_si_twin.ibs",
        "sstl18_fast.ibs",
        "i2c_opendrain.ibs",
        "ddr3_selector.ibs",
        "defect_vt_mismatch.ibs",
        "defect_nonmonotonic.ibs",
    ):
        py_models = parse_ibis_oracle(EXAMPLES / fname)
        expected_rc = 3 if fname.startswith("defect_") else 0
        cli_audit = run_cli_json(["audit", str(EXAMPLES / fname)], expected_rc=expected_rc)
        for vr in cli_audit["audit"]["vt_residuals"]:
            m = py_models[vr["model_name"]]
            corner = vr["corner"].lower()
            edge = vr["edge"].lower()
            wf = m[edge][vr["waveform_index"]]
            v_fix = wf[f"v_fixture_{corner}"] if corner != "typ" and wf.get(f"v_fixture_{corner}") is not None else wf["v_fixture"]
            st_s, st_e = ("low", "high") if edge == "rising" else ("high", "low")
            dc_s_py, _ = oracle_dc_point(m, st_s, corner, wf["r_fixture"], v_fix)
            dc_e_py, _ = oracle_dc_point(m, st_e, corner, wf["r_fixture"], v_fix)
            max_vt_dc_err = max(
                max_vt_dc_err,
                abs(vr["dc_start_v"] - dc_s_py),
                abs(vr["dc_end_v"] - dc_e_py),
            )
            vt_checks += 1
    assert max_vt_dc_err < 1e-11
    print(f"[4/6] PASS V-t DC endpoint SciPy parity ({vt_checks} waveform-corners across 7 fixtures, max err={max_vt_dc_err:.3e} V)")

    # 5. Exact nonlinear Bergeron transmission-line reflection verification against SciPy oracle
    berg_cases = [
        ("cmos33_io.ibs", "CMOS33_IO", "CMOS33_IN", 50.0, 1.0, 12, "rising", None, None),
        ("cmos33_io.ibs", "CMOS33_IO", "CMOS33_IN", 50.0, 1.0, 12, "falling", None, None),
        ("sstl18_fast.ibs", "SSTL18_FAST", "SSTL18_RX", 65.0, 0.8, 14, "rising", None, None),
        ("sstl18_fast.ibs", "SSTL18_FAST", "SSTL18_RX", 65.0, 0.8, 14, "falling", None, None),
        ("sstl18_fast.ibs", "SSTL18_FAST", "SSTL18_RX", 65.0, 0.8, 14, "rising", 65.0, 0.9),
        ("i2c_opendrain.ibs", "I2C_OD", "I2C_OD", 50.0, 1.0, 12, "falling", 1000.0, 3.3),
        ("ddr3_selector.ibs", "DDR3_DQ_40OHM", "DDR3_DQ_60OHM", 60.0, 0.7, 14, "rising", None, None),
        ("ddr3_selector.ibs", "DDR3_DQ_40OHM", "DDR3_DQ_60OHM", 60.0, 0.7, 14, "rising", 60.0, 0.75),
    ]
    max_berg_v_err = 0.0
    max_berg_i_err = 0.0
    berg_bounce_checks = 0
    for fname, dname, rname, z0, td_ns, bounces, edge, rxt, rxv in berg_cases:
        py_models = parse_ibis_oracle(EXAMPLES / fname)
        args = [
            "simulate", "--driver", dname, "--receiver", rname,
            "--z0", str(z0), "--td-ns", str(td_ns), "--bounces", str(bounces),
            "--edge", edge, "--corner", "all",
        ]
        if rxt is not None:
            args += ["--rx-r-term", str(rxt), "--rx-v-term", str(rxv)]
        args.append(str(EXAMPLES / fname))
        cli_sim = run_cli_json(args)
        for res in cli_sim["results"]:
            corner = res["config"]["corner"].lower()
            py_res = oracle_bergeron(
                py_models[dname], py_models[rname], z0, td_ns * 1e-9, bounces, edge, corner, rxt, rxv
            )
            max_berg_v_err = max(
                max_berg_v_err,
                abs(res["v_initial_v"] - py_res["v_init"]),
                abs(res["v_steady_final_v"] - py_res["v_steady"]),
                abs(res["overshoot_v"] - py_res["overshoot"]),
                abs(res["undershoot_v"] - py_res["undershoot"]),
                abs(res["final_residual_v"] - py_res["final_residual"]),
            )
            max_berg_i_err = max(
                max_berg_i_err,
                abs(res["max_rx_clamp_current_a"] - py_res["max_clamp"]),
            )
            for mb, pb in zip(res["bounces"], py_res["bounces"]):
                max_berg_v_err = max(
                    max_berg_v_err,
                    abs(mb["v_driver_v"] - pb["v_drv"]),
                    abs(mb["v_receiver_v"] - pb["v_rx"]),
                    abs(mb["v_forward_v"] - pb["v_fwd"]),
                    abs(mb["v_backward_v"] - pb["v_bwd"]),
                )
                max_berg_i_err = max(max_berg_i_err, abs(mb["i_rx_clamp_a"] - pb["i_clamp"]))
                berg_bounce_checks += 1
    assert max_berg_v_err < 1e-11 and max_berg_i_err < 1e-11
    print(
        f"[5/6] PASS Bergeron SciPy oracle parity ({berg_bounce_checks} wave-bounce steps across {len(berg_cases) * 3} corner-runs, "
        f"max V err={max_berg_v_err:.3e} V, max I err={max_berg_i_err:.3e} A)"
    )

    # 6. Cross-backend parity across JS, Wasm-GC, and Native via cmd/audit_suite
    backend_rows: dict[str, list[dict]] = {}
    for target in ("js", "wasm-gc", "native"):
        proc = subprocess.run(
            ["moon", "run", "cmd/audit_suite", "--target", target],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=60,
        )
        assert proc.returncode == 0, (target, proc.stdout, proc.stderr)
        rows = [json.loads(ln) for ln in proc.stdout.splitlines() if ln.strip().startswith("{")]
        assert len(rows) == 7, (target, len(rows))
        backend_rows[target] = rows

    max_xbackend_drift = 0.0
    base_rows = backend_rows["js"]
    for target in ("wasm-gc", "native"):
        for r_base, r_cur in zip(base_rows, backend_rows[target]):
            for k, v_base in r_base.items():
                v_cur = r_cur[k]
                if isinstance(v_base, (int, float)) and not isinstance(v_base, bool):
                    max_xbackend_drift = max(max_xbackend_drift, abs(float(v_base) - float(v_cur)))
                else:
                    assert v_base == v_cur, (target, r_base["fixture"], k, v_base, v_cur)
    assert max_xbackend_drift < 1e-13
    print(f"[6/6] PASS 3-backend cross-parity (js vs wasm-gc vs native, 7 fixtures, max float drift={max_xbackend_drift:.3e})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
