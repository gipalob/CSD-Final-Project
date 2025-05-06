//
// Demo of Analog Devices SSM2603 audio codec
// Digilent Anvyl Board
//
// To hear the results of the test hardware on the FPGA, 
// plug your speakers into the green audio port 
// and the microphone into the pink audio port. Flip SW7 
// to hear the sine wave and SW6 to hear the microphone feedback. 
// If you are using headphones, strongly suggest that 
// you do not actually put them on in the sine wave mode, 
// as the volume at 0 dB is quite loud.
//  SW7 - Pure tone mode
//  SW6 - Feedback mode
//  SW0 - Active Low Reset

module sockit_top (
	input  OSC_100MHz,

    inout  AUD_ADCLRCK,
    input  AUD_ADCDAT,

    inout  AUD_DACLRCK,
    output AUD_DACDAT,

    output AUD_XCK,
    inout  AUD_BCLK,

    output AUD_I2C_SCLK,
    inout  AUD_I2C_SDAT,

	output PLL_LOCKED,
	
    input reset, //sockit_top only uses KEY[0] as reset- buttons are reserved for picoblaze, SW[0] is reset in top.v
    //input  [3:0] KEY,
    //input  [3:0] SW, // SW not needed (?), used as input to audio_effects module
    output [3:0] LED,

    output [1:0] sample_end,
    output [1:0] sample_req,
    output [15:0] audio_input, //microphone input to the codec
    input [15:0] audio_output, //data for speaker output
    input [6:0] binAudioLevel //7-bit audio level from top.v - an input to the audio codec to be loaded into codec's regs
);

//wire reset = !KEY[0]; reset alr tied to SW[0] in top.v
wire main_clk;
wire audio_clk;

// wire [15:0] audio_output;
// wire [15:0] audio_input;

// Clock PLL that synthesizes two frequencies: 50 MHz and 11.2896 MHz
// Input 100 MHz 
clk_wiz_v3_6 pll (
	 .CLK_IN1 (OSC_100MHz),
	 .CLK_OUT1 (main_clk),   // 50 MHz
    .CLK_OUT2 (audio_clk),  // 11.2896 MHz
	 .RESET (reset),
	 .LOCKED (PLL_LOCKED)
);

// I2C Protocol - FPGA is Master, Codec is Slave
i2c_av_config av_config (
    .clk (main_clk),
    .reset (reset),
    .binAudioLevel (binAudioLevel), //7-bit audio level from top.v - an input to the audio codec to be loaded into codec's regs
    .i2c_sclk (AUD_I2C_SCLK),
    .i2c_sdat (AUD_I2C_SDAT),
    .status (LED)
);

assign AUD_XCK = audio_clk;
// Serial to parallel conversion 
audio_codec ac (
    .clk (audio_clk),
    .reset (reset),
    .sample_end (sample_end),
    .sample_req (sample_req),
    .audio_output (audio_output),
    .audio_input (audio_input),
    .channel_sel (2'b10),

    .AUD_ADCLRCK (AUD_ADCLRCK),
    .AUD_ADCDAT (AUD_ADCDAT),
    .AUD_DACLRCK (AUD_DACLRCK),
    .AUD_DACDAT (AUD_DACDAT),
    .AUD_BCLK (AUD_BCLK)
);

// Audio source
// (1) Sine wave mode (tone)  SW7 UP
// (2) Playback mode (feedback from LINE IN to LINE OUT) SW6 UP

// audio_effects ae (
// 	  .clk (audio_clk),
//     .sample_end (sample_end[1]),
//     .sample_req (sample_req[1]),
//     .audio_output (audio_output),
//     .audio_input  (audio_input),
//     .control (SW)
// );

endmodule
