# Simulation

Requires Icarus Verilog and Python 3.

    python3 sim/run.py                 # all tests
    python3 sim/run.py --rev 38ecf1c   # the same tests on the 2025 sources
    python3 sim/mutants.py             # re-inject each fixed bug; a test must catch it
    python3 sim/wav_demo.py            # record and play back a tune

`top_tb.v` drives the real `top.v`, `StateController.v` and `i2c_av_config.v`
the way the PicoBlaze firmware does. `models/` stands in for the Xilinx FIFOs
and clocking, the DDR2 interface, the codec and the CPU.

## What this does not show

- Nothing here has been run on the board since these fixes.
- Simulation cannot show metastability; the clock-domain crossings are reviewed, not proven.
- The PicoBlaze firmware is not executed. Its one-line fix in `program.psm` is
  untested and needs reassembling with KCPSM6.
- The OLED driver (VHDL) is not simulated.
