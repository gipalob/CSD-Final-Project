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
    );

    //From 'Final project considerations'
        // o	Perform message playback (readout digital audio stored) and supply to the audio codec.
        // o	Accept/store the digital output from the audio codec. The messages are analog.
        // o	After each successful storing of the message, increment the address.
        // o	The controlling states within RAM should be enough to act on user input that goes picoblaze first, then top module followed by RAM again. 
        // o	An ideal RAM FSM should have read/write capability with corresponding set/reset address.  

    //WIRES FOR RAM INTERFACE WRAPPER AND AUDIO CODEC NEEDED

	module ram_interface_wrapper (
		address, data_in, write_enable, read_request, read_ack, data_out, reset, clk, 
		hw_ram_rasn, hw_ram_casn, hw_ram_wen, hw_ram_ba, hw_ram_udqs_p, hw_ram_udqs_n, 
		hw_ram_ldqs_p, hw_ram_ldqs_n, hw_ram_udm, hw_ram_ldm, hw_ram_ck, hw_ram_ckn, 
		hw_ram_cke, hw_ram_odt, hw_ram_ad, hw_ram_dq, hw_rzq_pin, hw_zio_pin, 
		clkout, sys_clk, rdy, rd_data_pres,
		max_ram_address, ledRAM
	);


    //state machine here :3


endmodule
