#!/usr/bin/env python3
"""Subprocess CLI contract test suite for `tools/ibis.cjs` (32 real end-to-end checks)."""

from __future__ import annotations

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
CLI = ROOT / "tools" / "ibis.cjs"
EXAMPLES = ROOT / "examples"


def run_cli(
    args: list[str],
    *,
    stdin_bytes: bytes | None = None,
    cwd: pathlib.Path | None = None,
) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        ["node", str(CLI), *args],
        input=stdin_bytes,
        cwd=str(cwd or ROOT),
        capture_output=True,
        timeout=30,
    )


def decode_json(proc: subprocess.CompletedProcess[bytes]) -> dict:
    txt = proc.stdout.decode("utf-8")
    return json.loads(txt)


def main() -> int:
    passed = 0

    def ok(label: str) -> None:
        nonlocal passed
        passed += 1
        print(f"  [{passed:02d}] PASS {label}")

    # 1. --help returns 0
    r = run_cli(["--help"])
    assert r.returncode == 0 and b"moonbit-ibis CLI" in r.stdout
    ok("--help returns exit 0 with usage")

    # 2. Unknown command returns 2
    r = run_cli(["bogus-cmd"])
    assert r.returncode == 2
    ok("unknown subcommand returns exit 2")

    # 3. Missing file returns 2
    r = run_cli(["inspect", "examples/does_not_exist.ibs"])
    assert r.returncode == 2
    ok("missing input file returns exit 2")

    # 4. --exclusive without --out returns 2
    r = run_cli(["inspect", "--exclusive", str(EXAMPLES / "cmos33_io.ibs")])
    assert r.returncode == 2
    ok("--exclusive without --out returns exit 2")

    # 5. inspect clean cmos33_io.ibs
    r = run_cli(["inspect", str(EXAMPLES / "cmos33_io.ibs")])
    assert r.returncode == 0, r.stderr
    j = decode_json(r)
    assert j["ok"] is True and j["schema"] == "moonbit.ibis.v1"
    assert j["summary"]["ibis_ver"] == "5.1"
    assert j["summary"]["model_count"] == 2
    assert j["summary"]["total_pins"] == 7
    assert j["summary"]["total_diff_pins"] == 1
    ok("inspect cmos33_io.ibs returns versioned JSON summary")

    # 6. inspect SI twin with custom comment char !_char
    r = run_cli(["inspect", str(EXAMPLES / "cmos33_io_si_twin.ibs")])
    assert r.returncode == 0, r.stderr
    j = decode_json(r)
    assert j["summary"]["comment_char"] == "!"
    ok("inspect cmos33_io_si_twin.ibs honors [Comment Char] !_char")

    # 7. inspect --stdin with UTF-8 BOM + CRLF
    raw_cmos = (EXAMPLES / "cmos33_io.ibs").read_text(encoding="utf-8")
    bom_crlf = b"\xef\xbb\xbf" + raw_cmos.replace("\n", "\r\n").encode("utf-8")
    r = run_cli(["inspect", "--stdin"], stdin_bytes=bom_crlf)
    assert r.returncode == 0, r.stderr
    assert decode_json(r)["summary"]["model_count"] == 2
    ok("inspect --stdin handles UTF-8 BOM + CRLF")

    # 8. inspect - with UTF-16 LE BOM
    utf16le = b"\xff\xfe" + raw_cmos.encode("utf-16-le")
    r = run_cli(["inspect", "-"], stdin_bytes=utf16le)
    assert r.returncode == 0, r.stderr
    assert decode_json(r)["summary"]["file_name"] == "cmos33_io.ibs"
    ok("inspect - decodes UTF-16 LE BOM cleanly")

    # 9. inspect --stdin rejects invalid UTF-8 bytes strictly (exit 2)
    r = run_cli(["inspect", "--stdin"], stdin_bytes=b"\xff\x20\x80\x81")
    assert r.returncode == 2
    j = decode_json(r)
    assert j["ok"] is False
    ok("inspect --stdin rejects invalid UTF-8 bytes with exit 2")

    # 10. audit all 4 clean fixtures -> exit 0, certified=True
    for fname in (
        "cmos33_io.ibs",
        "cmos33_io_si_twin.ibs",
        "sstl18_fast.ibs",
        "i2c_opendrain.ibs",
    ):
        r = run_cli(["audit", str(EXAMPLES / fname)])
        assert r.returncode == 0, (fname, r.returncode, r.stdout, r.stderr)
        j = decode_json(r)
        assert j["audit"]["certified"] is True and j["audit"]["error_count"] == 0
        ok(f"audit {fname} certified=True (exit 0)")

    # 14. audit defect_vt_mismatch.ibs -> exit 3
    r = run_cli(["audit", str(EXAMPLES / "defect_vt_mismatch.ibs")])
    assert r.returncode == 3, (r.returncode, r.stdout)
    j = decode_json(r)
    assert j["audit"]["certified"] is False
    assert any(f["code"] == "VT_ENDPOINT_MISMATCH" for f in j["audit"]["findings"])
    ok("audit defect_vt_mismatch.ibs fails closed with exit 3")

    # 15. audit defect_vt_mismatch.ibs with relaxed --vt-tol-pct 25 -> exit 0
    r = run_cli(["audit", "--vt-tol-pct", "25", str(EXAMPLES / "defect_vt_mismatch.ibs")])
    assert r.returncode == 0, r.stdout
    assert decode_json(r)["audit"]["certified"] is True
    ok("audit --vt-tol-pct override honors custom threshold")

    # 16. audit defect_nonmonotonic.ibs -> exit 3 with IV_COMBINED_NONMONOTONIC & IV_SWEEP_COVERAGE
    r = run_cli(["audit", str(EXAMPLES / "defect_nonmonotonic.ibs")])
    assert r.returncode == 3
    codes = {f["code"] for f in decode_json(r)["audit"]["findings"]}
    assert "IV_COMBINED_NONMONOTONIC" in codes and "IV_SWEEP_COVERAGE" in codes
    ok("audit defect_nonmonotonic.ibs catches negative resistance & coverage (exit 3)")

    # 17. audit with dangling pin model: strict mode exits 2, --lenient-refs exits 3 with PIN_MODEL_REF
    dangling = raw_cmos.replace("DQ0  CMOS33_IO", "DQ0  GHOST_MODEL").encode("utf-8")
    r_strict = run_cli(["audit", "--stdin"], stdin_bytes=dangling)
    assert r_strict.returncode == 2
    r_lenient = run_cli(["audit", "--lenient-refs", "--stdin"], stdin_bytes=dangling)
    assert r_lenient.returncode == 3
    assert any(f["code"] == "PIN_MODEL_REF" for f in decode_json(r_lenient)["audit"]["findings"])
    ok("dangling pin model: strict exit 2, --lenient-refs audit PIN_MODEL_REF exit 3")

    # 18. dc-point across all 3 corners
    r = run_cli([
        "dc-point", "--model", "CMOS33_IO", "--state", "high",
        "--r-load", "50", "--v-term", "0", "--corner", "all",
        str(EXAMPLES / "cmos33_io.ibs"),
    ])
    assert r.returncode == 0, r.stderr
    j = decode_json(r)
    assert len(j["points"]) == 3
    assert all(abs(p["kcl_residual_a"]) < 1e-12 for p in j["points"])
    ok("dc-point solves 3-corner exact Brent load-line (<1e-12 A KCL residual)")

    # 19. simulate Bergeron 3-corner on sstl18_fast.ibs (65-ohm unterminated -> overshoot > 0.55V)
    r = run_cli([
        "simulate", "--driver", "SSTL18_FAST", "--receiver", "SSTL18_RX",
        "--z0", "65", "--td-ns", "0.8", "--bounces", "14", "--edge", "rising", "--corner", "all",
        str(EXAMPLES / "sstl18_fast.ibs"),
    ])
    assert r.returncode == 0, r.stderr
    j = decode_json(r)
    assert len(j["results"]) == 3
    assert j["results"][2]["overshoot_v"] > 0.55
    assert j["results"][2]["max_rx_clamp_current_a"] > 0.01
    ok("simulate sstl18_fast.ibs 3-corner Bergeron captures overshoot & ESD clamp current")

    # 20. simulate with 65-ohm receiver parallel termination eliminates overshoot
    r = run_cli([
        "simulate", "--driver", "SSTL18_FAST", "--receiver", "SSTL18_RX",
        "--z0", "65", "--td-ns", "0.8", "--bounces", "14", "--corner", "max",
        "--rx-r-term", "65", "--rx-v-term", "0.9",
        str(EXAMPLES / "sstl18_fast.ibs"),
    ])
    assert r.returncode == 0, r.stderr
    assert decode_json(r)["result"]["overshoot_v"] < 1e-9
    ok("simulate --rx-r-term 65 --rx-v-term 0.9 eliminates overshoot")

    # 21. diff cmos33_io.ibs vs cmos33_io_si_twin.ibs -> 0.0 drift, exit 0
    r = run_cli([
        "diff", "--v-tol", "1e-12", "--i-tol", "1e-12",
        str(EXAMPLES / "cmos33_io.ibs"),
        str(EXAMPLES / "cmos33_io_si_twin.ibs"),
    ])
    assert r.returncode == 0, r.stdout
    dj = decode_json(r)["diff"]
    assert dj["passed"] is True
    assert dj["max_iv_delta_a"] == 0.0 and dj["max_dc_point_delta_v"] == 0.0
    ok("diff cmos33_io vs SI-unit twin yields exact 0.0 drift (exit 0)")

    # 22. diff cmos33_io.ibs vs defect_vt_mismatch.ibs -> exit 3
    r = run_cli([
        "diff", "--v-tol", "0.01",
        str(EXAMPLES / "cmos33_io.ibs"),
        str(EXAMPLES / "defect_vt_mismatch.ibs"),
    ])
    assert r.returncode == 3
    assert decode_json(r)["diff"]["passed"] is False
    ok("diff catches V-t regression with exit 3")

    with tempfile.TemporaryDirectory(prefix="ibis-cli-test-") as td:
        tdir = pathlib.Path(td)

        # 23. format --out --exclusive + collision protection
        fmt_out = tdir / "canonical.ibs"
        r1 = run_cli(["format", "--out", str(fmt_out), "--exclusive", str(EXAMPLES / "cmos33_io.ibs")])
        assert r1.returncode == 0 and fmt_out.is_file()
        orig_bytes = fmt_out.read_bytes()
        r2 = run_cli(["format", "--out", str(fmt_out), "--exclusive", str(EXAMPLES / "sstl18_fast.ibs")])
        assert r2.returncode == 2
        assert fmt_out.read_bytes() == orig_bytes
        ok("format --out --exclusive atomic write & collision protection (exit 2)")

        # 24. render-svg --out --exclusive
        svg_out = tdir / "dashboard.svg"
        r = run_cli([
            "render-svg", "--driver", "CMOS33_IO", "--receiver", "CMOS33_IN",
            "--title", "CI <Test & SVG>", "--out", str(svg_out), "--exclusive",
            str(EXAMPLES / "cmos33_io.ibs"),
        ])
        assert r.returncode == 0
        svg_txt = svg_out.read_text(encoding="utf-8")
        assert svg_txt.startswith("<svg ") and "</svg>" in svg_txt and "&lt;Test &amp; SVG&gt;" in svg_txt
        ok("render-svg --out --exclusive produces valid XML-escaped SVG")

        # 25. render-html --out
        html_out = tdir / "report.html"
        r = run_cli([
            "render-html", "--driver", "SSTL18_FAST", "--receiver", "SSTL18_RX",
            "--z0", "65", "--out", str(html_out),
            str(EXAMPLES / "sstl18_fast.ibs"),
        ])
        assert r.returncode == 0
        html_txt = html_out.read_text(encoding="utf-8")
        assert html_txt.startswith("<!DOCTYPE html>") and "<svg " in html_txt and "</html>" in html_txt
        ok("render-html --out produces standalone offline HTML SI report")

        # 26. Non-ASCII + space path & cross-CWD invocation
        unicode_ibs = tdir / "信号 完整性 模型.ibs"
        shutil.copyfile(EXAMPLES / "cmos33_io.ibs", unicode_ibs)
        r = run_cli(["audit", str(unicode_ibs)], cwd=tdir)
        assert r.returncode == 0 and decode_json(r)["audit"]["certified"] is True
        ok("non-ASCII space path & cross-CWD invocation passes cleanly")

        # 27. Invalid numeric option returns exit 2
        r = run_cli(["simulate", "--z0", "notanumber", str(EXAMPLES / "cmos33_io.ibs")])
        assert r.returncode == 2
        ok("invalid numeric CLI option rejected with exit 2")

        # 28. Half-specified termination or negative --rx-r-term returns exit 2
        r1 = run_cli(["simulate", "--rx-r-term", "65", str(EXAMPLES / "sstl18_fast.ibs")])
        r2 = run_cli(["simulate", "--rx-v-term", "0.9", str(EXAMPLES / "sstl18_fast.ibs")])
        r3 = run_cli(["simulate", "--rx-r-term", "-50", "--rx-v-term", "0.9", str(EXAMPLES / "sstl18_fast.ibs")])
        assert r1.returncode == 2 and r2.returncode == 2 and r3.returncode == 2
        ok("half-specified or non-positive --rx-r-term rejected with exit 2")

        # 29. Non-positive --vt-tol-pct rejected with exit 2
        r = run_cli(["audit", "--vt-tol-pct", "-1", str(EXAMPLES / "cmos33_io.ibs")])
        assert r.returncode == 2
        ok("non-positive --vt-tol-pct rejected fail-closed with exit 2")

        # 30. Unterminated Open_drain simulate fails closed with exit 2 (prevents floating 14.9V)
        r = run_cli(["simulate", "--driver", "I2C_OD", "--receiver", "I2C_OD", str(EXAMPLES / "i2c_opendrain.ibs")])
        assert r.returncode == 2
        assert decode_json(r)["ok"] is False
        ok("unterminated Open_drain simulate fails closed with exit 2")

        # 31. inspect & audit ddr3_selector.ibs reports [Model Selector] and certifies cleanly
        ri = run_cli(["inspect", str(EXAMPLES / "ddr3_selector.ibs")])
        assert ri.returncode == 0, ri.stderr
        ji = decode_json(ri)
        assert ji["summary"]["model_selector_count"] == 1
        assert ji["model_selectors"][0]["name"] == "DDR3_DQ_SEL"
        ra = run_cli(["audit", str(EXAMPLES / "ddr3_selector.ibs")])
        assert ra.returncode == 0, ra.stderr
        assert decode_json(ra)["audit"]["certified"] is True
        ok("ddr3_selector.ibs [Model Selector] + [Model Spec] inspect & audit pass (exit 0)")

        # 32. diff on open-drain and ddr3_selector yields 0.0 drift (exit 0)
        rd1 = run_cli(["diff", str(EXAMPLES / "i2c_opendrain.ibs"), str(EXAMPLES / "i2c_opendrain.ibs")])
        rd2 = run_cli(["diff", str(EXAMPLES / "ddr3_selector.ibs"), str(EXAMPLES / "ddr3_selector.ibs")])
        assert rd1.returncode == 0 and rd2.returncode == 0
        assert decode_json(rd1)["diff"]["max_bergeron_delta_v"] == 0.0
        assert decode_json(rd2)["diff"]["max_bergeron_delta_v"] == 0.0
        ok("diff on i2c_opendrain & ddr3_selector passes with 0.0 Bergeron drift")

    assert passed == 32, f"Expected 32 checks, got {passed}"
    print(f"PASS All {passed} Node.js CLI consumer contract checks succeeded!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
