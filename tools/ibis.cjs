#!/usr/bin/env node
"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");

const HELP_TEXT = `moonbit-ibis CLI (ANSI/EIA-656 IBIS Codec, IBISCHK Auditor, DC Solver & Bergeron Simulator)

Usage:
  node tools/ibis.cjs --help
  node tools/ibis.cjs inspect [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)
  node tools/ibis.cjs format [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)
  node tools/ibis.cjs audit [--vt-tol-pct <pct>] [--vt-tol-mv <mV>] [--no-strict-sweep] [--lenient-refs] [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)
  node tools/ibis.cjs dc-point [--model <name>] [--state <low|high|hiz>] [--corner <typ|min|max|all>] [--r-load <ohm>] [--v-term <V>] [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)
  node tools/ibis.cjs simulate [--driver <name>] [--receiver <name>] [--z0 <ohm>] [--td-ns <ns>] [--bounces <n>] [--edge <rising|falling>] [--corner <typ|min|max|all>] [--rx-r-term <ohm>] [--rx-v-term <V>] [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)
  node tools/ibis.cjs diff [--v-tol <V>] [--i-tol <A>] [--z0 <ohm>] [--td-ns <ns>] [--out <file> [--exclusive]] <baseline.ibs> <candidate.ibs>
  node tools/ibis.cjs render-svg [--driver <name>] [--receiver <name>] [--z0 <ohm>] [--td-ns <ns>] [--bounces <n>] [--edge <rising|falling>] [--title <text>] [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)
  node tools/ibis.cjs render-html [--driver <name>] [--receiver <name>] [--z0 <ohm>] [--td-ns <ns>] [--bounces <n>] [--edge <rising|falling>] [--title <text>] [--out <file> [--exclusive]] (<input.ibs> | --stdin | -)

Options:
  --stdin              Read raw IBIS bytes from standard input (equivalent to '-')
  --out <file>         Write output to <file> (JSON for inspect/audit/dc-point/simulate/diff, raw text for format/svg/html)
  --exclusive          Atomically publish --out via temp file + fsync + hard link; fail if target already exists

JSON Schema:
  All JSON responses include "schema": "moonbit.ibis.v1".

Exit codes:
  0  Success / valid / audit certified / diff within tolerance
  2  CLI usage, file I/O, exclusive collision, encoding error, or IBIS syntax/parse error
  3  IBISCHK audit gate failed (certified=false) or snapshot diff gate failed (passed=false)
`;

function loadCore() {
  const root = path.resolve(__dirname, "..");
  const candidates = [
    path.join(root, "_build", "js", "release", "build", "js", "js.js"),
    path.join(root, "_build", "js", "debug", "build", "js", "js.js"),
  ];
  for (const p of candidates) {
    if (fs.existsSync(p)) {
      return require(p);
    }
  }
  console.error(
    "Compiled MoonBit JS bundle not found. Run: moon build --target js --release"
  );
  process.exit(2);
}

function readRawInput(argPath) {
  let raw;
  if (argPath === "-") {
    try {
      raw = fs.readFileSync(0);
    } catch (err) {
      console.error(`Failed to read stdin: ${err.message}`);
      process.exit(2);
    }
    if (raw.length === 0) {
      console.error("Empty stdin IBIS input");
      process.exit(2);
    }
  } else {
    try {
      raw = fs.readFileSync(argPath);
    } catch (err) {
      console.error(`Failed to read file '${argPath}': ${err.message}`);
      process.exit(2);
    }
  }
  return new Uint8Array(raw.buffer, raw.byteOffset, raw.byteLength);
}

