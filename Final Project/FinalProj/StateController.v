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
// Description: 
//
// Dependencies: 
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module StateController(
        input ram_clk, //37.5MHZ ram CLK
        input clk_100MHz, //100mhz
        input aud_clk, //11.2896mhz for codec
        input reset,

        input [15:0] audio_in,
        output reg [15:0] audio_out,
        input [1:0] sample_end,
        input [1:0] sample_req,
        input [25:0] max_address,
        input dataPresent, //indicates data is present in RAM
        output reg read_ack,
        input rdy,
        input [31:0] data_out,
        output reg [31:0] data_in,
        output [25:0] address_out, //address to read/write to in RAM
        output reg write_enable,
        output reg read_request,

        //I/O to/from picoblaze through top.v:
        output smrecording,
        input PBcreateAudioFile,
        input PBdeleteAllFiles,
        input PBplayPause,
        input [7:0] PBidxToPlay,
        input [7:0] PBidxToDelete,
        output reg PBstopRecording,
        output reg [3:0] numAudioFiles
    );   
    //From 'Final project considerations'
        // o	Perform message playback (readout digital audio stored) and supply to the audio codec.
        // o	Accept/store the digital output from the audio codec. The messages are analog.
        // o	After each successful storing of the message, increment the address.
        // o	The controlling states within RAM should be enough to act on user input that goes picoblaze first, then top module followed by RAM again. 
        // o	An ideal RAM FSM should have read/write capability with corresponding set/reset address.  

    // Control / data for managing FIFO interfaces btwn memory and audio codec
    reg [15:0] left_ch_dat;
    reg [31:0] rec_fifo_din; // 32-bit word to be written to FIFO - right ch, left ch
    wire record_fifo_full, record_fifo_empty;
    reg write_to_rec_FIFO, read_from_rec_FIFO;

    wire [31:0] play_fifo_dout;
    wire playback_fifo_full, playback_fifo_empty;
    reg write_to_play_FIFO, read_from_play_FIFO;

    
    //FIFOs for RAM <-> Audio Codec recording and playback
    //   Created with core generator - FIFO generator v9.3
    //   Independent clocks,
    //   First-Word Fall-Through enabled - see the first word immediately after rd_en,
    //   32-bit data width, 512 bit depth
    fifo_generator_v9_3 record_fifo (
        .rst(reset), // input rst
        .wr_clk(aud_clk),   // input wr_clk - Codec is writing to this FIFO, so aud_clk -> 11.296MHz
        .rd_clk(ram_clk), // input rd_clk - RAM is reading from this FIFO, so systemCLK -> 37.5MHz
        .din(rec_fifo_din), // input [31 : 0] din
        .wr_en(write_to_rec_FIFO), // input wr_en
        .rd_en(read_from_rec_FIFO), // input rd_en
        .dout(data_In), // output [31 : 0] dout
        .full(record_fifo_full), // output full
        .empty(record_fifo_empty) // output empty
    );

    fifo_generator_v9_3 playback_fifo (
        .rst(reset), // input rst
        .wr_clk(ram_clk), // input wr_clk - RAM is writing to this FIFO, so systemCLK -> 37.5MHz
        .rd_clk(aud_clk), // input rd_clk - Codec is reading from this FIFO, so aud_clk -> 11.296MHz
        .din(data_out), // input [31 : 0] din
        .wr_en(write_to_play_FIFO), // input wr_en
        .rd_en(read_from_play_FIFO), // input rd_en
        .dout(play_fifo_dout), // output [31 : 0] dout
        .full(playback_fifo_full), // output full
        .empty(playback_fifo_empty) // output empty
    );
    // Below are declarations to maintain start and end addresses of each recording
    //     15 Recordings maximum.
    //     51 bit width per index -> store 26 bit start address, 26 bit end address.
    //     So... here's the thing:
    //          Memory management is a pain. We don't want to deal with it.
    //          We have a lot of DRAM- 256MBytes. Realistically, what's the chance that (for this project) we ever run out of memory?
    //          So, we're not going to deal with fragmentation- we're just going to shift indices down on deletion using a helper function
    localparam EMPTY_FILE  = 26'b1; //empty file is all 1s
    reg [51:0] audioFiles [0:14];
	reg [4:0] idx;
	 
	//state params for picoblaze I/O always block
	localparam IO_IDLE              = 4'b0000;
    localparam IO_INIT_REC          = 4'b0001;
    localparam IO_START_REC         = 4'b0010;
    localparam IO_RECORDING         = 4'b0011;
    localparam IO_REC_DONE          = 4'b0100;
    localparam IO_START_PLAY        = 4'b0101;
    localparam IO_PLAYING           = 4'b0110;
    localparam IO_DELETE            = 4'b0111;
    localparam IO_DELETE_LOOP       = 4'b1000;
    localparam IO_DELETE_END        = 4'b1001;
    localparam IO_DELETE_ALL        = 4'b1010;
    localparam IO_DELETE_ALL_LOOP   = 4'b1011;
    localparam IO_DELETE_ALL_END    = 4'b1100;

    //declarations for picoblaze I/O state machine, incl regs that let it control RAM / Codec FSMs
    //wire recording;
    reg playback;
    reg [3:0]  active_file_idx;
    reg [5:0]  io_state, next_io_state;
    reg [25:0] next_start_addr, start_address, stop_address;
    wire recording;
    assign recording = (io_state == IO_RECORDING) ? 1 : 0; // flag for mem
    // the picoblaze will only TEMPORARILY output the flags- we need to have them be registers here to hold the state of the system
    //     we also need to manage our table of currently recorded files here
    reg RAM_stopped; 
    assign smrecording = recording; //debug led out

    always @(posedge clk_100MHz) begin
        io_state <= next_io_state;
        if (reset) begin
            io_state     <= IO_IDLE;
            playback     <= 0;
            PBstopRecording <= 0;
            start_address <= 0;
			next_start_addr <= 0;
			stop_address <= max_address;
            numAudioFiles <= 0;
        end

        case (io_state)
        // ---------------------------------------------------------
        IO_IDLE : begin
            if (PBcreateAudioFile == 1) begin
                numAudioFiles <= numAudioFiles + 1;
                next_io_state <= IO_INIT_REC;
            end else if (PBidxToPlay != 8'h00) begin
                active_file_idx <= PBidxToPlay; //active file is the one we want to play
                next_io_state <= IO_START_PLAY;
            end else if (PBidxToDelete != 8'h00) begin
                next_io_state <= IO_DELETE;
            end else if (PBdeleteAllFiles == 1) begin
                next_io_state <= IO_DELETE_ALL;
            end else begin
                next_io_state <= IO_IDLE; //stay in idle state
            end
            //delete handled outside states, deleteAll handled outside states
        end
        // ---------------------------------------------------------
        IO_INIT_REC: begin
            PBstopRecording <= 0; //clear stop recording flag
            active_file_idx <= numAudioFiles; //active file is top of the stack
            start_address <= next_start_addr; //set start addr for MEM to next start addr
            stop_address <= max_address;
            next_io_state <= IO_START_REC; //go to start recording state
        end
        IO_START_REC : begin
            active_file_idx                  <= numAudioFiles;   //active file is top of the stack
            audioFiles[numAudioFiles][51:26] <= next_start_addr; //set start addr in table to next start addr
            start_address                    <= next_start_addr; //set start addr for MEM to next start addr
            next_io_state                    <= IO_RECORDING;     //next state
        end
        // ---------------------------------------------------------
        IO_RECORDING : begin
            if (RAM_stopped) begin //if we're out of space, stop recording
                PBstopRecording                     <= 1;
                next_io_state                       <= IO_REC_DONE;          //next state
            end 
            else if (PBcreateAudioFile) begin //picoblaze wants to stop recording when it raises create during record
                next_io_state                     <= IO_REC_DONE;          //next state
            end else begin
                next_io_state <= IO_RECORDING; //stay in record state
            end
        end
        // ---------------------------------------------------------
        IO_REC_DONE : begin
            audioFiles[active_file_idx][25:0] <= address; 
            numAudioFiles                     <= numAudioFiles + 1;
            next_start_addr    <= (address+1 < max_address) ? address + 1 : 26'b0;   // advance free pointer
            next_io_state      <= IO_IDLE;
        end
        // ---------------------------------------------------------
        IO_START_PLAY : begin
            /* load chosen slot */
            start_address   <= audioFiles[active_file_idx][51:26];
            stop_address    <= audioFiles[active_file_idx][25:0];
            playback <= 1;
            next_io_state   <= IO_PLAYING;
        end
        // ---------------------------------------------------------
        IO_PLAYING : begin
            if (RAM_stop) begin
                playback <= 0;
                next_io_state <= IO_START_PLAY; //loop
            end else 
            if (PBplayPause) begin
                playback      <= ~playback; //toggle playback state
                next_io_state <= IO_PLAYING; 
            end
            else if (PBidxToPlay == 8'hFF) begin //picoblaze signaled go home
                playback        <= 0;       //stop playback
                next_io_state   <= IO_IDLE;    //go home
            end 
            else if (playback) begin
                playback        <= 1; //start playback
                next_io_state   <= IO_PLAYING; //stay in playing state
            end
        end
        // ---------------------------------------------------------
        IO_DELETE : begin
            idx <= PBidxToDelete; //picoblaze signaled delete this file
        end
        IO_DELETE_LOOP : begin
            if (idx < numAudioFiles - 1) begin
                audioFiles[idx] <= audioFiles[idx+1]; //shift down the list of files
                idx             <= idx + 1; //increment index
                next_io_state   <= IO_DELETE_LOOP; //stay in delete loop
            end else begin
                next_io_state   <= IO_DELETE_END;
            end
        end
        IO_DELETE_END : begin
            audioFiles[numAudioFiles-1] <= {EMPTY_FILE, 26'b0};
            numAudioFiles               <= numAudioFiles - 1;
            next_io_state               <= IO_IDLE;
        end
        // ---------------------------------------------------------
        IO_DELETE_ALL : begin
            idx             <= 0;                   //picoblaze signaled delete all files
            next_io_state   <= IO_DELETE_ALL_LOOP;  //go to delete loop state        
        end
        IO_DELETE_ALL_LOOP : begin
            if (idx < 16) begin
                audioFiles[idx] <= {EMPTY_FILE, 26'b0}; //set file to empty
                idx             <= idx + 1; //increment index
                next_io_state   <= IO_DELETE_ALL_LOOP; //stay in delete loop
            end else begin
                next_io_state   <= IO_DELETE_ALL_END; //go to delete end state
            end
        end
        IO_DELETE_ALL_END : begin
            numAudioFiles    <= 0;
            next_start_addr  <= 26'b0;
            next_io_state    <= IO_IDLE;
        end

        // ---------------------------------------------------------
        default : next_io_state <= IO_IDLE;
        endcase
    end

    // USING THE RAM:
    // TO WRITE TO MEMORY:
    // - Set address to mem address
    // - Set data_in to input
    // - Set start_write and rdy to 1
    // - Completed when write_done is high

    // TO READ FROM MEMORY:
    // - Set address to mem address
    // - Set start_read and rdy to 1
    // - Completed when read_done is high
    // - Find stored value inside read_data
    
    // Alius for RAM States
    localparam  RAM_idle        = 4'b0000;
    localparam  RAM_write_start = 4'b0001;
    localparam  RAM_write_wait  = 4'b0010;
    localparam  RAM_write_done  = 4'b0011; 
    localparam  RAM_read_start  = 4'b0100;
    localparam  RAM_read_wait   = 4'b0101;
    localparam  RAM_read_done   = 4'b0110;
    localparam  RAM_stop        = 4'b0111; // wait  for io manager

    reg RAM_state, RAM_next_state; // RAM state machine state
    reg [25:0] address;
    assign address_out = address; // output address to RAM

    always @(posedge ram_clk) begin
        RAM_state <= RAM_next_state; // update RAM state

        if (reset) begin
            RAM_state <= RAM_idle;
            RAM_next_state <= RAM_idle; // reset to idle state
            write_enable <= 0;
            read_request <= 0;
            read_from_rec_FIFO <= 0;
            write_to_play_FIFO <= 0;
            address <= 0;
            data_in <= 0;
            RAM_stopped <= 0;
        end
        else if (rdy) begin
            RAM_stopped <= 0;
            case (RAM_state)
                RAM_idle: begin
                    if (recording) begin
                        address <= start_address;
                        RAM_next_state <= RAM_write_start; // go to write state
                    end else if (playback) begin
                        address <= start_address;
                        RAM_next_state <= RAM_read_start; // go to read state
                    end else begin
                        RAM_next_state <= RAM_idle; // stay in idle state
                    end
                end
    //------------------------------------------------------------------------------------------------------------------------------------------
                RAM_write_start: begin
                    read_from_rec_FIFO <= 1; // record FIFO Dout is straight to RAM data_in
                    RAM_next_state <= RAM_write_wait; // go to write wait state
                end
                RAM_write_wait: begin
                    write_enable <= 1;
                    read_from_rec_FIFO <= 0;
                    RAM_next_state <= RAM_write_done; // go to write done state
                end
                RAM_write_done: begin
                    write_enable <= 0;
                    if (address == stop_address) begin
                        RAM_next_state <= RAM_stop; // stay in write done state
                        RAM_stopped <= 1;
                    end else if (recording) begin
                        address <= address + 1; // increment address for next write
                        RAM_next_state <= RAM_write_start; // go back to write start state
                    end else begin
                        RAM_next_state <= RAM_idle; // go back to idle state
                    end
                end
    //------------------------------------------------------------------------------------------------------------------------------------------
                RAM_read_start: begin
                    read_request <= 1; // set read request to 1
                    RAM_next_state <= RAM_read_wait; // go to read wait state
                end
                RAM_read_wait: begin
                    read_request <= 0; // clear read request
                    if (dataPresent) begin
                        write_to_play_FIFO <= 1; // set write to play FIFO to 1
                        read_ack <= 1; // set read ack to 1
                    end else begin
                        RAM_next_state <= RAM_read_wait;
                    end
                end
                RAM_read_done: begin
                    read_ack <= 0;
                    if (address == stop_address) begin 
                        RAM_next_state <= RAM_stop;
                        RAM_stopped <= 1;
                    end else if (playback) begin
                        address <= address + 1;
                        RAM_next_state <= RAM_read_start; // go back to read start state
                    end else begin
                        RAM_next_state <= RAM_idle; // go back to idle state
                    end
                end
    //------------------------------------------------------------------------------------------------------------------------------------------
                RAM_stop: begin
                    RAM_next_state <= RAM_idle; //wait for io manager to figure it out
                end
            endcase
        end
    end

    //Control for RECORDING data through the audio codec- must be based on aud_clk, the 11.2896MHz CLK the codec operates on
    //        If recording flag active, take data from codec and write to record FIFO for RAM FSM to read and place in mem
    always @ (posedge aud_clk or posedge reset) begin
        if (reset) begin
            write_to_rec_FIFO <= 0;
            left_ch_dat <= 16'b0;
        end else begin 
            write_to_rec_FIFO <= 0; //default to not writing to record FIFO
            if (recording) begin
                if (sample_end[1]) begin // if codec is just output left ch
                    left_ch_dat <= audio_in; //set left channel data to audio input
                end else begin //if codec is outputting right ch
                    if (!record_fifo_full) begin //if record FIFO isn't full
                        rec_fifo_din <= {audio_in, left_ch_dat}; //set ADC word to right channel data + left channel data
                        write_to_rec_FIFO <= 1; //set write to record FIFO to 1
                    end else begin
                        rec_fifo_din <= 32'h89ABCDEF; //if FIFO full, set ADC word something- helps catch errors, if we hear a crazy sound we know its a FIFO issue
                        //in theory not actually writing this data. but whatevs
                    end
                end
            end
        end
    end


    reg [31:0] playback_dat;
    reg got_data;
    // control for OUTPUTTING data through the audio codec- must be based on aud_clk, the 11.2896MHz CLK the codec operates on
    //        RAM reads, places data in play fifo, this always block reads from play fifo and outputs 
    always @ (posedge aud_clk or posedge reset) begin
        if (reset) begin
            got_data <= 0;
            read_from_play_FIFO <= 0;
            playback_dat <= 32'b0;
        end else begin 
            read_from_play_FIFO <= 0;

            if (playback && sample_req[1]) begin //if codec requesting data from left ch
                if (!got_data) begin
                    if (!playback_fifo_empty) begin
                        read_from_play_FIFO <= 1;    //set read from play FIFO to 1
                        playback_dat <= play_fifo_dout; //get data from play FIFO
                        got_data <= 1;               //set got data to 1
                    end else begin
                        playback_dat <= 32'b0; //if FIFO empty, set playback data to 0
                        got_data <= 0; //set got data to 0
                    end
                    audio_out <= playback_dat[15:0]; //set audio output to left channel data
                end
            end else begin           //if codec isn't requesting left, it wants right
                audio_out <= playback_dat[31:16]; //set audio output to right channel data
                got_data <= 0; //set got data to 0 -> this word is done
            end
        end
    end


endmodule
