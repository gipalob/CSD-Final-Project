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
	SW, LED, BTN, rs232_tx, rs232_rx, CLK, reset,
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
    // Top-level Inputs and Outputs - connect directly to FPGA pins via the pin map
	// CLK in
	input			CLK, reset;			// 100 MHz

	// OLED
	output SDIN, SCLK, DC, RES, VBAT, VDD; 

	// Audio Codec
	input AUD_ADCDAT;
	inout AUD_ADCLRCK, AUD_DACLRCK, AUD_BCLK, AUD_I2C_SDAT;
	output AUD_DACDAT, AUD_XCK, AUD_I2C_SCLK, AUD_MUTE;

	// RAM Outputs to memory (NOT the inputs to ram_interface_wrapper)
	output hw_ram_ck, hw_ram_ckn, hw_ram_cke; // DDR2 diff clk
	
	output hw_ram_rasn, hw_ram_casn, hw_ram_wen, hw_ram_udm, hw_ram_ldm, hw_ram_odt; // DDR2 control signals

	output hw_ram_udqs_p, hw_ram_udqs_n, hw_ram_ldqs_p, hw_ram_ldqs_n; // DDR2 diff. control signals

	output [2:0] hw_ram_ba; // DDR2 bank select signals
	output [12:0] hw_ram_ad; // DDR2 address signal
	inout [15:0] hw_ram_dq; // DDR2 data signal

	// GPIO
	input	[6:0]	SW; // Only 7 switches instead of 8 as in Anvyl_Master_UCF SW[0] is assigned to net reset
	input	[3:0]	BTN;
	output	[7:0]	LED;
	
	// RS232 Lines
	input			rs232_rx;
	output			rs232_tx;
	// End top level I/O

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

	// Custom Picoblaze I/O - Input expected behavior, copied from program.psm: 
	// INPUT EXPECTED BEHAVIOR:
    // numAudioFiles_in: How many audio files are currently stored in memory
    // curVolume_in:     The current volume level, in decimal form, 0-16 (0x00 - 0x10)
    //       For both of the above, this PSM code is tolerant of (in decimal form) 0-16 (0x00 - 0x0F).
    //       This is due to the current implementation of conv_ascii- only intended to convert 0-15
    
    // stopRecording_in: Flag from top.v that tells the PicoBlaze to indicate to the user that recording has been stopped by the system- out of space, error, etc
    //                   0xFF to raise flag (1111 1111)
	wire [7:0] numAudioFiles; // will need to be reg from state machine
	wire [7:0] curVolumeLevel; // will need to be reg from state machine
	wire [7:0] stopRecording; // will need to be reg from state machine

	// OUTPUT BEHAVIOR:
    // newVolume_out:     The new volume level, in decimal form, 0-16 (0x00 - 0x10)
    //                    This should always be held at whatever the PicoBlaze WANTS the current volume to be- see labels 'volume_plus' and 'volume_minus' for how PB handles it

    // newAudioFlag_out:  Output flag that indicates that the PicoBlaze expects recording is active.
    //                    0x00 to indicate not recording, 0xFF for as long as the PicoBlaze wants to record.
    //                    Note that this flag is correlated to stopRecording_in- this flag will go LOW when the PicoBlaze has captured the stopRecording_in signal, or when the user stops recording via UI

    // delAudioFile_out:  User-seleced audio file for deleted, in range 1 - numAudioFiles_in (inclusive)
    //                    0x00 to indicate no file selected, 0x01 to indicate file 1, etc. Held for 6 cycles.

    // playAudioFile_out: User-seleced audio file for playback, in range 1 - numAudioFiles_in (inclusive)
    //                    0x00 to indicate no file selected, 0x01 to indicate file 1, etc. Held for 6 cycles.

	// playPause_out:    Flag to indicate that the user has pressed the play/pause button. 
	//                   0x00 to indicate no status, 0xFF to indicate pause or start playback.

    // delAllFile_out:    Delete all audio files (0x00, 0xFF)

    // char_out:          ASCII character to add to framebuff in hex

    // dispDone_out:      Flag to indicate entire display has been written to char_out (0x00, 0xFF), held for 6 cycles
	reg [7:0] newVolumeLevel;
	reg [7:0] newAudioFile;   
	reg [7:0] delAudioFile;   
	reg [7:0] playAudioFile;  
	reg [7:0] delAllFiles;   
	wire [7:0] playPause;      // playPause_out
	// char_out won't be wired in top.v - loading of display buffer will be procedural in "PB I/O / selection routing" always block
	wire new_oled_data_pres;  // aka: dispDone_out
	reg oled_reset;
	reg oled_clk; 
	
	//Wire Assignments for PB I/O
	assign new_oled_data_pres = pb_write_strobe & (pb_port_id == 8'h17) & (pb_out_port == 8'hFF); //raise new_oled_data_pres flag to OLED ctrl if data written to PicoBlaze outp port 17, and that data == FF
	assign curVolumeLevel = (pb_write_strobe & (pb_port_id == 8'h11))? newVolumeLevel : 8'h08; //curVolumeLevel = newVolumeLevel if written to port, else 50% volume (8/16)
	assign playPause = (pb_write_strobe & (pb_port_id == 8'h18))? pb_out_port : 8'h00; //playPause = newVolumeLevel if written to port, else 0
	assign numAudioFiles = 8'h00;
	assign stopRecording = 8'h00;
	
	
	// LED wires
	wire write_to_leds;
	wire led_reset;
	assign led_reset = reset; // LED driver expects active high reset, so we just tie it to the same reset as the rest of the system
	

    //inst ram + audio state machine, provide top level I/O
	StateController ramAudioStateMachine (
		// GPIO
		.CLK(CLK),
		.reset(reset),
		//sockit_top I/O
		.AUD_ADCLRCK(AUD_ADCLRCK),
		.AUD_ADCDAT(AUD_ADCDAT),
		.AUD_DACLRCK(AUD_DACLRCK),
		.AUD_DACDAT(AUD_DACDAT),
		.AUD_XCK(AUD_XCK),
		.AUD_BCLK(AUD_BCLK),
		.AUD_I2C_SDAT(AUD_I2C_SDAT),
		.AUD_I2C_SCLK(AUD_I2C_SCLK),
		.AUD_MUTE(AUD_MUTE),
		.PLL_LOCKED(), // PLL_LOCKED isn't a valid net name in OUR UCF- PLL_LOCKED in sockit_top.ucf is pin AB4, which is LED[4]. We'll provide LED[4] to sockit_top.v
		
		// Outputs
		.hw_ram_ck(hw_ram_ck), 
		.hw_ram_ckn(hw_ram_ckn), 
		.hw_ram_cke(hw_ram_cke), 
		.hw_ram_rasn(hw_ram_rasn), 
		.hw_ram_casn(hw_ram_casn),
		.hw_ram_wen(hw_ram_wen),  
		.hw_ram_udm(hw_ram_udm), 
		.hw_ram_ldm(hw_ram_ldm), 
		.hw_ram_odt(hw_ram_odt), 
		.hw_ram_udqs_p(hw_ram_udqs_p), 
		.hw_ram_udqs_n(hw_ram_udqs_n), 
		.hw_ram_ldqs_p(hw_ram_ldqs_p), 
		.hw_ram_ldqs_n(hw_ram_ldqs_n),  
		.hw_ram_ba(hw_ram_ba),
		.hw_ram_ad(hw_ram_ad), 
		.hw_ram_dq(hw_ram_dq),
		.hw_rzq_pin(), // ??
		.hw_zio_pin() // ??
	);


	// LED Driver and control logic
	// LED driver expects ACTIVE-HIGH reset - provided by SW[0]
	led_driver_wrapper led_driver (
		.led_value(pb_out_port),
		.leds(LED),
		.write_to_leds(write_to_leds),
		.reset(led_reset),
		.clk(CLK)
	);

	
	// UART and control logic
	// UART expects ACTIVE-HIGH reset - provided by SW[0] with renamed net "reset"
	assign uart_reset = reset;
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
		.clk(CLK)
	);	


    //inst OLED screen - should (fingers crossed) be a verilog black box / stub for the imported netlist generated from VHDL project.
	reg [511:0] new_oled_data;
	reg [6:0] buffer_idx;
	
	always @ (posedge CLK) begin
		oled_clk <= ~CLK;
	end
	
	//assign oled_reset = reset; // OLED controller expects active high reset, so we just tie it to the same reset as the rest of the system
	// currently seems to be generating errors about clock and RST input. unsure why 5/4/25
    PmodOLEDCtrl oled_inst(
        .CLK(oled_clk), //100 mhz, opposite of cur clock for DDR
        .RST(oled_reset),
        .SDIN(SDIN), // Serial Data In - from FPGA to oled
        .SCLK(SCLK), // Serial Clock - from FPGA to oled
        .DC(DC), // Data/Command select- 0 = Command, 1 = Data
        .RES(RES), // HW level reset
        .VBAT(VBAT), // Enables / Controls power to OLED charge pump (power supply)
        .VDD(VDD), // "powers oled logic"
		  
		.new_data(new_oled_data_pres),  // 1 bit flag to indicate new data is being provided to OLED
		.disp_data(new_oled_data)		//512 bit buffer, 4 * 16 ASCII chars 
    );

	
	// PicoBlaze and control logic
	//
	// PB expects ACTIVE-HIGH reset - provided by SW[0] with renamed net "reset"
	// Disable interrupt by assigning 0 to interrupt
	assign pb_interrupt = 1'b0;
	assign pb_reset = reset;  
	// PB CPU instantiation
	picoblaze CPU (
		.port_id(pb_port_id),
		.read_strobe(pb_read_strobe),
		.in_port(pb_in_port),
		.write_strobe(pb_write_strobe),
		.out_port(pb_out_port),
		.interrupt(pb_interrupt),
		.interrupt_ack(),
		.reset(pb_reset),
		.clk(CLK)
	);	
	
	// PB I/O selection/routing
	// Handle PicoBlaze Output Port Logic
	//manage picoblaze I/O ports, frame buffer writing
	always @(posedge CLK or posedge pb_reset) begin
		if(pb_reset) begin
			pb_in_port <= 0;
			read_from_uart <= 0;
			new_oled_data <= 512'b0;
			oled_reset <= 1'b1;
		end else begin
			oled_reset <= 1'b0; // Deassert OLED reset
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
				8'h00: pb_in_port <= SW;
				8'h02: pb_in_port <= uart_rx_data;
				8'h04: pb_in_port <= {7'b0000000,uart_data_present};
				8'h05: pb_in_port <= {7'b0000000,uart_buffer_full};
				8'h06: pb_in_port <= numAudioFiles;
				8'h07: pb_in_port <= curVolumeLevel;
				8'h08: pb_in_port <= stopRecording;
				8'h09: pb_in_port <= {4'b0000, BTN};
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
