#!/usr/bin/env python3
"""Build and run the standalone external public-package consumer (`examples/public_consumer`)
inside an isolated `moon work` workspace across JS, Wasm-GC, and Native backends."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP = {"_build", ".git", ".mooncakes", "__pycache__", "node_modules"}


def copy_tree(src: Path, dst: Path) -> None:
    def ignore(directory, names):
        return [n for n in names if n in SKIP]

    shutil.copytree(src, dst, ignore=ignore)


def run_cmd(cmd, cwd: Path, env: dict) -> str:
    proc = subprocess.run(
        cmd,
        cwd=str(cwd),
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"Command {cmd} failed ({proc.returncode}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc.stdout


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="ibis-pub-consumer-") as td:
        ws = Path(td)
        product = ws / "product"
        receiver = ws / "receiver"
        copy_tree(ROOT, product)
        shutil.copytree(ROOT / "examples" / "public_consumer", receiver)
        nested = product / "examples" / "public_consumer"
        if nested.exists():
            shutil.rmtree(nested)

        env = os.environ.copy()
        run_cmd(["moon", "work", "init", "./product", "./receiver"], ws, env)
        env["MOON_WORK"] = str((ws / "moon.work").resolve())

        results = {}
        for target in ("js", "wasm-gc", "native"):
            run_cmd(
                ["moon", "-C", str(receiver), "check", "--target", target, "--deny-warn"],
                ws,
                env,
            )
            out = run_cmd(
                ["moon", "-C", str(receiver), "run", ".", "--target", target],
                ws,
                env,
            )
            lines = [ln.strip() for ln in out.splitlines() if ln.strip().startswith("{")]
            assert lines, f"No JSON output from public_consumer on {target}:\n{out}"
            payload = json.loads(lines[-1])
            assert payload["ok"] is True, f"public_consumer ok=False on {target}: {payload}"
            assert payload["roundtrip_exact"] is True
            assert payload["clean_certified"] is True
            assert payload["ddr_selectors"] == 1
            assert payload["defect_certified"] is False
            assert payload["defect_errors"] >= 3
            assert payload["si_twin_passed"] is True
            assert payload["si_twin_max_iv_delta"] == 0.0
            assert payload["si_twin_max_dc_delta"] == 0.0
            assert payload["sstl_max_overshoot_v"] > 0.55
            assert payload["sstl_max_clamp_a"] > 0.01
            assert payload["svg_bytes"] > 2000
            assert payload["html_bytes"] > 4000
            results[target] = payload
            print(
                f"  PASS public_consumer [{target:7s}] | dc_hi={payload['sstl_dc_high_v']:.6f}V "
                f"| sstl_ov={payload['sstl_max_overshoot_v']*1000:.2f}mV "
                f"| svg={payload['svg_bytes']}B | html={payload['html_bytes']}B"
            )

        base = results["js"]
        for t in ("wasm-gc", "native"):
            cur = results[t]
            for k in (
                "roundtrip_exact",
                "clean_certified",
                "defect_certified",
                "defect_errors",
                "si_twin_passed",
                "si_twin_max_iv_delta",
                "si_twin_max_dc_delta",
                "svg_bytes",
                "html_bytes",
            ):
                assert cur[k] == base[k], (
                    f"Cross-backend mismatch on {k}: js={base[k]} vs {t}={cur[k]}"
                )
            for fk in ("sstl_dc_high_v", "sstl_max_overshoot_v", "sstl_max_clamp_a"):
                assert abs(cur[fk] - base[fk]) < 1e-13, (
                    f"Cross-backend float drift on {fk}: js={base[fk]} vs {t}={cur[fk]}"
                )

    print("PASS Standalone public-package consumer verified identically on JS, Wasm-GC, and Native!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
