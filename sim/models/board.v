// Stand-ins for everything in top.v that needs Xilinx primitives, VHDL, or
// files that are not redistributed here. Port lists match what top.v connects.
`timescale 1ns / 1ps

// DDR2 behind the course's wrapper: word addressed, reads return after a delay
// into a first-word fall-through buffer popped by read_ack.
module ram_interface_wrapper (
    input [25:0] address, input [31:0] data_in,
    input write_enable, input read_request, input read_ack,
    output [31:0] data_out, input reset, input clk,
    output hw_ram_rasn, output hw_ram_casn, output hw_ram_wen, output [2:0] hw_ram_ba,
    inout hw_ram_udqs_p, inout hw_ram_udqs_n, inout hw_ram_ldqs_p, inout hw_ram_ldqs_n,
    output hw_ram_udm, output hw_ram_ldm, output hw_ram_ck, output hw_ram_ckn,
    output hw_ram_cke, output hw_ram_odt, output [12:0] hw_ram_ad, inout [15:0] hw_ram_dq,
    inout hw_rzq_pin, inout hw_zio_pin,
    output reg clkout, input sys_clk, output reg rdy, output rd_data_pres,
    output [25:0] max_ram_address, output reg ledRAM
);
    localparam LATENCY = 8;
    reg [31:0] mem [0:65535];
    reg [25:0] max_word = 26'd65535;          // tests shrink this to fill memory
    reg [31:0] queue [0:15];
    reg [3:0]  head = 0, tail = 0;
    reg [31:0] pipe [0:LATENCY-1];
    reg [LATENCY-1:0] pipe_v = 0;
    integer i, writes = 0;

    assign max_ram_address = max_word;
    assign data_out = queue[head];
    assign rd_data_pres = head != tail;

    initial begin clkout = 0; rdy = 0; ledRAM = 0; #2000 rdy = 1; end
    always #13.333 clkout = ~clkout;          // 37.5 MHz

    always @(posedge sys_clk) begin
        if (reset) begin head <= 0; tail <= 0; pipe_v <= 0; end
        else begin
            if (write_enable) begin mem[address[15:0]] <= data_in; writes <= writes + 1; end
            pipe[0] <= mem[address[15:0]];
            pipe_v  <= {pipe_v[LATENCY-2:0], read_request};
            for (i = 1; i < LATENCY; i = i + 1) pipe[i] <= pipe[i-1];
            if (pipe_v[LATENCY-1]) begin queue[tail] <= pipe[LATENCY-1]; tail <= tail + 1'b1; end
            if (read_ack && head != tail) head <= head + 1'b1;
        end
    end
endmodule

module clk_wiz_100 (input CLK_IN1, output reg CLK_OUT1, input RESET,
                    output LOCKED, output CLK_VALID);
    initial CLK_OUT1 = 0;
    always #5 CLK_OUT1 = ~CLK_OUT1;
    assign LOCKED = ~RESET, CLK_VALID = ~RESET;
endmodule

// Codec side of sockit_top: the same per-frame strobe order as the course's
// audio_codec (256 clocks per frame; `frame` can be shortened to save time).
module sockit_top (
    input OSC_100MHz, inout AUD_ADCLRCK, input AUD_ADCDAT, inout AUD_DACLRCK,
    output AUD_DACDAT, inout AUD_BCLK, output AUD_I2C_SCLK, inout AUD_I2C_SDAT,
    output PLL_LOCKED, output reg audio_clk, input reset, output [3:0] LED,
    output [1:0] sample_end, output [1:0] sample_req,
    output [15:0] audio_input, input [15:0] audio_output, input [6:0] binAudioLevel
);
    integer frame = 32, phase = 0, in_n = 0, out_n = 0, src_len = 0;
    reg [15:0] src  [0:65535];                // microphone samples; a ramp if empty
    reg [15:0] left [0:65535];                // speaker samples, one per frame
    reg [15:0] right[0:65535];

    initial audio_clk = 0;
    always #44.3 audio_clk = ~audio_clk;      // 11.2896 MHz
    assign PLL_LOCKED = ~reset;

    assign audio_input   = src_len == 0 ? in_n[15:0] : (in_n < src_len ? src[in_n] : 16'd0);
    assign sample_end[1] = phase == frame/4;
    assign sample_end[0] = phase == 3*frame/4;
    assign sample_req[1] = phase == frame-2;
    assign sample_req[0] = phase == frame/2-2;

    always @(posedge audio_clk) begin
        if (phase == frame-1) begin           // codec latches the left sample here
            left[out_n[15:0]] <= audio_output;
            in_n <= in_n + 1;
            phase <= 0;
        end else begin
            if (phase == frame/2-1) begin right[out_n[15:0]] <= audio_output; out_n <= out_n + 1; end
            phase <= phase + 1;
        end
    end
endmodule

module PmodOLEDCtrl (input CLK, input RST, output SDIN, output SCLK, output DC,
                     output RES, output VBAT, output VDD,
                     input new_data, input [511:0] disp_data);
endmodule

// PicoBlaze bus functional model. Like KCPSM6, port_id and out_port carry
// register contents at all times and only mean something while a strobe is high.
module picoblaze (output reg [7:0] port_id, output reg read_strobe, input [7:0] in_port,
                  output reg write_strobe, output reg [7:0] out_port,
                  input interrupt, output interrupt_ack, input reset, input clk);
    initial begin port_id = 0; out_port = 0; read_strobe = 0; write_strobe = 0; end

    task bus(input [7:0] port, input [7:0] value, input strobe);
        begin
            @(negedge clk) port_id = port; out_port = value;
            @(negedge clk) write_strobe = strobe;       // second cycle of OUTPUT
            @(negedge clk) write_strobe = 0; port_id = 0; out_port = 0;
        end
    endtask
endmodule
