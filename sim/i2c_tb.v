// The codec must receive a new volume when it changes after start-up.
`timescale 1ns / 1ps
module i2c_controller (input clk, output i2c_sclk, inout i2c_sdat, input [23:0] i2c_data,
                       input start, output reg done, output reg ack);
    integer count = 0, sent = 0;
    reg [23:0] last_left, last_right;
    initial begin done = 0; ack = 1; end
    always @(posedge clk) begin
        done <= 0;
        if (start) begin
            count <= 5; sent <= sent + 1;
            if (i2c_data[15:9] == 7'd2) last_left  <= i2c_data;
            if (i2c_data[15:9] == 7'd3) last_right <= i2c_data;
        end else if (count != 0) begin count <= count - 1; done <= count == 1; end
    end
endmodule

module i2c_tb;
    reg clk = 0, reset = 1;
    reg [6:0] level = 7'h79;
    wire sclk, sdat; wire [3:0] status;
    integer errors = 0, n;
    always #10 clk = ~clk;
    i2c_av_config dut (.clk(clk), .reset(reset), .binAudioLevel(level),
                       .i2c_sclk(sclk), .i2c_sdat(sdat), .status(status));
    task check(input ok, input [8*48-1:0] what);
        if (ok !== 1'b1) begin errors = errors + 1; $display("  FAIL: %0s", what); end
    endtask
    initial begin
        #100 reset = 0; #5000;
        check(dut.control.last_left[6:0] === 7'h79, "start-up programs 0 dB");
        n = dut.control.sent; level = 7'h7F; #5000;
        check(dut.control.last_left[6:0] === 7'h7F && dut.control.last_right[6:0] === 7'h7F,
              "new volume reaches both outputs");
        check(dut.control.sent - n == 2, "only the two volume registers are rewritten");
        $display("%0s i2c_volume", errors == 0 ? "PASS" : "FAIL"); $finish;
    end
endmodule
