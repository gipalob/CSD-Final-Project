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
    input resets
    );

    //From 'Final project considerations'
        // o	Perform message playback (readout digital audio stored) and supply to the audio codec.
        // o	Accept/store the digital output from the audio codec. The messages are analog.
        // o	After each successful storing of the message, increment the address.
        // o	The controlling states within RAM should be enough to act on user input that goes picoblaze first, then top module followed by RAM again. 
        // o	An ideal RAM FSM should have read/write capability with corresponding set/reset address.  

    //WIRES FOR RAM INTERFACE WRAPPER AND AUDIO CODEC NEEDED

    wire [25:0] address;
    wire [31:0] data_in;
    wire [31:0] data_out;
    wire write_enable, read_request, read_ack;
    wire rd_data_pres;
    wire rdy;

	ram_interface_wrapper ramControl(
		.address(write_address),
        .data_in(data_in),
        .write_enable(write_enable),
        .read_request(read_request),
        .read_ack(read_ack),
        .data_out(data_out),
        .reset(reset),
        .clk(clk),
        .hw_ram_rasn(),
        .hw_ram_casn(),
        .hw_ram_wen(),
        .hw_ram_ba(),
        .hw_ram_udqs_p(),
        .hw_ram_udqs_n(),
        .hw_ram_ldqs_p(),
        .hw_ram_ldqs_n(),
        .hw_ram_udm(),
        .hw_ram_ldm(),
        .hw_ram_ck(),
        .hw_ram_ckn(),
        .hw_ram_cke(),
        .hw_ram_odt(),
        .hw_ram_ad(),
        .hw_ram_dq(),
        .hw_rzq_pin(),
        .hw_zio_pin(),
        .clkout(),
        .sys_clk(),
        .rdy(rdy),
        .rd_data_pres(rd_data_pres),
        .max_ram_address(),
        .ledRAM()
	);

    sockit_top audioCodec(
	     .OSC_100MHz(clk), // this is ok- the sockit project calls the system CLK pin (D11) OSC_100MHZ, Anvyl_Master_UCF.cf calls D11 "CLK". Same thing, same freq.

        .AUD_ADCLRCK(),
        .AUD_ADCDAT(),

        .AUD_DACLRCK(),
        .AUD_DACDAT(),

        .AUD_XCK(),
        .AUD_BCLK(),

        .AUD_I2C_SCLK(),
        .AUD_I2C_SDAT(),

        .AUD_MUTE(),
	    .PLL_LOCKED(),
	 
        .KEY(), // [3:0]
        .SW(),  // [3:0]
        .LED(),  // [3:0]


        .audio_input(), // [15:0]
        .audio_output() // [15:0]
    );

    // Dummy State Logic: 00 = IDLE, 01 = WRITE, 10 = READ
    reg [1:0] state;
    reg [31:0] read_data;

    localparam IDLE = 2'b00,
    WRITE = 2'b01,
    READ = 2'b10,
    DONE = 2'b11;

    // state = IDLE; can't assign outside of always block if reg -ben
    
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
    
    always @(posedge clk or posedge reset) begin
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
            case (state)
                IDLE: begin
                    write_done <= 1'b0;
                    read_done <= 1'b0;
                    if (start_write && rdy) begin
                        state <= WRITE;
                    end
                    else if (start_read && rdy) begin
                        state <= READ;
                        address <= 26'b0;
                    end
                end

                WRITE: begin
                    if (rdy) begin
                        write_enable <= 1'b1;
                        state <= DONE;
                    end
                end

                READ: begin
                    if (rdy) begin
                        read_request <= 1'b1;
                        if (read_ack) begin
                            read_data <= data_out;
                            state <= DONE;
                        end
                    end
                end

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