function writeFileOutput(destPath, content, exclusive) {
  const resolved = path.resolve(destPath);
  const parent = path.dirname(resolved);
  const buf = Buffer.isBuffer(content) ? content : Buffer.from(content, "utf8");
  if (!exclusive) {
    try {
      fs.writeFileSync(resolved, buf);
      return;
    } catch (err) {
      console.error(`Failed to write '${destPath}': ${err.message}`);
      process.exit(2);
    }
  }
  const tmpName = `.ibis-tmp-${process.pid}-${crypto.randomBytes(6).toString("hex")}`;
  const tmpPath = path.join(parent, tmpName);
  let fd = null;
  let linked = false;
  try {
    fd = fs.openSync(tmpPath, "wx", 0o644);
    fs.writeFileSync(fd, buf);
    fs.fsyncSync(fd);
    fs.closeSync(fd);
    fd = null;
    fs.linkSync(tmpPath, resolved);
    linked = true;
  } catch (err) {
    if (fd !== null) {
      try {
        fs.closeSync(fd);
      } catch (_) {}
    }
    try {
      if (fs.existsSync(tmpPath)) {
        fs.unlinkSync(tmpPath);
      }
    } catch (_) {}
    console.error(`Failed exclusive publish to '${destPath}': ${err.message}`);
    process.exit(2);
  }
  try {
    fs.unlinkSync(tmpPath);
  } catch (err) {
    console.error(
      `Published '${destPath}' but failed cleaning temp '${tmpPath}': ${err.message}`
    );
    process.exit(2);
  }
  if (!linked) {
    process.exit(2);
  }
}

function writeStdoutAndExit(text, exitCode) {
  process.stdout.on("error", (err) => {
    console.error(`stdout: ${err.message}`);
    process.exit(2);
  });
  process.stdout.write(text, () => {
    process.exit(exitCode);
  });
}

function parseIntOpt(name, raw) {
  if (!/^-?\d+$/.test(raw)) {
    console.error(`${name} must be an integer, got '${raw}'`);
    process.exit(2);
  }
  const n = Number(raw);
  if (!Number.isSafeInteger(n)) {
    console.error(`${name} out of integer range: '${raw}'`);
    process.exit(2);
  }
  return n;
}

function parseFloatOpt(name, raw) {
  if (raw === undefined || raw === "" || !/^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(raw)) {
    console.error(`${name} must be a finite number, got '${raw}'`);
    process.exit(2);
  }
  const n = Number(raw);
  if (!Number.isFinite(n)) {
    console.error(`${name} must be finite, got '${raw}'`);
    process.exit(2);
  }
  return n;
}

function parseArgs(argv) {
  const opts = {
    stdin: false,
    out: null,
    exclusive: false,
    vtTolPct: 2.0,
    vtTolMv: 5.0,
    strictSweep: true,
    checkPinRefs: true,
    model: "",
    driver: "",
    receiver: "",
    state: "high",
    corner: "all",
    rLoad: 50.0,
    vTerm: 0.0,
    z0: 50.0,
    tdNs: 1.0,
    bounces: 12,
    edge: "rising",
    rxRTerm: 0.0,
    rxVTerm: 0.0,
    hasRxRTerm: false,
    hasRxVTerm: false,
    vTol: 0.01,
    iTol: 0.001,
    title: "",
  };
  const positional = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const needVal = () => {
      if (i + 1 >= argv.length) {
        console.error(`Option ${a} requires a value`);
        process.exit(2);
      }
      return argv[++i];
    };
    if (a === "--stdin") {
      opts.stdin = true;
    } else if (a === "--exclusive") {
      opts.exclusive = true;
    } else if (a === "--no-strict-sweep") {
      opts.strictSweep = false;
    } else if (a === "--lenient-refs") {
      opts.checkPinRefs = false;
    } else if (a === "--out") {
      opts.out = needVal();
    } else if (a === "--vt-tol-pct") {
      opts.vtTolPct = parseFloatOpt(a, needVal());
    } else if (a === "--vt-tol-mv") {
      opts.vtTolMv = parseFloatOpt(a, needVal());
    } else if (a === "--model") {
      opts.model = needVal();
    } else if (a === "--driver") {
      opts.driver = needVal();
    } else if (a === "--receiver") {
      opts.receiver = needVal();
    } else if (a === "--state") {
      opts.state = needVal();
    } else if (a === "--corner") {
      opts.corner = needVal();
    } else if (a === "--r-load") {
      opts.rLoad = parseFloatOpt(a, needVal());
    } else if (a === "--v-term") {
      opts.vTerm = parseFloatOpt(a, needVal());
    } else if (a === "--z0") {
      opts.z0 = parseFloatOpt(a, needVal());
    } else if (a === "--td-ns") {
      opts.tdNs = parseFloatOpt(a, needVal());
    } else if (a === "--bounces") {
      opts.bounces = parseIntOpt(a, needVal());
    } else if (a === "--edge") {
      opts.edge = needVal();
    } else if (a === "--rx-r-term") {
      opts.rxRTerm = parseFloatOpt(a, needVal());
      opts.hasRxRTerm = true;
    } else if (a === "--rx-v-term") {
      opts.rxVTerm = parseFloatOpt(a, needVal());
      opts.hasRxVTerm = true;
    } else if (a === "--v-tol") {
      opts.vTol = parseFloatOpt(a, needVal());
    } else if (a === "--i-tol") {
      opts.iTol = parseFloatOpt(a, needVal());
    } else if (a === "--title") {
      opts.title = needVal();
    } else if (a === "-") {
      positional.push(a);
    } else if (a.startsWith("-")) {
      console.error(`Unknown option: ${a}`);
      process.exit(2);
    } else {
      positional.push(a);
    }
  }
  return { opts, positional };
}

