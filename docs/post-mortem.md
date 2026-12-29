# Why recording and playback failed

## What we concluded in 2025

The design missed several timing constraints in ISE, and we attributed the
failure of record and playback to that, most likely in the clocking or the memory
interface. Menus and OLED output, which did work, were unaffected.

## What was actually wrong

Simulating the top level shows the audio path could not have worked even with
timing met.

| Bug | Effect |
|---|---|
| Record FIFO output wired to a misspelled net, `data_In` | Nothing from the microphone could reach memory. Verilog silently declared a new 1-bit wire. |
| RAM state register declared 1 bit wide for 8 states | The memory FSM could not leave its first two states. |
| Capture wrote a word on nearly every audio clock | The FIFO flooded instead of receiving one word per sample. |
| `if (RAM_stop)` tested a constant | Playback restarted continually; pause and stop could not be reached. |
| Read-done state never entered; no check for a full FIFO | Reads could not advance, and long files would overrun. |
| File count incremented at both start and end | Recordings were numbered wrongly. |
| Delete state never advanced | Deleting one message stalled the controller. |
| Commands decoded without `write_strobe` | Ordinary processor activity could look like a command. |
| Volume arithmetic overflowed 7 bits above level 8 | Turning the volume up made it nearly silent. |
| Codec registers written only at start-up | Volume changes never reached the codec. |
| Firmware left its "recording" flag set after a stop | The next recording was ignored. |

## How it was fixed

The controller kept its module interface; its two state machines were rewritten.
Commands are now one-cycle pulses, level signals cross clock domains through
synchronizers, and FIFOs are reset after each recording or playback. Each fix in
Verilog has a test that fails when the bug is put back (`sim/mutants.py`). The
firmware fix is untested.

## What is still open

- Timing closure. The 2025 failures were real and have not been re-measured.
- The clock-domain crossings have been reviewed but not analyzed with a CDC tool.
- Nothing has run on the board since the fixes.

## Lessons

Simulate each interface before building the whole. A testbench with a simple
memory model finds most of these in seconds, without ISE. Verilog's implicit
nets hid the worst one: `` `default_nettype none `` would have made it a compile
error. So would a lint pass for width mismatches.
