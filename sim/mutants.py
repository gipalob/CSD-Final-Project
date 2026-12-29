#!/usr/bin/env python3
"""Re-inject each 2025 bug into the fixed sources; a test must catch every one."""
import pathlib, sys, tempfile
import run

M = [  # name, file, fixed text, buggy replacement
 ("RAM state register is 1 bit", "StateController.v", "reg [2:0] ram_state;", "reg ram_state;"),
 ("FIFO output not connected to DDR2", "StateController.v", ".dout(data_in),", ".dout(),"),
 ("a word every audio clock, not per frame", "StateController.v",
  "end else if (sample_end[0] && !record_fifo_full)", "end else if (!record_fifo_full)"),
 ("reads ignore a full playback FIFO", "StateController.v", "end else if (!playback_fifo_full) begin", "end else begin"),
 ("FIFOs keep stale audio after stop", "StateController.v", "wire fifo_reset = reset | fifo_flush;", "wire fifo_reset = reset;"),
 ("file count incremented twice", "StateController.v",
  "numAudioFiles   <= numAudioFiles + 1'b1;", "numAudioFiles   <= numAudioFiles + 2'd2;"),
 ("delete does not shift the table", "StateController.v", "if (del_idx < numAudioFiles) begin", "if (1'b0) begin"),
 ("full memory wraps over old files", "StateController.v", "next_start_addr <= end_address;",
  "next_start_addr <= end_address > max_address ? 26'b0 : end_address;"),
 ("stop acknowledgement starts a recording", "StateController.v", "if (PBstopRecording) begin", "if (1'b0) begin"),
 ("commands decoded without write_strobe", "top.v",
  "(pb_write_strobe && pb_port_id == 8'h13)", "(pb_port_id == 8'h13)"),
 ("OLED write position never reset", "top.v", "buffer_idx <= 7'd0;", ""),
 ("volume register wraps and inverts", "top.v", "7'd113 + pb_out_port[6:0];",
  "pb_out_port < 8'h08 ? 7'h79 - pb_out_port[6:0] : 7'h79 + pb_out_port[6:0];"),
 ("codec programmed only at start-up", "audio/i2c_av_config.v", "if (level_sync != level_sent)", "if (1'b0)"),
]
survived = 0
for name, f, old, new in M:
    with tempfile.TemporaryDirectory() as d:
        tmp = pathlib.Path(d)
        src = run.sources(None, tmp)
        text = src[f].read_text()
        assert text.count(old) >= 1, f"mutation text missing: {name}"
        src[f] = tmp / pathlib.Path(f).name
        src[f].write_text(text.replace(old, new, 1))
        run.build(src, tmp)
        caught = [c for c, ok, _ in run.run_all(tmp) if not ok]
    survived += not caught
    print(f"{'caught  ' if caught else 'SURVIVED'} {name}: {', '.join(caught)}")
print(f"{len(M) - survived}/{len(M)} caught")
sys.exit(1 if survived else 0)
