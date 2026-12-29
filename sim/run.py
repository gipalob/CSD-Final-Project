#!/usr/bin/env python3
"""Build and run the simulations with Icarus Verilog.

  python3 sim/run.py                 # current sources
  python3 sim/run.py --rev 38ecf1c   # the 2025 sources, from git history
"""
import argparse, pathlib, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parent.parent
SIM = ROOT / "sim"
OLD = "Final Project/FinalProj"   # layout before the repository was reorganised
SOURCES = {  # name: (path now, path in older revisions)
    "top.v": ("rtl/top.v", f"{OLD}/top.v"),
    "StateController.v": ("rtl/StateController.v", f"{OLD}/StateController.v"),
    "audio/i2c_av_config.v": ("rtl/audio/i2c_av_config.v", f"{OLD}/audio/i2c_av_config.v"),
}
CASES = ["record", "playback", "long", "pause", "switch", "delete", "delete_all",
         "full", "max_files", "strobe", "oled", "volume"]

def compile_(out, top, files):
    r = subprocess.run(["iverilog", "-g2012", "-s", top, "-o", str(out), *map(str, files)],
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"compile failed for {top}:\n{r.stderr}")

def sources(rev, tmp):
    if not rev:
        return {f: ROOT / now for f, (now, _) in SOURCES.items()}
    paths = {}
    for f, candidates in SOURCES.items():
        for path in candidates:
            r = subprocess.run(["git", "-C", str(ROOT), "show", f"{rev}:{path}"], capture_output=True)
            if r.returncode == 0:
                break
        else:
            sys.exit(f"{f} not found in revision {rev}")
        data = r.stdout
        paths[f] = tmp / pathlib.Path(f).name
        paths[f].write_bytes(hoist(data.decode()) if f == "StateController.v" else data)
    return paths

def hoist(text):
    """The 2025 StateController uses `address` and `RAM_stop` before declaring
    them, which ISE accepts and Icarus does not. Move the two declarations to the
    top of the module; no logic changes."""
    moved = ["reg [25:0] address;", "localparam  RAM_stop        = 4'b0111;"]
    if not all(m in text for m in moved):
        return text.encode()
    for m in moved:
        text = text.replace(m, "", 1)
    body = text.index(");", text.index("module StateController")) + 2
    return (text[:body] + "\n    " + "\n    ".join(moved) + text[body:]).encode()

def build(src, tmp):
    compile_(tmp / "top.vvp", "top_tb",
             [SIM / "top_tb.v", src["top.v"], src["StateController.v"],
              SIM / "models/board.v", SIM / "models/fifo_generator_v9_3.v"])
    compile_(tmp / "i2c.vvp", "i2c_tb", [SIM / "i2c_tb.v", src["audio/i2c_av_config.v"]])

def run_all(tmp):
    def one(case):
        cmd = ["vvp", "-n", str(tmp / "i2c.vvp")] if case == "i2c_volume" else \
              ["vvp", "-n", str(tmp / "top.vvp"), f"+case={case}"]
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=120).stdout
        except subprocess.TimeoutExpired:
            out = "  FAIL: wall-clock timeout"
        return case, f"PASS {case}" in out, out
    with ThreadPoolExecutor(max_workers=4) as pool:
        return list(pool.map(one, CASES + ["i2c_volume"]))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--rev", help="test the sources from this git revision")
    args = ap.parse_args()
    with tempfile.TemporaryDirectory() as d:
        tmp = pathlib.Path(d)
        build(sources(args.rev, tmp), tmp)
        results = run_all(tmp)
    for case, ok, out in results:
        print(f"{'PASS' if ok else 'FAIL'}  {case}")
        for line in out.splitlines():
            if "FAIL:" in line:
                print("    ", line.strip())
    failed = sum(not ok for _, ok, _ in results)
    print(f"{len(results) - failed}/{len(results)} passed")
    sys.exit(1 if failed else 0)
