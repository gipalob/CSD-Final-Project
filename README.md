# FPGA audio message recorder

A push-button voice recorder for the Digilent Anvyl board (Spartan-6 XC6SLX45):
record messages to DDR2, list them on the OLED, play, pause and delete them. A
PicoBlaze soft processor runs the menus and a Verilog controller moves audio
between the codec and memory. Final project for CDA 4203, Computer System
Design, University of South Florida, Spring 2025.

**Status.** In 2025 the menus and OLED worked on the board; recording and
playback did not. In December 2026 the failure was traced to bugs in our logic,
which are now fixed, with record and playback verified **in simulation**. The fixed design
has not been rebuilt in ISE or run on hardware. See the
[post-mortem](docs/post-mortem.md).

![A tune recorded and played back by the 2025 and fixed designs](docs/before-after.png)

## Architecture

```mermaid
flowchart LR
    BTN[Buttons] --> PB[PicoBlaze<br>menu firmware]
    PB -->|command ports| SC[StateController]
    PB -->|64 characters| OLED[OLED driver]
    MIC[Microphone] --> CODEC[SSM2603 codec]
    CODEC -->|11.29 MHz| REC[record FIFO]
    REC --> SC
    SC <-->|37.5 MHz| DDR[(DDR2)]
    SC --> PLAY[playback FIFO]
    PLAY --> CODEC
    CODEC --> SPK[Speaker]
```

The controller spans three clock domains: the command FSM at 100 MHz, the memory
FSM at 37.5 MHz and audio capture and playback at the codec's 11.2896 MHz.

## User interface

```mermaid
stateDiagram-v2
    [*] --> Home
    Home --> Play: BTN3
    Home --> Record: BTN2
    Home --> Delete: BTN1
    Home --> Volume: BTN0
    Play --> NowPlaying: BTN1 select
    NowPlaying --> NowPlaying: BTN1 pause or resume
    NowPlaying --> Home: BTN0 stop
    Record --> Record: BTN3 start, BTN2 stop and save
    Delete --> Confirm: BTN1 select
    Confirm --> Home: BTN3 delete one, BTN2 delete all
```

In the list screens BTN3 and BTN2 scroll; BTN0 returns home.

## Try it

With [Icarus Verilog](https://github.com/steveicarus/iverilog) and Python 3:

```sh
python3 sim/run.py        # 13 tests of the real top level
python3 sim/wav_demo.py   # record and play back a tune; writes sim/build/tune_out.wav
python3 sim/mutants.py    # put each fixed bug back and check a test catches it
```

See [sim/README.md](sim/README.md) for what the simulation does and does not
show, and [docs/building.md](docs/building.md) to rebuild for the board.

## Known limits

- Up to 14 recordings; space is reclaimed only when all of them are deleted.
- A recording plays on a loop until stopped.
- Leaving the record screen with BTN0 does not stop the recording.
- Audio is mono: the codec interface captures and plays one channel.

## Layout

| Path | Contents |
|---|---|
| `rtl/` | Verilog and VHDL: top level, controller, codec setup, OLED driver |
| `firmware/` | PicoBlaze assembly and the screen layouts |
| `constraints/`, `ip/` | Pin and timing constraints, Core Generator settings |
| `sim/` | Testbench, board models, tests |

## Team and credits

Built by Benjamin Gipalo, Amber Nguyen and Logan White. As recorded in our 2025
report: Amber broke the problem into modules and drew the interface diagrams,
Logan prepared and checked the report and wrote some of the PicoBlaze code, and
Ben did much of the Verilog and reviewed the PicoBlaze code. The git history has
each person's commits. The 2026 fixes, tests and documentation were done by Ben
with Claude Code.

Some files are adapted from course starter code and Digilent demos (the OLED
driver, constraints, codec setup and DDR2 wrapper); their original headers are
kept. No license is granted for third-party material.
