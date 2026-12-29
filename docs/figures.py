#!/usr/bin/env python3
"""Regenerate docs/before-after.png: one tune through the 2025 and current designs.
Needs matplotlib as well as Icarus."""
import array, pathlib, subprocess, sys, tempfile, wave
ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "sim"))
import run, wav_demo
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

BEFORE = "38ecf1c"

def signed(path):
    return [v - 65536 if v > 32767 else v for v in (int(x, 16) for x in path.read_text().split()
                                                    if not x.startswith("x"))]

def simulate(rev, samples):
    with tempfile.TemporaryDirectory() as d:
        t = pathlib.Path(d)
        run.build(run.sources(rev, t), t)
        (t / "in.hex").write_text("".join(f"{s & 0xFFFF:04x}\n" for s in samples))
        subprocess.run(["vvp", "-n", str(t / "top.vvp"), "+case=wav", f"+len={len(samples)}",
                        f"+in={t / 'in.hex'}", f"+out={t / 'out.hex'}", f"+mem={t / 'mem.hex'}"],
                       check=True, capture_output=True)
        return signed(t / "mem.hex"), signed(t / "out.hex")[:len(samples) + 40]

with tempfile.TemporaryDirectory() as d:
    p = pathlib.Path(d) / "tune.wav"
    wav_demo.tune(p)
    with wave.open(str(p)) as w:
        samples = array.array("h", w.readframes(w.getnframes()))

fig, axes = plt.subplots(3, 2, figsize=(11, 6), sharex=True, sharey=True)
for col, (title, rev) in enumerate([("2025 submission", BEFORE), ("Fixed", None)]):
    mem, out = simulate(rev, samples)
    for row, (label, data) in enumerate([("microphone", samples), ("written to DDR2", mem),
                                         ("speaker", out)]):
        ax = axes[row][col]
        ax.plot(range(len(data)), data, linewidth=0.4)
        ax.set_xlim(0, len(samples))
        if not data or not any(data):
            ax.text(0.5, 0.5, "nothing" if not data else "silence", transform=ax.transAxes, ha="center")
        if col == 0: ax.set_ylabel(label)
        if row == 0: ax.set_title(title)
for ax in axes[2]: ax.set_xlabel("sample")
fig.suptitle("Record, then play back (simulation)")
fig.tight_layout()
fig.savefig(ROOT / "docs/before-after.png", dpi=130)
