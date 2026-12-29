`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    19:08:53 04/24/2025 
// Design Name: 
// Module Name:    PmodOLEDCtrl 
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
//	THIS MODULE IS A STUB FOR PmodOLEDCtrl.ngc.
// IF WE'RE HAVING ISSUES, THE PROJECT HELD IN FinalProj/Anvyl_OLED/project MUST BE MODIFIED, Synthesize - XST -> Generate Post-Synthesis Simulation Model, THEN RE-IMPORT PmodOLEDCtrl.ngc.
// ISE WILL ASSOCIATE THIS STUB TO THE NEW NETLIST.
	//Just a P.I.T.A., because Digilent's project examples are written in VHDL. this is how it is :(
module PmodOLEDCtrl(
    input CLK,
    input RST,
    output SDIN,
    output SCLK,
    output DC,
    output RES,
    output VBAT,
    output VDD,

    input new_data,
    input [511:0] disp_data
    );
endmodule
