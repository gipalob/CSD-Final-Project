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
        input clk,
        input reset,
        //input [3:0] KEY, //sockit_top only uses KEY[0] as reset- buttons are reserved for picoblaze, SW[0] is reset in top.v
        //input [3:0] SW,  // SW used for CTRL to audio_effects, not used - except for the testing here? is that the best way?
        output [3:0] LED,
        inout AUD_ADCLRCK,
        input AUD_ADCDAT,
        inout AUD_DACLRCK,
        output AUD_DACDAT,
        output AUD_XCK,
        inout AUD_BCLK,
        output AUD_I2C_SCLK,
        inout AUD_I2C_SDAT,
        output AUD_MUTE,
        output PLL_LOCKED,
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

    //WIRES FOR RAM INTERFACE WRAPPER AND AUDIO CODEC NEEDED

    wire [25:0] address = 26'b0;
    reg [31:0] data_in;
    reg [31:0] data_out;
    reg write_enable, read_request, read_ack;
    wire rd_data_pres;
    wire rdy;

    //WIRES FOR AUDIO signals
    wire [15:0] audio_in;
    wire [15:0] audio_out;

    // Instantiate RAM Interface
	ram_interface_wrapper ramControl(
		.address(write_address),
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
        .clkout(),  // 37.5 MHz CLK out... copy of sys_clk? idk where this routes
        .sys_clk(), //37.5MHz CLK for ram
        .rdy(rdy),
        .rd_data_pres(rd_data_pres),
        .max_ram_address(),
        .ledRAM()
	);


    // Instantiate Audio Codec System
    sockit_top audioSystem (
        .OSC_100MHz(clk),
        .reset(reset),
        .AUD_ADCLRCK(AUD_ADCLRCK),
        .AUD_ADCDAT(AUD_ADCDAT),
        .AUD_DACLRCK(AUD_DACLRCK),
        .AUD_DACDAT(AUD_DACDAT),
        .AUD_XCK(AUD_XCK),
        .AUD_BCLK(AUD_BCLK),
        .AUD_I2C_SCLK(AUD_I2C_SCLK),
        .AUD_I2C_SDAT(AUD_I2C_SDAT),
        .AUD_MUTE(AUD_MUTE),
        .PLL_LOCKED(PLL_LOCKED),
        // .KEY(KEY), //sockit_top only uses KEY[0] as reset- buttons are reserved for picoblaze, SW[0] is reset in top.v
        // .SW(SW),
        .LED(LED),
        .audio_input(audio_input),
        .audio_output(audio_output)
    );

    // RAM State Logic: 00 = IDLE, 01 = WRITE, 10 = READ
    reg [1:0] state = 2'b00;
    reg [31:0] read_data;

    // Alius for RAM States
    localparam IDLE = 2'b00,
    WRITE = 2'b01,
    READ = 2'b10,
    DONE = 2'b11;
    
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
    

    // FOR TEST: SW[0] = WRITE, SW[1] = READ

    // State Logic for RAM
    always @(posedge clk or posedge reset) begin
        // On Reset, wipe inputs and signals, set State to IDLE
        if (reset) begin
            state <= IDLE;
            address <= 26'b0;
            data_in <= 32'b0;
            write_enable <= 1'b0;
            read_request <= 1'b0;
            write_done <= 1'b0;
            read_done <= 1'b0;
        end 
        else begin
        // If No Reset, use switch cases to handle state logic
            case (state)
                // On IDLE, listen for start_write or start_read to change state
                IDLE: begin
                    write_done <= 1'b0;
                    read_done <= 1'b0;
                    if (SW[0]) begin
                        state <= WRITE;
                    end
                    else if (SW[1]) begin
                        state <= READ;

                    end
                end
                // On WRITE, set write_enable high to store data_in at address, before moving to DONE state
                WRITE: begin
                    if (rdy) begin
                        data_in <= {16'b0, audio_in}; // this might be an issue... 16 bits of each block wasted? idk probably no issue
                        write_enable <= 1'b1;
                        state <= DONE;
                    end
                end
                // On READ, set read_request high to store the value at address in data_out, before relaying to read_data and moving to DONE state
                READ: begin
                    if (rdy) begin
                        read_request <= 1'b1;
                        if (read_ack) begin
                            audio_out <= data_out[15:0];
                            read_data <= data_out;
                            state <= DONE;
                        end
                    end
                end
                // On DONE, set write_enable and read_enable low, and set the corresponding output signal low before moving to IDLE state
                DONE: begin
                    write_enable <= 1'b0;
                    read_request <= 1'b0;
                    if (start_write) write_done <= 1'b1;
                    if (start_read) read_done <= 1'b1;
                    start_write <= 1'b0;
                    start_read <= 1'b0;
                    state <= IDLE;
                end
            endcase
        end
	end


endmodule
