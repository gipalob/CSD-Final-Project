// Drives the unmodified top.v through its PicoBlaze ports. Select a scenario
// with +case=NAME. Only top-level signals are observed, so the same bench runs
// against the 2025 sources and the fixed ones.
`timescale 1ns / 1ps
module top_tb;
    reg CLK = 0, reset = 1;
    reg [6:0] SW = 0;
    reg [3:0] BTN = 0;
    wire [5:0] LED;
    always #5 CLK = ~CLK;

    top dut (.CLK(CLK), .reset(reset), .SW(SW), .BTN(BTN), .LED(LED),
             .AUD_ADCDAT(1'b0));

    localparam NEW = 8'h12, DEL = 8'h13, PLAY = 8'h14, DELALL = 8'h15,
               OLED = 8'h16, PAUSE = 8'h18, VOL = 8'h11;

    integer errors = 0;
    reg [8*32-1:0] name;

    task check(input ok, input [8*64-1:0] what);
        if (ok !== 1'b1) begin errors = errors + 1; $display("  FAIL: %0s", what); end
    endtask
    // the firmware waits ~0.3 s between commands; 3 us is plenty at sim scale
    task cmd(input [7:0] port, input [7:0] value);
        begin dut.CPU.bus(port, value, 1'b1); #3000; end
    endtask
    task frames(input integer n);
        integer target;
        begin target = dut.audioSystem.in_n + n; wait (dut.audioSystem.in_n >= target); end
    endtask
    // record n frames, returning the first sample number that was live
    task record(input integer n, output integer first);
        begin
            first = dut.audioSystem.in_n;
            cmd(NEW, 8'hFF); frames(n); cmd(NEW, 8'hFF); #20000;
        end
    endtask

    // first non-zero output sample at or after index `from`
    function integer first_sound(input integer from);
        integer k; begin
            first_sound = -1;
            for (k = from; k < dut.audioSystem.out_n && first_sound < 0; k = k + 1)
                if (dut.audioSystem.left[k] !== 16'd0) first_sound = k;
        end
    endfunction
    // n consecutive output samples from k follow the recorded ramp
    function ramp_from(input integer k, input integer n);
        integer j; begin
            ramp_from = k >= 0 && k + n <= dut.audioSystem.out_n;
            for (j = 1; j < n && ramp_from; j = j + 1)
                ramp_from = dut.audioSystem.left[k+j] === dut.audioSystem.left[k] + j[15:0];
        end
    endfunction

    integer a, b, c, k, k2, n0, i, len, prev;
    reg ok;
    reg [8*200-1:0] infile, outfile;
    integer fd;

    initial begin
        if (!$value$plusargs("case=%s", name)) name = "record";
        #500 reset = 0;
        #5000;                                   // DDR2 calibration

        if (name == "record") begin
            record(40, a);
            check(dut.numAudioFiles === 4'd1, "one file after one recording");
            len = dut.ramControl.writes;
            check(len >= 38 && len <= 44, "one DDR2 word per audio frame");
            ok = 1;
            for (i = 0; i < 38; i = i + 1)
                ok = ok && dut.ramControl.mem[i][15:0] === dut.ramControl.mem[0][15:0] + i[15:0];
            check(ok, "stored words are consecutive microphone samples");
            check(dut.ramControl.mem[0][15:0] >= a[15:0] && dut.ramControl.mem[0][15:0] < a[15:0] + 10,
                  "recording starts when asked");
        end
        else if (name == "playback") begin
            record(40, a);
            n0 = dut.audioSystem.out_n; cmd(PLAY, 8'h01); frames(100);
            k = first_sound(n0);
            check(k >= 0, "playback makes sound");
            check(k >= 0 && dut.audioSystem.left[k] >= a[15:0] && dut.audioSystem.left[k] < a[15:0] + 10,
                  "playback starts at the first recorded sample");
            check(ramp_from(k, 36), "samples play once each, in order");
            check(k >= 0 && dut.audioSystem.right[k+5] === dut.audioSystem.right[k+4] + 16'd1,
                  "right channel follows");
            ok = 0;
            for (i = k + 36; i < dut.audioSystem.out_n; i = i + 1)
                if (dut.audioSystem.left[i] === dut.audioSystem.left[k]) ok = 1;
            check(k >= 0 && ok, "recording loops until stopped");
            cmd(PLAY, 8'hFF); frames(4); n0 = dut.audioSystem.out_n; frames(20);
            check(first_sound(n0) < 0, "silent after stop");
        end
        else if (name == "long") begin                 // longer than the 512-word FIFOs
            record(1500, a);
            n0 = dut.audioSystem.out_n; cmd(PLAY, 8'h01); frames(1400);
            check(ramp_from(first_sound(n0), 1300), "no samples skipped past the FIFO depth");
        end
        else if (name == "pause") begin
            record(200, a);
            n0 = dut.audioSystem.out_n; cmd(PLAY, 8'h01); frames(30);
            cmd(PAUSE, 8'hFF); frames(4); k = dut.audioSystem.out_n; prev = dut.audioSystem.left[k-6];
            frames(40);
            check(first_sound(k) < 0, "silent while paused");
            k2 = dut.audioSystem.out_n; cmd(PAUSE, 8'hFF); frames(30);
            c = first_sound(k2);
            check(c >= 0 && ramp_from(c, 10), "plays again after resume");
            i = first_sound(n0);
            ok = i >= 0 && c >= 0;
            if (ok) begin                              // last sample before the gap
                for (b = k2 - 1; b > n0 && dut.audioSystem.left[b] === 16'd0; b = b - 1) ;
                ok = dut.audioSystem.left[c] === dut.audioSystem.left[b] + 16'd1;
            end
            check(ok, "resume continues at the next sample");
        end
        else if (name == "switch") begin               // play one file, stop, play another
            record(60, a); frames(200); record(60, b);
            check(dut.numAudioFiles === 4'd2, "two files");
            cmd(PLAY, 8'h01); frames(20); cmd(PLAY, 8'hFF); #10000;
            n0 = dut.audioSystem.out_n; cmd(PLAY, 8'h02); frames(40);
            k = first_sound(n0);
            check(k >= 0 && dut.audioSystem.left[k] >= b[15:0] && dut.audioSystem.left[k] < b[15:0] + 10,
                  "no leftover audio from the previous file");
        end
        else if (name == "delete") begin
            record(40, a); frames(100); record(40, b); frames(100); record(40, c);
            check(dut.numAudioFiles === 4'd3, "three files");
            cmd(DEL, 8'h02); #5000;
            check(dut.numAudioFiles === 4'd2, "two files after delete");
            n0 = dut.audioSystem.out_n; cmd(PLAY, 8'h02); frames(30);
            k = first_sound(n0);
            check(k >= 0 && dut.audioSystem.left[k] >= c[15:0] && dut.audioSystem.left[k] < c[15:0] + 10,
                  "third file moved into slot 2");
        end
        else if (name == "delete_all") begin
            record(20, a); record(20, b);
            cmd(DELALL, 8'hFF); #5000;
            check(dut.numAudioFiles === 4'd0, "no files after delete all");
            k = dut.ramControl.writes; record(20, c);
            check(dut.numAudioFiles === 4'd1, "recording works afterwards");
            check(dut.ramControl.mem[0][15:0] >= c[15:0], "memory reused from the start");
        end
        else if (name == "full") begin
            dut.ramControl.max_word = 26'd63;
            cmd(NEW, 8'hFF); frames(120); #20000;
            check(dut.stopRecording === 1'b1, "system raises stop flag when memory fills");
            check(dut.ramControl.writes === 64, "writes stop at the last address");
            cmd(NEW, 8'hFF); #5000;                    // firmware's stop pulse
            check(dut.numAudioFiles === 4'd1, "the full recording is kept");
            check(dut.stopRecording === 1'b0, "flag cleared by the acknowledgement");
            frames(20);
            check(dut.ramControl.writes === 64, "acknowledgement does not start a recording");
            cmd(NEW, 8'hFF); frames(20); #5000;
            check(dut.stopRecording === 1'b1 && dut.ramControl.writes === 64,
                  "further recording refused instead of overwriting");
        end
        else if (name == "max_files") begin
            for (i = 0; i < 14; i = i + 1) record(6, a);
            check(dut.numAudioFiles === 4'd14, "fourteen files");
            record(6, a);
            check(dut.numAudioFiles === 4'd14, "fifteenth refused");
        end
        else if (name == "strobe") begin
            record(20, a); record(20, b);
            // bus values that happen to look like commands, with no strobe
            dut.CPU.bus(DEL, 8'h01, 1'b0); dut.CPU.bus(DELALL, 8'hFF, 1'b0);
            dut.CPU.bus(NEW, 8'hFF, 1'b0); #20000;
            check(dut.numAudioFiles === 4'd2, "no command without write_strobe");
        end
        else if (name == "oled") begin
            for (i = 0; i < 64; i = i + 1) dut.CPU.bus(OLED, 8'h20 + i[7:0], 1'b1);
            ok = 1;
            for (i = 0; i < 64; i = i + 1) ok = ok && dut.new_oled_data[i*8 +: 8] === 8'h20 + i[7:0];
            check(ok, "64 characters land in screen order");
        end
        else if (name == "volume") begin
            check(dut.binVolumeLevel === 7'h79, "starts at 0 dB");
            prev = 0; ok = 1;
            for (i = 1; i <= 15; i = i + 1) begin
                cmd(VOL, i[7:0]);
                ok = ok && dut.binVolumeLevel >= prev;
                prev = dut.binVolumeLevel;
            end
            check(ok, "register rises with the level");
            cmd(VOL, 8'h08); check(dut.binVolumeLevel === 7'h79, "level 8 is 0 dB");
            cmd(VOL, 8'h0F); check(dut.binVolumeLevel === 7'h7F, "level 15 is the maximum");
            cmd(VOL, 8'h00); check(dut.AUD_MUTE === 1'b0, "level 0 mutes");
        end
        else if (name == "wav") begin
            if (!$value$plusargs("in=%s", infile) || !$value$plusargs("out=%s", outfile) ||
                !$value$plusargs("len=%d", len)) begin $display("need +in +out +len"); $finish; end
            $readmemh(infile, dut.audioSystem.src, 0, len - 1);
            dut.audioSystem.src_len = len; dut.audioSystem.in_n = len;   // silent until record
            #3000 cmd(NEW, 8'hFF); dut.audioSystem.in_n = 0;
            frames(len); cmd(NEW, 8'hFF); #20000;
            n0 = dut.audioSystem.out_n; cmd(PLAY, 8'h01); frames(len + 40);
            fd = $fopen(outfile, "w");
            for (i = n0; i < dut.audioSystem.out_n; i = i + 1) $fdisplay(fd, "%h", dut.audioSystem.left[i]);
            $fclose(fd);
            if ($value$plusargs("mem=%s", outfile)) begin    // what reached DDR2
                fd = $fopen(outfile, "w");
                for (i = 0; i < dut.ramControl.writes && i < len; i = i + 1)
                    $fdisplay(fd, "%h", dut.ramControl.mem[i][15:0]);
                $fclose(fd);
            end
        end
        else check(0, "unknown case");

        $display("%0s %0s", errors == 0 ? "PASS" : "FAIL", name);
        $finish;
    end

    initial begin #200_000_000; $display("  FAIL: timeout"); $display("FAIL %0s", name); $finish; end
endmodule
