#!/usr/bin/env python3
"""Record a WAV file through the simulated recorder, play it back, save the result.

  python3 sim/wav_demo.py                    # built-in tune
  python3 sim/wav_demo.py in.wav out.wav     # 16-bit mono WAV, up to 65000 samples
"""
import array, math, pathlib, subprocess, sys, tempfile, wave
import run

def tune(path, rate=8000):
    notes = [523, 659, 784, 1047, 784, 659, 523, 587, 698, 880, 698, 587, 523]
    data = array.array("h")
    for f in notes:
        n = rate // 10
        data.extend(int(12000 * math.sin(math.pi * i / n) * math.sin(2 * math.pi * f * i / rate))
                    for i in range(n))
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate); w.writeframes(data.tobytes())

def main():
    build_dir = run.SIM / "build"; build_dir.mkdir(exist_ok=True)
    if len(sys.argv) == 3:
        src, dst = map(pathlib.Path, sys.argv[1:])
    else:
        src, dst = build_dir / "tune_in.wav", build_dir / "tune_out.wav"
        tune(src)
    with wave.open(str(src)) as w:
        if (w.getnchannels(), w.getsampwidth()) != (1, 2):
            sys.exit("input must be 16-bit mono")
        rate, samples = w.getframerate(), array.array("h", w.readframes(w.getnframes()))
    if not 0 < len(samples) <= 65000:
        sys.exit("input must hold 1 to 65000 samples")

    with tempfile.TemporaryDirectory() as d:
        tmp = pathlib.Path(d)
        run.build(run.sources(None, tmp), tmp)
        (tmp / "in.hex").write_text("".join(f"{s & 0xFFFF:04x}\n" for s in samples))
        subprocess.run(["vvp", "-n", str(tmp / "top.vvp"), "+case=wav", f"+len={len(samples)}",
                        f"+in={tmp / 'in.hex'}", f"+out={tmp / 'out.hex'}"],
                       check=True, capture_output=True)
        out = [int(x, 16) for x in (tmp / "out.hex").read_text().split()]
    out = array.array("h", (v - 65536 if v > 32767 else v for v in out))

    # playback starts after a short silence; line the two up and compare exactly
    first = next(i for i, s in enumerate(samples) if s)
    matched, start = 0, 0
    for i, s in enumerate(out):
        if s == samples[first]:
            j = i - first
            n = 0
            while first + n < len(samples) - 2 and i + n < len(out) and out[i + n] == samples[first + n]:
                n += 1
            if n > matched:
                matched, start = n, j
    with wave.open(str(dst), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(out[max(start, 0):max(start, 0) + len(samples)].tobytes())
    print(f"{matched} of {len(samples) - first} samples after the first sound match exactly; wrote {dst}")
    sys.exit(0 if matched >= len(samples) - first - 2 else 1)

if __name__ == "__main__":
    main()
