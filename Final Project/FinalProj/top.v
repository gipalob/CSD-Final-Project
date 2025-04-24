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
module top(
    );

    //inst OLED screen - should (fingers crossed) be a verilog black box for the imported VHDL module.
    PmodOLEDCtrl oled_inst(
        .CLK(OLEDclk),
        .RST(OLEDreset),
        .SDIN(oled_clk),
        .SCLK(oled_data),
        .DC(), // Data/Command select- 0 = Command, 1 = Data
        .RES(), // HW level reset
        .VBAT(), // Enables / Controls power to OLED charge pump (power supply)
        .VDD() // "powers oled logic" according to chatgpt
    );

    //inst picoblaze



    //inst audio codec
    
    //inst ram state machine, wire to codec


endmodule
