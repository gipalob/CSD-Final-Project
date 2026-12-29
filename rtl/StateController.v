`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    21:35:55 04/23/2025 
// Design Name: 
// Module Name:    StateController 
// Project Name: 
// Target Devices: 
// Tool versions: 
// Description: Record / play / delete controller between the PicoBlaze UI, the
//              audio codec and DDR2.  Three clock domains:
//                clk_100MHz : file table and command FSM
//                ram_clk    : DDR2 transfer FSM
//                aud_clk    : codec sample capture / playback
//              Level signals cross domains through 2-flop synchronizers;
//              addresses are held stable while a request is pending.
//
// Dependencies: 
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module StateController #(
        parameter MAX_FILES    = 14,   // slots are 1-based, matching the PicoBlaze menu
        parameter FLUSH_CYCLES = 64,   // 100 MHz cycles the FIFO reset is held
        parameter QUIET_CYCLES = 64    // ram_clk cycles of empty FIFO before a recording is closed
    )(
        input ram_clk,      // 37.5 MHz, DDR2 user clock
        input clk_100MHz,
        input aud_clk,      // 11.2896 MHz codec clock
        input reset,

        input [15:0] audio_in,
        output reg [15:0] audio_out,
        input [1:0] sample_end,
        input [1:0] sample_req,
        input [25:0] max_address,      // last usable word address
        input dataPresent,             // read data is waiting in the RAM interface
        output reg read_ack,
        input rdy,                     // DDR2 calibration done
        input [31:0] data_out,
        output [31:0] data_in,
        output [25:0] address_out,
        output reg write_enable,
        output reg read_request,

        // I/O to/from PicoBlaze through top.v. Commands are one-cycle pulses.
        output smrecording,
        input PBcreateAudioFile,       // starts a recording; pulsed again to stop it
        input PBdeleteAllFiles,
        input PBplayPause,
        input [7:0] PBidxToPlay,       // 1..numAudioFiles to play, 0xFF to stop
        input [7:0] PBidxToDelete,     // 1..numAudioFiles
        output reg PBstopRecording,    // the system refused or ended a recording
        output reg [3:0] numAudioFiles
    );

    //------------------------------------------------------------------ signals
    // requests from the command FSM (clk_100MHz)
    reg rec_req, play_req, paused, fifo_flush;
    reg [25:0] start_address, stop_address;   // stop_address is exclusive
    // status from the RAM FSM (ram_clk)
    reg ram_busy, ram_done;
    reg [25:0] address, end_address;
    assign address_out = address;
    assign smrecording = rec_req;

    //------------------------------------------------------------------ FIFOs
    reg  [15:0] left_ch_dat;
    reg  [31:0] rec_fifo_din;
    reg  write_to_rec_FIFO, read_from_rec_FIFO;
    reg  write_to_play_FIFO, read_from_play_FIFO;
    wire record_fifo_full, record_fifo_empty;
    wire playback_fifo_full, playback_fifo_empty;
    wire [31:0] play_fifo_dout;
    wire fifo_reset = reset | fifo_flush;

    // Core Generator FIFOs: independent clocks, first-word fall-through, 32 x 512
    fifo_generator_v9_3 record_fifo (
        .rst(fifo_reset),
        .wr_clk(aud_clk),
        .rd_clk(ram_clk),
        .din(rec_fifo_din),
        .wr_en(write_to_rec_FIFO),
        .rd_en(read_from_rec_FIFO),
        .dout(data_in),                // record FIFO head goes straight to DDR2
        .full(record_fifo_full),
        .empty(record_fifo_empty)
    );

    fifo_generator_v9_3 playback_fifo (
        .rst(fifo_reset),
        .wr_clk(ram_clk),
        .rd_clk(aud_clk),
        .din(data_out),
        .wr_en(write_to_play_FIFO),
        .rd_en(read_from_play_FIFO),
        .dout(play_fifo_dout),
        .full(playback_fifo_full),
        .empty(playback_fifo_empty)
    );

    //------------------------------------------------------------------ synchronizers
    reg [1:0] rec_r, play_r;                   // into ram_clk
    reg [1:0] rec_a, play_a, paused_a;         // into aud_clk
    reg [1:0] busy_c, done_c, rdy_c;           // into clk_100MHz

    always @(posedge ram_clk) begin
        rec_r  <= reset ? 2'b00 : {rec_r[0],  rec_req};
        play_r <= reset ? 2'b00 : {play_r[0], play_req};
    end
    always @(posedge aud_clk) begin
        rec_a    <= reset ? 2'b00 : {rec_a[0],    rec_req};
        play_a   <= reset ? 2'b00 : {play_a[0],   play_req};
        paused_a <= reset ? 2'b00 : {paused_a[0], paused};
    end
    always @(posedge clk_100MHz) begin
        busy_c <= reset ? 2'b00 : {busy_c[0], ram_busy};
        done_c <= reset ? 2'b00 : {done_c[0], ram_done};
        rdy_c  <= reset ? 2'b00 : {rdy_c[0],  rdy};
    end

    //------------------------------------------------------------------ command FSM
    localparam IO_IDLE      = 3'd0,
               IO_RECORDING = 3'd1,
               IO_REC_CLOSE = 3'd2,   // waiting for the last words to reach DDR2
               IO_PLAYING   = 3'd3,
               IO_STOPPING  = 3'd4,   // waiting for the RAM FSM to finish its read
               IO_FLUSH     = 3'd5,   // resetting the FIFOs
               IO_RELEASE   = 3'd6,   // waiting for the RAM FSM to go idle
               IO_DELETE    = 3'd7;

    reg [2:0]  io_state;
    reg [25:0] file_start [1:MAX_FILES];
    reg [25:0] file_end   [1:MAX_FILES];
    reg [25:0] next_start_addr;
    reg [3:0]  del_idx;
    reg [7:0]  flush_count;
    reg        stop_pending;

    wire play_idx_valid   = PBidxToPlay   != 8'h00 && PBidxToPlay   <= {4'b0, numAudioFiles};
    wire delete_idx_valid = PBidxToDelete != 8'h00 && PBidxToDelete <= {4'b0, numAudioFiles};
    wire out_of_space     = numAudioFiles == MAX_FILES || next_start_addr > max_address;

    always @(posedge clk_100MHz) begin
        if (reset) begin
            io_state        <= IO_IDLE;
            rec_req         <= 1'b0;
            play_req        <= 1'b0;
            paused          <= 1'b0;
            fifo_flush      <= 1'b0;
            PBstopRecording <= 1'b0;
            start_address   <= 26'b0;
            stop_address    <= 26'b0;
            next_start_addr <= 26'b0;
            numAudioFiles   <= 4'd0;
            stop_pending    <= 1'b0;
        end else case (io_state)
            IO_IDLE: begin
                stop_pending <= 1'b0;
                if (PBcreateAudioFile) begin
                    if (PBstopRecording) begin
                        // the firmware answering our stop flag: not a new recording
                        PBstopRecording <= 1'b0;
                    end else if (out_of_space) begin
                        PBstopRecording <= 1'b1;
                    end else if (rdy_c[1]) begin
                        start_address <= next_start_addr;
                        rec_req       <= 1'b1;
                        io_state      <= IO_RECORDING;
                    end
                end else if (play_idx_valid) begin
                    PBstopRecording <= 1'b0;
                    if (rdy_c[1] && file_end[PBidxToPlay[3:0]] != file_start[PBidxToPlay[3:0]]) begin
                        start_address <= file_start[PBidxToPlay[3:0]];
                        stop_address  <= file_end[PBidxToPlay[3:0]];
                        paused        <= 1'b0;
                        play_req      <= 1'b1;
                        io_state      <= IO_PLAYING;
                    end
                end else if (delete_idx_valid) begin
                    PBstopRecording <= 1'b0;
                    del_idx         <= PBidxToDelete[3:0];
                    io_state        <= IO_DELETE;
                end else if (PBdeleteAllFiles) begin
                    PBstopRecording <= 1'b0;
                    numAudioFiles   <= 4'd0;
                    next_start_addr <= 26'b0;
                end
            end

            IO_RECORDING: begin
                if (PBcreateAudioFile) stop_pending <= 1'b1;
                if (done_c[1]) begin              // memory ran out
                    PBstopRecording <= 1'b1;
                    rec_req         <= 1'b0;
                    io_state        <= IO_REC_CLOSE;
                end else if (stop_pending && busy_c[1]) begin
                    rec_req         <= 1'b0;
                    io_state        <= IO_REC_CLOSE;
                end
            end

            IO_REC_CLOSE: if (done_c[1]) begin    // end_address is stable now
                file_start[numAudioFiles + 1'b1] <= start_address;
                file_end[numAudioFiles + 1'b1]   <= end_address;
                numAudioFiles   <= numAudioFiles + 1'b1;
                next_start_addr <= end_address;
                flush_count     <= FLUSH_CYCLES;
                fifo_flush      <= 1'b1;
                io_state        <= IO_FLUSH;
            end

            IO_PLAYING: begin
                if (PBidxToPlay == 8'hFF) stop_pending <= 1'b1;
                if (PBplayPause)          paused       <= ~paused;
                if (stop_pending && busy_c[1]) begin
                    play_req <= 1'b0;
                    io_state <= IO_STOPPING;
                end
            end

            IO_STOPPING: if (done_c[1]) begin
                flush_count <= FLUSH_CYCLES;
                fifo_flush  <= 1'b1;
                io_state    <= IO_FLUSH;
            end

            IO_FLUSH: begin
                flush_count <= flush_count - 1'b1;
                if (flush_count == 8'd1) begin
                    fifo_flush <= 1'b0;
                    io_state   <= IO_RELEASE;
                end
            end

            IO_RELEASE: if (!done_c[1] && !busy_c[1]) io_state <= IO_IDLE;

            // shift later entries down one; audio data itself is not moved, so
            // space is only reclaimed once every file is gone
            IO_DELETE: begin
                if (del_idx < numAudioFiles) begin
                    file_start[del_idx] <= file_start[del_idx + 1'b1];
                    file_end[del_idx]   <= file_end[del_idx + 1'b1];
                    del_idx             <= del_idx + 1'b1;
                end else begin
                    numAudioFiles <= numAudioFiles - 1'b1;
                    if (numAudioFiles == 4'd1) next_start_addr <= 26'b0;
                    io_state      <= IO_IDLE;
                end
            end
        endcase
    end

    //------------------------------------------------------------------ RAM FSM
    localparam RAM_IDLE       = 3'd0,
               RAM_WRITE      = 3'd1,
               RAM_WRITE_STEP = 3'd2,
               RAM_READ       = 3'd3,
               RAM_READ_WAIT  = 3'd4,
               RAM_READ_STEP  = 3'd5,
               RAM_DONE       = 3'd6;

    reg [2:0] ram_state;
    reg [7:0] quiet_count;

    always @(posedge ram_clk) begin
        // strobes last one cycle
        write_enable       <= 1'b0;
        read_from_rec_FIFO <= 1'b0;
        read_request       <= 1'b0;
        read_ack           <= 1'b0;
        write_to_play_FIFO <= 1'b0;

        if (reset) begin
            ram_state   <= RAM_IDLE;
            ram_busy    <= 1'b0;
            ram_done    <= 1'b0;
            address     <= 26'b0;
            end_address <= 26'b0;
            quiet_count <= 8'd0;
        end else case (ram_state)
            RAM_IDLE: if (rdy && (rec_r[1] || play_r[1])) begin
                address     <= start_address;
                quiet_count <= 8'd0;
                ram_busy    <= 1'b1;
                ram_state   <= rec_r[1] ? RAM_WRITE : RAM_READ;
            end

            RAM_WRITE: begin
                if (address > max_address) begin
                    ram_state <= RAM_DONE;
                end else if (!record_fifo_empty) begin
                    write_enable       <= 1'b1;
                    read_from_rec_FIFO <= 1'b1;
                    quiet_count        <= 8'd0;
                    ram_state          <= RAM_WRITE_STEP;
                end else if (rec_r[1]) begin
                    quiet_count <= 8'd0;
                end else if (quiet_count == QUIET_CYCLES) begin
                    ram_state <= RAM_DONE;      // stopped and drained
                end else begin
                    quiet_count <= quiet_count + 1'b1;
                end
            end

            RAM_WRITE_STEP: begin               // DDR2 takes the word this cycle
                address   <= address + 1'b1;
                ram_state <= RAM_WRITE;
            end

            RAM_READ: begin
                if (!play_r[1]) begin
                    ram_state <= RAM_DONE;
                end else if (!playback_fifo_full) begin   // one read in flight at a time
                    read_request <= 1'b1;
                    ram_state    <= RAM_READ_WAIT;
                end
            end

            RAM_READ_WAIT: if (dataPresent) begin
                read_ack           <= 1'b1;
                write_to_play_FIFO <= 1'b1;
                ram_state          <= RAM_READ_STEP;
            end

            RAM_READ_STEP: begin                // loop the recording until stopped
                address   <= (address + 1'b1 == stop_address) ? start_address : address + 1'b1;
                ram_state <= RAM_READ;
            end

            RAM_DONE: begin
                end_address <= address;
                ram_done    <= 1'b1;
                if (ram_done && !rec_r[1] && !play_r[1]) begin
                    ram_done  <= 1'b0;
                    ram_busy  <= 1'b0;
                    ram_state <= RAM_IDLE;
                end
            end

            default: ram_state <= RAM_IDLE;
        endcase
    end

    //------------------------------------------------------------------ capture (aud_clk)
    // one 32-bit word per audio frame: {right, left}
    always @(posedge aud_clk or posedge reset) begin
        if (reset) begin
            write_to_rec_FIFO <= 1'b0;
            left_ch_dat       <= 16'b0;
            rec_fifo_din      <= 32'b0;
        end else begin
            write_to_rec_FIFO <= 1'b0;
            if (rec_a[1]) begin
                if (sample_end[1]) begin
                    left_ch_dat <= audio_in;
                end else if (sample_end[0] && !record_fifo_full) begin
                    rec_fifo_din      <= {audio_in, left_ch_dat};
                    write_to_rec_FIFO <= 1'b1;
                end
            end
        end
    end

    //------------------------------------------------------------------ playback (aud_clk)
    reg [31:0] playback_dat;
    always @(posedge aud_clk or posedge reset) begin
        if (reset) begin
            read_from_play_FIFO <= 1'b0;
            playback_dat        <= 32'b0;
            audio_out           <= 16'b0;
        end else begin
            read_from_play_FIFO <= 1'b0;
            if (sample_req[1]) begin                    // start of a frame: next word
                if (play_a[1] && !paused_a[1] && !playback_fifo_empty) begin
                    read_from_play_FIFO <= 1'b1;
                    playback_dat        <= play_fifo_dout;
                    audio_out           <= play_fifo_dout[15:0];
                end else begin                          // silence
                    playback_dat <= 32'b0;
                    audio_out    <= 16'b0;
                end
            end else if (sample_req[0]) begin
                audio_out <= playback_dat[31:16];
            end
        end
    end

endmodule
