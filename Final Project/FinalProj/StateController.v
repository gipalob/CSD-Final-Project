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
        input clk, //100mhz for RAM
        input audio_clk, //11.2896mhz for audio codec
        input main_clk, //50mhz for audio codec
        input OSC_100MHZ, //100mhz for codec
        input pb_clk, //picoblaze clock
        input reset,
        //I/O to/from picoblaze through top.v:
        input [6:0] binAudioLevel, //7-bit audio level from top.v - an input to the audio codec to be loaded into codec's regs
        input PBcreateAudioFile,
        input PBdeleteAllFiles,
        input PBplayPause,
        input [7:0] PBidxToPlay,
        input [7:0] PBidxToDelete,
        output reg PBstopRecording,
        output reg [3:0] numAudioFiles,
        //input [3:0] KEY, //sockit_top only uses KEY[0] as reset- buttons are reserved for picoblaze, SW[0] is reset in top.v
        //input [3:0] SW,  // SW used for CTRL to audio_effects, not used - except for the testing here? is that the best way?
        output [3:0] LED,
        inout AUD_ADCLRCK,
        input AUD_ADCDAT,
        inout AUD_DACLRCK,
        output AUD_DACDAT,
        inout AUD_BCLK,
        output AUD_I2C_SCLK,
        inout AUD_I2C_SDAT,
        //no aud_mute, going to be controlled in top.v
        // DDR2 diff clk
        output hw_ram_ck, 
        output hw_ram_ckn, 
        output hw_ram_cke, 	
        // DDR2 control signals
        output hw_ram_rasn, 
        output hw_ram_casn, 
        output hw_ram_wen, 
        output hw_ram_udm, 
        output hw_ram_ldm, 
        output hw_ram_odt,
        // DDR2 diff. control signals
        output hw_ram_udqs_p, 
        output hw_ram_udqs_n, 
        output hw_ram_ldqs_p, 
        output hw_ram_ldqs_n,
        output [2:0] hw_ram_ba, // DDR2 bank select signals
        output [12:0] hw_ram_ad, // DDR2 address signal
        inout [15:0] hw_ram_dq, // DDR2 data signal
        inout hw_rzq_pin, // ??
        inout hw_zio_pin  // ??
    );   
    //From 'Final project considerations'
        // o	Perform message playback (readout digital audio stored) and supply to the audio codec.
        // o	Accept/store the digital output from the audio codec. The messages are analog.
        // o	After each successful storing of the message, increment the address.
        // o	The controlling states within RAM should be enough to act on user input that goes picoblaze first, then top module followed by RAM again. 
        // o	An ideal RAM FSM should have read/write capability with corresponding set/reset address.  

    reg [25:0] address = 26'b0;
    reg [25:0] write_address = 26'b0; //address to write to in RAM
    reg [25:0] read_address = 26'b0; //address to read from in RAM
    reg [31:0] data_in;
    wire [31:0] data_out;
    reg write_enable, read_request, read_ack;
    wire rd_data_pres;
    wire rdy;
    wire systemCLK;

    //WIRES FOR AUDIO signals
    wire [15:0] audio_in;
    reg [15:0] audio_out;
    wire [1:0] sample_end;
    wire [1:0] sample_req;

    // Instantiate RAM Interface
	ram_interface_wrapper ramControl(
		.address(address),
        .data_in(data_in),
        .write_enable(write_enable),
        .read_request(read_request),
        .read_ack(read_ack),
        .data_out(data_out),
        .reset(reset),
        .clk(clk),
        .hw_ram_rasn(hw_ram_rasn),
        .hw_ram_casn(hw_ram_casn),
        .hw_ram_wen(hw_ram_wen),
        .hw_ram_ba(hw_ram_ba),
        .hw_ram_udqs_p(hw_ram_udqs_p),
        .hw_ram_udqs_n(hw_ram_udqs_n),
        .hw_ram_ldqs_p(hw_ram_ldqs_p),
        .hw_ram_ldqs_n(hw_ram_ldqs_n),
        .hw_ram_udm(hw_ram_udm),
        .hw_ram_ldm(hw_ram_ldm),
        .hw_ram_ck(hw_ram_ck),
        .hw_ram_ckn(hw_ram_ckn),
        .hw_ram_cke(hw_ram_cke),
        .hw_ram_odt(hw_ram_odt),
        .hw_ram_ad(hw_ram_ad),
        .hw_ram_dq(hw_ram_dq),
        .hw_rzq_pin(),
        .hw_zio_pin(),
        .clkout(systemCLK),  // 37.5 MHz CLK out... copy of sys_clk? idk where this routes
        .sys_clk(systemCLK), //37.5MHz CLK for ram
        .rdy(rdy),
        .rd_data_pres(rd_data_pres),
        .max_ram_address(),
        .ledRAM()
	);


    // Instantiate Audio Codec System
    sockit_top audioSystem (
        .OSC_100MHz(OSC_100MHz),
        .main_clk(main_clk),
        .audio_clk(audio_clk),
        .reset(reset),
        .AUD_ADCLRCK(AUD_ADCLRCK),
        .AUD_ADCDAT(AUD_ADCDAT),
        .AUD_DACLRCK(AUD_DACLRCK),
        .AUD_DACDAT(AUD_DACDAT),
        .AUD_BCLK(AUD_BCLK),
        .AUD_I2C_SCLK(AUD_I2C_SCLK),
        .AUD_I2C_SDAT(AUD_I2C_SDAT),
        .PLL_LOCKED(PLL_LOCKED),
        // .KEY(KEY), //sockit_top only uses KEY[0] as reset- buttons are reserved for picoblaze, SW[0] is reset in top.v
        // .SW(SW),
        .LED(LED),
        .sample_end(sample_end),
        .sample_req(sample_req),
        .audio_input(audio_in),
        .audio_output(audio_out),
        .binAudioLevel(binAudioLevel) 
    );


    // Control / data for managing FIFO interfaces btwn memory and audio codec
    reg [15:0] left_ch_dat;
    reg [31:0] rec_fifo_din; // 32-bit word to be written to FIFO - right ch, left ch
    wire [31:0] rec_fifo_dout;
    wire record_fifo_full, record_fifo_empty;
    reg write_to_rec_FIFO, read_from_rec_FIFO;


    reg [31:0] play_fifo_din;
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
        .wr_clk(AUD_XCK),   // input wr_clk - Codec is writing to this FIFO, so AUD_XCK -> 11.296MHz
        .rd_clk(systemCLK), // input rd_clk - RAM is reading from this FIFO, so systemCLK -> 37.5MHz
        .din(rec_fifo_din), // input [31 : 0] din
        .wr_en(write_to_rec_FIFO), // input wr_en
        .rd_en(read_from_rec_FIFO), // input rd_en
        .dout(rec_fifo_dout), // output [31 : 0] dout
        .full(record_fifo_full), // output full
        .empty(record_fifo_empty) // output empty
    );

    fifo_generator_v9_3 playback_fifo (
        .rst(reset), // input rst
        .wr_clk(systemCLK), // input wr_clk - RAM is writing to this FIFO, so systemCLK -> 37.5MHz
        .rd_clk(AUD_XCK), // input rd_clk - Codec is reading from this FIFO, so AUD_XCK -> 11.296MHz
        .din(play_fifo_din), // input [31 : 0] din
        .wr_en(write_to_play_FIFO), // input wr_en
        .rd_en(read_from_play_FIFO), // input rd_en
        .dout(play_fifo_dout), // output [31 : 0] dout
        .full(playback_fifo_full), // output full
        .empty(playback_fifo_empty) // output empty
    );
	 
	 
	 

    // Alius for RAM States
    localparam  WRITE_IDLE = 1'b0,
                WRITE_WAIT = 1'b1,
                READ_IDLE = 1'b0,
                READ_WAIT = 1'b1;
    
    reg write_state = WRITE_IDLE; // write start state
    reg read_state = READ_IDLE; // read start state

    // Below are declarations to maintain start and end addresses of each recording
    //     15 Recordings maximum.
    //     51 bit width per index -> store 26 bit start address, 26 bit end address.
    //     So... here's the thing:
    //          Memory management is a pain. We don't want to deal with it.
    //          We have a lot of DRAM- 256MBytes. Realistically, what's the chance that (for this project) we ever run out of memory?
    //          So, we're not going to deal with fragmentation- we're just going to shift indices down on deletion using a helper function
    localparam EMPTY_FILE  = 26'b1; //empty file is all 1s
	localparam max_address = 26'b1;
    reg [51:0] audioFiles [0:14];
	integer idx;
	 
	//state params for picoblaze I/O always block
	localparam IO_IDLE              = 4'b0001;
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
    wire recording;
    reg playback;
    reg [3:0]  active_file_idx;
    reg [5:0]  io_state, next_io_state;
    reg [25:0] next_start_addr, start_address, stop_address;
    reg updWrAddr, updRdAddr;         //signals coming FROM PicoBlaze IO block (directly below) to RAM FSMs
    reg wrAddrUpdated, rdAddrUpdated; //signals coming FROM RAM FSMs to PicoBlaze IO block, indicating above signals received

    assign recording = (io_state == IO_RECORDING) ? 1'b1 : 1'b0; // flag for mem

    // the picoblaze will only TEMPORARILY output the flags- we need to have them be registers here to hold the state of the system
    //     we also need to manage our table of currently recorded files here
    always @(posedge pb_clk or posedge reset) begin
        if (reset) begin
            io_state     <= IO_IDLE;
            updWrAddr    <= 1'b0;
            updRdAddr    <= 1'b0;
            playback     <= 1'b0;
        end else begin
            io_state <= next_io_state;
        end

        case (io_state)
        // ---------------------------------------------------------
        IO_IDLE : begin
            if      (PBcreateAudioFile)        next_io_state <= IO_START_REC;
            else if (PBidxToPlay)              next_io_state <= IO_START_PLAY;
            else if (PBidxToDelete)            next_io_state <= IO_DELETE;
            else if (PBdeleteAllFiles)         next_io_state <= IO_DELETE_ALL;
            //delete handled outside states, deleteAll handled outside states
        end
        // ---------------------------------------------------------
        IO_START_REC : begin
            if (numAudioFiles < 15) begin
                active_file_idx                  <= numAudioFiles;   //active file is top of the stack
                audioFiles[numAudioFiles][51:26] <= next_start_addr; //set start addr in table to next start addr
                start_address                    <= next_start_addr; //set start addr for MEM to next start addr
                updWrAddr                        <= 1'b1;            //signal to RAM fsm to update its address
                next_io_state                    <= IO_RECORDING;     //next state
            end else begin
                next_io_state   <= IO_IDLE;   // out of slots
                PBstopRecording   <= 1'b1; // flag to picoblaze to stop recording
            end
        end
        // ---------------------------------------------------------
        IO_RECORDING : begin
            if (wrAddrUpdated) begin
                updWrAddr <= 1'b0; //clear flag - if RAM FSM hasn't grabbed it, we wont start eval either of below conds
            end
            else if (max_address < write_address+1) begin //if we're out of space, stop recording
                PBstopRecording                     <= 1'b1;
                audioFiles[active_file_idx][25:0] <= write_address;       //set end address in table
                numAudioFiles                     <= numAudioFiles + 1'b1;//increment number of audio files
                next_io_state                     <= IO_REC_DONE;          //next state
            end 
            else if (PBcreateAudioFile) begin //picoblaze wants to stop recording when it raises create during record
                audioFiles[active_file_idx][25:0] <= write_address;       //set end address in table
                numAudioFiles                     <= numAudioFiles + 1'b1;//increment number of audio files
                next_io_state                     <= IO_REC_DONE;          //next state
            end 
        end
        // ---------------------------------------------------------
        IO_REC_DONE : begin
            next_start_addr    <= (write_address+1 > max_address) ? write_address : 26'b0;   // advance free pointer
            next_io_state      <= IO_IDLE;
        end
        // ---------------------------------------------------------
        IO_START_PLAY : begin
            /* load chosen slot */
            start_address   <= audioFiles[PBidxToPlay][51:26];
            stop_address    <= audioFiles[PBidxToPlay][25:0];
            active_file_idx <= PBidxToPlay;
            updRdAddr       <= 1'b1;
            next_io_state   <= IO_PLAYING;
            playback        <= 1'b1; //start playback
        end
        // ---------------------------------------------------------
        IO_PLAYING : begin
            if (rdAddrUpdated) begin
                updRdAddr <= 1'b0; //clear flag - if RAM FSM hasn't grabbed it, we wont start eval any of below conds
            end 
            else if (PBplayPause) begin
                playback      <= ~playback; //toggle playback state
                next_io_state <= IO_PLAYING; 
            end
            else if (read_address >= stop_address) begin //if at end of file, stop playback
                playback        <= 1'b0;       //stop playback
                start_address   <= audioFiles[active_file_idx][51:26];
                stop_address    <= audioFiles[active_file_idx][25:0];
                updRdAddr       <= 1'b1;
                next_io_state   <= IO_PLAYING; //but, stay in playback state- user might want to play again
            end 
            else if (PBidxToPlay == 8'hFF) begin //picoblaze signaled go home
                playback        <= 1'b0;       //stop playback
                next_io_state   <= IO_IDLE;    //go home
            end 
            else begin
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
            numAudioFiles               <= numAudioFiles - 1'b1;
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
            next_start_addr  <= 0;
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
    
    always @(posedge systemCLK) begin
        if (write_enable) begin
            address = write_address;
        end else if (read_request) begin
            address = read_address;
        end else begin
            address = 26'b0; //default to 0 if not writing or reading
        end
    end
	 
    always @(posedge systemCLK or posedge reset) begin
        if (reset) begin
            write_state <= WRITE_IDLE;
            write_enable <= 1'b0;
            data_in <= 32'b0;
        end else begin
            if (updWrAddr) begin //if update flag raised, update address, signal we updated
                write_address <= start_address;
                wrAddrUpdated <= 1'b1;
            end else if (rdy) begin //only deal with RAM if it's ready
                wrAddrUpdated <= 1'b0;
                write_enable <= 1'b0; //default to not writing
                read_from_rec_FIFO <= 1'b0; //default to not reading from record FIFO

                case (write_state)
                    WRITE_IDLE: begin
                        if (recording && !record_fifo_empty) begin
                            read_from_rec_FIFO <= 1'b1;
                            data_in <= rec_fifo_dout; //set memory data in to recording FIFO dout
                            write_address <= write_address + 1'b1; //increment write address
                            write_enable <= 1'b1; //set write enable to 1
                            write_state <= WRITE_WAIT; //go to wait state
                        end 
                    end
                    WRITE_WAIT: begin
                        write_state <= WRITE_IDLE; //go back to IDLE after waiting
                    end
                endcase
            end
        end
	end

    //State machine for READING from RAM
    always @(posedge systemCLK or posedge reset) begin
        if (reset) begin
            read_state <= READ_IDLE;
            read_request <= 1'b0;
        end else begin
            if (updRdAddr) begin
                read_address <= start_address;
                rdAddrUpdated <= 1'b1;
            end else if (rdy) begin //only deal with RAM if it's ready and we're allowed to startRead
                rdAddrUpdated <= 1'b0;
                read_request <= 1'b0; //default to not reading
                write_to_play_FIFO <= 1'b0; //default to not writing to play FIFO

                case (read_state)
                    READ_IDLE: begin
                        if (playback && !playback_fifo_full) begin
                            read_request <= 1'b1; //set read request to 1
                            read_address <= read_address + 1'b1; //increment read address
                            read_state <= READ_WAIT; //go to wait state
                        end 
                    end
                    READ_WAIT: begin
                        if (read_ack) begin //if read ack is high, we can read from RAM
                            if (!playback_fifo_full) begin //if play FIFO isn't full
                                play_fifo_din <= data_out; //set play FIFO din to data out from RAM
                                write_to_play_FIFO <= 1'b1; //set write to play FIFO to 1
                                read_state <= READ_IDLE; //go back to IDLE   
                            end
                            //if FIFO full, continue waiting
                        end
                        //if not read_ack, wait
                    end
                endcase
            end
        end
    end


    //Control for RECORDING data through the audio codec- must be based on AUD_XCK, the 11.2896MHz CLK the codec operates on
    //        If recording flag active, take data from codec and write to record FIFO for RAM FSM to read and place in mem
    always @ (posedge AUD_XCK or posedge reset) begin
        if (reset) begin
            write_to_rec_FIFO <= 1'b0;
            left_ch_dat <= 16'b0;
        end else begin 
            write_to_rec_FIFO <= 1'b0; //default to not writing to record FIFO
            if (recording) begin
                if (sample_end[1]) begin // if codec is just output left ch
                    left_ch_dat <= audio_in; //set left channel data to audio input
                end else begin //if codec is outputting right ch
                    if (!record_fifo_full) begin //if record FIFO isn't full
                        rec_fifo_din <= {audio_in, left_ch_dat}; //set ADC word to right channel data + left channel data
                        write_to_rec_FIFO <= 1'b1; //set write to record FIFO to 1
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
    // control for OUTPUTTING data through the audio codec- must be based on AUD_XCK, the 11.2896MHz CLK the codec operates on
    //        RAM reads, places data in play fifo, this always block reads from play fifo and outputs 
    always @ (posedge AUD_XCK or posedge reset) begin
        if (reset) begin
            got_data <= 1'b0;
            read_from_play_FIFO <= 1'b0;
            playback_dat <= 32'b0;
        end else begin 
            read_from_play_FIFO <= 1'b0;

            if (sample_req[1]) begin //if codec requesting data from left ch
                if (!got_data) begin
                    if (!playback_fifo_empty) begin
                        read_from_play_FIFO <= 1'b1;    //set read from play FIFO to 1
                        playback_dat <= play_fifo_dout; //get data from play FIFO
                        got_data <= 1'b1;               //set got data to 1
                    end else begin
                        playback_dat <= 32'b0; //if FIFO empty, set playback data to 0
                        got_data <= 1'b0; //set got data to 0
                    end
                    audio_out <= playback_dat[15:0]; //set audio output to left channel data
                end
            end else begin           //if codec isn't requesting left, it wants right
                audio_out <= playback_dat[31:16]; //set audio output to right channel data
                got_data <= 1'b0; //set got data to 0 -> this word is done
            end
        end
    end


endmodule
