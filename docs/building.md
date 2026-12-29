# Building for the Anvyl board

Target: XC6SLX45-CSG484-3, Xilinx ISE 14.7. **This has not been tried since the
repository was reorganised**, so expect to fix a path or two in `FinalProj.xise`.

Not included, because they cannot be redistributed or are generated:

| Needed at | What to do |
|---|---|
| `rtl/kcpsm6.v` | Download KCPSM6 (PicoBlaze) from AMD. |
| `firmware/program.v` | Assemble `firmware/program.psm` with the KCPSM6 assembler. |
| `rtl/audio/audio_codec.v`, `i2c_controller.v`, `clk_wiz_v3_6.vhd` | From the SSM2603 audio demo for the Anvyl board (supplied with the course). |
| `ip/` cores | Open each `.xco` in Core Generator and regenerate. |

Notes from 2025, for ISE on Linux: the RAM and clock wizard generators failed
under the bundled `java4` runtime and `libstdc++`, so put a newer Java first on
ISE's path.
