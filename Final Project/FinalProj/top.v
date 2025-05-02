`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    21:34:47 04/23/2025 
// Design Name: 
// Module Name:    top 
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
module top( // All I/O signals below are FROM BOARD FPGA PINS, defined in Anvyl_Master_UCF.ucf
	// "Normal" I/O Signals
	SW, LED, BTN, rs232_tx, rs232_rx, CLK, 
	// OLED Signals
	SDIN, SCLK, DC, RES, VBAT, VDD,
	// Audio Codec Signals
	AUD_ADCLRCK, AUD_ADCDAT, AUD_DACLRCK, AUD_DACDAT, AUD_XCK, AUD_BCLK, AUD_I2C_SDAT, AUD_I2C_SCLK, AUD_MUTE, //PLL_LOCKED, // PLL_LOCKED isn't a valid net name in OUR UCF- PLL_LOCKED in sockit_top.ucf is pin AB4, which is LED[4]. We'll provide LED[4] to sockit_top.v
	// RAM signals. This is the whopper
	// DDR2 diff. CLK     |	DDR2 Control ->
	hw_ram_ck, hw_ram_ckn, hw_ram_cke, hw_ram_casn, hw_ram_ldm, hw_ram_odt, hw_ram_rasn, hw_ram_udm, hw_ram_wen,
	// DDR2 Diff. Ctrl Signals								   |DDR2 Data|DDR2 Addr | Bank Sel |
	hw_ram_ldqs_n, hw_ram_ldqs_p, hw_ram_udqs_n, hw_ram_udqs_p, hw_ram_dq, hw_ram_ad, hw_ram_ba
	);
    // Top-level Inputs and Outputs
	// These connect directly to FPGA pins via the pin map
	//

	// Control - clk, rst, etc
	input			clk;			// 100 MHz

	// OLED
	output SDIN, SCLK, DC, RES, VBAT, VDD; 

	// Audio Codec
	input AUD_ADCDAT;
	inout AUD_ADCLRCK, AUD_DACLRCK, AUD_DACDAT, AUD_BCLK, AUD_I2C_SDAT;
	output AUD_DACDAT, AUD_XCK, AUD_I2C_SCLK, AUD_MUTE;

	// GPIO
	input	[7:0]	SW;
	input	[3:0]	BTN;
	output	[7:0]	LED;
	
	// RS232 Lines
	input			rs232_rx;
	output			rs232_tx;


	// Wires and Register Declarations
	wire reset;
	assign reset = SW[0]; //active low reset - assign RESET to SW[0], we're using all buttons

	// PicoBlaze Data Lines
	wire	[7:0]	pb_port_id;
	wire	[7:0]	pb_out_port;
	reg		[7:0]	pb_in_port;
	wire			pb_read_strobe;
	wire			pb_write_strobe;
	// PicoBlaze CPU Control Wires
	wire			pb_reset;
	wire			pb_interrupt;
	wire			pb_int_ack;
	
	// UART wires
	wire			write_to_uart;
	wire			uart_buffer_full;
	wire			uart_data_present;
	reg				read_from_uart;
	wire			uart_reset;
	// UART Data Lines
	// TX does not need a wire, as it is fed directly by pb_out_port
	wire	[7:0]	uart_rx_data;

	// Custom Picoblaze i/o - might need to be changed to reg
	// inputs:
	reg [7:0] numAudioFiles; //how many recordings are currently stored in the ram
	reg [7:0] curVolumeLevel; //what the current audio level is
	reg [7:0] stopRecording; //indicate to picoblaze to stop recording; max audiofile len met - raise to 0xFF if out of space  

	//outputs
	reg [7:0] newVolumeLevel; // what the new volume level is
	reg [7:0] newAudioFile;   // new audio file is being selected for recording - will be rasied to 0xFF when user starts recording
	reg [7:0] delAudioFile;   // Index of file to delete - 0x00 no delete, 0x01 delete file 1, etc.
	reg [7:0] playAudioFile;  // Index of file to play - 0x00 no play, 0x01 play file 1, etc.
	reg [7:0] delAllFiles;    // delete all audio recordings - will be raised to 0xFF to indicate deletion of all files requested 
 
    // LED wires
	wire write_to_leds;
	wire led_reset;
	
    
    //inst audio codec
    
    //inst ram state machine, wire to codec



	// LED Driver and control logic
	//
	// LED driver expects ACTIVE-HIGH reset
	assign led_reset = ~reset;
	// LED driver instantiation
	led_driver_wrapper led_driver (
		.led_value(pb_out_port),
		.leds(leds),
		.write_to_leds(write_to_leds),
		.reset(led_reset),
		.clk(clk)
	);

	
	// UART and control logic
	//
	// UART expects ACTIVE-HIGH reset	
	assign uart_reset =  ~reset;

        // NOTE THAT WE WILL NEED TO RE-ROUTE AT LEAST UART RX TO A REG, TO PROCESS FOR DISPLAY.
        // I'M VISUALIZING ANOTHER (CUSTOM DEFINED) PORT TO PICOBLAZE, WHICH IT RAISES TO INDICATE UART DATA
        // IS DISPLAY DATA. WHEN THIS FLAG IS RAISED, top.v WILL RE-ROUTE UART FROM SERIAL I/O PINS TO REG FOR DISPLAY DATA.

	// UART instantiation
	//
	// Within the UART Module (rs232_uart.v), make sure you fill in the
	// appropriate sections.
	rs232_uart UART (
		.tx_data_in(pb_out_port), // The UART only accepts data from PB, so we just tie the PB output to the UART input.
		.write_tx_data(write_to_uart), // Goes high when PB sends write strobe and PORT_ID is the UART write port number
		.tx_buffer_full(uart_buffer_full),
		.rx_data_out(uart_rx_data),
		.read_rx_data_ack(read_from_uart),
		.rx_data_present(uart_data_present),
		.rs232_tx(rs232_tx),
		.rs232_rx(rs232_rx),
		.reset(uart_reset),
		.clk(clk)
	);	


    //inst OLED screen - should (fingers crossed) be a verilog black box / stub for the imported netlist generated from VHDL project.
	wire new_oled_data_pres;
	reg [511:0] new_oled_data;
	reg [5:0] buffer_idx;
	
	//raise new_oled_data_pres flag to OLED ctrl if data written to PicoBlaze outp port 17, and that data == FF
	assign new_oled_data_pres = pb_write_strobe & (pb_port_id == 8'h17) & (pb_out_port == 8'hFF);


    PmodOLEDCtrl oled_inst(
        .CLK(clk),
        .RST(reset),
        .SDIN(), // unsure if any of these (SDIN to VDD) need to be connected
        .SCLK(),
        .DC(), // Data/Command select- 0 = Command, 1 = Data
        .RES(), // HW level reset
        .VBAT(), // Enables / Controls power to OLED charge pump (power supply)
        .VDD(), // "powers oled logic" according to chatgpt
		  
		.new_data(new_oled_data_pres),
		.disp_data(new_oled_data)
    );

	
	// PicoBlaze and control logic
	//
	// PB expects ACTIVE-HIGH reset
	assign pb_reset = ~reset;
	// Disable interrupt by assigning 0 to interrupt
	assign pb_interrupt = 1'b0;
	// PB CPU instantiation
	//
	// Within the PicoBlaze Module (picoblaze.v), make sure you fill in the
	// appropriate sections.
	picoblaze CPU (
		.port_id(pb_port_id),
		.read_strobe(pb_read_strobe),
		.in_port(pb_in_port),
		.write_strobe(pb_write_strobe),
		.out_port(pb_out_port),
		.interrupt(pb_interrupt),
		.interrupt_ack(),
		.reset(pb_reset),
		.clk(clk)
	);	
	// PB I/O selection/routing
	//
	// Handle PicoBlaze Output Port Logic
	// Output Ports:
	// * leds_out : port 01
	// * uart_data_tx : port 03
	//
	// These signals are effectively "write enable" lines for the UART and LED
	// Driver modules. They must be asserted when PB is outputting to the
	// corresponding port

	//manage picoblaze I/O ports, frame buffer writing
	always @(posedge clk or posedge pb_reset) begin
		if(pb_reset) begin
			pb_in_port <= 0;
			read_from_uart <= 0;
			new_oled_data <= 512'b0;
		end else begin
			// Set pb input port to appropriate value
			case(pb_port_id)
				//POPULATE OUTPUTS FROM PICOBLAZE
				8'h11: newVolumeLevel <= pb_out_port;
				8'h12: newAudioFile <= pb_out_port;
				8'h13: delAudioFile <= pb_out_port;
				8'h14: playAudioFile <= pb_out_port;
				8'h15: delAllFiles <= pb_out_port;
				// 8'h16 is OLED data
				// 8'h17 is picoblaze flag for framebuff outp done

				//INPUTS TO PICOBLAZE
				8'h00: pb_in_port <= switches;
				8'h02: pb_in_port <= uart_rx_data;
				8'h04: pb_in_port <= {7'b0000000,uart_data_present};
				8'h05: pb_in_port <= {7'b0000000,uart_buffer_full};
				8'h06: pb_in_port <= numAudioFiles;
				8'h07: pb_in_port <= curVolumeLevel;
				8'h08: pb_in_port <= stopRecording;
				8'h09: pb_in_port <= {4'b0000, buttons};
				default: pb_in_port <= 8'h00;
			endcase

			if (pb_write_strobe && (pb_port_id == 8'h16)) begin
				new_oled_data[(buffer_idx*8) +:8] <= pb_out_port;
				buffer_idx <= buffer_idx + 1;
				
				if (buffer_idx == 63) begin
					buffer_idx <= 0;
				end
			end

			// Set up acknowledge/enable signals.
			//
			// Some modules, such as the UART, need confirmation that the data
			// has been read, since it needs to push it off the queue and make
			// the next byte available. This logic will set the 'read_from'
			// signal high for corresponding ports, as needed. Most input
			// ports will not need this.
			read_from_uart <= pb_read_strobe & (pb_port_id == 8'h04);
		end
	end

endmodule