function resolveSingleInput(opts, positional) {
  if (opts.stdin && positional.length > 0) {
    console.error("Cannot combine --stdin with a positional input file");
    process.exit(2);
  }
  if (opts.stdin) {
    return readRawInput("-");
  }
  if (positional.length !== 1) {
    console.error("Expected exactly 1 input file path (or --stdin / -)");
    process.exit(2);
  }
  return readRawInput(positional[0]);
}

function emitJsonResult(rawJson, opts, gateExitCodeFn) {
  let obj;
  try {
    obj = JSON.parse(rawJson);
  } catch (err) {
    console.error(`Internal JSON parse error: ${err.message}`);
    process.exit(2);
  }
  const pretty = JSON.stringify(obj, null, 2) + "\n";
  if (!obj.ok) {
    writeStdoutAndExit(pretty, 2);
    return;
  }
  const code = gateExitCodeFn ? gateExitCodeFn(obj) : 0;
  if (opts.out) {
    writeFileOutput(opts.out, pretty, opts.exclusive);
    writeStdoutAndExit(pretty, code);
  } else {
    writeStdoutAndExit(pretty, code);
  }
}

function main() {
  const args = process.argv.slice(2);
  if (args.length === 0 || args[0] === "--help" || args[0] === "-h") {
    writeStdoutAndExit(HELP_TEXT, 0);
    return;
  }
  const cmd = args[0];
  const { opts, positional } = parseArgs(args.slice(1));
  if (opts.exclusive && !opts.out) {
    console.error("--exclusive requires --out <file>");
    process.exit(2);
  }
  const core = loadCore();

  if (cmd === "inspect") {
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.inspect_ibis_bytes_json(bytes);
    emitJsonResult(raw, opts, null);
  } else if (cmd === "format") {
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.format_ibis_bytes_json(bytes);
    const obj = JSON.parse(raw);
    if (!obj.ok) {
      writeStdoutAndExit(JSON.stringify(obj, null, 2) + "\n", 2);
      return;
    }
    if (opts.out) {
      writeFileOutput(opts.out, obj.ibis_text, opts.exclusive);
      const summary = JSON.stringify(
        {
          ok: true,
          schema: obj.schema,
          roundtrip_exact: obj.roundtrip_exact,
          out: opts.out,
          bytes: Buffer.byteLength(obj.ibis_text, "utf8"),
        },
        null,
        2
      ) + "\n";
      writeStdoutAndExit(summary, 0);
    } else {
      writeStdoutAndExit(obj.ibis_text, 0);
    }
  } else if (cmd === "audit") {
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.audit_ibis_bytes_json(
      bytes,
      opts.vtTolPct,
      opts.vtTolMv,
      opts.strictSweep,
      opts.checkPinRefs
    );
    emitJsonResult(raw, opts, (obj) => (obj.audit && obj.audit.certified ? 0 : 3));
  } else if (cmd === "dc-point") {
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.dc_point_bytes_json(
      bytes,
      opts.model,
      opts.state,
      opts.corner,
      opts.rLoad,
      opts.vTerm
    );
    emitJsonResult(raw, opts, null);
  } else if (cmd === "simulate") {
    if (opts.hasRxRTerm !== opts.hasRxVTerm) {
      console.error("--rx-r-term and --rx-v-term must both be provided or both omitted");
      process.exit(2);
    }
    if (opts.hasRxRTerm && opts.rxRTerm <= 0.0) {
      console.error(`--rx-r-term must be strictly positive, got ${opts.rxRTerm}`);
      process.exit(2);
    }
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.simulate_bergeron_bytes_json(
      bytes,
      opts.driver,
      opts.receiver,
      opts.z0,
      opts.tdNs,
      opts.bounces,
      opts.edge,
      opts.corner,
      opts.rxRTerm,
      opts.rxVTerm
    );
    emitJsonResult(raw, opts, null);
  } else if (cmd === "diff") {
    if (positional.length !== 2) {
      console.error("diff requires exactly 2 files: <baseline.ibs> <candidate.ibs>");
      process.exit(2);
    }
    const baseBytes = readRawInput(positional[0]);
    const candBytes = readRawInput(positional[1]);
    const raw = core.diff_ibis_bytes_json(
      baseBytes,
      candBytes,
      opts.vTol,
      opts.iTol,
      opts.z0,
      opts.tdNs
    );
    emitJsonResult(raw, opts, (obj) => (obj.diff && obj.diff.passed ? 0 : 3));
  } else if (cmd === "render-svg") {
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.render_svg_bytes(
      bytes,
      opts.driver,
      opts.receiver,
      opts.z0,
      opts.tdNs,
      opts.bounces,
      opts.edge,
      opts.title
    );
    if (!raw.startsWith("<svg ")) {
      writeStdoutAndExit(raw + "\n", 2);
      return;
    }
    if (opts.out) {
      writeFileOutput(opts.out, raw, opts.exclusive);
      const meta = JSON.stringify(
        {
          ok: true,
          schema: "moonbit.ibis.v1",
          format: "svg",
          out: opts.out,
          bytes: Buffer.byteLength(raw, "utf8"),
        },
        null,
        2
      ) + "\n";
      writeStdoutAndExit(meta, 0);
    } else {
      writeStdoutAndExit(raw, 0);
    }
  } else if (cmd === "render-html") {
    const bytes = resolveSingleInput(opts, positional);
    const raw = core.render_html_bytes(
      bytes,
      opts.driver,
      opts.receiver,
      opts.z0,
      opts.tdNs,
      opts.bounces,
      opts.edge,
      opts.title
    );
    if (!raw.startsWith("<!DOCTYPE html>")) {
      writeStdoutAndExit(raw + "\n", 2);
      return;
    }
    if (opts.out) {
      writeFileOutput(opts.out, raw, opts.exclusive);
      const meta = JSON.stringify(
        {
          ok: true,
          schema: "moonbit.ibis.v1",
          format: "html",
          out: opts.out,
          bytes: Buffer.byteLength(raw, "utf8"),
        },
        null,
        2
      ) + "\n";
      writeStdoutAndExit(meta, 0);
    } else {
      writeStdoutAndExit(raw, 0);
    }
  } else {
    console.error(`Unknown subcommand '${cmd}'. Run with --help for usage.`);
    process.exit(2);
  }
}

main();
