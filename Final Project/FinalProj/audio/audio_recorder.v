`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 15:47:16 01/30/2015 
// Design Name: 
// Module Name: audio_message_recorder
// Description: Audio recording/playback system with DDR2 RAM and audio codec
//////////////////////////////////////////////////////////////////////////////////

module audio_message_recorder(
    input           reset,              // Active LOW reset
    input           reset_pll,
    input           clk,                // 100 MHz base clock
    input   [7:0]   switches,
    output  [7:0]   leds,
    input           rs232_rx,
    output          rs232_tx,
    input   [3:0]   button,

    // Audio Codec Interface
    inout           AUD_ADCLRCK,
    input           AUD_ADCDAT,
    inout           AUD_DACLRCK,
    output          AUD_DACDAT,
    output          AUD_XCK,
    inout           AUD_BCLK,
    output          AUD_I2C_SCLK,
    inout           AUD_I2C_SDAT,
    output          AUD_MUTE,
    output          PLL_LOCKED,

    // DDR2 RAM Interface
    output          hw_ram_rasn,
    output          hw_ram_casn,
    output          hw_ram_wen,
    output  [2:0]   hw_ram_ba,
    inout           hw_ram_udqs_p,
    inout           hw_ram_udqs_n,
    inout           hw_ram_ldqs_p,
    inout           hw_ram_ldqs_n,
    output          hw_ram_udm,
    output          hw_ram_ldm,
    output          hw_ram_ck,
    output          hw_ram_ckn,
    output          hw_ram_cke,
    output          hw_ram_odt,
    output  [12:0]  hw_ram_ad,
    inout   [15:0]  hw_ram_dq,
    inout           hw_rzq_pin,
    inout           hw_zio_pin,

    output          ledRAM,
    output          freqcount,
    output  [2:0]   LED
);

//-----------------------------------
// Wire and Register Declarations
//-----------------------------------

// PicoBlaze Interface
wire        pb_read_strobe, pb_write_strobe, pb_reset, pb_interrupt, pb_int_ack;
wire [7:0]  pb_port_id, pb_out_port;
reg  [7:0]  pb_in_port;

// UART
wire        write_to_uart, uart_buffer_full, uart_data_present;
reg         read_from_uart;
wire        uart_reset;
wire [7:0]  uart_rx_data;

// LED and Control
wire        write_to_leds, led_reset;

// Clocks
wire        main_clk, ram_clk, audio_clk, systemCLK, clk_100MHz;

// Audio
wire [1:0]  sample_end, sample_req;
wire [15:0] audio_input;
reg  [15:0] audio_output;
reg  [1:0]  recordmode = 2'b00;
reg         audio_mute = 1'b0;

// DDR2 RAM Control
reg  [25:0] DDR2_address = 26'h0000000;
reg  [25:0] DDR2_max_address;
reg  [15:0] DDR2_data_in;
reg         DDR2_write_enable = 1'b1;
wire        DDR2_rdy, DDR2_rd_data_pres;
reg         DDR2_read_request, DDR2_read_ack;
wire [15:0] DDR2_data_out;

reg  [7:0]  DDR2_address_low, DDR2_address_mid, DDR2_address_high;
reg  [2:0]  DDR2_address_banksel;

// Additional RAM Interface Signals
reg  [25:0] address = 0;
reg  [15:0] RAMin;
wire [15:0] RAMout;
reg  [7:0]  dataOut;
reg         reqRead, enableWrite, ackRead = 0;
reg  [7:0]  audio_ramhi, audio_ramlo;
reg  [3:0]  state = 4'b0000;
reg         ram_write_request, ram_read_request;
reg         ram_write_ack, ram_read_ack;
reg  [15:0] audio_input_sample, audio_output_sample, debug_sample;

// State Definitions
parameter stInit         = 4'b0000;
parameter stReadFromPorts = 3'b001;
parameter stMemWrite     = 3'b0010;
parameter stMemReadReq   = 3'b0011;
parameter stMemReadData  = 3'b0100;

//-----------------------------------
// Clock Generation
//-----------------------------------

clkgen clock_generator (
    .CLK_IN1(systemCLK),
    .CLK_OUT1(clk_100MHz)
);

clk_wiz_v3_6 pll (
    .CLK_IN1(clk_100MHz),
    .CLK_OUT1(main_clk),    // 50 MHz
    .CLK_OUT2(audio_clk),   // 11.2896 MHz
    .RESET(reset_pll),
    .LOCKED(PLL_LOCKED)
);

endmodule
