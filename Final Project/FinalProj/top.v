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
	SW, LED, BTN, CLK, reset, PLL_LOCKED2,// rs232_tx, rs232_rx,
	// OLED Signals
	SDIN, SCLK, DC, RES, VBAT, VDD,
	// Audio Codec Signals
	AUD_ADCLRCK, AUD_ADCDAT, AUD_DACLRCK, AUD_DACDAT, AUD_XCK, AUD_BCLK, AUD_I2C_SDAT, AUD_I2C_SCLK, AUD_MUTE, PLL_LOCKED,
	// RAM signals. This is the whopper
	// DDR2 diff. CLK     |	DDR2 Control ->
	hw_ram_ck, hw_ram_ckn, hw_ram_cke, hw_ram_casn, hw_ram_ldm, hw_ram_odt, hw_ram_rasn, hw_ram_udm, hw_ram_wen,
	// DDR2 Diff. Ctrl Signals								   |DDR2 Data|DDR2 Addr | Bank Sel |
	hw_ram_ldqs_n, hw_ram_ldqs_p, hw_ram_udqs_n, hw_ram_udqs_p, hw_ram_dq, hw_ram_ad, hw_ram_ba,
	hw_rzq_pin, hw_zio_pin
	);
    // Top-level Inputs and Outputs - connect directly to FPGA pins via the pin map
	// CLK in
	input			CLK, reset;			// 100 MHz
	output PLL_LOCKED, PLL_LOCKED2;
	// OLED
	output SDIN, SCLK, DC, RES, VBAT, VDD; 

	// Audio Codec
	input AUD_ADCDAT;
	inout AUD_ADCLRCK, AUD_DACLRCK, AUD_BCLK, AUD_I2C_SDAT;
	output AUD_DACDAT, AUD_XCK, AUD_I2C_SCLK;
	output AUD_MUTE; // Mute signal for audio codec - active LOW

	// RAM Outputs to memory (NOT the inputs to ram_interface_wrapper)
	output hw_ram_ck, hw_ram_ckn, hw_ram_cke; // DDR2 diff clk
	
	output hw_ram_rasn, hw_ram_casn, hw_ram_wen, hw_ram_udm, hw_ram_ldm, hw_ram_odt; // DDR2 control signals

	output hw_ram_udqs_p, hw_ram_udqs_n, hw_ram_ldqs_p, hw_ram_ldqs_n; // DDR2 diff. control signals
	
	inout hw_rzq_pin, hw_zio_pin;

	output [2:0] hw_ram_ba; // DDR2 bank select signals
	output [12:0] hw_ram_ad; // DDR2 address signal
	inout [15:0] hw_ram_dq; // DDR2 data signal

	// GPIO
	input	[6:0]	SW; // Only 7 switches instead of 8 as in Anvyl_Master_UCF SW[0] is assigned to net reset
	input	[3:0]	BTN;
	output	[5:0]	LED;
	
	// RS232 Lines
	//input			rs232_rx;
	//output			rs232_tx;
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
	// wire			write_to_uart;
	// wire			uart_buffer_full;
	// wire			uart_data_present;
	// reg				read_from_uart;
	// wire			uart_reset;
	// UART Data Lines
	// TX does not need a wire, as it is fed directly by pb_out_port
	// wire	[7:0]	uart_rx_data;

	// Custom Picoblaze I/O - Input expected behavior, copied from program.psm: 
	// INPUT EXPECTED BEHAVIOR:
    // numAudioFiles_in: How many audio files are currently stored in memory
    // curVolume_in:     The current volume level, in decimal form, 0-16 (0x00 - 0x10)
    //       For both of the above, this PSM code is tolerant of (in decimal form) 0-16 (0x00 - 0x0F).
    //       This is due to the current implementation of conv_ascii- only intended to convert 0-15
    
    // stopRecording_in: Flag from top.v that tells the PicoBlaze to indicate to the user that recording has been stopped by the system- out of space, error, etc
    //                   0xFF to raise flag (1111 1111)
	wire [3:0] numAudioFiles; // 4-bit reg from state machine, we can store 14 files in memory
	reg [7:0] curVolumeLevel; // current volume, translated to 0-15 8 bit for inp to picoblaze
	reg [6:0] binVolumeLevel; // binary current volume for inp to audio codec. - 7 bits
	wire stopRecording;         // single bit output coming from state machine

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
	wire newAudioFile;   // wire because it is a flag, not a value
	wire [7:0] delAudioFile;   
	wire [7:0] playAudioFile;  
	wire delAllFiles;    // wire because it is a flag, not a value
	wire playPause;      // wire because it is a flag, not a value
	// char_out won't be wired in top.v - loading of display buffer will be procedural in "PB I/O / selection routing" always block
	wire new_oled_data_pres;  // aka: dispDone_out
	
	//Wire Assignments for PB I/O
	assign new_oled_data_pres = (pb_write_strobe && (pb_port_id == 8'h17 && pb_out_port == 8'hFF))? 1'b1 : 1'b0; //raise new_oled_data_pres flag to OLED ctrl if data written to PicoBlaze outp port 17, and that data == FF

	wire pb_clk, OSC_100MHz, oled_clk, clk_100MHz, systemCLK, audio_clk;
	wire [26:0] address;
	wire [31:0] data_in;
	wire [31:0] data_out;
	wire write_enable;
	wire read_request;
	wire read_ack;
	wire read_data_pres;
	wire rdy;
	wire [15:0] audio_in;
	wire [15:0] audio_out;
	wire [1:0] sample_end;
	wire [1:0] sample_req;	
	// // LED wires
	// wire write_to_leds;
	// wire led_reset;
	// assign led_reset = reset; // LED driver expects active high reset, so we just tie it to the same reset as the rest of the system
	

	wire [25:0] max_ram_address;
	// Instantiate RAM Interface
	ram_interface_wrapper ramControl(
			.address(address),
        .data_in(data_in),
        .write_enable(write_enable),
        .read_request(read_request),
        .read_ack(read_ack),
        .data_out(data_out),
        .reset(reset),
        .clk(CLK),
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
        .hw_rzq_pin(hw_rzq_pin),
        .hw_zio_pin(hw_zio_pin),
        .clkout(systemCLK),  // 37.5 MHz CLK out... copy of sys_clk? idk where this routes
        .sys_clk(systemCLK), //37.5MHz CLK for ram
        .rdy(rdy),
        .rd_data_pres(read_data_pres),
        .max_ram_address(max_ram_address),
        .ledRAM(LED[4])
	);

	clk_wiz_100 ram_to_100 (
		.CLK_IN1(systemCLK),      	// IN  - 37.5MHz
		// Clock out ports
		.CLK_OUT1(clk_100MHz),		// OUT - 100MHz
		// Status and control signals
		.RESET(reset),// IN
		.LOCKED(PLL_LOCKED2),
		.CLK_VALID(LED[5])         // LED[5] indicates 37.5MHz->100MHz conversion is valid
	);    
	
	assign pb_clk 		= clk_100MHz;
	assign OSC_100MHz = clk_100MHz;
	assign oled_clk   = clk_100MHz;

	sockit_top audioSystem (
        .OSC_100MHz(OSC_100MHz),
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
        .LED(LED[3:0]),
		.audio_clk(audio_clk),
        .sample_end(sample_end),
        .sample_req(sample_req),
        .audio_input(audio_in),
        .audio_output(audio_out),
        .binAudioLevel(binVolumeLevel) 
    );

	assign AUD_XCK = audio_clk;


	wire smrecording;
	// assign LED[4] = smrecording; 
    //inst ram + audio state machine, provide top level I/O
	StateController ramAudioStateMachine (
		// GPIO
		.ram_clk(systemCLK),
		.clk_100MHz(clk_100MHz),
		.aud_clk(audio_clk),
		.reset(reset),

		.audio_in(audio_in),
		.audio_out(audio_out),
		.sample_end(sample_end),
		.sample_req(sample_req),

		.max_address(max_ram_address), // 26-bit address for RAM
		
		.read_ack(read_ack),
		.dataPresent(read_data_pres),
		.rdy(rdy),
		.data_out(data_out),
		.data_in(data_in),
		.address_out(address),
		.write_enable(write_enable),
		.read_request(read_request),
		//I/O signals to/from PicoBlaze
		.smrecording(smrecording),
		.numAudioFiles(numAudioFiles), // 8-bit number of audio files in memory 											- out from SC
		.PBcreateAudioFile(newAudioFile), // 1-bit flag to indicate that the user has pressed the create audio file button  - in to SC
		.PBdeleteAllFiles(delAllFiles), // 1-bit flag to indicate that the user has pressed the delete all files button     - in to SC
		.PBplayPause(playPause), // 1-bit flag to indicate that the user has pressed the play/pause button                  - in to SC
		.PBidxToPlay(playAudioFile), // 8-bit index of the audio file to play												- in to SC
		.PBidxToDelete(delAudioFile), // 8-bit index of the audio file to delete											- in to SC						
		.PBstopRecording(stopRecording) // 8-bit flag to indicate that the user has pressed the stop recording button      - in to SC
	);


	// LED Driver and control logic - not needed?
	// LED driver expects ACTIVE-HIGH reset - provided by SW[0]
	// led_driver_wrapper led_driver (
	// 	.led_value(pb_out_port),
	// 	.leds(LED),
	// 	.write_to_leds(write_to_leds),
	// 	.reset(led_reset),
	// 	.clk(CLK)
	// );

	
	// UART and control logic - not used in our implementation?
	// UART expects ACTIVE-HIGH reset - provided by SW[0] with renamed net "reset"
	// assign uart_reset = reset;
	// rs232_uart UART (
	// 	.tx_data_in(pb_out_port), // The UART only accepts data from PB, so we just tie the PB output to the UART input.
	// 	.write_tx_data(write_to_uart), // Goes high when PB sends write strobe and PORT_ID is the UART write port number
	// 	.tx_buffer_full(uart_buffer_full),
	// 	.rx_data_out(uart_rx_data),
	// 	.read_rx_data_ack(read_from_uart),
	// 	.rx_data_present(uart_data_present),
	// 	.rs232_tx(rs232_tx),
	// 	.rs232_rx(rs232_rx),
	// 	.reset(uart_reset),
	// 	.clk(CLK)
	// );	


    //inst OLED screen - should (fingers crossed) be a verilog black box / stub for the imported netlist generated from VHDL project.
	reg [511:0] new_oled_data;
	reg [6:0] buffer_idx;
	
	//assign oled_reset = reset; // OLED controller expects active high reset, so we just tie it to the same reset as the rest of the system
	// currently seems to be generating errors about clock and RST input. unsure why 5/4/25
	wire oled_reset;
	assign oled_reset = reset;
    PmodOLEDCtrl oled_inst(
        .CLK(oled_clk),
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
		.clk(pb_clk)
	);	

	assign AUD_MUTE = (curVolumeLevel == 8'h00) ? 1'b0 : 1'b1; //mute is active low- mute if cur volume is 0
	assign newAudioFile = (pb_port_id == 8'h12 && pb_out_port == 8'hFF) ? 1'b1 : 1'b0; //newAudioFile if written to port, else 0
	assign delAudioFile = (pb_port_id == 8'h13) ? pb_out_port : 8'h00; //delAudioFile if written to port, else 0
	assign playAudioFile = (pb_port_id == 8'h14) ? pb_out_port : 8'h00; //playAudioFile if written to port, else 0
	assign delAllFiles = (pb_port_id == 8'h15 && pb_out_port == 8'hFF) ? 1'b1 : 1'b0; //delAllFiles if written to port, else 0
	assign playPause = (pb_port_id == 8'h18 && pb_out_port == 8'hFF) ? 1'b1 : 1'b0; //playPause if written to port, else 0
	// PB I/O selection/routing
	// Handle PicoBlaze Output Port Logic
	//manage picoblaze I/O ports, frame buffer writing
	always @(posedge pb_clk or posedge pb_reset) begin
		if(pb_reset) begin
			pb_in_port <= 0;
			//read_from_uart <= 0;
			new_oled_data <= 512'b0;
			curVolumeLevel <= 8'h08; // "50%" volume at start
			binVolumeLevel <= 7'b1111001; //0db start vol
		end else begin
			// Set pb input port to appropriate value
			case(pb_port_id)
				//POPULATE OUTPUTS FROM PICOBLAZE
				// 8'h12 is newAudioFile flag
				// 8'h13 is delAudioFile  - index of file to delete
				// 8'h14 is playAudioFile - index of file to play
				// 8'h15 is delAllFiles flag
				// 8'h16 is OLED data
				// 8'h17 is picoblaze flag for framebuff outp done
				// 8'h18 is picoblaze playPause flag

				//INPUTS TO PICOBLAZE
				8'h00: pb_in_port <= SW;
				// 8'h02: pb_in_port <= uart_rx_data;
				// 8'h04: pb_in_port <= {7'b0000000,uart_data_present};
				// 8'h05: pb_in_port <= {7'b0000000,uart_buffer_full};
				8'h06: pb_in_port <= {4'b0000, numAudioFiles};
				8'h07: pb_in_port <= curVolumeLevel;
				8'h08: pb_in_port <= stopRecording ? 8'hFF : 8'h00;
				8'h09: pb_in_port <= {4'b0000, BTN};
				default: pb_in_port <= 8'h00;
			endcase

			//Set up dynamic volume control, around 0db start val from sockit_top (1111001 for output, no control of recording vol)
			if (pb_write_strobe && (pb_port_id == 8'h11)) begin
				if (pb_out_port > 8'h0E) begin //if volume is greater than or equal to 15, set to 15
					curVolumeLevel <= 8'h0F; //'decimal' value for picoblaze
					binVolumeLevel <= 7'b1111111; // max binary volume
				end else if (pb_out_port < 8'h01) begin //if volume is less than 1, set to 0 and raise mute flag - keep binary volume at prev val
					curVolumeLevel <= 8'h00;
				end else begin //else set to whatever the user has selected
					if (pb_out_port < 8'h08) begin // if volume is decreased in ref to 0db (0db = 50% volume)
						curVolumeLevel <= pb_out_port;
						binVolumeLevel <= 7'b1111001 - pb_out_port[6:0]; // pb_out_port is 8 bits, so cut down to 7 bits and subtract value from 0db
					end else begin // if volume is increased in ref to 0db (0db = 50% volume)
						curVolumeLevel <= pb_out_port;
						binVolumeLevel <= 7'b1111001 + pb_out_port[6:0]; // pb_out_port is 8 bits, so cut down to 7 bits and add value to 0db
					end
				end
			end

			// Set up write to OLED data buffer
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
			// read_from_uart <= pb_read_strobe & (pb_port_id == 8'h04);
		end
	end

endmodule
